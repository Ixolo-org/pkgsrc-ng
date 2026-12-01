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
        "sqlite3-",
        "libfetch-",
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
        "vim-share-",
        "vim-",
        "openssh-",
        "git-base-",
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
            "3.4.0",
            "x86_64",
            "All",
        ),
        help="Path to packages/<ver>/<arch>/All directory",
    )
    ap.add_argument("--qemu", default="qemu-system-x86_64")
    ap.add_argument("--mem", type=int, default=2048, help="Guest RAM in MB")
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
        print(
            "qemu-validate: packed %d packages (%d MB tar)"
            % (len(ordered), os.path.getsize(disk_path) // (1024 * 1024)),
            flush=True,
        )

        sock_path = os.path.join(tmpdir, "serial.sock")
        cmd = [args.qemu]
        if kvm_usable():
            cmd += ["-enable-kvm", "-cpu", "host"]
            print("qemu-validate: using KVM", flush=True)
        else:
            cmd += ["-cpu", "max"]
            print("qemu-validate: KVM unavailable, using TCG (-cpu max)", flush=True)
        cmd += [
            "-smp", "1",
            "-m", str(args.mem),
            "-cdrom", os.path.abspath(args.iso),
            "-boot", "d",
            "-display", "none",
            "-monitor", "none",
            "-no-reboot",
            "-serial", "unix:%s,server,nowait" % sock_path,
            "-drive", "file=%s,if=ide,index=1,format=raw,snapshot=on" % disk_path,
        ]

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

        rc, out = ser.run("uname -srmp; ls -d /dev/ram* 2>/dev/null; mount", 30)
        print("qemu-validate: guest info (rc=%d):\n%s" % (rc, out), flush=True)

        # Stage writable MFS ramdisks for /mnt (tarballs + pkgdb) and /usr/pkg.
        rc, out = ser.run(
            "ramdisk 131072 /dev/ram4 && mkfs.mfs /dev/ram4 && "
            "mount /dev/ram4 /mnt && mkdir -p /mnt/pkgdb && "
            "(cd /mnt && tar xf /dev/c0d1)",
            240,
        )
        if rc != 0:
            print("qemu-validate: failed staging /mnt:\n%s" % out, file=sys.stderr)
            return 1

        rc, out = ser.run(
            "if mount -t tmpfs none /usr/pkg; then true; "
            "elif ramdisk 262144 /dev/ram5 && mkfs.mfs /dev/ram5; then mount /dev/ram5 /usr/pkg; "
            "else exit 1; fi && "
            "mkdir -p /usr/pkg/etc /usr/pkg/var",
            120,
        )
        if rc != 0:
            print("qemu-validate: failed mounting writable /usr/pkg:\n%s" % out, file=sys.stderr)
            return 1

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

        # Smoke test binaries corresponding to installed Tier 1 packages.
        smoke_checks = [
            ("digest", "/usr/pkg/bin/digest", "echo ixolo | /usr/pkg/bin/digest sha256"),
            ("bmake", "/usr/pkg/bin/bmake", "/usr/pkg/bin/bmake -V MACHINE_ARCH -f /dev/null"),
            ("gmake", "/usr/pkg/bin/gmake", "/usr/pkg/bin/gmake --version | head -n 1"),
            ("bash", "/usr/pkg/bin/bash", "/usr/pkg/bin/bash -c 'echo BASH_OK:$BASH_VERSION'"),
            ("pkg_info", "/usr/pkg/sbin/pkg_info", "/usr/pkg/sbin/pkg_info -V"),
            ("pkgin", "/usr/pkg/bin/pkgin", "/usr/pkg/bin/pkgin -v"),
            ("curl", "/usr/pkg/bin/curl", "/usr/pkg/bin/curl --version | head -n 2"),
            ("vim", "/usr/pkg/bin/vim", "/usr/pkg/bin/vim --version | head -n 2"),
            ("ssh", "/usr/pkg/bin/ssh", "/usr/pkg/bin/ssh -V 2>&1"),
            ("git", "/usr/pkg/bin/git", "/usr/pkg/bin/git --version"),
        ]
        for label, bin_path, cmd_str in smoke_checks:
            rc, out = ser.run(
                "if [ -x %s ]; then %s; else echo MISSING_BIN; exit 127; fi"
                % (bin_path, cmd_str),
                60,
            )
            if "MISSING_BIN" in out:
                print("qemu-validate: smoke %-10s -> SKIP (not installed)" % label, flush=True)
            elif rc == 0:
                print("qemu-validate: smoke %-10s -> PASS | %s" % (label, out.replace("\n", " / ")), flush=True)
            else:
                print("qemu-validate: smoke %-10s -> FAIL(rc=%d) | %s" % (label, rc, out), flush=True)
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
