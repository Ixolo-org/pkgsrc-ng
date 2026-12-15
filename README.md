# Ixolo `pkgsrc-ng` (`pkgsrc-2026Q3`)

`pkgsrc-ng` is the third-party package tree for **Ixolo** (a 64-bit `amd64` desktop OS built on the MINIX 3 kernel and NetBSD-derived userland), synced to **NetBSD `pkgsrc-2026Q3`**.

## Platform & Naming Contract

Per Ixolo's OS naming contract (`docs/NAMING.md` in the OS repository):

| Identifier | Value on Ixolo `amd64` | Notes |
|---|---|---|
| `uname -s` (`OS_NAME`) | `Minix` | Native `OPSYS=Minix` (`mk/platform/Minix.mk`, `mk/tools/tools.Minix.mk`) |
| `uname -r` (`OS_VERSION`) | `3.4.0` | MINIX interface version; does not change with Ixolo's ABI |
| `IXOLO_ABI` (`IXOLO_PKG_ABI` in `/etc/os-release`) | `ixolo-0.1` | Package ABI version: repository path and release tag |
| `uname -m` (`MACHINE`) | `amd64` | Hardware class (`build.sh -m amd64`) |
| `uname -p` (`MACHINE_ARCH`) | `x86_64` | Package & `pkgin` `$arch` path component |
| Target GNU triple | `x86_64-elf64-minix` | Toolchain prefix (`x86_64-elf64-minix-clang`) |
| Compiler / Linker | Clang/LLVM + LLD | Base `/usr/bin/clang` (`HAVE_LLVM=yes`); no GCC/GNU binutils |

> **Package path convention (`x86_64` vs `amd64`):**
> `pkgsrc-ng`, `pkgin` (`$arch`), and Ixolo's `setup.sh` standardize on `MACHINE_ARCH` (`x86_64`), producing repositories at `packages/ixolo-0.1/x86_64/All/`; Ixolo's `setup` and `pkgin_cd` look for the CD's packages there.

## Branch & Tag Layout

- **`ixolo`** *(default branch)*: Current Ixolo `pkgsrc-2026Q3` baseline (`pkgin-26.4.0`, `bmake-20240909`, `curl-8.23.0`, `git-base-2.55.0`, `vim-9.2.1316`, `openssh-10.6p1`, `bash-5.3`, `python313-3.13.15`, `perl-5.44.0`, `cmake-4.4.3`, `meson-1.12.0`, `wayland-1.25.0`, `qt6`, `lxqt-2.4.0`).
- **`upstream`**: Clean NetBSD `pkgsrc` imports (`pkgsrc-2013Q2` through `pkgsrc-2026Q3`).
- **`ixolo-2016Q3`** *(tag)*: Preserved snapshot of the pre-resync `pkgsrc-2016Q3` Ixolo baseline.
- **`3.4.0`**, **`3.4.0-2015Q3`**, **`3.3.0`**: Historical upstream MINIX 3 branches (untouched).

## Tiered Package Lists

- **Tier 1 (`minix/limited_list.minimal`):** Core bootstrap & CLI (`pkg_install`, `pkgin`, `digest`, `bmake`, `gmake`, `git-base`, `curl`, `vim`, `openssh`, `bash`).
- **Tier 2 (`minix/limited_list.devtools`):** Scripting & build tools (`python313`, `perl5`, `cmake`, `meson`, `ninja-build`, `pkgconf`, `bison`, `m4`, `libtool-base`, `gettext-tools`).
- **Tier 3 (`minix/limited_list.desktop`):** Desktop / Wayland / Qt6 / LXQt ecosystem (`wayland`, `glib2`, `dbus`, `freetype2`, `pixman`, `qt6-qtbase`, `qt6-qtsvg`, `lxqt`).

## Quick Start

### 1. Native Bootstrap & Single Package Build (Inside Ixolo)

```sh
cd /usr/pkgsrc

sed -e '/.*BSD_PKG_MK/d' minix/mk.conf.minix > minix/mk.conf.minix.frag

./bootstrap/bootstrap \
  --varbase=/usr/pkg/var \
  --pkgdbdir=/usr/pkg/var/db/pkg \
  --mk-fragment=minix/mk.conf.minix.frag

sh minix/minibootstrap.sh
bmake -C editors/vim package-install
```

### 2. Unified Build Driver (`minix/pbulk-ng.sh`)

`minix/pbulk-ng.sh` supports both **native** chrooted `pbulk` builds on Ixolo and **cross-compilation** from a Linux/NetBSD build host (`USE_CROSS_COMPILE?=yes` with `CROSS_OPSYS=Minix` and `CROSS_LOWER_VENDOR=elf64`):

```sh
# Dry-run native or cross mode
sh minix/pbulk-ng.sh --mode native --dry-run
sh minix/pbulk-ng.sh --mode cross --dry-run

# Cross-build a single package against sibling ../obj.amd64
sh minix/pbulk-ng.sh --mode cross --pkg pkgtools/digest

# Cross-build a tiered package list
sh minix/pbulk-ng.sh --mode cross --tier minimal

# Native chroot pbulk build on Ixolo
MINIXSRCDIR=/usr/src sh minix/pbulk-ng.sh --mode native --tier minimal

# Regenerate pkg_summary.{bz2,gz}
sh minix/pbulk-ng.sh --mode index --packages packages/ixolo-0.1/x86_64
```

### 3. Binary Packages (GitHub Releases)

- **`pkgin` repository URL:** one GitHub Release per Ixolo ABI version,
  `https://github.com/Ixolo-org/pkgsrc-ng/releases/download/packages-ixolo-0.1-x86_64`
  (`IXOLO_ABI` in `minix/mk.conf.minix`). The URL stays the same; rebuilds replace its files.
- **Local overrides:** Create `minix/local.mk.conf` (gitignored) and set `PKGIN_REPOSITORY_URL` or `MASTER_SITE_BACKUP` as needed.
- **Publishing:** `minix/publish-release.sh`, locally or through `.github/workflows/publish-packages.yml`; see [`minix/PUBLISHING.md`](minix/PUBLISHING.md), which also covers signing.

## Validation

```sh
sh minix/validate.sh
```
