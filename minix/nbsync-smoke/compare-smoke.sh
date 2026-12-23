#!/bin/sh
# Compare two smoke runs (labels) made by run-smoke.sh: results, warning and
# implicit-declaration counts per package, the gnulib substitutions of the
# generated headers, and python313's pyconfig.h.
#
# Usage: [SMOKE_TOP=<dir>] compare-smoke.sh <old-label> <new-label> [symbol...]
#   symbols: extra names to grep for in the new run's logs (new libc
#   functions or removed macros), e.g. LOG_MAKEPRI timespec_get
set -u
PKGSRCDIR=$(cd "$(dirname "$0")/../.." && pwd)
TOP=${SMOKE_TOP:-$(dirname "$PKGSRCDIR")/pkgsrc-smoke-nb}
L=$TOP/logs
OLD=$1; NEW=$2; shift 2

echo "== results"
paste "$L/$OLD.results" "$L/$NEW.results" 2>/dev/null

echo "== warnings / implicit declarations ($OLD -> $NEW)"
for f in "$L/$NEW".*.log; do
	p=${f#$L/$NEW.}; p=${p%.log}
	case $p in driver) continue ;; esac
	o=$L/$OLD.$p.log
	[ -f "$o" ] || o=/dev/null
	printf '%-20s warn %5s -> %-5s implicit %3s -> %s\n' "$p" \
	    "$(grep -c 'warning:' "$o")" "$(grep -c 'warning:' "$f")" \
	    "$(grep -c 'implicit declaration' "$o")" \
	    "$(grep -c 'implicit declaration' "$f")"
done

echo "== configure results that changed"
chk() {
	grep -a '^checking .*\.\.\. ' "$1" 2>/dev/null |
	    grep -v 'cached\|seconds\|/home' | sort -u
}
for f in "$L/$NEW".*.log; do
	p=${f#$L/$NEW.}; p=${p%.log}
	case $p in driver) continue ;; esac
	chk "$L/$OLD.$p.log" > "${TMPDIR:-/tmp}/cmp.$$.o"
	chk "$f" > "${TMPDIR:-/tmp}/cmp.$$.n"
	diff "${TMPDIR:-/tmp}/cmp.$$.o" "${TMPDIR:-/tmp}/cmp.$$.n" |
	    grep '^[<>]' | sed "s|^|$p: |"
done
rm -f "${TMPDIR:-/tmp}/cmp.$$.o" "${TMPDIR:-/tmp}/cmp.$$.n"

echo "== gnulib substitutions that changed (HAVE_*, REPLACE_*, *_DEFINES_*)"
subs() {
	grep -ho "@''[A-Z0-9_]*''@|[^|]*|g" "$L/$1".*.log 2>/dev/null |
	    sed "s/@''\([A-Z0-9_]*\)''@|\([^|]*\)|g/\1=\2/" |
	    grep -E '^(HAVE_|REPLACE_|[A-Z_]*_DEFINES_)' | sort -u
}
subs "$OLD" > "${TMPDIR:-/tmp}/cmp.$$.o"
subs "$NEW" > "${TMPDIR:-/tmp}/cmp.$$.n"
diff "${TMPDIR:-/tmp}/cmp.$$.o" "${TMPDIR:-/tmp}/cmp.$$.n" | grep '^[<>]'
rm -f "${TMPDIR:-/tmp}/cmp.$$.o" "${TMPDIR:-/tmp}/cmp.$$.n"

echo "== python313 pyconfig.h"
pyc() {
	f=$(ls "$TOP/$1"/packages/All/python313-*.tgz 2>/dev/null | head -1)
	[ -n "$f" ] && tar -xzOf "$f" --wildcards '*/pyconfig.h' 2>/dev/null |
	    grep '^#define'
}
pyc "$OLD" > "${TMPDIR:-/tmp}/cmp.$$.o"
pyc "$NEW" > "${TMPDIR:-/tmp}/cmp.$$.n"
diff "${TMPDIR:-/tmp}/cmp.$$.o" "${TMPDIR:-/tmp}/cmp.$$.n" | grep '^[<>]' ||
    echo "(unchanged)"
rm -f "${TMPDIR:-/tmp}/cmp.$$.o" "${TMPDIR:-/tmp}/cmp.$$.n"

for s in "$@"; do
	echo "== $s in $NEW logs"
	grep -l -- "$s" "$L/$NEW".*.log 2>/dev/null || echo "(none)"
done
