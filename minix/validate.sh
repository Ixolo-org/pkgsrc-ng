#!/bin/sh
# Repository validation checks for Ixolo pkgsrc-ng (pkgsrc-2026Q3).

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)

cd "${REPO_ROOT}"

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

echo "==> Checking shell syntax (sh -n)"
for f in \
	minix/minibootstrap.sh \
	minix/pbulk-ng.sh \
	minix/publish-release.sh \
	minix/validate.sh \
	bootstrap/bootstrap \
	mk/gnu-config/config.guess \
	pkgtools/digest/files/config.guess; do
	[ -f "$f" ] || fail "Missing script: $f"
	sh -n "$f" || fail "Syntax error in $f"
done

if command -v shellcheck >/dev/null 2>&1; then
	echo "==> Running shellcheck on minix/*.sh"
	shellcheck -S warning minix/minibootstrap.sh minix/pbulk-ng.sh minix/publish-release.sh minix/validate.sh
else
	echo "==> Skipping shellcheck (not installed on host)"
fi

echo "==> Checking tiered limited package lists"
for list in minix/limited_list.minimal minix/limited_list.devtools minix/limited_list.desktop; do
	[ -f "$list" ] || fail "Missing list: $list"
	for pkg in $(sed -e 's/#.*$//' -e '/^[[:space:]]*$/d' "$list"); do
		[ -f "${pkg}/Makefile" ] || fail "${list}: missing ${pkg}/Makefile"
	done
done

echo "==> Checking config.guess and config.sub Minix/Ixolo triples"
TMPBIN=$(mktemp -d)
trap 'rm -rf "${TMPBIN}"' EXIT

check_guess() {
	guess_script="$1"
	sub_script="$2"
	machine="$3"
	expected="$4"

	cat > "${TMPBIN}/uname" <<EOF
#!/bin/sh
case "\$1" in
-s) echo Minix ;;
-m) echo ${machine} ;;
-r) echo 3.4.0 ;;
-p) echo ${machine} ;;
-v) echo 3.4.0 ;;
*)  echo Minix ;;
esac
EOF
	chmod +x "${TMPBIN}/uname"
	got=$(PATH="${TMPBIN}:${PATH}" sh "${guess_script}")
	[ "${got}" = "${expected}" ] || fail "${guess_script} (${machine}): got '${got}', expected '${expected}'"
	sub_out=$(sh "${sub_script}" "${got}")
	[ "${sub_out}" = "${expected}" ] || fail "${sub_script} (${got}): got '${sub_out}', expected '${expected}'"
}

for pair in \
	"mk/gnu-config/config.guess:mk/gnu-config/config.sub" \
	"pkgtools/digest/files/config.guess:pkgtools/digest/files/config.sub"; do
	g=${pair%%:*}
	s=${pair#*:}
	check_guess "$g" "$s" "amd64" "x86_64-elf64-minix"
	check_guess "$g" "$s" "x86_64" "x86_64-elf64-minix"
	check_guess "$g" "$s" "i386" "i386-elf32-minix"
done

echo "==> Checking pkgtools/pkgin Ixolo repository URL"
if ! grep -q 'https://github.com/Ixolo-org/pkgsrc-ng/releases/download/packages-' pkgtools/pkgin/Makefile; then
	fail "pkgtools/pkgin/Makefile missing Ixolo repository URL"
fi

echo "==> Checking for legacy MINIX/Gerrit regressions"
[ ! -e fetch.sh ] || fail "Root fetch.sh should not be present"
[ ! -e minix/git-review ] || fail "Obsolete minix/git-review should not be present"
if grep -q 'git-review' minix/Makefile; then
	fail "minix/Makefile still references git-review"
fi
if grep -q 'git://git.minix3.org' minix/pbulk-ng.sh; then
	fail "minix/pbulk-ng.sh still references git://git.minix3.org"
fi
if grep -q 'MASTER_SITE_OVERRIDE' minix/mk.conf.minix; then
	fail "minix/mk.conf.minix still sets MASTER_SITE_OVERRIDE"
fi

echo "==> Checking pbulk-ng.sh dry-run modes"
sh minix/pbulk-ng.sh --mode native --dry-run >/dev/null || fail "pbulk-ng.sh native dry-run failed"
if [ -d ../obj.amd64/destdir.amd64 ]; then
	sh minix/pbulk-ng.sh --mode cross --dry-run >/dev/null || fail "pbulk-ng.sh cross dry-run failed"
fi

echo "ALL VALIDATION CHECKS PASSED"
