#!/bin/sh
# Unified Ixolo / MINIX 3 pkgsrc build & pbulk driver (pkgsrc-2026Q3).
#
# Modes:
#   native  Chrooted pbulk build inside Ixolo / MINIX 3 (original pbulk-ng flow)
#   cross   Cross-compile packages from a Linux/NetBSD host using build.sh
#           TOOLDIR + DESTDIR (USE_CROSS_COMPILE?=yes, CROSS_OPSYS=Minix)
#   index   Generate pkg_summary.{bz2,gz} index for an existing All/ repo
#
# By default (--mode auto), selects "native" on Minix/Ixolo and "cross" on
# other hosts.

set -eu

YES="yes"
NO="no"

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)

: "${BUILD_MODE:=auto}"
: "${DRY_RUN:=${NO}}"

if [ "$(uname -s)" = "Minix" ]; then
	: "${ARCH:=$(uname -m)}"
	: "${OS_VERSION:=$(uname -r)}"
	: "${TARGET_ARCH:=$(uname -p)}"
else
	: "${ARCH:=amd64}"
	: "${OS_VERSION:=3.4.0}"
	: "${TARGET_ARCH:=}"
fi

: "${PKGSRCDIR:=${REPO_ROOT}}"
# The Ixolo ABI version: the packages' directory and the name of their
# release (packages-<abi>-<arch>).  Keep in step with IXOLO_ABI in
# mk.conf.minix and DISTRO_PKG_ABI in the base system.
: "${IXOLO_ABI:=ixolo-0.1}"
: "${DISTFILESDIR:=${PKGSRCDIR}/distfiles}"
: "${PACKAGES:=}"
: "${LIMITED_LIST:=${SCRIPT_DIR}/limited_list.minimal}"
: "${PKGS_TO_BUILD:=}"

# Native pbulk chroot defaults
: "${TOPDIR:=/usr/bbuild}"
: "${SAVEDIR:=${TOPDIR}/save}"
: "${OBJDIR:=}"
: "${MINIXSRCDIR:=/usr/src}"
: "${ROOT_MINIX:=${TOPDIR}/chroot-minix}"
: "${ROOT_BOOTSTRAP:=${TOPDIR}/chroot-bootstrap}"
: "${ROOT_PBULK:=${TOPDIR}/chroot-pbulk}"
: "${PKGSRC_COPY:=${YES}}"
: "${PKGSRC_REMOTE:=origin}"
: "${PKGSRC_URL:=https://github.com/Ixolo-org/pkgsrc-ng.git}"
: "${PKGSRC_BRANCH:=ixolo}"
: "${PKGSRC_PREFIX:=/usr/pkgsrc}"
: "${PKGSRC_GIT:=${ROOT_BOOTSTRAP}${PKGSRC_PREFIX}/.git}"
: "${BOOTSTRAP_PREFIX:=/usr/pbulk}"
: "${BUILD_ROOT_BOOTSTRAP:=${NO}}"
: "${BUILD_ROOT_MINIX:=${NO}}"
: "${BUILD_ROOT_PBULK:=${NO}}"
: "${SAVE_PACKAGES:=${YES}}"
: "${SAVE_DISTFILES:=${YES}}"
: "${SAVE_LOGS:=${YES}}"

# Cross-compile defaults
: "${CROSS_TOPDIR:=${PKGSRCDIR}/work.cross}"
: "${HOST_PREFIX:=${CROSS_TOPDIR}/host-pkg}"
: "${HOST_WRKDIR:=${CROSS_TOPDIR}/host-bootstrap}"
: "${HOST_DISTDIR:=${DISTFILESDIR}}"
: "${CROSS_WRKOBJDIR:=}"
: "${TOOLDIR:=}"
: "${CROSS_DESTDIR:=}"
: "${REFRESH_DESTDIR:=${NO}}"
: "${PKG_INFO:=}"

usage() {
	cat <<EOF
Usage: $0 [options]

Modes:
  --mode <auto|native|cross|index>  Build mode (default: ${BUILD_MODE})

Common options:
  --arch <arch>             Target MACHINE (default: ${ARCH})
  --target-arch <arch>      Target MACHINE_ARCH (default: derived from --arch)
  --os-version <ver>        Target OS_VERSION (default: ${OS_VERSION})
  --abi <name>              Ixolo ABI version (default: ${IXOLO_ABI})
  --packages <dir>          Output PACKAGES dir (default: <repo>/packages/<abi>/<target-arch>)
  --tier <minimal|devtools|desktop>
                            Select a tiered package list (sets --list)
  --list <file>             Limited list file (default: ${LIMITED_LIST}; "all" for none)
  --pkg <cat/pkg>           Build a specific package (repeatable; cross mode)
  --dry-run                 Print commands without executing them
  -h, --help                Show this help

Cross-compile options (--mode cross):
  --tooldir <dir>           Ixolo TOOLDIR (auto-detected from ../obj.<arch>/tooldir.*)
  --destdir <dir>           Ixolo DESTDIR (auto-detected from ../obj.<arch>/destdir.<arch>)
  --refresh-destdir         Re-stage isolated work.cross/destdir.<arch> copy from --destdir
  --host-prefix <dir>       Host pkgsrc bootstrap prefix (default: ${HOST_PREFIX})

Index options (--mode index):
  --pkg-info <path>         Path to pkg_info binary
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
	--mode)
		BUILD_MODE="$2"
		shift 2
		;;
	--arch)
		ARCH="$2"
		shift 2
		;;
	--target-arch)
		TARGET_ARCH="$2"
		shift 2
		;;
	--os-version)
		OS_VERSION="$2"
		shift 2
		;;
	--abi)
		IXOLO_ABI="$2"
		shift 2
		;;
	--tooldir)
		TOOLDIR="$2"
		shift 2
		;;
	--destdir)
		CROSS_DESTDIR="$2"
		shift 2
		;;
	--refresh-destdir)
		REFRESH_DESTDIR="${YES}"
		shift
		;;
	--packages)
		PACKAGES="$2"
		shift 2
		;;
	--host-prefix)
		HOST_PREFIX="$2"
		shift 2
		;;
	--tier)
		case "$2" in
		minimal|devtools|desktop)
			LIMITED_LIST="${SCRIPT_DIR}/limited_list.$2"
			;;
		*)
			echo "Unknown --tier: $2 (expected minimal, devtools, or desktop)" >&2
			exit 2
			;;
		esac
		shift 2
		;;
	--list)
		LIMITED_LIST="$2"
		shift 2
		;;
	--pkg)
		PKGS_TO_BUILD="${PKGS_TO_BUILD} $2"
		shift 2
		;;
	--pkg-info)
		PKG_INFO="$2"
		shift 2
		;;
	--dry-run)
		DRY_RUN="${YES}"
		shift
		;;
	-h|--help)
		usage
		exit 0
		;;
	*)
		echo "Unknown option: $1" >&2
		usage >&2
		exit 2
		;;
	esac
done

if [ -z "${TARGET_ARCH}" ]; then
	case "${ARCH}" in
	amd64) TARGET_ARCH="x86_64" ;;
	*)     TARGET_ARCH="${ARCH}" ;;
	esac
fi

case "${TARGET_ARCH}" in
x86_64|amd64)
	TARGET_ARCH="x86_64"
	TARGET_VENDOR="elf64"
	TARGET_TRIPLET="x86_64-elf64-minix"
	;;
i386|i586|i686)
	TARGET_VENDOR="elf32"
	TARGET_TRIPLET="i486-elf32-minix"
	;;
*)
	TARGET_VENDOR="elf32"
	TARGET_TRIPLET="${TARGET_ARCH}-elf32-minix"
	;;
esac

: "${PACKAGES:=${PKGSRCDIR}/packages/${IXOLO_ABI}/${TARGET_ARCH}}"
: "${OBJDIR:=${TOPDIR}/obj.${ARCH}}"
: "${CROSS_WRKOBJDIR:=${CROSS_TOPDIR}/work.${TARGET_ARCH}}"

if [ "${BUILD_MODE}" = "auto" ]; then
	if [ "$(uname -s)" = "Minix" ]; then
		BUILD_MODE="native"
	else
		BUILD_MODE="cross"
	fi
fi

run_cmd() {
	if [ "${DRY_RUN}" = "${YES}" ]; then
		echo "##: $*"
	else
		"$@"
	fi
}

sync_dir() {
	src="$1"
	dst="$2"
	run_cmd mkdir -p "${dst}"
	if command -v synctree >/dev/null 2>&1; then
		if [ "${DRY_RUN}" = "${YES}" ]; then
			echo "##: synctree -uf ${src} ${dst}"
		else
			synctree -uf "${src}" "${dst}" >/dev/null
		fi
	elif command -v rsync >/dev/null 2>&1; then
		run_cmd rsync -a "${src}/" "${dst}/"
	else
		run_cmd cp -a "${src}/." "${dst}/"
	fi
}

generate_pkg_index() {
	all_dir="${PACKAGES}/All"
	pkg_info_bin="${PKG_INFO}"

	if [ -z "${pkg_info_bin}" ]; then
		if [ -x "${HOST_PREFIX}/sbin/pkg_info" ]; then
			pkg_info_bin="${HOST_PREFIX}/sbin/pkg_info"
		elif [ -x "${BOOTSTRAP_PREFIX}/sbin/pkg_info" ]; then
			pkg_info_bin="${BOOTSTRAP_PREFIX}/sbin/pkg_info"
		elif command -v pkg_info >/dev/null 2>&1; then
			pkg_info_bin=$(command -v pkg_info)
		fi
	fi

	if [ "${DRY_RUN}" = "${YES}" ]; then
		echo "##: ${pkg_info_bin:-pkg_info} -X ${all_dir}/*.tgz > ${all_dir}/pkg_summary"
		echo "##: bzip2 -kf ${all_dir}/pkg_summary && gzip -9 -kf ${all_dir}/pkg_summary"
		return 0
	fi

	if [ ! -d "${all_dir}" ]; then
		echo "Package directory ${all_dir} does not exist." >&2
		return 1
	fi
	if [ -z "${pkg_info_bin}" ] || [ ! -x "${pkg_info_bin}" ]; then
		echo "pkg_info not found; cannot generate pkg_summary in ${all_dir}." >&2
		return 1
	fi

	has_tgz="${NO}"
	for pkgfile in "${all_dir}"/*.tgz; do
		if [ -e "${pkgfile}" ]; then
			has_tgz="${YES}"
			break
		fi
	done
	if [ "${has_tgz}" = "${NO}" ]; then
		echo "No .tgz packages found in ${all_dir}; skipping index generation."
		return 0
	fi

	echo ":-> Generating pkg_summary index in ${all_dir}"
	"${pkg_info_bin}" -X "${all_dir}"/*.tgz > "${all_dir}/pkg_summary"
	bzip2 -kf "${all_dir}/pkg_summary"
	gzip -9 -kf "${all_dir}/pkg_summary"
}

#============================================================================
# Native chrooted pbulk build (runs on Ixolo / MINIX 3)
#============================================================================
build_minix() {
	if [ ! -d "${MINIXSRCDIR}" ] && [ "${DRY_RUN}" != "${YES}" ]; then
		echo "Please install the Ixolo/MINIX sources in ${MINIXSRCDIR}." >&2
		exit 1
	fi

	echo ":-> Building Ixolo chroot in ${ROOT_MINIX} (ARCH=${ARCH})"
	if [ "${DRY_RUN}" = "${YES}" ]; then
		echo "##: (cd ${MINIXSRCDIR} && HOST_CC=clang HOST_CXX=clang++ ./build.sh -m ${ARCH} -O ${OBJDIR} -T ${TOOLDIR:-${TOPDIR}/tooldir.${ARCH}} -D ${ROOT_MINIX} -V SLOPPY_FLIST=yes -V MKUPDATE=yes -V MKLLVM=yes -V MKLIBCXX=yes -V MKGCCCMDS=no -V MKLIBSTDCXX=no -V MKKYUA=no -V MKATF=no distribution)"
		return 0
	fi

	(
		exec 2>&1
		set -e
		cd "${MINIXSRCDIR}"
		HOST_CC=clang HOST_CXX=clang++ ./build.sh \
			-m "${ARCH}" \
			-O "${OBJDIR}" \
			-T "${TOOLDIR:-${TOPDIR}/tooldir.${ARCH}}" \
			-D "${ROOT_MINIX}" \
			-V SLOPPY_FLIST=yes \
			-V MKUPDATE=yes \
			-V MKLLVM=yes \
			-V MKLIBCXX=yes \
			-V MKGCCCMDS=no \
			-V MKLIBSTDCXX=no \
			-V MKKYUA=no \
			-V MKATF=no \
			distribution

		for f in hosts resolv.conf; do
			[ -f "/etc/${f}" ] && cp "/etc/${f}" "${ROOT_MINIX}/etc/${f}"
		done
	) | tee "${TOPDIR}/1-build_minix.log"
}

build_bootstrap() {
	echo ":-> Building bootstrapped chroot (${ROOT_BOOTSTRAP})"
	if [ "${PKGSRC_COPY}" = "${YES}" ]; then
		sync_dir "${PKGSRCDIR}" "${ROOT_BOOTSTRAP}${PKGSRC_PREFIX}"
	else
		sync_dir "${PKGSRCDIR}/.git" "${PKGSRC_GIT}"
		run_cmd git --git-dir "${PKGSRC_GIT}" remote set-url "${PKGSRC_REMOTE}" "${PKGSRC_URL}"
		run_cmd git --git-dir "${PKGSRC_GIT}" fetch "${PKGSRC_REMOTE}"
		run_cmd git --git-dir "${PKGSRC_GIT}" checkout -f "${PKGSRC_REMOTE}/${PKGSRC_BRANCH}"
	fi

	if [ -d "${DISTFILESDIR}" ]; then
		sync_dir "${DISTFILESDIR}" "${ROOT_BOOTSTRAP}${PKGSRC_PREFIX}/distfiles"
	fi

	run_cmd rm -rf "${ROOT_BOOTSTRAP}${PKGSRC_PREFIX}/packages/${IXOLO_ABI}"
	run_cmd mkdir -p "${ROOT_BOOTSTRAP}${PKGSRC_PREFIX}/packages/${IXOLO_ABI}/${TARGET_ARCH}/All"

	if [ "${LIMITED_LIST}" = "all" ]; then
		pbulk_limited=""
	else
		pbulk_limited="/usr/pkgsrc/minix/$(basename "${LIMITED_LIST}")"
	fi

	if [ "${DRY_RUN}" = "${YES}" ]; then
		echo "##: chroot ${ROOT_BOOTSTRAP} bootstrap pbulk into ${BOOTSTRAP_PREFIX} (arch=${TARGET_ARCH}, os=${OS_VERSION}, limited_list=${pbulk_limited:-none})"
		echo "##: chroot ${ROOT_BOOTSTRAP} build binary kit ${BOOTSTRAP_PREFIX}/bootstrap.tar.gz"
		return 0
	fi

	CHROOT_PATH="${BOOTSTRAP_PREFIX}/bin:${BOOTSTRAP_PREFIX}/sbin:/usr/pkg/bin:/usr/pkg/sbin:/usr/bin:/usr/sbin:/bin:/sbin"
	LD_CHROOT_PATH="/usr/pkg/lib:/usr/lib:/lib"

	(
		exec 2>&1
		set -e
		chroot "${ROOT_BOOTSTRAP}" /bin/sh -c "
			set -e
			export PATH=${CHROOT_PATH}
			export LD_LIBRARY_PATH=${LD_CHROOT_PATH}
			cd ${PKGSRC_PREFIX}

			sed \
				-e '/.*BSD_PKG_MK/d' \
				-e 's@VARBASE?=.*@VARBASE=	${BOOTSTRAP_PREFIX}/var@' \
				-e 's@PKG_DBDIR?=.*@PKG_DBDIR=	${BOOTSTRAP_PREFIX}/pkgdb@' \
				-e 's@WRKOBJDIR?=.*@WRKOBJDIR=	${BOOTSTRAP_PREFIX}/work@' \
				./minix/mk.conf.minix \
				> ./minix/mk.conf.minix.pbulk.frag

			./bootstrap/bootstrap \
				--prefix=${BOOTSTRAP_PREFIX} \
				--varbase=${BOOTSTRAP_PREFIX}/var \
				--pkgdbdir=${BOOTSTRAP_PREFIX}/pkgdb \
				--workdir=${BOOTSTRAP_PREFIX}/work \
				--mk-fragment=./minix/mk.conf.minix.pbulk.frag

			if [ '${TARGET_ARCH}' != 'x86_64' ] && [ '${TARGET_ARCH}' != 'amd64' ]; then
				${BOOTSTRAP_PREFIX}/bin/bmake -C ./devel/pth package-install
			fi
			${BOOTSTRAP_PREFIX}/bin/bmake -C ./pkgtools/pbulk package-install

			sed \
				-e 's|OP_SYS_VER|${OS_VERSION}|g' \
				-e 's|IXOLO_ABI|${IXOLO_ABI}|g' \
				-e 's|OP_SYS_ARCH|${TARGET_ARCH}|g' \
				-e 's|PBULK_LIMITED_LIST|${pbulk_limited}|g' \
				./minix/pbulk.conf > ${BOOTSTRAP_PREFIX}/etc/pbulk.conf

			./bootstrap/cleanup

			sed -e '/.*BSD_PKG_MK/d' \
				./minix/mk.conf.minix \
				> ./minix/mk.conf.minix.frag

			./bootstrap/bootstrap \
				--varbase=/usr/pkg/var \
				--pkgdbdir=/usr/pkg/pkgdb \
				--mk-fragment=./minix/mk.conf.minix.frag \
				--workdir=${PKGSRC_PREFIX}/work \
				--gzip-binary-kit=${BOOTSTRAP_PREFIX}/bootstrap.tar.gz

			rm -rf ./packages/${IXOLO_ABI}
			mkdir -p ./packages/${IXOLO_ABI}/${TARGET_ARCH}/All

			tar -C /tmp -xzf ${BOOTSTRAP_PREFIX}/bootstrap.tar.gz
			cp ./minix/mk.conf.minix /tmp/usr/pkg/etc/mk.conf
			tar -C /tmp -hzcf ${BOOTSTRAP_PREFIX}/bootstrap.tar.gz usr
			rm -rf /tmp/usr
		"
	) | tee "${TOPDIR}/2-build_bootstrap.log"
}

run_native_pbulk() {
	[ ! -d "${ROOT_MINIX}" ] && BUILD_ROOT_MINIX=${YES}
	[ ! -d "${ROOT_BOOTSTRAP}" ] && BUILD_ROOT_BOOTSTRAP=${YES}
	[ ! -d "${ROOT_PBULK}" ] && BUILD_ROOT_PBULK=${YES}
	[ "${BUILD_ROOT_MINIX}" = "${YES}" ] && BUILD_ROOT_BOOTSTRAP=${YES}
	[ "${BUILD_ROOT_BOOTSTRAP}" = "${YES}" ] && BUILD_ROOT_PBULK=${YES}

	run_cmd mkdir -p "${TOPDIR}"
	build_start=$(date '+%Y-%m-%d %H:%M:%S')
	echo ":: Native pbulk started on ${build_start}"

	if [ "${BUILD_ROOT_MINIX}" = "${YES}" ]; then
		run_cmd rm -rf "${ROOT_MINIX}"
		run_cmd mkdir -p "${ROOT_MINIX}"
		build_minix
	fi

	if [ "${BUILD_ROOT_BOOTSTRAP}" = "${YES}" ]; then
		sync_dir "${ROOT_MINIX}" "${ROOT_BOOTSTRAP}"
		build_bootstrap
	fi

	CHROOT_PATH="${BOOTSTRAP_PREFIX}/bin:${BOOTSTRAP_PREFIX}/sbin:/usr/pkg/bin:/usr/pkg/sbin:/usr/bin:/usr/sbin:/bin:/sbin"
	LD_CHROOT_PATH="/usr/pkg/lib:/usr/lib:/lib"

	if [ "${BUILD_ROOT_PBULK}" = "${YES}" ]; then
		sync_dir "${ROOT_BOOTSTRAP}" "${ROOT_PBULK}"
		if [ "${DRY_RUN}" = "${YES}" ]; then
			echo "##: chroot ${ROOT_PBULK} bulkbuild"
		else
			(
				exec 2>&1
				set -e
				chroot "${ROOT_PBULK}" /bin/sh -c "
					set -e
					export PATH=${CHROOT_PATH}
					export LD_LIBRARY_PATH=${LD_CHROOT_PATH}
					cd ${PKGSRC_PREFIX}
					bulkbuild
				"
			) | tee "${TOPDIR}/3-pbulk.log"
		fi
	else
		if [ "${DRY_RUN}" = "${YES}" ]; then
			echo "##: chroot ${ROOT_PBULK} bulkbuild-restart"
		else
			(
				exec 2>&1
				set -e
				chroot "${ROOT_PBULK}" /bin/sh -c "
					set -e
					export PATH=${CHROOT_PATH}
					export LD_LIBRARY_PATH=${LD_CHROOT_PATH}
					cd ${PKGSRC_PREFIX}
					test ! -f /usr/pbulk-logs/meta/error || rm /usr/pbulk-logs/meta/error
					bulkbuild-restart
				"
			) | tee "${TOPDIR}/3-pbulk.log"
		fi
	fi

	timestamp=$(date '+%Y%m%d-%H%M%S')
	if [ "${SAVE_LOGS}" = "${YES}" ]; then
		run_cmd mkdir -p "${SAVEDIR}/${timestamp}.logs"
		for lf in 1-build_minix.log 2-build_bootstrap.log 3-pbulk.log; do
			[ -f "${TOPDIR}/${lf}" ] && run_cmd cp -p "${TOPDIR}/${lf}" "${SAVEDIR}/${timestamp}.logs/"
		done
		[ -d "${ROOT_PBULK}/usr/pbulk-logs" ] && sync_dir "${ROOT_PBULK}/usr/pbulk-logs" "${SAVEDIR}/${timestamp}.logs/pbulk-logs"
	fi
	if [ "${SAVE_DISTFILES}" = "${YES}" ] && [ -d "${ROOT_PBULK}${PKGSRC_PREFIX}/distfiles" ]; then
		sync_dir "${ROOT_PBULK}${PKGSRC_PREFIX}/distfiles" "${SAVEDIR}/${timestamp}.distfiles"
	fi
	if [ "${SAVE_PACKAGES}" = "${YES}" ]; then
		if [ -d "${ROOT_PBULK}${PKGSRC_PREFIX}/packages" ]; then
			sync_dir "${ROOT_PBULK}${PKGSRC_PREFIX}/packages" "${SAVEDIR}/${timestamp}.packages"
		fi
		PKG_INFO="${ROOT_PBULK}${BOOTSTRAP_PREFIX}/sbin/pkg_info" \
		PACKAGES="${ROOT_PBULK}${PKGSRC_PREFIX}/packages/${IXOLO_ABI}/${TARGET_ARCH}" \
			generate_pkg_index || true
	fi
}

#============================================================================
# Host cross-compilation mode (runs on Linux / NetBSD build host)
#============================================================================
detect_cross_paths() {
	parent_dir=$(CDPATH='' cd -- "${PKGSRCDIR}/.." && pwd)
	default_obj="${parent_dir}/obj.${ARCH}"

	if [ -z "${CROSS_DESTDIR}" ] && [ -d "${default_obj}/destdir.${ARCH}" ]; then
		CROSS_DESTDIR="${default_obj}/destdir.${ARCH}"
	fi

	if [ -z "${TOOLDIR}" ] && [ -d "${default_obj}" ]; then
		for d in "${default_obj}"/tooldir.*; do
			if [ -d "${d}/bin" ]; then
				TOOLDIR="${d}"
				break
			fi
		done
	fi
}

bootstrap_host_tools() {
	if [ -x "${HOST_PREFIX}/bin/bmake" ] && [ -x "${HOST_PREFIX}/sbin/pkg_info" ] && [ -x "${HOST_PREFIX}/bin/digest" ]; then
		return 0
	fi

	echo ":-> Bootstrapping host pkgsrc tools into ${HOST_PREFIX}"
	unpriv_flag=""
	if [ "$(id -u)" -ne 0 ]; then
		unpriv_flag="--unprivileged"
	fi

	run_cmd mkdir -p "${HOST_PREFIX}" "${CROSS_TOPDIR}"
	if [ "${DRY_RUN}" = "${YES}" ]; then
		echo "##: (cd ${PKGSRCDIR} && ./bootstrap/bootstrap ${unpriv_flag} --prefix=${HOST_PREFIX} --varbase=${HOST_PREFIX}/var --pkgdbdir=${HOST_PREFIX}/pkgdb --workdir=${HOST_WRKDIR})"
		echo "##: ${HOST_PREFIX}/bin/bmake -C ${PKGSRCDIR}/pkgtools/digest install"
		return 0
	fi

	if [ ! -x "${HOST_PREFIX}/bin/bmake" ] || [ ! -x "${HOST_PREFIX}/sbin/pkg_info" ]; then
		rm -rf "${HOST_WRKDIR}"
		(
			cd "${PKGSRCDIR}"
			./bootstrap/bootstrap \
				${unpriv_flag} \
				--prefix="${HOST_PREFIX}" \
				--varbase="${HOST_PREFIX}/var" \
				--pkgdbdir="${HOST_PREFIX}/pkgdb" \
				--workdir="${HOST_WRKDIR}"
		)
	fi

	if [ ! -x "${HOST_PREFIX}/bin/digest" ]; then
		env MAKECONF="${HOST_PREFIX}/etc/mk.conf" \
			WRKOBJDIR="${HOST_WRKDIR}/wrk" \
			PACKAGES="${HOST_WRKDIR}/packages" \
			PATH="${HOST_PREFIX}/bin:${HOST_PREFIX}/sbin:${PATH}" \
			"${HOST_PREFIX}/bin/bmake" -C "${PKGSRCDIR}/pkgtools/digest" install
	fi
}

run_cross_build() {
	detect_cross_paths

	source_destdir="${CROSS_DESTDIR}"
	staged_destdir="${CROSS_TOPDIR}/destdir.${ARCH}"
	if [ -z "${TOOLDIR}" ] || [ ! -d "${TOOLDIR}/bin" ]; then
		echo "TOOLDIR not found (${TOOLDIR:-unset}). Pass --tooldir <dir>." >&2
		exit 1
	fi
	if [ -z "${source_destdir}" ] || [ ! -f "${source_destdir}/usr/include/stddef.h" ]; then
		echo "CROSS_DESTDIR incomplete (${source_destdir:-unset}). Pass --destdir <dir>." >&2
		exit 1
	fi
	if [ ! -x "${TOOLDIR}/bin/${TARGET_TRIPLET}-clang" ] && [ "${DRY_RUN}" != "${YES}" ]; then
		echo "Missing cross-compiler ${TOOLDIR}/bin/${TARGET_TRIPLET}-clang." >&2
		exit 1
	fi

	echo ":: Cross-build configuration"
	echo "   PKGSRCDIR     : ${PKGSRCDIR}"
	echo "   TARGET_ARCH   : ${TARGET_ARCH} (${TARGET_TRIPLET})"
	echo "   OS_VERSION    : ${OS_VERSION}"
	echo "   TOOLDIR       : ${TOOLDIR}"
	echo "   SOURCE_DESTDIR: ${source_destdir} (read-only)"
	echo "   CROSS_DESTDIR : ${staged_destdir} (isolated)"
	echo "   HOST_PREFIX   : ${HOST_PREFIX}"
	echo "   PACKAGES      : ${PACKAGES}"

	bootstrap_host_tools

	run_cmd mkdir -p "${PACKAGES}/All" "${CROSS_WRKOBJDIR}" "${HOST_DISTDIR}"

	if [ "${source_destdir}" != "${staged_destdir}" ]; then
		if [ "${REFRESH_DESTDIR}" = "${YES}" ] || [ ! -f "${staged_destdir}/usr/include/stddef.h" ]; then
			echo ":-> Staging isolated CROSS_DESTDIR into ${staged_destdir}"
			run_cmd rm -rf "${staged_destdir}"
			if [ "${DRY_RUN}" = "${YES}" ]; then
				echo "##: cp -a --reflink=auto ${source_destdir} ${staged_destdir}"
			else
				cp -a --reflink=auto "${source_destdir}" "${staged_destdir}" 2>/dev/null || \
					cp -a "${source_destdir}" "${staged_destdir}"
			fi
		fi
	fi

	cross_mkconf="${CROSS_TOPDIR}/mk.conf.cross"
	if [ "${DRY_RUN}" != "${YES}" ]; then
		cross_su_conf=""
		unpriv_conf=""
		if [ "$(id -u)" -ne 0 ]; then
			cross_su_conf="SU_CMD=				/bin/sh -c"
			unpriv_conf="UNPRIVILEGED=		yes"
		fi
		cat > "${cross_mkconf}" <<EOF
# Auto-generated by minix/pbulk-ng.sh (--mode cross)
USE_CROSS_COMPILE?=		yes
CROSS_OPSYS=			Minix
CROSS_OS_VERSION=		${OS_VERSION}
CROSS_OPSYS_VERSION=		030400
CROSS_LOWER_OPSYS=		minix
CROSS_LOWER_OPSYS_VERSUFFIX=	# empty
CROSS_LOWER_VARIANT_VERSION=	# empty
CROSS_LOWER_OS_VARIANT=		# empty
CROSS_OS_VARIANT=		# empty
CROSS_MACHINE_ARCH=		${TARGET_ARCH}
CROSS_LOWER_VENDOR=		${TARGET_VENDOR}
CROSS_OBJECT_FMT=		ELF
TOOLDIR=			${TOOLDIR}
CROSS_DESTDIR=			${staged_destdir}
LOCALBASE=			${HOST_PREFIX}
CROSS_LOCALBASE=		/usr/pkg
CROSS_VARBASE=			/usr/pkg/var
CROSS_SYSCONFBASE=		/usr/pkg/etc
DISTDIR=			${HOST_DISTDIR}
WRKOBJDIR=			${CROSS_WRKOBJDIR}
.if \${USE_CROSS_COMPILE:U:tl} == "yes"
PACKAGES=			${PACKAGES}
${cross_su_conf}
.else
PACKAGES=			${HOST_WRKDIR}/packages
${unpriv_conf}
# Host Linux may ship LibreSSL in /usr without OpenSSL blake2/scrypt APIs needed by host python313
PREFER.openssl?=		pkgsrc
# Host python313: curses headers and library from the same place. The
# wrappers drop native directories from the run path, so _curses.so loads
# the libncurses in LOCALBASE (which other host tools pull in); its headers
# must come from there too, not the host's reentrant ncursesw/ headers.
PREFER.ncurses?=		pkgsrc
.if !empty(.CURDIR:M*/lang/python313)
CONFIGURE_ENV+=			ac_cv_header_ncursesw_curses_h=no
CONFIGURE_ENV+=			ac_cv_header_ncursesw_ncurses_h=no
CONFIGURE_ENV+=			ac_cv_header_ncursesw_panel_h=no
.endif
# The host Qt only supplies moc, rcc, qsb, qmlcachegen and friends to the
# target build: leave out printing, GPU and X11 (and with them vulkan-headers,
# libX11 and its tool chain) and libproxy (gobject-introspection, vala, Rust).
PKG_OPTIONS.qt6-qtbase?=	-cups -opengl -x11 -libproxy
# Its dbus dependency would otherwise bring libX11 back.
PKG_OPTIONS.dbus?=		-x11
PKG_OPTIONS.libxkbcommon?=	-x11
.endif
PKG_TOOLS_BIN=			${HOST_PREFIX}/sbin
TOOLS_PLATFORM.digest=		${HOST_PREFIX}/bin/digest
TOOLS_PLATFORM.gzcat?=		/usr/bin/gzip -dc
PKG_DBDIR=			${HOST_PREFIX}/pkgdb
VARBASE=			${HOST_PREFIX}/var
.include "${SCRIPT_DIR}/mk.conf.minix"
EOF
	else
		echo "##: write ${cross_mkconf} (CROSS_OPSYS=Minix, CROSS_MACHINE_ARCH=${TARGET_ARCH}, USE_CROSS_COMPILE?=yes)"
	fi

	pkg_list=""
	if [ -n "${PKGS_TO_BUILD}" ]; then
		pkg_list="${PKGS_TO_BUILD}"
	elif [ "${LIMITED_LIST}" != "all" ]; then
		if [ ! -f "${LIMITED_LIST}" ]; then
			echo "Limited list not found: ${LIMITED_LIST}" >&2
			exit 1
		fi
		pkg_list=$(sed -e 's/#.*$//' -e '/^[[:space:]]*$/d' "${LIMITED_LIST}")
	else
		echo "Full tree cross-build requires native pbulk or explicit --list / --pkg." >&2
		exit 1
	fi

	bmake_bin="${HOST_PREFIX}/bin/bmake"
	for pkg in ${pkg_list}; do
		if [ ! -f "${PKGSRCDIR}/${pkg}/Makefile" ]; then
			echo "Package not found: ${pkg}" >&2
			exit 1
		fi
		echo ":-> Cross-building ${pkg}"
		run_cmd env \
			MAKECONF="${cross_mkconf}" \
			PATH="${TOOLDIR}/bin:${HOST_PREFIX}/bin:${HOST_PREFIX}/sbin:${PATH}" \
			"${bmake_bin}" -C "${PKGSRCDIR}/${pkg}" package
	done

	generate_pkg_index
}

case "${BUILD_MODE}" in
native)
	run_native_pbulk
	;;
cross)
	run_cross_build
	;;
index)
	generate_pkg_index
	;;
*)
	echo "Invalid --mode: ${BUILD_MODE} (expected auto, native, cross, or index)" >&2
	exit 2
	;;
esac
