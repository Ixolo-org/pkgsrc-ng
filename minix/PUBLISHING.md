# Publishing Ixolo binary packages

## Where packages live

Each Ixolo ABI version has one GitHub Release in this repository, with a
fixed tag:

    packages-<abi>-<arch>            packages-ixolo-0.1-x86_64

pkgin's repository URL is that release's download prefix:

    https://github.com/Ixolo-org/pkgsrc-ng/releases/download/packages-ixolo-0.1-x86_64

pkgin needs only a URL under which it finds `pkg_summary.{xz,bz2,gz}` and the
package files. A release has no limit on its total size or downloads; each
file must be under 2 GiB, and a release holds up to 1,000 files. Note that
GitHub Releases rewrites `+` in asset filenames to `.`, so
`publish-release.sh` rejects `.tgz` filenames containing `+` (relevant for
Phase 3 GTK/C++ packages such as `gtk3+`) rather than publishing broken
`pkg_summary` entries.

The URL never changes: a rebuild replaces the files in the release. The ABI
version (`IXOLO_ABI` in `mk.conf.minix`, `DISTRO_PKG_ABI` in the base
system's `config.h`, `IXOLO_PKG_ABI` in its `/etc/os-release`) goes up when
Ixolo changes its ABI incompatibly; then every package is rebuilt into a new
release, and the old one stays for one Ixolo release.

`pkg_add` alone can't install from a release with dependencies, since it
looks for them by listing the directory, and a release has no listing.
`pkgin` reads exact file names from `pkg_summary`, and the base system's
`pkgin_bootstrap` installs `pkgin` itself the same way.

## Publishing

Build the packages (`minix/pbulk-ng.sh`), then either:

- **Locally**, if you hold the signing key:

      sh minix/publish-release.sh --sign <subkey fingerprint>! \
          --pkg-info <pkg_info> --pkg-admin <pkg_admin> \
          packages/ixolo-0.1/x86_64/All

- **From CI**: upload the `.tgz` files to a staging release
  (`gh release create staging-ixolo-0.1-x86_64 --prerelease packages/.../All/*.tgz`)
  and run the "Publish Binary Packages" workflow with that tag. It runs in
  the `packages` environment, which holds the signing key and needs a
  reviewer's approval. It defaults to a dry run.

`publish-release.sh` signs every package, writes `pkg_summary` for the set,
uploads only the files whose SHA-256 differs from the release's copy, and
uploads `pkg_summary` last, so a client never reads an index that names a
file not uploaded yet. Note that `--sign` writes fresh OpenPGP signature
timestamps on every run, so re-signing unsigned inputs produces new SHA-256
digests and re-uploads all packages. `--prune` then deletes the files no
longer in the set. `--dry-run` shows the changes and makes none.

## Signing

`pkg_admin gpg-sign-package` signs with GnuPG; Ixolo verifies with the
`netpgpverify` code built into `pkg_add`. What that code accepts decides
the key:

- **RSA only.** It verifies RSA and DSA signatures; not Ed25519 or ECDSA.
  Use RSA 4096 for the primary key and RSA 3072 for the signing subkey.
- **A signing subkey works**, and the published public key must contain it.
- **An expired key fails every signature it made**, including those made
  before it expired. Ixolo systems carry a copy of the public key, so a
  subkey that expires breaks package installation on every system whose
  copy still has the old expiry date, until the system is updated. So
  give each ABI version its own signing subkey, valid for two years
  (longer than an ABI version is in use), and ship the public key with
  that subkey in the base release for that ABI version.
- The base system's `pkg_add` needs the issuer-fingerprint fix
  (Ixolo `fix/base-pkg-install`) to verify signatures from GnuPG 2.2 or
  later; pkgsrc's `pkg_install` 20260227 has it.

### Setting up the key (once)

`sh minix/make-signing-key.sh`, run in a terminal, does all of the steps
below, including storing the secret.  By hand:

On an offline machine, or with the primary key on a hardware token:

    gpg --quick-gen-key 'Ixolo packages <packages@ixolo.org>' rsa4096 cert 0
    gpg --quick-add-key <primary fingerprint> rsa3072 sign 2y
    gpg --armor --export <primary fingerprint> > ixolo-packages.pub
    gpg --armor --export-secret-subkeys '<subkey fingerprint>!' > signing-subkey.asc

Store `signing-subkey.asc` (no passphrase; the environment protects it) as
the `PKG_SIGNING_KEY` secret of the `packages` environment, add a required
reviewer to that environment, then delete the file. Keep the primary key
offline: it is needed only to make the next subkey or to revoke one.

### Turning verification on in Ixolo

Ship the public key in the base system and add to
`/usr/pkg/etc/pkg_install.conf` (the base and the pkgsrc `pkg_install` both
read it):

    VERIFIED_INSTALLATION=always
    GPG_KEYRING_VERIFY=/etc/pkg/ixolo-packages.gpg

`GPG_KEYRING_VERIFY` must be a binary keyring (`gpg --export`, not
`--armor`). With this, `pkg_add` refuses unsigned packages and packages
whose contents don't match the signature.

Tested on Ixolo with pkg_install 20260227: a signed package installs; one
with a changed byte stops at the first bad block (files already extracted
from earlier blocks stay behind, as `pkg_add` reports); an unsigned one is
refused.
