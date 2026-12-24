#!/usr/bin/env python3
"""Boot an Ixolo amd64 ISO read-only in QEMU, install cross-built pkgsrc
packages onto writable MFS ramdisks, and run runtime smoke checks.

Neither the ISO nor the host workspace is modified: binary packages from
--packages-dir are packed into a temporary padded USTAR image attached
read-only as IDE disk 1 (/dev/c0d1).
"""

import argparse
import glob
import os
import re
import select
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import time

MARK = "QT_DONE"
PROMPT = "QT#"


class Timeout(Exception):
    pass


def kvm_usable():
    if not os.access("/dev/kvm", os.R_OK | os.W_OK):
        return False
    try:
        fd = os.open("/dev/kvm", os.O_RDWR)
        os.close(fd)
        return True
    except OSError:
        return False


class Serial:
    """QEMU guest serial console driven over a Unix domain socket."""

    def __init__(self, sock_path, log_fp):
        self.sock = None
        deadline = time.time() + 30
        while self.sock is None:
            try:
                s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                s.connect(sock_path)
                self.sock = s
            except OSError:
                if time.time() > deadline:
                    raise
                time.sleep(0.2)
        self.buf = bytearray()
        self.log = log_fp

    def pump(self, timeout):
        r, _, _ = select.select([self.sock], [], [], timeout)
        if not r:
            return True
        data = self.sock.recv(65536)
        if not data:
            return False
        self.buf.extend(data)
        self.log.write(data)
        self.log.flush()
        return True

    def expect(self, pattern, timeout, start=0):
        rx = re.compile(pattern.encode(), re.M)
        deadline = time.time() + timeout
        while True:
            m = rx.search(self.buf, start)
            if m:
                return m
            left = deadline - time.time()
            if left <= 0:
                raise Timeout(pattern)
            if not self.pump(min(left, 1.0)):
                raise Timeout(pattern + " (EOF)")

    def send(self, text):
        # MINIX tty input buffer is 256 bytes: drip one character at a time.
        for ch in text:
            try:
                self.sock.sendall(ch.encode())
            except OSError as exc:
                raise Timeout("guest gone: %s" % exc)
            time.sleep(0.025)

    def wait_prompt(self, timeout=10):
        deadline = time.time() + timeout
        while not self.buf.rstrip().endswith(PROMPT.encode()):
            left = deadline - time.time()
            if left <= 0 or not self.pump(min(left, 0.5)):
                return
        time.sleep(0.05)

    def run(self, cmd, timeout=60):
        self.wait_prompt()
        start = len(self.buf)
        self.send("%s; echo QT_RC=$? QT_'DONE'\n" % cmd)
        m = self.expect(r"QT_RC=(\d+) " + MARK + r"\s*\r?\n", timeout, start)
        out = self.buf[start:m.start()].decode("utf-8", "replace")
        out = out.split("\n", 1)[1] if "\n" in out else ""
        return int(m.group(1)), out.replace("\r", "").strip()


def build_package_disk(packages_dir, disk_path):
    """Pack *.tgz and pkg_summary* into a cylinder-padded USTAR tar image."""
    pkg_files = sorted(glob.glob(os.path.join(packages_dir, "*.tgz")))
    if not pkg_files:
        raise RuntimeError("No .tgz packages found in %s" % packages_dir)

    with tarfile.open(disk_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        for path in pkg_files:
            tf.add(path, arcname="pkgs/" + os.path.basename(path))
        for idx in ("pkg_summary", "pkg_summary.bz2", "pkg_summary.gz"):
            idx_path = os.path.join(packages_dir, idx)
            if os.path.isfile(idx_path):
                tf.add(idx_path, arcname="pkgs/" + idx)

    # MINIX IDE geometry uses 16x63x512 cylinders; tar reads in 10 KB records.
    cyl = 16 * 63 * 512
    size = os.path.getsize(disk_path) + 10240
    with open(disk_path, "ab") as fp:
        fp.truncate((size + cyl - 1) // cyl * cyl)
    return [os.path.basename(p) for p in pkg_files]


def pick_install_order(pkg_basenames):
    """Order dependency packages first so pkg_add resolves locally cleanly."""
    priority = [
        "libnbcompat-",
        "bootstrap-mk-files-",
        "digest-",
        "bmake-",
        "gmake-",
        "bash-",
        "bzip2-",
        "xz-",
        "lz4-",
        "zstd-",
        "db4-",
        "libffi-",
        "libuuid-",
        "mpdecimal-",
        "ncurses-",
        "readline-",
        "sqlite3-",
        "libfetch-",
        "libarchive-",
        "pkg_install-",
        "pkgin-",
        "libunistring-",
        "libidn2-",
        "xmlcatmgr-",
        "libxml2-",
        "nghttp2-",
        "curl-",
        "expat-",
        "pcre2-",
        "gettext-lib-",
        "m4-",
        "flex-",
        "python313-",
        "gettext-tools-",
        "bison-",
        "pkgconf-",
        "libtool-base-",
        "ninja-build-",
        "meson-",
        "libuv-",
        "rhash-",
        "cmake-",
        "vim-share-",
        "vim-",
        "openssh-",
        "git-base-",
        "brotli-",
        "png-",
        "freetype2-",
        "pixman-",
        "glib2-",
        "dbus-",
    ]
    ordered = []
    remaining = list(pkg_basenames)
    for pref in priority:
        for name in list(remaining):
            if name.startswith(pref):
                ordered.append(name)
                remaining.remove(name)
    ordered.extend(sorted(remaining))
    return ordered


def stage_guest_storage(ser, ram4_kb):
    """Mount writable MFS/tmpfs storage for /mnt (tarballs) and /usr/pkg."""
    rc, out = ser.run(
        "ramdisk %d /dev/ram4 && mkfs.mfs /dev/ram4 && "
        "mount /dev/ram4 /mnt && mkdir -p /mnt/pkgdb && "
        "(cd /mnt && tar xf /dev/c0d1)" % ram4_kb,
        420,
    )
    if rc != 0:
        print("qemu-validate: failed staging /mnt:\n%s" % out, file=sys.stderr)
        return False

    rc, out = ser.run(
        "if mount -t tmpfs none /usr/pkg; then true; "
        "elif ramdisk 262144 /dev/ram5 && mkfs.mfs /dev/ram5; then mount /dev/ram5 /usr/pkg; "
        "else exit 1; fi && "
        "mkdir -p /usr/pkg/etc /usr/pkg/var/db /usr/pkg/pkgdb",
        120,
    )
    if rc != 0:
        print("qemu-validate: failed mounting writable /usr/pkg:\n%s" % out, file=sys.stderr)
        return False

    rc, out = ser.run(
        "(cd /etc && tar cf /mnt/etc.tar .) && "
        "mount -t tmpfs none /etc && "
        "(cd /etc && tar xf /mnt/etc.tar)",
        60,
    )
    if rc != 0:
        print("qemu-validate: failed mounting writable /etc:\n%s" % out, file=sys.stderr)
        return False
    return True


def run_remote_pkgin_test(ser, ordered, repo_url):
    """Bootstrap pkgin from /mnt/pkgs and install digest from remote HTTPS repo."""
    rc, out = ser.run(
        "echo 'nameserver 10.0.2.3' > /etc/resolv.conf && "
        "ifconfig em0 inet 10.0.2.15 netmask 255.255.255.0 up && "
        "route add default 10.0.2.2",
        60,
    )
    print("qemu-validate: network setup -> rc=%d%s" % (rc, "\n" + out if rc else ""), flush=True)
    if rc != 0:
        return 1

    bootstrap_prefixes = (
        "libnbcompat-",
        "sqlite3-",
        "xz-",
        "libarchive-",
        "pkg_install-",
        "pkgin-",
    )
    bootstrap_pkgs = [
        p for p in ordered if any(p.startswith(pref) for pref in bootstrap_prefixes)
    ]
    for pkg in bootstrap_pkgs:
        rc, out = ser.run(
            "PKG_PATH=/mnt/pkgs /usr/sbin/pkg_add -K /usr/pkg/pkgdb /mnt/pkgs/%s" % pkg,
            180,
        )
        print(
            "qemu-validate: bootstrap pkg_add %-28s -> %s"
            % (pkg, "OK" if rc == 0 else "FAIL(rc=%d)" % rc),
            flush=True,
        )
        if rc != 0:
            print("  output: %s" % out, flush=True)
            return 1

    rc, out = ser.run(
        "mkdir -p /usr/pkg/etc/pkgin && echo '%s' > /usr/pkg/etc/pkgin/repositories.conf"
        % repo_url,
        30,
    )
    if rc != 0:
        print("qemu-validate: failed writing repositories.conf:\n%s" % out, file=sys.stderr)
        return 1

    for label, cmd_str in (
        ("pkgin update", "PKG_DBDIR=/usr/pkg/pkgdb /usr/pkg/bin/pkgin -y update"),
        ("pkgin in digest", "PKG_DBDIR=/usr/pkg/pkgdb /usr/pkg/bin/pkgin -y in digest"),
        ("digest sha256", "echo ixolo | /usr/pkg/bin/digest sha256"),
    ):
        rc, out = ser.run(cmd_str, 180)
        status = "PASS" if rc == 0 else "FAIL(rc=%d)" % rc
        print("qemu-validate: remote %-16s -> %s" % (label, status), flush=True)
        if out:
            print("  output: %s" % out.replace("\n", " / "), flush=True)
        if rc != 0:
            return 1

    print("qemu-validate: LIVE REMOTE PKGIN CHECK PASSED", flush=True)
    return 0


def main():
    ap = argparse.ArgumentParser(
        description="Validate cross-built pkgsrc-ng packages in live QEMU Ixolo ISO"
    )
    ap.add_argument(
        "--iso",
        default="/home/david/Documentos/Code/minix/minix_amd64.iso",
        help="Path to Ixolo amd64 ISO (opened read-only)",
    )
    ap.add_argument(
        "--packages-dir",
        default=os.path.join(
            os.path.dirname(os.path.abspath(__file__)),
            "..",
            "packages",
            "ixolo-0.1",
            "x86_64",
            "All",
        ),
        help="Path to packages/<ver>/<arch>/All directory",
    )
    ap.add_argument(
        "--test-remote-pkgin",
        action="store_true",
        help="Enable SLIRP networking and test pkgin update/install from --repo-url",
    )
    ap.add_argument(
        "--repo-url",
        default="https://github.com/Ixolo-org/pkgsrc-ng/releases/download/packages-ixolo-0.1-x86_64",
        help="Remote pkgin repository URL for --test-remote-pkgin",
    )
    ap.add_argument("--qemu", default="qemu-system-x86_64")
    ap.add_argument("--mem", type=int, default=3072, help="Guest RAM in MB")
    ap.add_argument("--smp", type=int, default=1, help="Guest vCPU count")
    ap.add_argument("--boot-timeout", type=int, default=180)
    args = ap.parse_args()

    if not os.path.isfile(args.iso):
        print("ISO not found: %s" % args.iso, file=sys.stderr)
        return 2

    tmpdir = tempfile.mkdtemp(prefix="ixolo-pkg-val.")
    proc = None
    log_fp = open(os.path.join(tmpdir, "serial.log"), "wb")
    try:
        disk_path = os.path.join(tmpdir, "packages.tar")
        pkg_files = build_package_disk(os.path.abspath(args.packages_dir), disk_path)
        ordered = pick_install_order(pkg_files)
        tar_mb = (os.path.getsize(disk_path) + (1024 * 1024) - 1) // (1024 * 1024)
        ram4_kb = max(131072, (tar_mb * 2 + 64) * 1024)
        print(
            "qemu-validate: packed %d packages (%d MB tar, %d MB /dev/ram4)"
            % (len(ordered), tar_mb, ram4_kb // 1024),
            flush=True,
        )

        sock_path = os.path.join(tmpdir, "serial.sock")
        cmd = [args.qemu]
        if kvm_usable():
            # -tsc-deadline: with the TSC-deadline LAPIC timer the guest loses
            # its clock tick (boots stall after inetd, sleep() hangs).
            cmd += ["-enable-kvm", "-cpu", "host,-tsc-deadline"]
            print("qemu-validate: using KVM", flush=True)
        else:
            cmd += ["-cpu", "max"]
            print("qemu-validate: KVM unavailable, using TCG (-cpu max)", flush=True)
        cmd += [
            "-smp", str(args.smp),
            "-m", str(args.mem),
            "-cdrom", os.path.abspath(args.iso),
            "-boot", "d",
            "-display", "none",
            "-monitor", "none",
            "-no-reboot",
            "-serial", "unix:%s,server,nowait" % sock_path,
            "-drive", "file=%s,if=ide,index=1,format=raw,snapshot=on" % disk_path,
        ]
        if args.test_remote_pkgin:
            cmd += ["-netdev", "user,id=n0", "-device", "e1000,netdev=n0"]

        proc = subprocess.Popen(
            cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE
        )
        try:
            ser = Serial(sock_path, log_fp)
        except Exception:
            if proc.poll() is not None and proc.stderr is not None:
                err = proc.stderr.read().decode("utf-8", "replace").strip()
                if err:
                    print("qemu-validate: qemu stderr:\n%s" % err, file=sys.stderr)
            raise

        t0 = time.time()
        ser.expect(r"login: $", args.boot_timeout)
        print("qemu-validate: booted to login in %.1fs" % (time.time() - t0), flush=True)
        ser.send("root\n")
        ser.expect(r"# $", 60)
        ser.send("PS1='Q''T#'\n")
        ser.expect(r"\n" + PROMPT, 30)

        # Ixolo's base /etc/profile sets LD_LIBRARY_PATH=/lib:/usr/lib:... ahead of DT_RPATH,
        # which would shadow /usr/pkg/lib when base /usr/lib ships the same SONAME (e.g. libdbus-1).
        ser.run("unset LD_LIBRARY_PATH", 10)

        rc, out = ser.run("uname -srmp; ls -d /dev/ram* 2>/dev/null; mount", 30)
        print("qemu-validate: guest info (rc=%d):\n%s" % (rc, out), flush=True)

        if not stage_guest_storage(ser, ram4_kb):
            return 1

        if args.test_remote_pkgin:
            return run_remote_pkgin_test(ser, ordered, args.repo_url)

        # Install each package in dependency order using PKG_PATH=/mnt/pkgs.
        failures = []
        for pkg in ordered:
            rc, out = ser.run(
                "PKG_PATH=/mnt/pkgs /usr/sbin/pkg_add -K /mnt/pkgdb /mnt/pkgs/%s" % pkg,
                180,
            )
            status = "OK" if rc == 0 else "FAIL(rc=%d)" % rc
            print("qemu-validate: pkg_add %-32s -> %s" % (pkg, status), flush=True)
            if rc != 0:
                print("  output: %s" % out, flush=True)
                failures.append(("pkg_add " + pkg, rc, out))

        # Smoke test binaries corresponding to installed Tier 1 and Tier 2 packages.
        smoke_checks = [
            ("digest", "/usr/pkg/bin/digest", "echo ixolo | /usr/pkg/bin/digest sha256"),
            ("bmake", "/usr/pkg/bin/bmake", "/usr/pkg/bin/bmake -V MACHINE_ARCH -f /dev/null"),
            ("gmake", "/usr/pkg/bin/gmake", "v=$(/usr/pkg/bin/gmake --version) && printf '%s\\n' \"$v\" | head -n 1"),
            ("bash", "/usr/pkg/bin/bash", "/usr/pkg/bin/bash -c 'echo BASH_OK:$BASH_VERSION'"),
            ("bash-jc", "/usr/pkg/bin/bash", "/usr/pkg/bin/bash -c 'set -m; set -o | grep -q \"monitor.*on\" && echo JC_OK'"),
            ("pkg_info", "/usr/pkg/sbin/pkg_info", "/usr/pkg/sbin/pkg_info -V"),
            ("pkgin", "/usr/pkg/bin/pkgin", "/usr/pkg/bin/pkgin -v"),
            ("curl", "/usr/pkg/bin/curl", "v=$(/usr/pkg/bin/curl --version) && printf '%s\\n' \"$v\" | head -n 2"),
            ("vim", "/usr/pkg/bin/vim", "v=$(/usr/pkg/bin/vim --version) && printf '%s\\n' \"$v\" | head -n 2"),
            ("ssh", "/usr/pkg/bin/ssh", "/usr/pkg/bin/ssh -V 2>&1"),
            ("git", "/usr/pkg/bin/git", "/usr/pkg/bin/git --version"),
            ("pkgconf", "/usr/pkg/bin/pkgconf", "/usr/pkg/bin/pkgconf --version"),
            ("m4", "/usr/pkg/bin/gm4", "v=$(/usr/pkg/bin/gm4 --version) && printf '%s\\n' \"$v\" | head -n 1"),
            ("libtool", "/usr/pkg/bin/libtool", "v=$(/usr/pkg/bin/libtool --version) && printf '%s\\n' \"$v\" | head -n 1"),
            ("bison", "/usr/pkg/bin/bison", "v=$(/usr/pkg/bin/bison --version) && printf '%s\\n' \"$v\" | head -n 1"),
            ("msgfmt", "/usr/pkg/bin/msgfmt", "v=$(/usr/pkg/bin/msgfmt --version) && printf '%s\\n' \"$v\" | head -n 1"),
            (
                "python3.13",
                "/usr/pkg/bin/python3.13",
                "/usr/pkg/bin/python3.13 -c \"import sys, ssl, hashlib, sqlite3, ctypes, curses; print('PY_OK:' + sys.version.split()[0])\"",
            ),
            (
                "ctypes-closure",
                "/usr/pkg/bin/python3.13",
                "/usr/pkg/bin/python3.13 -c \"import ctypes as c; f=c.CFUNCTYPE(c.c_int,c.c_int)(lambda x: x+41); assert f(1)==42; print('CTYPES_CLOSURE_OK')\"",
            ),
            (
                "sqlite3-wal",
                "/usr/pkg/bin/sqlite3",
                "db=/tmp/qt_wal.db; rm -f \"$db\" \"$db-wal\" \"$db-shm\"; /usr/pkg/bin/sqlite3 \"$db\" 'PRAGMA journal_mode=WAL; CREATE TABLE t(x INT); INSERT INTO t VALUES(42); SELECT x FROM t;' && rm -f \"$db\" \"$db-wal\" \"$db-shm\"",
            ),
            (
                "uv-exepath",
                "/usr/pkg/bin/python3.13",
                "[ -e /usr/pkg/lib/libuv.so ] || { echo MISSING_BIN; exit 0; }; /usr/pkg/bin/python3.13 -c \"import ctypes as c; u=c.CDLL('/usr/pkg/lib/libuv.so'); b=c.create_string_buffer(512); s=c.c_size_t(512); rc=u.uv_exepath(b,c.byref(s)); p=b.value.decode(); assert rc==0 and 'python3.13' in p, (rc,p); print('UV_EXEPATH_OK:' + p)\"",
            ),
            ("ninja", "/usr/pkg/bin/ninja", "/usr/pkg/bin/ninja --version"),
            ("meson", "/usr/pkg/bin/meson", "/usr/pkg/bin/meson --version"),
            ("cmake", "/usr/pkg/bin/cmake", "v=$(/usr/pkg/bin/cmake --version) && printf '%s\\n' \"$v\" | head -n 1"),
            (
                "tier3a-pc",
                "/usr/pkg/bin/pkg-config",
                "v=$(/usr/pkg/bin/pkg-config --modversion pixman-1 freetype2 glib-2.0 dbus-1) && printf '%s\\n' \"$v\" | tr '\\n' ' '",
            ),
            ("gio", "/usr/pkg/bin/gio", "/usr/pkg/bin/gio version"),
            (
                "dbus-daemon",
                "/usr/pkg/bin/dbus-daemon",
                "v=$(/usr/pkg/bin/dbus-daemon --version) && printf '%s\\n' \"$v\" | head -n 1",
            ),
            ("dbus-uuidgen", "/usr/pkg/bin/dbus-uuidgen", "/usr/pkg/bin/dbus-uuidgen"),
            (
                "dlopen-gfx",
                "/usr/pkg/bin/python3.13",
                "/usr/pkg/bin/python3.13 -c \"import ctypes as c; c.CDLL('/usr/pkg/lib/libpixman-1.so'); c.CDLL('/usr/pkg/lib/libfreetype.so'); print('GFX_SO_OK')\"",
            ),
            (
                "dlopen-bus",
                "/usr/pkg/bin/python3.13",
                "/usr/pkg/bin/python3.13 -c \"import ctypes as c; [c.CDLL('/usr/pkg/lib/'+n) for n in ('libglib-2.0.so','libgobject-2.0.so','libgio-2.0.so','libdbus-1.so')]; print('BUS_SO_OK')\"",
            ),
            ("perl", "/usr/pkg/bin/perl", "/usr/pkg/bin/perl -e 'print \"PERL_OK:\" . $] . \"\\n\"'"),
        ]
        for label, bin_path, cmd_str in smoke_checks:
            rc, out = ser.run(
                "if [ -x %s ]; then %s; else echo MISSING_BIN; fi"
                % (bin_path, cmd_str),
                60,
            )
            if "MISSING_BIN" in out:
                print("qemu-validate: smoke %-12s -> SKIP (not installed)" % label, flush=True)
            elif rc == 0 and "Shared object" not in out and "wrong number of segments" not in out:
                print("qemu-validate: smoke %-12s -> PASS | %s" % (label, out.replace("\n", " / ")), flush=True)
            else:
                print("qemu-validate: smoke %-12s -> FAIL(rc=%d) | %s" % (label, rc, out), flush=True)
                failures.append(("smoke " + label, rc, out))

        if failures:
            print("qemu-validate: %d check(s) FAILED" % len(failures), file=sys.stderr)
            return 1
        print("qemu-validate: ALL INSTALL AND RUNTIME SMOKE CHECKS PASSED", flush=True)
        return 0
    except Timeout as exc:
        print("qemu-validate: TIMEOUT waiting for %s" % exc, file=sys.stderr)
        if "ser" in locals() and ser.buf:
            tail = ser.buf[-1000:].decode("utf-8", "replace").replace("\r", "")
            print("qemu-validate: serial tail:\n%s" % tail, file=sys.stderr)
        return 3
    finally:
        if proc is not None:
            proc.terminate()
            try:
                proc.wait(10)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        log_fp.close()
        shutil.rmtree(tmpdir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
