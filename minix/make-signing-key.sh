#!/bin/sh
# Create the Ixolo package signing key and hand its signing subkey to CI.
#
# Run it in a terminal (gpg asks for passphrases):
#     sh minix/make-signing-key.sh
#
# Makes, following minix/PUBLISHING.md:
#   - a primary key, RSA 4096, certify only, no expiry, protected by the
#     passphrase you choose: it only ever makes or revokes subkeys;
#   - a signing subkey, RSA 3072, valid 2 years (one per ABI version);
# and stores a passphrase-less copy of the subkey alone as the
# PKG_SIGNING_KEY secret of the "packages" environment.  Nothing secret is
# printed.  Files go to $OUT (default ~/ixolo-signing):
#   ixolo-packages.pub / .gpg     public key (armored / binary keyring)
#   primary-secret-BACKUP.asc     primary key, passphrase-protected
#   <fingerprint>.rev             revocation certificate
# Copy the last two somewhere offline, then delete them here.
set -eu

NAME=${NAME:-Ixolo packages}
EMAIL=${EMAIL:-packages@ixolo.org}
REPO=${REPO:-Ixolo-org/pkgsrc-ng}
OUT=${OUT:-$HOME/ixolo-signing}
GNUPGHOME=${GNUPGHOME:-$HOME/.gnupg}

umask 077
mkdir -p "$OUT"

if gpg --list-keys "<$EMAIL>" >/dev/null 2>&1; then
	echo "A key for <$EMAIL> exists already; not making another." >&2
	exit 1
fi
gh auth status >/dev/null 2>&1 || { echo "Log in with 'gh auth login' first." >&2; exit 1; }

echo "== 1/4 Primary key (choose a strong passphrase; keep it in your password manager)"
gpg --quick-gen-key "$NAME <$EMAIL>" rsa4096 cert 0
FPR=$(gpg --list-keys --with-colons "<$EMAIL>" | awk -F: '/^fpr/ { print $10; exit }')

echo "== 2/4 Signing subkey (RSA 3072, 2 years)"
gpg --quick-add-key "$FPR" rsa3072 sign 2y
SUB=$(gpg --list-keys --with-colons "$FPR" |
    awk -F: '/^sub/ { s = 1 } s && /^fpr/ { print $10; exit }')

echo "== 3/4 Public key, backup and revocation certificate -> $OUT"
gpg --armor --export "$FPR" > "$OUT/ixolo-packages.pub"
gpg --export "$FPR" > "$OUT/ixolo-packages.gpg"
gpg --armor --export-secret-keys "$FPR" > "$OUT/primary-secret-BACKUP.asc"
cp "$GNUPGHOME/openpgp-revocs.d/$FPR.rev" "$OUT/" 2>/dev/null || true

echo "== 4/4 CI copy of the subkey (no passphrase) -> PKG_SIGNING_KEY"
T=$(mktemp -d)
trap 'gpgconf --homedir "$T" --kill all 2>/dev/null; rm -rf "$T"' EXIT
gpg --armor --export-secret-subkeys "$SUB!" | gpg --homedir "$T" --batch --import
echo "   gpg now asks for the passphrase, then a NEW one: leave the new one EMPTY"
echo "   and confirm. This changes only the throwaway copy for CI."
gpg --homedir "$T" --passwd "$FPR"
gpg --homedir "$T" --armor --export-secret-subkeys "$SUB!" |
    gh secret set PKG_SIGNING_KEY --env packages -R "$REPO"

cat <<EOF

Done.
  Primary key:     $FPR
  Signing subkey:  $SUB  (expires in 2 years)
  Secret stored:   PKG_SIGNING_KEY in the "packages" environment of $REPO

Now:
  1. Copy $OUT/primary-secret-BACKUP.asc and $OUT/$FPR.rev
     to an offline place (USB stick, password manager), then delete them here.
  2. The public key ($OUT/ixolo-packages.gpg) goes into the base system
     as /etc/pkg/ixolo-packages.gpg (see minix/PUBLISHING.md).
EOF
