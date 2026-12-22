#!/bin/sh
#
# ixolo-keyring: point pkg_install at the keyring of the ixolo-keyring
# package, or back at the base system's.
#
#   ixolo-keyring activate     use this package's keyring
#   ixolo-keyring deactivate   use the base system's keyring again
#   ixolo-keyring status       show which keyring pkg_install uses
#
# Only the GPG_KEYRING_VERIFY line of pkg_install.conf is touched, and only
# when it names exactly the keyring being replaced: a keyring set by hand
# is left alone.

CONF=@PKG_INSTALL_CONF@
BASE=@BASE_KEYRING@
OURS=@KEYRINGDIR@/ixolo-packages.gpg
SED=/usr/bin/sed

current()
{
	${SED} -n 's/^[[:space:]]*GPG_KEYRING_VERIFY[[:space:]]*=[[:space:]]*//p' \
	    "$CONF" 2>/dev/null | ${SED} -e 's/[[:space:]]*$//' -e q
}

# repoint FROM TO: replace the line naming FROM, in place (keeping the
# file's owner and mode).
repoint()
{
	tmp="$CONF.ixolo-keyring.$$"
	from_re=$(echo "$1" | ${SED} 's/[.]/\\./g')
	${SED} "s|^\([[:space:]]*GPG_KEYRING_VERIFY[[:space:]]*=[[:space:]]*\)$from_re[[:space:]]*\$|\1$2|" \
	    "$CONF" > "$tmp" &&
	cat "$tmp" > "$CONF"
	rc=$?
	rm -f "$tmp"
	return $rc
}

case "$1" in
activate)	from=$BASE; to=$OURS ;;
deactivate)	from=$OURS; to=$BASE ;;
status)
	if [ ! -f "$CONF" ]; then
		echo "$CONF does not exist."
		exit 0
	fi
	c=$(current)
	case "$c" in
	"$OURS")	echo "pkg_install uses this package's keyring ($OURS)." ;;
	"$BASE")	echo "pkg_install uses the base system's keyring ($BASE)."
			echo "Run 'ixolo-keyring activate' to use the newer one from this package." ;;
	"")		echo "$CONF sets no GPG_KEYRING_VERIFY." ;;
	*)		echo "pkg_install uses $c (set by hand; left alone)." ;;
	esac
	exit 0
	;;
*)	echo "usage: ixolo-keyring activate | deactivate | status" >&2
	exit 2
	;;
esac

if [ ! -f "$CONF" ]; then
	echo "ixolo-keyring: $CONF does not exist; nothing to change." >&2
	exit 0
fi
c=$(current)
if [ "$c" = "$to" ]; then
	exit 0
fi
if [ "$c" != "$from" ]; then
	echo "ixolo-keyring: GPG_KEYRING_VERIFY is ${c:-not set} in $CONF; left alone." >&2
	exit 0
fi
if [ "$1" = activate ] && [ ! -s "$OURS" ]; then
	echo "ixolo-keyring: $OURS is missing." >&2
	exit 1
fi
repoint "$from" "$to" || exit 1
echo "ixolo-keyring: pkg_install now verifies packages with $to."
