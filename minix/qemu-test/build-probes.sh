#!/bin/sh
# Cross-compile qt6probe and qt6probe2 against the Qt packages of a set.
#
# Usage: build-probes.sh <tooldir> <sysroot> <pkgdir> [outdir]
#   tooldir  the Ixolo build tooldir (has bin/x86_64-elf64-minix-clang++)
#   sysroot  the cross destdir the set was built in (base + /usr/pkg libraries)
#   pkgdir   the package set (.../All); its qt6-* packages are extracted to a
#            temporary directory for the headers and libraries
#   outdir   where the binaries go (default: probes/ next to this script)
set -eu
[ $# -ge 3 ] || { sed -n '2,9p' "$0" >&2; exit 2; }
TOOLDIR=$1; SYSROOT=$2; PKGDIR=$3
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${4:-$HERE/probes}
QTROOT=$(mktemp -d "${TMPDIR:-/tmp}/qtroot.XXXXXX")
trap 'rm -rf "$QTROOT"' EXIT INT TERM
mkdir -p "$OUT"

for p in qtbase qtsvg qtdeclarative; do
	f=$(ls "$PKGDIR"/qt6-$p-[0-9]*.tgz | tail -1)
	tar -xzf "$f" -C "$QTROOT" qt6 2>/dev/null
done

Q=$QTROOT/qt6
inc() { for m in "$@"; do printf ' -isystem %s/include/%s' "$Q" "$m"; done; }
CXX="$TOOLDIR/bin/x86_64-elf64-minix-clang++ --sysroot=$SYSROOT -std=c++17 -O1 -fPIC -Wno-unused-result"
LINK="-L$Q/lib -L$SYSROOT/usr/pkg/lib -Wl,-rpath-link,$Q/lib -Wl,-rpath-link,$SYSROOT/usr/pkg/lib -Wl,-rpath,/usr/pkg/qt6/lib:/usr/pkg/lib"

# shellcheck disable=SC2046,SC2086
$CXX -isystem "$Q/include" $(inc QtCore QtGui QtWidgets QtNetwork QtSql QtDBus) \
    "$HERE/qt6probe.cpp" -o "$OUT/qt6probe" $LINK \
    -lQt6Widgets -lQt6Gui -lQt6Network -lQt6Sql -lQt6DBus -lQt6Core
# shellcheck disable=SC2046,SC2086
$CXX -isystem "$Q/include" $(inc QtCore QtGui QtQml QtQmlIntegration QtQmlMeta \
    QtQmlModels QtQmlWorkerScript QtQuick QtSvg) \
    "$HERE/qt6probe2.cpp" -o "$OUT/qt6probe2" $LINK \
    -lQt6Quick -lQt6QmlWorkerScript -lQt6QmlModels -lQt6QmlMeta -lQt6Qml \
    -lQt6Svg -lQt6Gui -lQt6Network -lQt6Core
echo "built $OUT/qt6probe $OUT/qt6probe2"
