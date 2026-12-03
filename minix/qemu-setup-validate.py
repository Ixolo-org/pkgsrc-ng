#!/usr/bin/env python3
"""End-to-end QEMU validator for Ixolo setup(8), MFS4 boot/reinstall, and pkgin.

Phases:
  A: Boot installation --iso read-only with a blank sparse IDE disk, run setup(8)
     interactively over tty00 serial console (MFS4 default), check bundled pkgin.
  B: Boot directly from the installed MFS4 hard disk (no CD), log in with root
     password set in setup, verify printroot/mount/fsck_mfs, and optionally test
     live HTTPS pkgin install + DT_RPATH binary execution without unsetting LD_LIBRARY_PATH.
  C (--check-reinstall): Boot the installation CD with the installed MFS4 disk
     attached and verify setup(8) Step 4 detects the existing MFS4 /home partition.
"""

import argparse
import os
import re
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import time

MARK = "QTS_DONE"
PROMPT = "QTS#"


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

    def expect_progress(self, pattern, idle_timeout=180, total_timeout=1200, start=0):
        rx = re.compile(pattern.encode(), re.M)
        now = time.time()
        deadline = now + total_timeout
        last_rx = now
        last_log = now
        while True:
            m = rx.search(self.buf, start)
            if m:
                return m
            now = time.time()
            if now >= deadline:
                raise Timeout(pattern + " (total timeout %ds)" % total_timeout)
            prev_len = len(self.buf)
            if not self.pump(min(2.0, deadline - now)):
                raise Timeout(pattern + " (EOF)")
            now = time.time()
            if len(self.buf) > prev_len:
                last_rx = now
            elif now - last_rx >= idle_timeout:
                raise Timeout(pattern + " (idle %ds)" % idle_timeout)
            if now - last_log >= 30:
                tail = self.buf[max(start, len(self.buf) - 512):].decode("utf-8", "replace").replace("\r", "\n")
                lines = [ln.strip() for ln in tail.splitlines() if ln.strip()]
                last_line = lines[-1] if lines else "..."
                print("qemu-setup: [progress] %s" % last_line[:100], flush=True)
                last_log = now

    def send(self, text):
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

    def run(self, cmd, timeout=60, progress=False):
        self.wait_prompt()
        start = len(self.buf)
        self.send("%s; echo QT_RC=$? QTS_'DONE'\n" % cmd)
        pattern = r"QT_RC=(\d+) " + MARK + r"\s*\r?\n"
        if progress:
            m = self.expect_progress(pattern, idle_timeout=180, total_timeout=timeout, start=start)
        else:
            m = self.expect(pattern, timeout, start)
        out = self.buf[start:m.start()].decode("utf-8", "replace")
        out = out.split("\n", 1)[1] if "\n" in out else ""
        return int(m.group(1)), out.replace("\r", "").strip()


def launch_qemu(args, disk_path, cdrom_iso=None, nic=False, tmpdir=None, name="vm"):
    sock_path = os.path.join(tmpdir, "%s.sock" % name)
    log_fp = open(os.path.join(tmpdir, "%s.log" % name), "wb")
    cmd = [args.qemu]
    if kvm_usable():
        cmd += ["-enable-kvm", "-cpu", "host"]
    else:
        cmd += ["-cpu", "max"]
    cmd += [
        "-M", args.machine,
        "-smp", "1",
        "-m", str(args.mem),
        "-display", "none",
        "-monitor", "none",
        "-no-reboot",
        "-serial", "unix:%s,server,nowait" % sock_path,
    ]
    if args.machine == "q35":
        cmd += [
            "-drive", "file=%s,if=none,id=hd,format=raw,cache=unsafe" % disk_path,
            "-device", "ide-hd,drive=hd,bus=ide.0",
        ]
        if cdrom_iso is not None:
            cmd += [
                "-drive", "file=%s,if=none,id=cd,media=cdrom,readonly=on" % os.path.abspath(cdrom_iso),
                "-device", "ide-cd,drive=cd,bus=ide.1",
                "-boot", "d",
            ]
        else:
            cmd += ["-boot", "c"]
    else:
        cmd += ["-drive", "file=%s,if=ide,index=0,format=raw,cache=unsafe" % disk_path]
        if cdrom_iso is not None:
            cmd += ["-cdrom", os.path.abspath(cdrom_iso), "-boot", "d"]
        else:
            cmd += ["-boot", "c"]
    if nic:
        cmd += ["-netdev", "user,id=n0,ipv6=off", "-device", "e1000,netdev=n0"]

    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        ser = Serial(sock_path, log_fp)
    except Exception:
        if proc.poll() is not None and proc.stderr is not None:
            err = proc.stderr.read().decode("utf-8", "replace").strip()
            if err:
                print("qemu-setup: qemu stderr:\n%s" % err, file=sys.stderr)
        log_fp.close()
        raise
    return proc, ser, log_fp


def stop_qemu(proc, log_fp):
    if proc is not None:
        proc.terminate()
        try:
            proc.wait(10)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
    if log_fp is not None:
        log_fp.close()


def boot_to_login(args, disk_path, cdrom_iso, nic, tmpdir, name, login_fn):
    """Launch QEMU and run login_fn, retrying early boot stalls on q35 AHCI."""
    last_exc = None
    last_tail = ""
    attempts = max(1, args.boot_retries)
    for attempt in range(1, attempts + 1):
        proc = None
        log_fp = None
        ser = None
        tag = "%s_try%d" % (name, attempt)
        try:
            proc, ser, log_fp = launch_qemu(
                args, disk_path, cdrom_iso=cdrom_iso, nic=nic, tmpdir=tmpdir, name=tag
            )
            login_fn(ser, args.boot_timeout)
            return proc, ser, log_fp
        except Timeout as exc:
            last_exc = exc
            if ser is not None and ser.buf:
                last_tail = ser.buf[-1800:].decode("utf-8", "replace").replace("\r", "")
            stop_qemu(proc, log_fp)
            if attempt < attempts:
                print(
                    "qemu-setup: %s boot attempt %d/%d timed out waiting for login "
                    "(known q35 AHCI non-contiguous DMA race); retrying..."
                    % (name, attempt, attempts),
                    flush=True,
                )
        except Exception:
            stop_qemu(proc, log_fp)
            raise
    if last_tail:
        print("qemu-setup: serial tail:\n%s" % last_tail, file=sys.stderr)
    raise last_exc


def login_cd(ser, timeout):
    t0 = time.time()
    ser.expect(r"login: $", timeout)
    print("qemu-setup: CD booted to login in %.1fs" % (time.time() - t0), flush=True)
    ser.send("root\n")
    ser.expect(r"# $", 60)
    ser.send("PS1='QT''S#'\n")
    ser.expect(r"\n" + PROMPT, 30)


def login_disk(ser, timeout):
    t0 = time.time()
    ser.expect(r"login: $", timeout)
    print("qemu-setup: Disk booted to login in %.1fs" % (time.time() - t0), flush=True)
    ser.send("root\n")
    ser.expect(r"[Pp]assword:\s*$", 60)
    ser.send("ixolo\n")
    ser.expect(r"# $", 60)
    ser.send("PS1='QT''S#'\n")
    ser.expect(r"\n" + PROMPT, 30)


def drive_setup_until_step4(ser):
    """Run setup from greeting through Step 3 autopart and capture Step 4 output."""
    ser.wait_prompt()
    start = len(ser.buf)
    ser.send("setup; echo QT_RC=$? QTS_'DONE'\n")
    m0 = ser.expect(r"(?:\n:\s*$|QT_RC=(\d+) " + MARK + r"\s*\r?\n)", 60, start)
    if m0.group(1) is not None:
        early = ser.buf[start:m0.start()].decode("utf-8", "replace").replace("\r", "")
        raise RuntimeError("setup exited early (rc=%s):\n%s" % (m0.group(1).decode(), early))
    ser.send("\n")
    ser.expect(r"Keyboard type\? \[us-std\]\s*$", 60, start)
    ser.send("\n")
    ser.expect(r"Press ENTER for automatic mode, or type 'expert':\s*$", 60, start)
    ser.send("\n")
    ser.expect(r"Enter the disk number to use:", 90, start)
    ser.expect(r"\s$", 30, len(ser.buf) - 16)
    ser.send("0\n")
    ser.expect(r"Enter the region number to use or type 'delete':", 60, start)
    ser.expect(r"\s$", 30, len(ser.buf) - 16)
    ser.send("0\n")
    ser.expect(r"Please enter 'yes' or 'no':\s*$", 60, start)
    ser.send("yes\n")
    pos = len(ser.buf)
    m = ser.expect(
        r"(?:\(F\)ull or \(R\)einstall\? \[R\]\s*$|No old /home found\. Doing full install\.)",
        90,
        pos,
    )
    step4_out = ser.buf[pos:m.end()].decode("utf-8", "replace").replace("\r", "")
    return start, m.group(0).decode("utf-8", "replace"), step4_out


def phase_a_install(args, disk_path, tmpdir):
    print("=== Phase A: Fresh MFS4 setup(8) install to blank %d GB disk ===" % args.disk_gb, flush=True)
    proc = None
    log_fp = None
    try:
        proc, ser, log_fp = boot_to_login(
            args, disk_path, cdrom_iso=args.iso, nic=True, tmpdir=tmpdir,
            name="phase_a", login_fn=login_cd,
        )
        rc, out = ser.run("ls -d /usr/*/binary/sets /packages/*/*/All 2>/dev/null; which mkfs.mfs; mkfs.mfs -h 2>&1 | head -n 5", 30)
        print("qemu-setup: CD preflight:\n%s" % out, flush=True)

        start, step4_match, step4_out = drive_setup_until_step4(ser)
        print("qemu-setup: Step 4 match: %r" % step4_match, flush=True)
        if "full install" not in step4_match.lower():
            print("qemu-setup: unexpected Step 4 on blank disk:\n%s" % step4_out, file=sys.stderr)
            return False

        ser.expect(r"How big do you want your /home to be in MB \([^)]+\) \? \[\d+\]\s*$", 60, start)
        ser.send("\n")
        ser.expect(r"MB Ok\? \[Y\]\s*$", 60, start)
        ser.send("\n")
        ser.expect(r"Block size in kilobytes\? \[4\]\s*$", 60, start)
        ser.send("\n")

        # Set extraction + MAKEDEV + installboot + netconf.
        ser.expect_progress(
            r"--- Step 8: Select your Ethernet chip ---",
            idle_timeout=180,
            total_timeout=args.extract_timeout,
            start=start,
        )
        ser.expect(r"Interface choice\? \[\d+\]\s*$", 60, start)
        ser.send("\n")

        m = ser.expect(
            r"(?:Configuration choice\? \[\d+\]\s*$|New root password:\s*$)",
            60,
            len(ser.buf) - 128,
        )
        if b"Configuration choice" in m.group(0):
            ser.send("\n")
            ser.expect(r"Menu choice\? \[2\]\s*$", 60, start)
            ser.send("\n")
            ser.expect(r"New root password:\s*$", 60, start)

        ser.send("ixolo\n")
        ser.expect(r"Retype new root password:\s*$", 60, start)
        ser.send("ixolo\n")

        m = ser.expect(r"QT_RC=(\d+) " + MARK + r"\s*\r?\n", 240, start)
        setup_rc = int(m.group(1))
        tail = ser.buf[start:m.start()].decode("utf-8", "replace").replace("\r", "")
        for line in tail.splitlines():
            if any(k in line.lower() for k in (
                "pkgin", "package dir", "unmounted", "error", "failed",
                "installboot", "creating /dev/", "reboot"
            )):
                print("qemu-setup: [setup] %s" % line, flush=True)
        if setup_rc != 0:
            print("qemu-setup: setup exited rc=%d" % setup_rc, file=sys.stderr)
            return False

        ser.run("sync", 30)
        rc, out = ser.run(
            "mount -r /dev/c0d0p0s0 /mnt && mount -r /dev/c0d0p0s2 /mnt/usr && "
            "head -n 10 /mnt/etc/fstab /mnt/boot.cfg; "
            "ls -la /mnt/usr/pkg/bin /mnt/usr/pkg/etc/pkgin 2>&1; "
            "umount /mnt/usr; umount /mnt",
            30,
        )
        print("qemu-setup: post-setup root inspect (rc=%d):\n%s" % (rc, out), flush=True)
        return True
    except (Timeout, RuntimeError) as exc:
        print("qemu-setup: Phase A FAILED: %s" % exc, file=sys.stderr)
        if "ser" in locals() and ser.buf:
            print("qemu-setup: serial tail:\n%s" % ser.buf[-1800:].decode("utf-8", "replace").replace("\r", ""), file=sys.stderr)
        return False
    finally:
        stop_qemu(proc, log_fp)


def phase_b_boot_and_pkg(args, disk_path, tmpdir):
    print("=== Phase B: Boot directly from installed MFS4 hard disk (no CD) ===", flush=True)
    proc = None
    log_fp = None
    failures = []
    try:
        proc, ser, log_fp = boot_to_login(
            args, disk_path, cdrom_iso=None, nic=True, tmpdir=tmpdir,
            name="phase_b", login_fn=login_disk,
        )

        for label, cmd in (
            ("printroot", "printroot"),
            ("mount", "mount"),
            ("ld_path", "printf 'LD_LIBRARY_PATH=%s\\n' \"${LD_LIBRARY_PATH:-<unset>}\""),
            ("fsck_root", "fsck_mfs /dev/c0d0p0s0"),
            ("fsck_usr", "fsck_mfs /dev/c0d0p0s2"),
        ):
            rc, out = ser.run(cmd, 90)
            ok = (rc == 0)
            if label == "printroot" and "4 rw" not in out:
                ok = False
            print("qemu-setup: %-16s -> %s | %s" % (label, "PASS" if ok else "FAIL(rc=%d)" % rc, out.replace("\n", " / ")), flush=True)
            if not ok:
                failures.append(label)

        if args.expect_bundled_pkgin:
            rc, out = ser.run("test -x /usr/pkg/bin/pkgin && /usr/pkg/bin/pkgin -v && cat /usr/pkg/etc/pkgin/repositories.conf", 30)
            print("qemu-setup: %-16s -> %s | %s" % ("bundled-pkgin", "PASS" if rc == 0 else "FAIL(rc=%d)" % rc, out.replace("\n", " / ")), flush=True)
            if rc != 0:
                failures.append("bundled-pkgin")

        if args.test_pkgin_remote:
            # Wait briefly for dhcpcd started by netconf configuration; ensure DNS fallback only if dhcpcd didn't finish yet.
            rc, out = ser.run(
                "i=0; while [ $i -lt 15 ]; do "
                "ifconfig em0 2>/dev/null | grep -q 'inet 10\\.0\\.2\\.' && break; "
                "i=$((i + 1)); sleep 1; done; "
                "ifconfig em0 | grep inet; cat /etc/resolv.conf 2>/dev/null",
                30,
            )
            print("qemu-setup: network check (rc=%d): %s" % (rc, out.replace("\n", " / ")), flush=True)
            for label, cmd in (
                ("pkgin-update", "/usr/pkg/bin/pkgin -y update"),
                ("pkgin-in", "/usr/pkg/bin/pkgin -y in digest dbus"),
                ("digest", "echo ixolo | /usr/pkg/bin/digest sha256"),
                ("dbus-daemon", "/usr/pkg/bin/dbus-daemon --version"),
                ("dbus-uuidgen", "/usr/pkg/bin/dbus-uuidgen"),
            ):
                rc, out = ser.run(cmd, 360, progress=(label == "pkgin-in"))
                print("qemu-setup: %-16s -> %s | %s" % (label, "PASS" if rc == 0 else "FAIL(rc=%d)" % rc, out.replace("\n", " / ")), flush=True)
                if rc != 0:
                    failures.append(label)

        return len(failures) == 0
    except Timeout as exc:
        print("qemu-setup: Phase B TIMEOUT waiting for %s" % exc, file=sys.stderr)
        if "ser" in locals() and ser.buf:
            print("qemu-setup: serial tail:\n%s" % ser.buf[-1800:].decode("utf-8", "replace").replace("\r", ""), file=sys.stderr)
        return False
    finally:
        stop_qemu(proc, log_fp)


def phase_c_reinstall_check(args, disk_path, tmpdir):
    print("=== Phase C: Re-run setup(8) on existing MFS4 disk (Step 4 detection) ===", flush=True)
    proc = None
    log_fp = None
    try:
        proc, ser, log_fp = boot_to_login(
            args, disk_path, cdrom_iso=args.iso, nic=False, tmpdir=tmpdir,
            name="phase_c", login_fn=login_cd,
        )
        _, step4_match, step4_out = drive_setup_until_step4(ser)
        detected = "(F)ull or (R)einstall?" in step4_out or "Reinstall" in step4_match
        print("qemu-setup: reinstall-detect -> %s | %s" % ("PASS" if detected else "FAIL", step4_out.replace("\n", " / ")), flush=True)
        return detected
    except (Timeout, RuntimeError) as exc:
        print("qemu-setup: Phase C FAILED: %s" % exc, file=sys.stderr)
        if "ser" in locals() and ser.buf:
            print("qemu-setup: serial tail:\n%s" % ser.buf[-1800:].decode("utf-8", "replace").replace("\r", ""), file=sys.stderr)
        return False
    finally:
        stop_qemu(proc, log_fp)


def main():
    ap = argparse.ArgumentParser(description="Validate Ixolo setup(8), MFS4 boot/reinstall, and pkgin")
    ap.add_argument("--iso", default="/home/david/Documentos/Code/minix/minix_amd64.iso")
    ap.add_argument("--qemu", default="qemu-system-x86_64")
    ap.add_argument("--machine", default="q35", choices=("q35", "pc"))
    ap.add_argument("--disk-gb", type=int, default=4)
    ap.add_argument("--mem", type=int, default=2048)
    ap.add_argument("--boot-timeout", type=int, default=75)
    ap.add_argument("--boot-retries", type=int, default=4)
    ap.add_argument("--extract-timeout", type=int, default=1200)
    ap.add_argument("--expect-bundled-pkgin", action="store_true")
    ap.add_argument("--test-pkgin-remote", action="store_true")
    ap.add_argument("--check-reinstall", action="store_true")
    ap.add_argument("--keep-disk", default=None,
                    help="Preserve the installed disk image at this path for post-mortem inspection")
    args = ap.parse_args()

    if not os.path.isfile(args.iso):
        print("ISO not found: %s" % args.iso, file=sys.stderr)
        return 2

    tmpdir = tempfile.mkdtemp(prefix="ixolo-setup-val.")
    try:
        disk_path = args.keep_disk or os.path.join(tmpdir, "disk.img")
        with open(disk_path, "wb") as fp:
            fp.truncate(args.disk_gb * 1024 * 1024 * 1024)

        if not phase_a_install(args, disk_path, tmpdir):
            return 1
        if not phase_b_boot_and_pkg(args, disk_path, tmpdir):
            return 1
        if args.check_reinstall and not phase_c_reinstall_check(args, disk_path, tmpdir):
            return 1

        print("qemu-setup: ALL SETUP / MFS4 / PKGIN CHECKS PASSED", flush=True)
        return 0
    finally:
        if args.keep_disk:
            print("qemu-setup: kept disk image at %s" % disk_path, flush=True)
        shutil.rmtree(tmpdir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
