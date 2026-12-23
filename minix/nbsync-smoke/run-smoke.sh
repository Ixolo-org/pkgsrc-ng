#!/bin/sh
# pkgsrc cross-build smoke test for the Ixolo NetBSD 11 userland resync
# batches (see README.md).  The sysroot is an isolated copy of
# <source-destdir>; the source is never modified.  Host tools, work dirs,
# logs and packages all stay under $SMOKE_TOP (outside the pkgsrc tree).
#
# Usage: TOOLDIR=<tooldir> [SMOKE_TOP=<dir>] run-smoke.sh <label> <source-destdir> <pkg>...
set -u
PKGSRCDIR=$(cd "$(dirname "$0")/../.." && pwd)
: "${TOOLDIR:?set TOOLDIR to the Ixolo build tooldir (e.g. build-nb/tooldir)}"
TOP=${SMOKE_TOP:-$(dirname "$PKGSRCDIR")/pkgsrc-smoke-nb}
[ $# -ge 3 ] || { echo "usage: run-smoke.sh <label> <source-destdir> <pkg>..." >&2; exit 2; }
LABEL=$1; SRC_DESTDIR=$2; shift 2
CT=$TOP/$LABEL
RES=$TOP/logs/$LABEL.results
mkdir -p "$CT" "$TOP/logs"
# host-pkg has its label's paths baked in (libtool's sysroot, pkgdb, ...):
# never copy it from another label.
if [ -d "$CT/host-pkg" ] && grep -rlI "$TOP/" "$CT/host-pkg" 2>/dev/null |
    xargs grep -hoI "$TOP/[a-z0-9]*/" 2>/dev/null | grep -qv "^$CT/"; then
	echo "$CT/host-pkg refers to another label; remove it first." >&2
	exit 1
fi
: > "$RES"

for pkg in "$@"; do
	log=$TOP/logs/$LABEL.$(echo "$pkg" | tr / _).log
	echo "=== $(date '+%F %T') $pkg -> $log"
	env CROSS_TOPDIR="$CT" HOST_DISTDIR="$TOP/distfiles" \
	    sh "$PKGSRCDIR/minix/pbulk-ng.sh" --mode cross \
	    --tooldir "$TOOLDIR" \
	    --destdir "$SRC_DESTDIR" \
	    --packages "$CT/packages" \
	    --pkg "$pkg" > "$log" 2>&1
	rc=$?
	if ls "$CT/packages/All/$(basename "$pkg" | sed 's/-base$//')"*.tgz >/dev/null 2>&1 || \
	   ls "$CT/packages/All/$(basename "$pkg")"-[0-9]*.tgz >/dev/null 2>&1; then
		st=PASS
	else
		st=FAIL
	fi
	[ $rc -ne 0 ] && st=FAIL
	echo "$pkg $st rc=$rc" | tee -a "$RES"
	if [ $st = FAIL ]; then
		# Keep the configure logs of the failed build before the wipe.
		find "$CT/work.x86_64" -name config.log -newer "$RES" 2>/dev/null |
		while read -r f; do
			cp "$f" "$TOP/logs/$LABEL.$(echo "${f#$CT/work.x86_64/}" | tr / _)"
		done
	fi
	# Work dirs go between packages; installed deps stay in the staged sysroot.
	rm -rf "$CT/work.x86_64" "$CT/host-bootstrap/wrk"
	df -h /home | tail -1
done
echo "=== done $(date '+%F %T')"
