# $NetBSD: buildlink3.mk,v 1.5 2022/08/11 05:08:14 gutteridge Exp $

BUILDLINK_TREE+=	wayland

.if !defined(WAYLAND_BUILDLINK3_MK)
WAYLAND_BUILDLINK3_MK:=

BUILDLINK_API_DEPENDS.wayland+=	wayland>=1.21.0
BUILDLINK_PKGSRCDIR.wayland?=	../../devel/wayland

.include "../../mk/bsd.fast.prefs.mk"
# Minix: the base system's libwayland (see builtin.mk), which brings its
# own poll-based event loop and libffi.
.if ${OPSYS} != "Linux" && ${OPSYS} != "Minix"
.  include "../../devel/libepoll-shim/buildlink3.mk"
.endif
.if ${OPSYS} != "Minix"
.  include "../../devel/libffi/buildlink3.mk"
.endif
.endif	# WAYLAND_BUILDLINK3_MK

BUILDLINK_TREE+=	-wayland
