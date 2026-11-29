#!/usr/bin/env bash
# ZineROM Engine filesystem resolver.
#
#   ZineROM/engine/resolve-filesystem.sh A52s                -> ext4
#   ZineROM/engine/resolve-filesystem.sh A52s target-default -> ext4
#   ZineROM/engine/resolve-filesystem.sh A52s erofs          -> error (not verified)
#
# The target config owns the filesystem contract:
#
#   TARGET_FS_DEFAULT   filesystem built when the request is `target-default`
#   TARGET_FS_VERIFIED  space/comma separated filesystems that may be packaged
#   INSTALLER_FILESYSTEM concrete filesystem the recovery package enforces
#
# Fail-closed rules, in order:
#   1. the requested filesystem must be one of ext4, erofs, f2fs;
#   2. it must appear in TARGET_FS_VERIFIED, otherwise the build refuses;
#   3. it must match a concrete INSTALLER_FILESYSTEM, otherwise the package
#      would enforce a different filesystem than the one that was built.
#
# Nothing is verified unless the target declares it. When TARGET_FS_VERIFIED is
# absent only ext4 is accepted, which keeps EROFS/F2FS disabled until someone
# records real evidence for that target.
#
# Prints the resolved filesystem on stdout. Exits non-zero with a reason on
# stderr, so callers can stop before firmware is downloaded or images are built.
set -euo pipefail

usage() {
    echo "Usage: $0 <target-folder|profile-id|target-dir> [target-default|ext4|erofs|f2fs]" >&2
    exit 2
}

case "$#" in
    1) TARGET_ARG="$1"; REQUESTED="target-default" ;;
    2) TARGET_ARG="$1"; REQUESTED="${2:-target-default}" ;;
    *) usage ;;
esac
[ -n "$TARGET_ARG" ] || usage

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [ -d "$TARGET_ARG" ]; then
    TARGET_DIR="$(cd "$TARGET_ARG" && pwd)"
else
    TARGET_DIR="$(bash "$ROOT/ZineROM/engine/target-dir.sh" "$TARGET_ARG")" || exit 1
fi

CONFIG="$TARGET_DIR/config"
if [ ! -f "$CONFIG" ]; then
    echo "ERROR: target config missing: $CONFIG" >&2
    exit 1
fi

config() {
    sed -n "s/^$1=//p" "$CONFIG" | head -n 1 | tr -d '\r'
}

TARGET_NAME="$(config TARGET_NAME)"
[ -n "$TARGET_NAME" ] || TARGET_NAME="$(basename "$TARGET_DIR")"

FS_DEFAULT="$(config TARGET_FS_DEFAULT)"
FS_DEFAULT="${FS_DEFAULT:-ext4}"
FS_VERIFIED="$(config TARGET_FS_VERIFIED)"
FS_VERIFIED="${FS_VERIFIED//,/ }"
FS_VERIFIED="$(printf '%s' "$FS_VERIFIED" | tr -s ' ')"
INSTALLER_FS="$(config INSTALLER_FILESYSTEM)"
INSTALLER_FS="${INSTALLER_FS:-any}"

is_supported_fs() {
    case "$1" in
        ext4|erofs|f2fs) return 0 ;;
        *) return 1 ;;
    esac
}

# A target that never declared TARGET_FS_VERIFIED only has ext4 verified. This
# is deliberately conservative: an undeclared filesystem is not evidence.
if [ -z "$FS_VERIFIED" ]; then
    FS_VERIFIED="ext4"
fi

is_verified() {
    case " $FS_VERIFIED " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

case "$REQUESTED" in
    target-default|auto|default|'') REQUESTED="$FS_DEFAULT" ;;
esac

if ! is_supported_fs "$REQUESTED"; then
    echo "ERROR: unsupported filesystem '$REQUESTED' (expected ext4, erofs or f2fs)." >&2
    exit 1
fi
if ! is_supported_fs "$FS_DEFAULT"; then
    echo "ERROR: target '$TARGET_NAME' declares an invalid TARGET_FS_DEFAULT='$FS_DEFAULT'." >&2
    exit 1
fi

if ! is_verified "$REQUESTED"; then
    echo "ERROR: filesystem '$REQUESTED' is not verified for target '$TARGET_NAME' (verified: $FS_VERIFIED)." >&2
    echo "       EROFS/F2FS stay disabled for a target until TARGET_FS_VERIFIED lists them" >&2
    echo "       after a build that actually packaged and validated that filesystem." >&2
    echo "       Use '$FS_DEFAULT' (the target default) or record real evidence in $CONFIG." >&2
    exit 1
fi

case "$INSTALLER_FS" in
    ''|any) ;;
    *)
        if [ "$INSTALLER_FS" != "$REQUESTED" ]; then
            echo "ERROR: target '$TARGET_NAME' packages INSTALLER_FILESYSTEM='$INSTALLER_FS' but the build resolved '$REQUESTED'." >&2
            echo "       The installer would enforce a different filesystem than the images were built with." >&2
            exit 1
        fi
        ;;
esac

printf '%s\n' "$REQUESTED"
