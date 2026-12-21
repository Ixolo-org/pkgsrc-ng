# $NetBSD$

PKG_OPTIONS_VAR=	PKG_OPTIONS.libxkbcommon
PKG_SUPPORTED_OPTIONS=	x11
# Minix (Ixolo) has no X11: libxkbcommon there serves Wayland clients only.
.if ${OPSYS} != "Minix"
PKG_SUGGESTED_OPTIONS=	x11
.endif

.include "../../mk/bsd.options.mk"

PLIST_VARS+=		interactive x11

# xkbcli-interactive needs an X11, Wayland or Linux evdev back end.
.if !empty(PKG_OPTIONS:Mx11) || ${OPSYS} == "Linux"
PLIST.interactive=	yes
.endif

.if !empty(PKG_OPTIONS:Mx11)
MESON_ARGS+=		-Denable-x11=true
PKGCONFIG_OVERRIDE+=	output/meson-private/xkbcommon-x11.pc
PLIST.x11=		yes
BUILDLINK_API_DEPENDS.libxcb+=	libxcb>=1.10
.  include "../../x11/libxcb/buildlink3.mk"
.else
MESON_ARGS+=		-Denable-x11=false
.endif
