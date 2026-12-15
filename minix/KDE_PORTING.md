# Bringing Ixolo's KDE port into pkgsrc

Ixolo's base system builds its Plasma desktop with
`releasetools/build-desktop.sh`, from `external/qt6` and `external/kf6` in
the Ixolo repository. This file maps that work onto pkgsrc's packages, so
the desktop can come from pkgsrc instead.

The two builds differ:

|  | Ixolo base build | pkgsrc |
|---|---|---|
| Qt | 6.12.1 | 6.11 |
| KDE Frameworks | 6.10.0 | 6.29.0 |
| Plasma | 6.3.5 | 6.7.4 |
| Libraries | static until recently, now shared | shared |
| Wayland | base libwayland 1.22 | `devel/wayland` 1.25 (builds on Minix) |

Many base patches exist only because of the static build, or for Qt 6.12, and
are not needed here.

## Done

| What | pkgsrc |
|---|---|
| libwayland 1.25 on Minix (the base system's poll(2) emulation of epoll) | `devel/wayland` |
| Qt without X11 and OpenGL | `x11/qt6-qtbase` options `x11`, `opengl` |
| KWindowSystem without X11, with a no-op `KX11Extras` (`kwindowsystem-x11stub`) | `x11/kf6-kwindowsystem` |
| KDE's platform check | already skipped by `meta-pkgs/kde/kf6.mk` |
| KCoreAddons: statvfs `f_fstypename`; `&` in the passwd name | `devel/kf6-kcoreaddons` (timed semaphores were already patched) |
| KIconThemes: colour-scheme manager only in GUI applications | `graphics/kf6-kiconthemes` |
| KIO: `f_flag` from statvfs | already patched in `devel/kf6-kio`; `copy_file_range` no longer exists in Ixolo's libc |

## Next: Qt itself

Ixolo's Qt is its own platform (`Q_OS_MINIX`), not NetBSD, so that Qt does not
assume kqueue and other NetBSD interfaces. That takes `external/qt6`:

- the `minix-clang` mkspec;
- 16 patches to qtbase (482 lines): `qsystemdetection.h`, `forkfd`,
  `qlockfile`, `qthread`, `qstorageinfo`, `qprocess`, `qnetworkinterface`,
  `qtimezoneprivate_tz`, and Wayland backing-store and display fixes;
- patches to qtdeclarative.

These have to go into `x11/qt6-qtbase` (and `qt6-qtdeclarative`,
`qt6-qtwayland`) and be rebased from 6.12 to pkgsrc's 6.11. Every KDE package
waits on this. The first Minix build also gives qtbase's PLIST without X11
and OpenGL.

## The rest of `external/kf6/patches`

| Base patch | What it does | In pkgsrc |
|---|---|---|
| breeze, phonon (OpenGLWidgets alias), kcrash | Don't require Qt's OpenGL modules | **Needed** (Qt has no OpenGL on Minix) |
| kwayland | EGL optional; fake-input without `<linux/input.h>` | **Needed** |
| libplasma | Complete the `WITHOUT_X11` build | **Needed**; check what Plasma 6.7 already guards |
| libkscreen | X11 guards | **Needed**; same check |
| libksysguard | A Minix process backend | **Needed** (rebase onto 6.7) |
| plasma-workspace (299 lines) | Reach the Plasma shell without Linux subsystems | **Needed**, and the package also has to run without KWin (pkgsrc marks it BROKEN: it needs KWin, and only `kwin-x11` is packaged) |
| plasma-desktop | Wayland-only subset of the desktop shell | **Needed** |
| knotifications, knotifyconfig | Make Canberra optional | Probably not: pkgsrc has `audio/libcanberra` |
| kwallet | Build only the client library (no Qca) | Probably not: pkgsrc has `security/qca2-qt6` |
| kxmlgui | Drop Qt6::PrintSupport | Not needed: pkgsrc's qtbase has it |
| kio (Test, plugin dirs), kcmutils, ksyntaxhighlighting (Test) | Drop Qt6Test; skip plugins | Not needed: pkgsrc's qtbase has Qt6Test, and builds are shared |
| ksyntaxhighlighting (native indexer) | Run the indexer on the build machine | Check in the first cross-build |
| kjobwidgets, knewstuff, kpackage, krunner, kstatusnotifieritem, ksvg, prison, kirigami, kiconthemes (01) | Only for static linking | Not needed |
| karchive | Qt 6.12 `QString::arg` change | Not needed with Qt 6.11 |
| qrencode, layer-shell-qt | Toolchain and static-plugin quirks | Not needed (shared Qt) |
| `dbus-stubs`, `startplasma` | Stand-ins for KScreenLocker and KWin D-Bus interfaces, and the session launcher | **Needed** while there is no KWin; candidates for a small `ixolo-plasma-session` package |

## Order

1. Qt: the mkspec and patches above; build `qt6-qtbase`, `qt6-qtwayland`,
   `qt6-qtdeclarative` for Minix, take the PLISTs from that build.
2. The Frameworks in dependency order, adding the "Needed" patches as each
   fails, then Plasma (`libplasma`, `plasma-workspace` without KWin,
   `plasma-desktop`).
3. Retire the base desktop build once pkgsrc's Plasma runs.
