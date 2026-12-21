# $NetBSD: Makefile,v 1.37 2026/09/02 19:03:13 wiz Exp $

DISTNAME=	qtdeclarative-everywhere-src-${QTVERSION}
PKGNAME=	qt6-qtdeclarative-${QTVERSION}
PKGREVISION=	1
COMMENT=	Qt6 module for the QML language
CATEGORIES=	lang x11

LICENSE=	gnu-lgpl-v3 OR gnu-gpl-v2 OR gnu-gpl-v3

.include "../../x11/qt6-qtbase/Makefile.common"

PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6LabsAnimation.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6LabsFolderListModel.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6LabsQmlModels.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6LabsSettings.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6LabsSharedImage.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6LabsWavefrontMesh.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6Qml.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QmlCore.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QmlLocalStorage.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QmlModels.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QmlWorkerScript.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QmlXmlListModel.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6Quick.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickControls2.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickControls2Impl.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickDialogs2.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickDialogs2QuickImpl.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickDialogs2Utils.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickLayouts.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickTemplates2.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickTest.pc
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6QuickWidgets.pc

PLIST_VARS+=	jit

# jit-enabled platforms per src/qml/configure.cmake.
# NetBSD-*-aarch64 could be added, but I/D cache flushing in ARM64Assembler.h is missing.
.if ${OPSYS} == "Minix"
# Qt's JIT has no Minix (Ixolo) port: its assembler and executable-memory
# code know only the listed systems.  QML runs on the bytecode interpreter.
CMAKE_CONFIGURE_ARGS+=	-DFEATURE_qml_jit=OFF
.elif	\
	  !empty(MACHINE_PLATFORM:M*-*-i386) ||			\
	  !empty(MACHINE_PLATFORM:M*-*-x86_64) ||		\
	  !empty(MACHINE_PLATFORM:MLinux-*-*arm*) ||		\
	  !empty(MACHINE_PLATFORM:MLinux-*-aarch64*)
PLIST.jit=	yes
.endif

# installs .cpp.o file that should not be there
post-install:
	${RM} -f -r ${DESTDIR}${QTPREFIX}/lib/objects-Release
	${RM} -f -r ${DESTDIR}${QTPREFIX}/qml/Qt/test/controls/objects-Release

.include "../../graphics/qt6-qtimageformats/buildlink3.mk"
.include "../../graphics/qt6-qtshadertools/buildlink3.mk"
.include "../../graphics/qt6-qtsvg/buildlink3.mk"
.include "../../lang/python/tool.mk"
.include "../../lang/qt6-qtlanguageserver/buildlink3.mk"
.include "../../x11/qt6-qtbase/buildlink3.mk"

# A cross-build names the qmltime tool's type file after its _native
# target (and its qmldir says so).
PLIST_VARS+=	cross native
.if ${USE_CROSS_COMPILE:Uno:tl} == "yes"
PLIST.cross=	yes
.else
PLIST.native=	yes
.endif

# The OpenGL-only Qt Quick API, when qt6-qtbase has OpenGL (as on Darwin).
PLIST_VARS+=	opengl
.if ${PKG_BUILD_OPTIONS.qt6-qtbase:Mopengl} || ${OPSYS} == "Darwin"
PLIST.opengl=	yes
.endif

.include "../../mk/bsd.pkg.mk"
