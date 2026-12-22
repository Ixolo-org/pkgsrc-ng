# $NetBSD$
#
# The OpenPGP keyring that Ixolo's binary packages are verified with.
# Bump the version whenever files/ixolo-packages.gpg changes (a subkey
# extended or added): see DESCR and docs/package-signing.md in the base.

DISTNAME=	ixolo-keyring-20261222
CATEGORIES=	security
DISTFILES=	# none

MAINTAINER=	packages@ixolo.org
HOMEPAGE=	https://github.com/Ixolo-org/pkgsrc-ng
COMMENT=	OpenPGP keyring for verifying Ixolo binary packages
LICENSE=	public-domain

ONLY_FOR_PLATFORM=	Minix-*-*

NO_CONFIGURE=	yes
NO_BUILD=	yes
NO_CHECKSUM=	yes
WRKSRC=		${WRKDIR}

USE_TOOLS+=	cmp:run sed:run

KEYRINGDIR=	${PREFIX}/share/ixolo-keyring
# The file the base pkg_install reads (SYSCONFDIR of the base build) and
# the keyring the base ships; the base PR owns both.
PKG_INSTALL_CONF=	/usr/pkg/etc/pkg_install.conf
BASE_KEYRING=		/etc/pkg/ixolo-packages.gpg

SUBST_CLASSES+=		paths
SUBST_STAGE.paths=	post-extract
SUBST_FILES.paths=	ixolo-keyring
SUBST_VARS.paths=	PKG_INSTALL_CONF BASE_KEYRING KEYRINGDIR
SUBST_SED.paths+=	-e 's,@SED@,${TOOLS_PATH.sed},g'

INSTALLATION_DIRS=	sbin share/ixolo-keyring

do-extract:
	${CP} ${FILESDIR}/ixolo-keyring.sh ${WRKSRC}/ixolo-keyring

do-install:
	${INSTALL_SCRIPT} ${WRKSRC}/ixolo-keyring ${DESTDIR}${PREFIX}/sbin/ixolo-keyring
	${INSTALL_DATA} ${FILESDIR}/ixolo-packages.gpg \
	    ${DESTDIR}${KEYRINGDIR}/ixolo-packages.gpg

.include "../../mk/bsd.pkg.mk"
