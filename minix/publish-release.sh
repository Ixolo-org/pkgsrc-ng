#!/bin/sh
# Publish a directory of Ixolo binary packages as a GitHub Release.
#
# Each Ixolo ABI version has one release with a fixed tag,
# packages-<abi>-<arch> (packages-ixolo-0.1-x86_64), so the repository URL
# that pkgin is built with never changes:
#
#   https://github.com/Ixolo-org/pkgsrc-ng/releases/download/packages-ixolo-0.1-x86_64
#
# A rebuild replaces the release's files.  This script:
#
#   1. optionally signs every package with GPG (pkg_admin gpg-sign-package);
#   2. writes pkg_summary.{xz,bz2,gz} for the packages it publishes;
#   3. uploads the packages that are new or changed (compared by SHA-256
#      against the digests GitHub keeps for each asset);
#   4. uploads the pkg_summary files last, so a client never sees an index
#      that names a package not uploaded yet;
#   5. with --prune, deletes the assets that are no longer in the set.
#
# Requires: gh (logged in, or GH_TOKEN), pkg_info (and pkg_admin and gpg to
# sign), bzip2, gzip, xz, and sha256sum or shasum.

set -eu

: "${IXOLO_ABI:=ixolo-0.1}"
: "${ARCH:=x86_64}"
: "${REPO:=Ixolo-org/pkgsrc-ng}"
: "${SIGN_AS:=}"
: "${PKG_INFO:=}"
: "${PKG_ADMIN:=}"
: "${GPG:=gpg}"
PRUNE=no
DRY_RUN=no

usage() {
	cat <<EOF
Usage: $0 [options] <dir with the .tgz files>

  --abi <name>        Ixolo ABI version (default: ${IXOLO_ABI})
  --arch <arch>       MACHINE_ARCH (default: ${ARCH})
  --repo <owner/name> GitHub repository (default: ${REPO})
  --sign <key>        Sign the packages with this GPG key (id or fingerprint)
  --pkg-info <path>   pkg_info to use (default: from PATH)
  --pkg-admin <path>  pkg_admin to use for --sign (default: from PATH)
  --prune             Delete release assets that are not in the directory
  --dry-run           Show what would be uploaded and deleted, change nothing
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
	--abi)		IXOLO_ABI="$2"; shift 2 ;;
	--arch)		ARCH="$2"; shift 2 ;;
	--repo)		REPO="$2"; shift 2 ;;
	--sign)		SIGN_AS="$2"; shift 2 ;;
	--pkg-info)	PKG_INFO="$2"; shift 2 ;;
	--pkg-admin)	PKG_ADMIN="$2"; shift 2 ;;
	--prune)	PRUNE=yes; shift ;;
	--dry-run)	DRY_RUN=yes; shift ;;
	-h|--help)	usage; exit 0 ;;
	-*)		echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
	*)		break ;;
	esac
done
[ $# -eq 1 ] || { usage >&2; exit 2; }
SRC=$1

TAG="packages-${IXOLO_ABI}-${ARCH}"
URL="https://github.com/${REPO}/releases/download/${TAG}"
: "${PKG_INFO:=$(command -v pkg_info || true)}"
: "${PKG_ADMIN:=$(command -v pkg_admin || true)}"

die() {
	echo "$0: $*" >&2
	exit 1
}

sha256() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

[ -d "${SRC}" ] || die "${SRC}: not a directory"
ls "${SRC}"/*.tgz >/dev/null 2>&1 || die "${SRC}: no .tgz files"
# GitHub Releases rewrites '+' to '.' in asset filenames, which breaks
# pkg_summary references when pkgin downloads packages.
for f in "${SRC}"/*.tgz; do
	case "${f##*/}" in
	*+*) die "${f##*/}: GitHub Releases rewrites '+' to '.' in asset names" ;;
	esac
done
[ -x "${PKG_INFO}" ] || die "pkg_info not found (use --pkg-info)"
command -v gh >/dev/null 2>&1 || die "gh not found"

STAGE=$(mktemp -d)
trap 'rm -rf "${STAGE}"' EXIT INT TERM
mkdir -p "${STAGE}/home"

# 1. Sign, or stage the packages as they are.
# Note: --sign writes a fresh OpenPGP signature timestamp on every run, so
# re-signing unsigned inputs yields new SHA-256 digests and re-uploads them.
if [ -n "${SIGN_AS}" ]; then
	[ -x "${PKG_ADMIN}" ] || die "pkg_admin not found (use --pkg-admin)"
	printf 'GPG=%s\nGPG_SIGN_AS=%s\n' "$(command -v "${GPG}")" "${SIGN_AS}" \
		> "${STAGE}/pkg_install.conf"
	# pkg_info reads a signed package only after checking its signature
	# against ~/.gnupg/pubring.gpg (it has no option for another keyring),
	# so give it a home with just this key: that also checks every
	# signature made here.
	mkdir -p "${STAGE}/home/.gnupg"
	"${GPG}" --export "${SIGN_AS}" > "${STAGE}/home/.gnupg/pubring.gpg"
	[ -s "${STAGE}/home/.gnupg/pubring.gpg" ] ||
		die "no public key for ${SIGN_AS}"
	mkdir "${STAGE}/All"
	for f in "${SRC}"/*.tgz; do
		"${PKG_ADMIN}" -C "${STAGE}/pkg_install.conf" \
			gpg-sign-package "$f" "${STAGE}/All/${f##*/}" ||
			die "signing ${f##*/} failed"
	done
	echo "Signed $(ls "${STAGE}/All" | wc -l | tr -d ' ') packages with ${SIGN_AS}."
else
	mkdir "${STAGE}/All"
	cp -p "${SRC}"/*.tgz "${STAGE}/All/"
fi

# 2. The index describes exactly the files being published.
(
	cd "${STAGE}/All"
	HOME="${STAGE}/home" "${PKG_INFO}" -X ./*.tgz > pkg_summary
	xz -9 -k pkg_summary
	bzip2 -9 -k pkg_summary
	gzip -9 -k pkg_summary
	rm pkg_summary
)

# 3. Compare with what the release holds.
# Fetch the release id first and paginate /assets so releases with >100 assets
# are not silently truncated at the single-resource endpoint limit.
# A missing release is a 404; gh prints the error body on stdout then, so
# take the answer only when it is a numeric id.
rel_id=$(gh api "repos/${REPO}/releases/tags/${TAG}" --jq '.id' 2>/dev/null) || rel_id=
case ${rel_id} in
''|*[!0-9]*) rel_id= ;;
esac
if [ -n "${rel_id}" ]; then
	gh api --paginate "repos/${REPO}/releases/${rel_id}/assets?per_page=100" \
		--jq '.[] | "\(.name) \(.digest // "")"' > "${STAGE}/remote"
else
	echo "Creating release ${TAG}."
	if [ "${DRY_RUN}" = no ]; then
		gh release create "${TAG}" --repo "${REPO}" --latest=false \
			--title "Ixolo packages (${IXOLO_ABI}, ${ARCH})" \
			--notes "Binary packages for Ixolo ${IXOLO_ABI} on ${ARCH}, built from pkgsrc-ng.

The pkgin repository URL is:

    ${URL}

The files here are replaced when the packages are rebuilt; the URL stays."
	fi
	: > "${STAGE}/remote"
fi

: > "${STAGE}/upload"
for f in "${STAGE}"/All/*.tgz; do
	name=${f##*/}
	remote=$(awk -v n="${name}" '$1 == n { print $2 }' "${STAGE}/remote")
	[ "${remote}" = "sha256:$(sha256 "$f")" ] || printf '%s\n' "${name}" >> "${STAGE}/upload"
done

: > "${STAGE}/stale"
while IFS=' ' read -r name _; do
	[ -e "${STAGE}/All/${name}" ] || printf '%s\n' "${name}" >> "${STAGE}/stale"
done < "${STAGE}/remote"

upload_count=$(wc -l < "${STAGE}/upload" | tr -d ' ')
total_count=$(ls "${STAGE}"/All/*.tgz | wc -l | tr -d ' ')
echo "${TAG}: ${upload_count} of ${total_count} packages to upload."
if [ "${DRY_RUN}" = yes ]; then
	while IFS= read -r name; do
		echo "  upload ${name}"
	done < "${STAGE}/upload"
	while IFS= read -r name; do
		case "${name}" in pkg_summary.*) continue ;; esac
		echo "  stale ${name}"
	done < "${STAGE}/stale"
	exit 0
fi

# 4. Packages first, then the index.
if [ "${upload_count}" -gt 0 ]; then
	set --
	while IFS= read -r name; do
		set -- "$@" "${STAGE}/All/${name}"
	done < "${STAGE}/upload"
	gh release upload "${TAG}" --repo "${REPO}" --clobber "$@"
fi
gh release upload "${TAG}" --repo "${REPO}" --clobber \
	"${STAGE}/All/pkg_summary.xz" "${STAGE}/All/pkg_summary.bz2" \
	"${STAGE}/All/pkg_summary.gz"

# 5. Old versions go after the new index no longer names them.
while IFS= read -r name; do
	case "${name}" in pkg_summary.*) continue ;; esac
	if [ "${PRUNE}" = yes ]; then
		gh release delete-asset "${TAG}" "${name}" --repo "${REPO}" --yes
	else
		echo "Not in this set (use --prune to delete): ${name}"
	fi
done < "${STAGE}/stale"

echo "Published: ${URL}"
