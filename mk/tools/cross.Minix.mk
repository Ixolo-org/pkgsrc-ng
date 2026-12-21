# $NetBSD$
#
# Cross-compiler toolchain for MINIX 3 / Ixolo.  Requires TOOLDIR to
# match build.sh for an Ixolo/MINIX build.

# The tool directory's install(1) strips ("install -s") with the strip it
# was built to use, which need not exist any more (with an external
# toolchain it names that toolchain's directory).  Run it through a wrapper
# that hands it the tool directory's own strip in STRIP, which install(1)
# prefers.  The name still ends in "install", which libtool relies on.
TOOLS_CREATE+=			${MACHINE_GNU_PLATFORM}-install
TOOLS_SCRIPT.${MACHINE_GNU_PLATFORM}-install?=	\
	STRIP=${TOOLDIR:Q}/bin/${MACHINE_GNU_PLATFORM}-strip; export STRIP; \
	exec ${TOOLDIR:Q}/bin/${MACHINE_GNU_PLATFORM}-install "$$@"
TOOLS_PLATFORM.install?=	${TOOLS_DIR}/bin/${MACHINE_GNU_PLATFORM}-install
.if exists(${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-readelf)
TOOLS_PLATFORM.readelf?=	${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-readelf
.elif exists(/usr/bin/readelf)
TOOLS_PLATFORM.readelf?=	/usr/bin/readelf
.elif exists(/usr/bin/llvm-readelf)
TOOLS_PLATFORM.readelf?=	/usr/bin/llvm-readelf
.endif
TOOLS_PLATFORM.strip?=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-strip

.for _t_ in ar ld nm objcopy ranlib readelf strip
TOOLS_PATH.${MACHINE_GNU_PLATFORM}-${_t_}?=	\
	${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-${_t_}
TOOLS_CREATE+=	${MACHINE_GNU_PLATFORM}-${_t_}
.endfor

TOOLS_PATH.ar?=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ar
TOOLS_CREATE+=			ar
TOOLS_PATH.ranlib?=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ranlib
TOOLS_CREATE+=			ranlib
TOOLS_SCRIPT.ranlib?=	\
	_ranlib_n=$$#; _ranlib_i=0; while [ "$$_ranlib_i" -lt "$$_ranlib_n" ]; do _ranlib_a=$$1; shift; [ "$$_ranlib_a" = "-t" ] || set -- "$$@" "$$_ranlib_a"; _ranlib_i=$$((_ranlib_i + 1)); done; exec ${TOOLS_PATH.ranlib:Q} "$$@"
TOOLS_SCRIPT.${MACHINE_GNU_PLATFORM}-ranlib?=	${TOOLS_SCRIPT.ranlib}
TOOLS_PATH.readelf?=		${TOOLS_PLATFORM.readelf}
TOOLS_CREATE+=			readelf

.if !empty(PKGSRC_COMPILER:Mclang)
CC=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-clang
CXX=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-clang++
.else
CC=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-gcc
CXX=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-g++
.endif
.if exists(${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ld.lld)
LD=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ld.lld
.else
LD=		${TOOLDIR}/bin/${MACHINE_GNU_PLATFORM}-ld
.endif

NATIVE_CC?=	/usr/bin/cc
NATIVE_CXX?=	/usr/bin/c++

# Target-base runtime tools present inside Ixolo's base DESTDIR
CROSS_TARGET_TOOLS_PLATFORM.install-info?=	/usr/bin/install-info
CROSS_TARGET_TOOLS_PLATFORM.sh?=		/bin/sh

# Target pkgsrc runtime tools (provided via DEPENDS under LOCALBASE)
CROSS_TARGET_TOOLS_PKGSRC.gm4?=		${LOCALBASE}/bin/gm4
CROSS_TARGET_TOOLS_PKGSRC.xz?=		${LOCALBASE}/bin/xz
CROSS_TARGET_TOOLS_PKGSRC.bash?=	${LOCALBASE}/bin/bash
CROSS_TARGET_TOOLS_PKGSRC.perl?=	${LOCALBASE}/bin/perl
