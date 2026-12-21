# $NetBSD: options.mk,v 1.5 2023/09/30 08:05:48 adam Exp $

PKG_OPTIONS_VAR=	PKG_OPTIONS.qt6-qtbase
PKG_SUPPORTED_OPTIONS+=	dbus gtk3 libproxy
PKG_SUGGESTED_OPTIONS+=	dbus

.include "../../mk/bsd.fast.prefs.mk"

.if ${OPSYS} != "Darwin"
PKG_SUPPORTED_OPTIONS+=	cups opengl x11
# Minix (Ixolo) has neither X11 nor Mesa: Qt runs on Wayland and draws
# into shared memory.  It has no printing system either.
.  if ${OPSYS} != "Minix"
PKG_SUGGESTED_OPTIONS+=	cups opengl x11
.  endif
.endif

# libproxy needs gobject-introspection, vala and gi-docgen (hence Rust).
# Qt falls back to the environment's proxy settings without it.
.if ${OPSYS} != "Minix"
PKG_SUGGESTED_OPTIONS+=	libproxy
.endif

.include "../../mk/bsd.options.mk"

PLIST_VARS+=		cross cups dbus gtk3 kms native opengl xcb

# KMS support needs libdrm, which Minix (Ixolo) does not have.
.if ${OPSYS} != "Minix"
PLIST.kms=		yes
.endif
.if ${USE_CROSS_COMPILE:Uno:tl} == "yes"
PLIST.cross=		yes
.else
# The Android deployment tools are only built for the build machine.
PLIST.native=		yes
.endif

.if !empty(PKG_OPTIONS:Mlibproxy)
.  include "../../www/libproxy/buildlink3.mk"
CONFIGURE_ARGS+=	-libproxy
.else
CONFIGURE_ARGS+=	-no-libproxy
.endif

.if !empty(PKG_OPTIONS:Mcups)
.  include "../../print/libcups/buildlink3.mk"
CONFIGURE_ARGS+=	-cups
PLIST.cups=		yes
.else
CONFIGURE_ARGS+=	-no-cups
.endif

.if !empty(PKG_OPTIONS:Mdbus)
# Use lib/dbus-1.0/include/dbus/dbus-arch-deps.h from sysutils/dbus
USE_DBUS-ARCH-DEPS_H=	yes
.include "../../sysutils/dbus/buildlink3.mk"
CONFIGURE_ARGS+=	-dbus-linked
PLIST.dbus=		yes
PKGCONFIG_OVERRIDE+=	lib/pkgconfig/Qt6DBus.pc
.else
CONFIGURE_ARGS+=	-no-dbus
.endif

# The xcb platform plugin (X11).  Without it Qt uses Wayland, or on macOS
# Cocoa.
.if !empty(PKG_OPTIONS:Mx11)
PLIST.xcb=		yes
BUILDLINK_API_DEPENDS.libxcb+=	libxcb>=1.11
.include "../../x11/libxcb/buildlink3.mk"
.include "../../x11/xcb-util/buildlink3.mk"
.include "../../x11/xcb-util-cursor/buildlink3.mk"
.include "../../x11/xcb-util-image/buildlink3.mk"
.include "../../x11/xcb-util-keysyms/buildlink3.mk"
.include "../../x11/xcb-util-renderutil/buildlink3.mk"
.include "../../x11/xcb-util-wm/buildlink3.mk"
.include "../../x11/libSM/buildlink3.mk"
.include "../../x11/libX11/buildlink3.mk"
.include "../../x11/libXext/buildlink3.mk"
.include "../../x11/libXcursor/buildlink3.mk"
.include "../../x11/libXft/buildlink3.mk"
.include "../../x11/libXi/buildlink3.mk"
.include "../../x11/libXmu/buildlink3.mk"
.include "../../x11/libXrandr/buildlink3.mk"
.include "../../x11/libXrender/buildlink3.mk"
.elif ${OPSYS} != "Darwin"
CONFIGURE_ARGS+=	-no-xcb -no-xcb-xlib
CMAKE_CONFIGURE_ARGS+=	-DFEATURE_xlib=OFF
.endif

# OpenGL, EGL and Vulkan: GPU rendering.  Without them Qt draws in
# software.  (vulkan-headers also brings in X11.)
.if !empty(PKG_OPTIONS:Mopengl)
PLIST.opengl=		yes
.include "../../graphics/glu/buildlink3.mk"
.include "../../graphics/vulkan-headers/buildlink3.mk"
.elif ${OPSYS} != "Darwin"
CONFIGURE_ARGS+=	-no-opengl -no-egl -no-vulkan
.else
PLIST.opengl=		yes
.endif

.if !empty(PKG_OPTIONS:Mgtk3)
.  include "../../x11/gtk3/buildlink3.mk"
CONFIGURE_ARGS+=	-gtk
PLIST.gtk3=		yes
.else
CONFIGURE_ARGS+=	-no-gtk
.endif
