#!/usr/bin/env python3
"""Runtime test of the cross-built qt6-qtbase package on Ixolo under QEMU.

Boots an Ixolo ISO under UEFI (OVMF, so /dev/fb0 exists for wlcompd), installs
every package from --packages-dir onto RAM-backed /usr/pkg, then runs the
qt6probe binary (Core, Network, Sql, DBus, offscreen Gui and Widgets, and a
Wayland window on wlcompd) plus the Qt build tools.  Screendumps go to --out.

The ISO and the packages are only read.  Serial log: <out>/serial.log.
"""
import argparse, base64, glob, importlib.util, json, os, re, shutil, socket
import subprocess, sys, tarfile, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location(
    "qv", os.path.join(HERE, "..", "qemu-validate.py"))
qv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(qv)

OVMF_CODE = "/usr/share/qemu/ovmf-x86_64-4m-code.bin"
OVMF_VARS = "/usr/share/qemu/ovmf-x86_64-4m-vars.bin"

results = []


def note(label, rc, out, ok=None):
    ok = (rc == 0) if ok is None else ok
    results.append((label, ok, out))
    print("%-28s %s" % (label, "PASS" if ok else "FAIL(rc=%d)" % rc), flush=True)
    if out:
        print("    " + out.replace("\n", "\n    "), flush=True)


def build_disk(pkgdir, extra, path):
    with tarfile.open(path, "w", format=tarfile.USTAR_FORMAT) as tf:
        for p in sorted(glob.glob(os.path.join(pkgdir, "*.tgz"))):
            tf.add(p, arcname="pkgs/" + os.path.basename(p))
        for e in extra:
            tf.add(e, arcname="probe/" + os.path.basename(e))
    cyl = 16 * 63 * 512
    size = os.path.getsize(path) + 10240
    with open(path, "ab") as fp:
        fp.truncate((size + cyl - 1) // cyl * cyl)
    return [os.path.basename(p) for p in sorted(glob.glob(os.path.join(pkgdir, "*.tgz")))]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True, help="Ixolo ISO (only read; use a copy)")
    ap.add_argument("--packages-dir", required=True, help="the package set: .../All")
    ap.add_argument("--probe-dir", default=os.path.join(HERE, "probes"),
                    help="qt6probe, qt6probe2 (from build-probes.sh)")
    ap.add_argument("--out", default="out")
    ap.add_argument("--mem", type=int, default=4096)
    ap.add_argument("--keep", action="store_true", help="leave the VM running at the end (Ctrl-C to stop)")
    args = ap.parse_args()

    os.makedirs(args.out, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix="qt6-qemu.")
    disk = os.path.join(tmp, "pkgs.tar")
    extra = [p for p in (os.path.join(args.probe_dir, "qt6probe"), os.path.join(HERE, "probe.h"),
                         os.path.join(args.probe_dir, "qt6probe2")) if os.path.exists(p)]
    # Signature test fixtures (throwaway key): a package signed with it, its
    # keyring, and an unrelated keyring.
    extra += sorted(glob.glob(os.path.join(HERE, "sigtest", "sig-*")))
    pkgs = build_disk(args.packages_dir, extra, disk)
    order = qv.pick_install_order(pkgs)
    tar_mb = os.path.getsize(disk) >> 20
    ram4_kb = (tar_mb * 2 + 64) * 1024
    vars_fd = os.path.join(tmp, "vars.fd")
    shutil.copy(OVMF_VARS, vars_fd)
    ser_path = os.path.join(tmp, "serial.sock")
    qmp_path = os.path.join(tmp, "qmp.sock")
    # -tsc-deadline: see qemu-validate.py (guest clock tick lost otherwise).
    cmd = ["qemu-system-x86_64", "-enable-kvm", "-cpu", "host,-tsc-deadline", "-smp", "2",
           "-m", str(args.mem),
           "-drive", "if=pflash,format=raw,readonly=on,file=" + OVMF_CODE,
           "-drive", "if=pflash,format=raw,file=" + vars_fd,
           "-cdrom", args.iso,
           "-drive", "file=%s,if=ide,index=1,format=raw,snapshot=on" % disk,
           "-display", "none", "-monitor", "none", "-no-reboot",
           "-serial", "unix:%s,server,nowait" % ser_path,
           "-qmp", "unix:%s,server,nowait" % qmp_path]
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    log = open(os.path.join(args.out, "serial.log"), "wb")

    def qmp(*cmds):
        s = socket.socket(socket.AF_UNIX)
        s.settimeout(30)
        s.connect(qmp_path)
        f = s.makefile("rw")
        f.readline()
        for c in ('{"execute":"qmp_capabilities"}',) + cmds:
            f.write(c + "\n")
            f.flush()
            f.readline()
        s.close()

    def screendump(name):
        qmp('{"execute":"screendump","arguments":{"filename":"%s","format":"png"}}'
            % os.path.join(args.out, name))

    try:
        ser = qv.Serial(ser_path, log)
        t0 = time.time()
        ser.expect(r"login: $", 300)
        print("booted in %.0fs" % (time.time() - t0), flush=True)
        ser.send("root\n")
        ser.expect(r"# $", 60)
        ser.send("PS1='Q''T#'\n")
        ser.expect(r"\n" + qv.PROMPT, 30)
        ser.run("unset LD_LIBRARY_PATH", 10)
        rc, out = ser.run("uname -a; sysctl -n kern.version 2>/dev/null | head -1; ls -l /usr/lib/libc.so.12*", 30)
        note("guest", rc, out)

        if not qv.stage_guest_storage(ser, ram4_kb):
            return 1
        rc, out = ser.run("df -k /usr/pkg /mnt | cat", 30)
        note("storage", rc, out)

        bad = []
        for p in order:
            rc, out = ser.run("PKG_PATH=/mnt/pkgs /usr/sbin/pkg_add -K /mnt/pkgdb /mnt/pkgs/%s" % p, 600)
            if rc != 0:
                bad.append("%s: %s" % (p, out))
        note("pkg_add %d packages" % len(order), len(bad), "\n".join(bad))

        run = lambda label, c, t=120, ok=None: note(label, *ser.run(c, t)) if ok is None else (
            lambda r: note(label, r[0], r[1], ok(r)))(ser.run(c, t))

        # security/ixolo-keyring against the base layout (base PR: the
        # keyring in /etc/pkg, pkg_install.conf naming it).
        CONF = "/usr/pkg/etc/pkg_install.conf"
        BASEK = "/etc/pkg/ixolo-packages.gpg"
        OURS = "/usr/pkg/share/ixolo-keyring/ixolo-packages.gpg"
        if any(p.startswith("ixolo-keyring-") for p in order):
            ser.run("mkdir -p /etc/pkg /usr/pkg/etc && cp %s %s && printf '# base\\nGPG_KEYRING_VERIFY=%s\\n"
                    "VERIFIED_INSTALLATION=never\\n' > %s" % (OURS, BASEK, BASEK, CONF), 30)
            run("keyring: activate", "ixolo-keyring activate; ixolo-keyring status; grep GPG %s" % CONF, 30,
                ok=lambda r: ("GPG_KEYRING_VERIFY=" + OURS) in r[1])
            run("keyring: pkg_delete -K /mnt/pkgdb reverts", "pkg_delete -K /mnt/pkgdb ixolo-keyring; grep GPG %s" % CONF, 60,
                ok=lambda r: ("GPG_KEYRING_VERIFY=" + BASEK) in r[1])
            kp = [p for p in order if p.startswith("ixolo-keyring-")][0]
            run("keyring: pkg_add points", "/usr/sbin/pkg_add -K /mnt/pkgdb /mnt/pkgs/%s; grep GPG %s; head -1 %s" % (kp, CONF, CONF), 60,
                ok=lambda r: ("GPG_KEYRING_VERIFY=" + OURS) in r[1] and "# base" in r[1])
            run("keyring: hand-set kept", "sed -i.bak 's|^GPG_KEYRING_VERIFY=.*|GPG_KEYRING_VERIFY=/root/mine.gpg|' %s; "
                "pkg_delete -K /mnt/pkgdb ixolo-keyring; /usr/sbin/pkg_add -K /mnt/pkgdb /mnt/pkgs/%s; grep GPG %s" % (CONF, kp, CONF), 60,
                ok=lambda r: "GPG_KEYRING_VERIFY=/root/mine.gpg" in r[1])
            ser.run("rm -f %s %s.bak" % (CONF, CONF), 10)

        # Signature verification by the base pkg_install (netpgpverify) of a
        # package signed by gpg 2.5 with a throwaway key.
        if any(e.endswith("sig-signed.tgz") for e in extra):
            def vconf(k):
                return ("printf 'VERIFIED_INSTALLATION=always\\nGPG_KEYRING_VERIFY=/mnt/probe/%s\\n' > /tmp/v.conf && " % k)
            ser.run("pkg_delete -K /mnt/pkgdb xorg-util-macros 2>/dev/null; true", 60)
            run("signed: right key accepts", vconf("sig-right.gpg") + "/usr/sbin/pkg_add -K /mnt/pkgdb -C /tmp/v.conf /mnt/probe/sig-signed.tgz 2>&1; "
                "pkg_info -K /mnt/pkgdb -e xorg-util-macros", 120)
            ser.run("pkg_delete -K /mnt/pkgdb xorg-util-macros 2>/dev/null; true", 60)
            run("signed: wrong key refused", vconf("sig-wrong.gpg") + "/usr/sbin/pkg_add -K /mnt/pkgdb -C /tmp/v.conf /mnt/probe/sig-signed.tgz 2>&1; "
                "pkg_info -K /mnt/pkgdb -e xorg-util-macros && echo INSTALLED", 120,
                ok=lambda r: "INSTALLED" not in r[1])
            um = [p for p in order if p.startswith("xorg-util-macros-")][0]
            run("signed: unsigned refused", vconf("sig-right.gpg") + "/usr/sbin/pkg_add -K /mnt/pkgdb -C /tmp/v.conf /mnt/pkgs/%s 2>&1; "
                "pkg_info -K /mnt/pkgdb -e xorg-util-macros && echo INSTALLED" % um, 120,
                ok=lambda r: "INSTALLED" not in r[1])
            ser.run("/usr/sbin/pkg_add -K /mnt/pkgdb /mnt/pkgs/%s 2>/dev/null; true" % um, 120)

        Q = "/usr/pkg/qt6"
        run("ldd unresolved", "for f in %s/lib/libQt6*.so.6 %s/plugins/*/*.so %s/libexec/moc; do "
            "ldd $f 2>&1 | grep -E 'not found|Cannot' | sed \"s|^|$f: |\"; done | head -20" % (Q, Q, Q), 300,
            ok=lambda r: r[0] == 0 and r[1] == "")
        run("moc -v", Q + "/libexec/moc -v")
        run("rcc/uic --version", Q + "/libexec/rcc --version && " + Q + "/libexec/uic --version")
        run("qmake -query", Q + "/bin/qmake -query QT_VERSION QT_INSTALL_PREFIX QT_HOST_PREFIX QMAKE_SPEC QMAKE_XSPEC 2>&1",
            ok=lambda r: r[0] == 0 and "6.11.2" in r[1] and "/usr/pkg/qt6" in r[1] and "QMAKE_SPEC:minix-clang" in r[1])
        run("qtpaths", Q + "/bin/qtpaths --plugin-dir; " + Q + "/bin/qtpaths --qt-query QT_INSTALL_LIBS")
        run("UTF-8 locale for Qt", "ls /usr/share/locale | grep -i utf | head -5; LC_ALL=C.UTF-8 " + Q + "/bin/qtpaths --qt-version 2>&1",
            ok=lambda r: r[0] == 0 and "not UTF-8" not in r[1])
        run("moc on a header", "cd /tmp && " + Q + "/libexec/moc /mnt/probe/probe.h -o moc_probe.cpp && "
            "grep -c qt_metacall moc_probe.cpp", ok=lambda r: r[0] == 0 and int((r[1].split() or ["0"])[-1]) > 0)
        run("rcc a resource", "cd /tmp && echo hi > a.txt && printf '<RCC><qresource><file>a.txt</file></qresource></RCC>' > a.qrc && "
            + Q + "/libexec/rcc a.qrc | grep -c qt_resource_data", ok=lambda r: r[0] == 0)

        run("pipe FIONREAD (OS)", "/usr/pkg/bin/python3.13 -c \"import os,fcntl,termios,array\n"
            "r,w=os.pipe(); os.write(w,b'abcdef'); a=array.array('i',[0])\n"
            "try:\n fcntl.ioctl(r, termios.FIONREAD, a); print('FIONREAD on pipe =', a[0])\n"
            "except OSError as e: print('FIONREAD on pipe fails:', e)\"", 60, ok=lambda r: True)
        # libxkbcommon must find its keymaps at /usr/pkg/share without
        # XKB_CONFIG_ROOT (1.13.2 had the build machine's sysroot compiled in).
        run("xkbcommon: compile keymap", "unset XKB_CONFIG_ROOT; /usr/pkg/libexec/xkbcommon/xkbcli-compile-keymap "
            "--layout es > /tmp/km.txt 2>&1; grep -i -e error -e couldn /tmp/km.txt | head -3; "
            "grep -q 'xkb_symbols' /tmp/km.txt && ! grep -qi -e error -e couldn /tmp/km.txt && echo KEYMAP_OK", 60,
            ok=lambda r: "KEYMAP_OK" in r[1])
        env = "HOME=/tmp XDG_RUNTIME_DIR=/tmp/rt "
        ser.run("mkdir -p /tmp/rt && chmod 700 /tmp/rt && cp /mnt/probe/qt6probe /tmp/ && chmod +x /tmp/qt6probe", 30)
        for mode in ("core", "net", "sql"):
            run("qt6probe " + mode, env + "/tmp/qt6probe %s 2>&1" % mode, 180)

        rc, out = ser.run("mkdir -p /usr/pkg/var/db/dbus /usr/pkg/var/run/dbus && /usr/pkg/bin/dbus-uuidgen --ensure && "
                          "/usr/pkg/bin/dbus-daemon --session --fork --print-address=1 > /tmp/dbus.addr 2>/tmp/dbus.err; "
                          "cat /tmp/dbus.addr /tmp/dbus.err", 60)
        note("dbus-daemon --session", rc, out)
        run("qt6probe dbus", env + "DBUS_SESSION_BUS_ADDRESS=$(head -1 /tmp/dbus.addr) /tmp/qt6probe dbus 2>&1", 120)

        run("qt6probe gui (offscreen)", env + "QT_QPA_PLATFORM=offscreen /tmp/qt6probe gui 2>&1", 180)
        run("qt6probe widgets (offscreen)", env + "QT_QPA_PLATFORM=offscreen /tmp/qt6probe widgets 2>&1", 180)
        # Bring the offscreen widget grab back over the serial line.
        rc, out = ser.run("b64encode -r /tmp/qt6probe-widgets.png /dev/stdout 2>/dev/null || uuencode -m /tmp/qt6probe-widgets.png x | sed '1d;$d'", 60)
        try:
            data = base64.b64decode("".join(l for l in out.splitlines() if not l.startswith("begin") and l != "===="))
            if data.startswith(b"\x89PNG"):
                open(os.path.join(args.out, "offscreen-widgets.png"), "wb").write(data)
        except Exception:
            pass

        run("fb + wlcompd", "minix-service up /service/fb -dev /dev/fb0; "
            "(env XDG_RUNTIME_DIR=/tmp/rt wlcompd > /tmp/wlcompd.log 2>&1 &); "
            "i=0; while [ $i -lt 30 ] && ! grep -q 'WLCOMPD READY' /tmp/wlcompd.log; do sleep 1; i=$((i+1)); done; "
            "grep 'WLCOMPD READY' /tmp/wlcompd.log", 90)
        ser.run("(" + env + "QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=wayland-0 QT_WAYLAND_DISABLE_WINDOWDECORATION=1 "
                "/tmp/qt6probe wayland 25 > /tmp/wl.log 2>&1 &)", 30)
        time.sleep(12)
        screendump("wayland-1.png")
        ser.run("sleep 6", 20)
        screendump("wayland-2.png")
        ser.run("sleep 12", 30)
        run("qt6probe wayland", "cat /tmp/wl.log", 30, ok=lambda r: "QT6PROBE wayland OK" in r[1])
        if any(e.endswith("qt6probe2") for e in extra):
            ser.run("cp /mnt/probe/qt6probe2 /tmp/ && chmod +x /tmp/qt6probe2", 30)
            for mode in ("svg", "formats", "qml"):
                run("qt6probe2 " + mode, env + "QT_QPA_PLATFORM=offscreen /tmp/qt6probe2 %s 2>&1" % mode, 180)
            ser.run("(" + env + "QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=wayland-0 QT_QUICK_BACKEND=software "
                    "/tmp/qt6probe2 quick 25 > /tmp/wl2.log 2>&1 &)", 30)
            time.sleep(14)
            screendump("quick-1.png")
            ser.run("sleep 4", 20)
            screendump("quick-2.png")
            ser.run("sleep 12", 30)
            run("qt6probe2 quick (wayland)", "cat /tmp/wl2.log", 30, ok=lambda r: "QT6PROBE2 quick OK" in r[1])
        run("wlcompd log", "grep -ciE 'commit' /tmp/wlcompd.log; grep -iE 'error|fail|qt6probe' /tmp/wlcompd.log | head -10", 30)

        if args.keep:
            print("VM left running; Ctrl-C to stop", flush=True)
            while proc.poll() is None:
                time.sleep(5)
    except qv.Timeout as e:
        print("TIMEOUT waiting for %s" % e, flush=True)
        print(ser.buf[-1500:].decode("utf-8", "replace"), flush=True)
        results.append(("timeout", False, str(e)))
    finally:
        proc.terminate()
        try:
            proc.wait(10)
        except subprocess.TimeoutExpired:
            proc.kill()
        log.close()
        shutil.rmtree(tmp, ignore_errors=True)
    fails = [r for r in results if not r[1]]
    print("SUMMARY: %d checks, %d failed: %s" % (len(results), len(fails), ", ".join(r[0] for r in fails)), flush=True)
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
