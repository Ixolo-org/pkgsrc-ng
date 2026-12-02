# $NetBSD$
#
# Cross-compiler toolchain for MINIX 3 / Ixolo.  Requires TOOLDIR to
# match build.sh for an Ixolo/MINIX build.

TOOLS_PLATFORM.install?=	${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-install
TOOLS_PLATFORM.readelf?=	${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-readelf
TOOLS_PLATFORM.strip?=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-strip

.for _t_ in ar as ld nm objcopy objdump ranlib readelf strip
TOOLS_PATH.${MACHINE_GNU_PLATFORM}-${_t_}?=	\
	${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-${_t_}
TOOLS_CREATE+=	${MACHINE_GNU_PLATFORM}-${_t_}
.endfor

TOOLS_PATH.ar?=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ar
TOOLS_CREATE+=			ar
TOOLS_PATH.ranlib?=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ranlib
TOOLS_CREATE+=			ranlib
TOOLS_PATH.readelf?=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-readelf
TOOLS_CREATE+=			readelf

.if !empty(PKGSRC_COMPILER:Mclang)
CC=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-clang
CXX=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-clang++
.else
CC=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-gcc
CXX=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-g++
.endif
LD=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ld

NATIVE_CC?=	/usr/bin/cc
NATIVE_CXX?=	/usr/bin/c++

# Target-base runtime tools present inside Ixolo's base DESTDIR
CROSS_TARGET_TOOLS_PLATFORM.install-info?=	/usr/bin/install-info
CROSS_TARGET_TOOLS_PLATFORM.sh?=		/bin/sh

# Target pkgsrc runtime tools (provided via DEPENDS under LOCALBASE)
CROSS_TARGET_TOOLS_PKGSRC.gm4?=		${LOCALBASE}/bin/gm4
CROSS_TARGET_TOOLS_PKGSRC.xz?=		${LOCALBASE}/bin/xz
