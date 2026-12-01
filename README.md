# Ixolo `pkgsrc-ng`

`pkgsrc-ng` is the third-party package tree for **Ixolo** (a 64-bit `amd64` desktop OS built on the MINIX 3 kernel and NetBSD-derived userland), forked from the MINIX 3 `pkgsrc-ng` repository.

## Platform & Naming Contract

Per Ixolo's OS naming contract (`docs/NAMING.md` in the OS repository):

| Identifier | Value on Ixolo `amd64` | Notes |
|---|---|---|
| `uname -s` (`OS_NAME`) | `Minix` | Mapped in `mk/bsd.prefs.mk` to `OPSYS=NetBSD`, `OS_VARIANT=Minix` |
| `uname -r` (`OS_VERSION`) | `3.4.0` | ABI / package tree version |
| `uname -m` (`MACHINE`) | `amd64` | Hardware class (`build.sh -m amd64`) |
| `uname -p` (`MACHINE_ARCH`) | `x86_64` | Package & `pkgin` `$arch` path component |
| Target GNU triple | `x86_64-elf64-minix` | Toolchain prefix (`x86_64-elf64-minix-clang`) |
| Compiler / Linker | Clang/LLVM + LLD | Base `/usr/bin/clang` (`HAVE_LLVM=yes`); no GCC/GNU binutils |

> **Package path convention (`x86_64` vs `amd64`):**
> `pkgsrc-ng`, `pkgin` (`$arch`), and Ixolo's `setup.sh` standardize on `MACHINE_ARCH` (`x86_64`), producing repositories at `packages/3.4.0/x86_64/All/`.
> Note that in the sibling OS repository, `releasetools/image.functions` (`bundle_packages`) and `pkgin_cd.sh` currently reference `$ARCH` / `uname -m` (`amd64`); keep those aligned or pass `ARCH=x86_64` / symlink when bundling ISOs.

## Branch Layout

Historical MINIX 3 branches are preserved untouched:

- **`ixolo`** *(active development branch)*: Based on `3.4.0` (`pkgsrc-2016Q3` + MINIX patches), updated for Ixolo `amd64` (`x86_64-elf64-minix`), Clang/LLVM, native/cross `pbulk-ng.sh`, and GitHub Pages binary distribution.
- **`3.4.0`**: Upstream MINIX 3.4.0 development branch (`pkgsrc-2016Q3` + 61 MINIX commits).
- **`3.4.0-2015Q3`**: Historical intermediate branch (`pkgsrc-2015Q3`).
- **`3.3.0`**: Historical MINIX 3.3.0 branch (`pkgsrc-2014Q1`).
- **`upstream`**: Clean NetBSD `pkgsrc` imports (`pkgsrc-2013Q2` through `pkgsrc-2016Q3`).

## Quick Start

### 1. Native Bootstrap & Single Package Build (Inside Ixolo)

```sh
cd /usr/pkgsrc

# Trim .ifdef BSD_PKG_MK / .endif when passing mk.conf.minix as a bootstrap fragment
sed -e '/.*BSD_PKG_MK/d' minix/mk.conf.minix > minix/mk.conf.minix.frag

./bootstrap/bootstrap \
  --varbase=/usr/pkg/var \
  --pkgdbdir=/usr/pkg/var/db/pkg \
  --mk-fragment=minix/mk.conf.minix.frag

# Install the full minix/mk.conf.minix (supports local overrides via minix/local.mk.conf)
sh minix/minibootstrap.sh

# Build and install a package
bmake -C editors/vim package-install
```

### 2. Unified Build Driver (`minix/pbulk-ng.sh`)

`minix/pbulk-ng.sh` supports both **native** chrooted `pbulk` builds on Ixolo and **cross-compilation** from a Linux/NetBSD build host (`--mode auto` picks based on `uname -s`):

#### Native chroot bulk build (on Ixolo)

```sh
# Dry-run
sh minix/pbulk-ng.sh --mode native --dry-run

# Build packages from minix/limited_list.minimal in /usr/bbuild chroots
MINIXSRCDIR=/usr/src sh minix/pbulk-ng.sh --mode native --list minix/limited_list.minimal
```

#### Host cross-compilation (from Linux/NetBSD against Ixolo `obj.amd64`)

When `pkgsrc-ng` sits next to the Ixolo `minix` and `obj.amd64` directories, `TOOLDIR` and `CROSS_DESTDIR` are auto-detected (or pass `--tooldir` / `--destdir` explicitly):

```sh
# Dry-run
sh minix/pbulk-ng.sh --mode cross --dry-run

# Cross-build a single package
sh minix/pbulk-ng.sh --mode cross --pkg pkgtools/digest

# Cross-build all packages in minix/limited_list.minimal
sh minix/pbulk-ng.sh --mode cross --list minix/limited_list.minimal
```

#### Regenerate `pkg_summary` index only

```sh
sh minix/pbulk-ng.sh --mode index --packages packages/3.4.0/x86_64
```

### 3. Binary Packages & GitHub Pages Distribution

- **Default `pkgin` / `BINPKG_SITES` URL:**
  `https://ixolo-org.github.io/pkgsrc-ng/packages/$osrelease/$arch/All`
- **Local overrides:** Create `minix/local.mk.conf` (gitignored) and set `PKGIN_REPOSITORY_URL`, `BINPKG_SITES`, or `MASTER_SITE_BACKUP` as needed.
- **On Ixolo with local media:** `pkgin_cd` or setting `PKG_REPOS=file:///packages/3.4.0/x86_64/All` installs directly from bundled packages without network access.
- **Publishing to GitHub Pages:**
  1. Upload `packages/3.4.0/x86_64/All/*.tgz`, `pkg_summary`, `pkg_summary.bz2`, and `pkg_summary.gz` as assets on a GitHub Release tagged `packages-3.4.0-x86_64-<date>`.
  2. `.github/workflows/publish-packages.yml` automatically (or via `workflow_dispatch`) stages those assets under `_site/packages/3.4.0/x86_64/All/` and deploys them to GitHub Pages.

## Validation

Run the repository sanity checks (shell syntax, `shellcheck` if installed, `limited_list.*` paths, `config.guess`/`config.sub` triples, `pkgin` patch checksum, regression checks):

```sh
sh minix/validate.sh
```

## Notes on `pkgsrc-2016Q3` & Future NetBSD Resync

- The current `ixolo` branch stabilizes the `pkgsrc-2016Q3` tree so Ixolo customizations stay atomic and easy to rebase.
- Ixolo ships **Clang/LLVM 22 + LLD** and **OpenSSL 3.5.7 LTS**, whereas `pkgsrc-2016Q3` dates from 2016. Older third-party C/C++ packages that rely on pre-C99 implicit declarations or OpenSSL 1.0 APIs may need targeted compatibility flags (e.g., `-Wno-implicit-function-declaration -Wno-implicit-int`) or package-level updates until `upstream` is resynced to a modern NetBSD `pkgsrc` quarterly branch.
- To resync in the future: import the new `pkgsrc-YYYYQQ` snapshot onto `upstream`, verify which MINIX/Ixolo patches were already upstreamed, and rebase the `ixolo` commits cleanly on top.
