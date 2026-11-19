#!/usr/bin/env bash
# ZineROM Engine - A52s compatibility entrypoint.
#
# Historical callers used this script and the "A52s5G" profile id. The generic
# packager now handles every target, so this wrapper keeps the old contract
# (skip when another profile is selected) without duplicating the logic.
set -Eeuo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 <stock-profile> <image-output-dir> <installer-zip>" >&2
    exit 2
fi

STOCK_PROFILE="$1"
IMAGE_DIR="$2"
INSTALLER_ZIP="$3"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ "$STOCK_PROFILE" != "A52s5G" && "$STOCK_PROFILE" != "A52s" && "$STOCK_PROFILE" != "SM-A528B" ]]; then
    rm -f -- "$INSTALLER_ZIP" "${INSTALLER_ZIP}.sha256"
    echo "Skipping A52s installer: stock profile '$STOCK_PROFILE' is not A52s5G."
    exit 0
fi

exec bash "$SCRIPT_DIR/package_installer.sh" A52s "$IMAGE_DIR" "$INSTALLER_ZIP"
