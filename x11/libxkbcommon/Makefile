# $NetBSD: Makefile,v 1.64 2026/06/01 13:31:40 wiz Exp $

PKGREVISION=	1
.include "Makefile.common"

MESON_ARGS+=	-Denable-docs=false

# In a cross build, meson reads the XKB data paths from xkeyboard-config's
# .pc through pkg-config, which prefixes them with the sysroot: the library
# would look for its keymaps under the build machine's destdir.  Strip the
# sysroot from the generated config.h and xkbcommon.pc.
.if !empty(_CROSS_DESTDIR)
SUBST_CLASSES+=		xkbroot
SUBST_STAGE.xkbroot=	post-configure
SUBST_MESSAGE.xkbroot=	Removing the cross sysroot from the XKB data paths.
SUBST_FILES.xkbroot=	output/config.h output/meson-private/xkbcommon.pc
SUBST_SED.xkbroot=	-e 's,${_CROSS_DESTDIR},,g'
.endif

.include "../../mk/bsd.pkg.mk"
