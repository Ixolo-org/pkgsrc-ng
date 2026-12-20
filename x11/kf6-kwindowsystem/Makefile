# $NetBSD: Makefile,v 1.18 2026/09/06 10:05:21 markd Exp $

DISTNAME=	kwindowsystem-${KF6VER}
CATEGORIES=	x11

HOMEPAGE=	https://community.kde.org/Frameworks
COMMENT=	Access to the windowing system
LICENSE=	gnu-lgpl-v2.1

.include "../../meta-pkgs/kde/kf6.mk"

USE_TOOLS+=	pkg-config

PKGCONFIG_OVERRIDE+=		_KDE_build/KF6WindowSystem.pc
PKGCONFIG_OVERRIDE_STAGE=	post-build

.include "../../devel/plasma-wayland-protocols/buildlink3.mk"
.include "../../devel/qt6-qttools/buildlink3.mk"
.include "../../devel/qt6-qtwayland/buildlink3.mk"
.include "../../devel/wayland-protocols/buildlink3.mk"
.include "../../x11/qt6-qtbase/buildlink3.mk"

# The X11 backend follows Qt: without Qt's xcb plugin (qt6-qtbase's x11
# option, off on Minix), there is no X11 to talk to.
PLIST_VARS+=	x11
.if ${PKG_BUILD_OPTIONS.qt6-qtbase:Mx11}
PLIST.x11=		yes
SUBST_CLASSES+=		path
SUBST_SED.path+=	-e "s,${BUILDLINK_DIR}/include,${BUILDLINK_PREFIX.libX11}/include,"
SUBST_SED.path+=	-e "s,-I${BUILDLINK_DIR}/include,-I${BUILDLINK_PREFIX.libX11}/include,"
SUBST_FILES.path+=	_KDE_build/CMakeFiles/Export/*/KF6WindowSystemTargets.cmake
SUBST_FILES.path+=	_KDE_build/KF6WindowSystem.pc
SUBST_MESSAGE.path=	Fixing path to libX11 in installed file.
SUBST_STAGE.path=	post-build
.else
CMAKE_CONFIGURE_ARGS+=	-DKWINDOWSYSTEM_X11=OFF
# KX11Extras is X11 only, but programs (plasma-workspace among them) call
# it after checking KWindowSystem::isPlatformX11(), so it must still exist
# to compile and link: install a no-op one (patch-src_CMakeLists.txt).
post-extract: kx11extras-stub
.PHONY: kx11extras-stub
kx11extras-stub:
	${CP} ${FILESDIR}/kx11extras-stub.h ${WRKSRC}/src/kx11extras.h
	${CP} ${FILESDIR}/kx11extras-stub.cpp ${WRKSRC}/src/kx11extras-stub.cpp
.endif

.include "../../mk/bsd.pkg.mk"
