# $NetBSD$
#
# The base system's libwayland.  Only Minix (Ixolo) has one: its compositor
# is part of the base system.  The base system installs the libraries and
# headers but no pkg-config files and no wayland-scanner, so this file
# writes the pkg-config files into the buildlink directory, and a
# cross-build takes wayland-scanner (and the protocol description,
# wayland.xml) from a native devel/wayland, as devel/wayland itself does.

BUILTIN_PKG:=	wayland

BUILTIN_FIND_HEADERS_VAR:=	H_WAYLAND
BUILTIN_FIND_HEADERS.H_WAYLAND=	wayland-version.h

.include "../../mk/buildlink3/bsd.builtin.mk"

###
### Determine if there is a built-in implementation of the package and
### set IS_BUILTIN.<pkg> appropriately ("yes" or "no").
###
.if !defined(IS_BUILTIN.wayland)
.  if empty(H_WAYLAND:M__nonexistent__)
IS_BUILTIN.wayland=	yes
.  else
IS_BUILTIN.wayland=	no
.  endif
.endif
MAKEVARS+=		IS_BUILTIN.wayland

###
### If there is a built-in implementation, then set BUILTIN_PKG.<pkg> to
### a package name to represent the built-in package.
###
.if !defined(BUILTIN_PKG.wayland) && \
    ${IS_BUILTIN.wayland:tl} == yes && \
    empty(H_WAYLAND:M__nonexistent__)
BUILTIN_VERSION.wayland!=						\
	${AWK} -F'"' '/\#define[ 	]*WAYLAND_VERSION[ 	]/ { print $$2 }' \
		${_CROSS_DESTDIR:U:Q}${H_WAYLAND:Q}
BUILTIN_PKG.wayland=	wayland-${BUILTIN_VERSION.wayland}
.endif
MAKEVARS+=		BUILTIN_PKG.wayland

###
### Determine whether we should use the built-in implementation if it
### exists, and set USE_BUILTIN.<pkg> appropriate ("yes" or "no").
###
.if !defined(USE_BUILTIN.wayland)
.  if ${PREFER.wayland} == "pkgsrc"
USE_BUILTIN.wayland=	no
.  else
USE_BUILTIN.wayland=	${IS_BUILTIN.wayland}
.    if defined(BUILTIN_PKG.wayland) && \
        ${IS_BUILTIN.wayland:tl} == yes
USE_BUILTIN.wayland=	yes
.      for _dep_ in ${BUILDLINK_API_DEPENDS.wayland}
.        if ${USE_BUILTIN.wayland:tl} == yes
USE_BUILTIN.wayland!=							\
	if ${PKG_ADMIN} pmatch ${_dep_:Q} ${BUILTIN_PKG.wayland}; then	\
		${ECHO} yes;						\
	else								\
		${ECHO} no;						\
	fi
.        endif
.      endfor
.    endif
.  endif  # PREFER.wayland
.endif
MAKEVARS+=		USE_BUILTIN.wayland

###
### The section below only applies if we are not including this file
### solely to determine whether a built-in implementation exists.
###
CHECK_BUILTIN.wayland?=	no
.if ${CHECK_BUILTIN.wayland:tl} == no && ${USE_BUILTIN.wayland:tl} == yes

BUILDLINK_PREFIX.wayland=	/usr

# wayland-scanner runs on the build machine.  Its pkg-config file gives the
# scanner's own version, which is newer than the base library's and decides
# what some packages generate (wayland-protocols' *-enum.h needs 1.22.90).
.  if ${USE_CROSS_COMPILE:tl} == "yes"
TOOL_DEPENDS+=		wayland>=1.21.0:../../devel/wayland
_WAYLAND_SCANNER_PREFIX=	${TOOLBASE}
.  else
_WAYLAND_SCANNER_PREFIX=	${LOCALBASE}
.  endif

.  if !empty(USE_TOOLS:C/:[A-z]*//:Mpkg-config)
pre-configure: override-wayland-pkgconfig

_WAYLAND_PKGCFG=	${BUILDLINK_DIR}/lib/pkgconfig

.PHONY: override-wayland-pkgconfig
override-wayland-pkgconfig:
	@${STEP_MSG} "Generating pkg-config files for builtin wayland package."
	${RUN} ${MKDIR} ${_WAYLAND_PKGCFG};				\
	for lib in client server cursor; do				\
		case $$lib in						\
		client)	name="Wayland Client";				\
			desc="Client side implementation of the Wayland protocol";; \
		server)	name="Wayland Server";				\
			desc="Server side implementation of the Wayland protocol";; \
		cursor)	name="Wayland Cursor";				\
			desc="Wayland cursor helper library";;		\
		esac;							\
		{							\
		${ECHO} "prefix=${BUILDLINK_PREFIX.wayland}";		\
		${ECHO} "exec_prefix=\$${prefix}";			\
		${ECHO} "libdir=\$${exec_prefix}/lib";			\
		${ECHO} "includedir=\$${prefix}/include";		\
		${ECHO} "";						\
		${ECHO} "Name: $$name";					\
		${ECHO} "Description: $$desc";				\
		${ECHO} "Version: ${BUILTIN_VERSION.wayland}";		\
		${ECHO} "Libs: -L\$${libdir} -lwayland-$$lib";		\
		${ECHO} "Cflags: -I\$${includedir}";			\
		} > ${_WAYLAND_PKGCFG}/wayland-$$lib.pc;		\
	done;								\
	scanner_version=`${_WAYLAND_SCANNER_PREFIX}/bin/wayland-scanner	\
	    --version 2>&1 | ${SED} -n 's/^wayland-scanner //p'`;	\
	: $${scanner_version:=${BUILTIN_VERSION.wayland}};		\
	{								\
	${ECHO} "prefix=${_WAYLAND_SCANNER_PREFIX}";			\
	${ECHO} "datarootdir=\$${prefix}/share";			\
	${ECHO} "pkgdatadir=\$${datarootdir}/wayland";			\
	${ECHO} "bindir=\$${prefix}/bin";				\
	${ECHO} "wayland_scanner=\$${bindir}/wayland-scanner";		\
	${ECHO} "";							\
	${ECHO} "Name: Wayland Scanner";				\
	${ECHO} "Description: Wayland scanner";				\
	${ECHO} "Version: $$scanner_version";				\
	} > ${_WAYLAND_PKGCFG}/wayland-scanner.pc
.  endif

.endif	# CHECK_BUILTIN.wayland
