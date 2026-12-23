# Runtime test of a package set on Ixolo under QEMU

`qt6-qemu-test.py` boots an Ixolo ISO in QEMU and installs every package of a
set with `pkg_add`. It then checks what the packages do at run time, not only
that they build. It was written for the Qt 6 port and covers the whole set:

- `pkg_add` of every package, in dependency order;
- `security/ixolo-keyring` against the base layout (`/etc/pkg`,
  `pkg_install.conf`), and the base `pkg_install`'s signature checks: a
  signed package is accepted with the right keyring and refused with a wrong
  one, and an unsigned package is refused;
- the Qt tools: `moc`, `rcc`, `uic`, `qmake`, `qtpaths`;
- libxkbcommon compiles a keymap from its own data paths;
- `qt6probe`: Core, Network, Sql, DBus, and offscreen Gui and Widgets;
- a dbus session bus;
- `qt6probe2`: Svg, image formats, QML/JS;
- Wayland windows and Qt Quick on the `wlcompd` compositor, with
  screendumps.

## Run

```sh
# once per package set: the probes link against the set's Qt
sh minix/qemu-test/build-probes.sh <tooldir> <cross-destdir> <pkgdir>

python3 minix/qemu-test/qt6-qemu-test.py --iso <ixolo.iso> \
    --packages-dir <pkgdir> [--out out] > run.log
```

- `<tooldir>` is the Ixolo build tooldir and `<cross-destdir>` the sysroot the
  set was built in (`work.cross/destdir.amd64` with pbulk-ng's cross mode).
- The ISO and the packages are only read. Use a copy of the ISO, so that a
  rebuild cannot change it during a run.
- Needs KVM and OVMF (`/usr/share/qemu/ovmf-x86_64-4m-*.bin`); UEFI gives the
  guest `/dev/fb0` for the compositor. About 10 minutes.
- The output directory gets `serial.log`, screendumps and the offscreen
  widget grab. The log ends with `SUMMARY: N checks, M failed`.
- Known failure: "UTF-8 locale for Qt", until the base system ships C.UTF-8.

## Files

| file | what |
|---|---|
| `qt6-qemu-test.py` | the harness; uses `../qemu-validate.py` for the serial console and guest storage |
| `qt6probe.cpp`, `qt6probe2.cpp` | the Qt probes; built by `build-probes.sh` into `probes/` (not committed) |
| `probe.h` | a `Q_OBJECT` header for the on-target `moc` check |
| `sigtest/` | signature test fixtures, made with a throwaway key whose secret part was not kept: `sig-signed.tgz` (xorg-util-macros signed with it), `sig-right.gpg` (its public key), `sig-wrong.gpg` (an unrelated public key) |
