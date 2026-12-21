# $NetBSD: Makefile,v 1.27 2026/09/02 19:01:44 wiz Exp $

DISTNAME=	qtwayland-everywhere-src-${QTVERSION}
PKGNAME=	qt6-qtwayland-${QTVERSION}
PKGREVISION=	1
COMMENT=	Qt6 wayland
CATEGORIES=	devel
LICENSE=	gnu-lgpl-v3 OR gnu-gpl-v2 OR gnu-gpl-v3

.include "../../devel/wayland/platform.mk"

.if ${PLATFORM_SUPPORTS_WAYLAND:tl} == no
PKG_SKIP_REASON+=	"Platform does not support Wayland"
.endif

.include "../../x11/qt6-qtbase/Makefile.common"

PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6WaylandClient.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6WaylandCompositor.pc

.include "../../mk/bsd.fast.prefs.mk"

.include "../../devel/wayland/buildlink3.mk"
.include "../../lang/qt6-qtdeclarative/buildlink3.mk"
.include "../../x11/qt6-qtbase/buildlink3.mk"

# The compositor's GPU buffer integrations (EGL, DRM, texture sharing,
# Vulkan) are built only when qt6-qtbase has OpenGL (as on Darwin, which
# has no Vulkan).
PLIST_VARS+=	opengl vulkan
.if ${PKG_BUILD_OPTIONS.qt6-qtbase:Mopengl} || ${OPSYS} == "Darwin"
PLIST.opengl=	yes
.  if ${OPSYS} != "Darwin"
PLIST.vulkan=	yes
.  endif
.endif

.include "../../mk/bsd.pkg.mk"
