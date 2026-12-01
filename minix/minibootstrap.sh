#!/bin/sh
set -eu

# Installs Ixolo/MINIX mk.conf into ${PREFIX}/etc/mk.conf.

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
MKCONF="${SCRIPT_DIR}/mk.conf.minix"
PREFIX="${PREFIX:-/usr/pkg}"
TARGET_DIR="${PREFIX}/etc"

if [ ! -f "${MKCONF}" ]; then
	echo "Missing ${MKCONF}" >&2
	exit 1
fi

mkdir -p "${TARGET_DIR}"
cp "${MKCONF}" "${TARGET_DIR}/mk.conf"
echo "Installed ${TARGET_DIR}/mk.conf"
