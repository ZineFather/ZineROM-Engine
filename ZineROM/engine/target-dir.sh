#!/usr/bin/env bash
# ZineROM Engine target resolver.
#
#   ZineROM/engine/target-dir.sh A15        -> <repo>/target/A15
#   ZineROM/engine/target-dir.sh SM-A155F   -> <repo>/target/A15
#
# Accepts a short target folder name or a profile id and prints the absolute
# target directory. Exits non-zero when the request is unknown, so callers can
# fail before touching firmware.
set -euo pipefail

if [ "$#" -ne 1 ] || [ -z "$1" ] || [ "$1" = "None" ]; then
    echo "Usage: $0 <target-folder|profile-id>" >&2
    exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGETS_DIR="${ZINEROM_TARGETS_DIR:-$ROOT/target}"
REGISTRY="${ZINEROM_TARGET_REGISTRY:-$ROOT/ZineROM/configs/targets.conf}"
KEY="$1"

if [ -d "$TARGETS_DIR/$KEY" ]; then
    printf '%s\n' "$TARGETS_DIR/$KEY"
    exit 0
fi

FOLDER=""
if [ -f "$REGISTRY" ]; then
    FOLDER="$(awk -F'|' -v k="$KEY" '$1 == k || $2 == k { print $1; exit }' "$REGISTRY")"
fi

if [ -n "$FOLDER" ] && [ -d "$TARGETS_DIR/$FOLDER" ]; then
    printf '%s\n' "$TARGETS_DIR/$FOLDER"
    exit 0
fi

echo "Unknown ZineROM target: '$KEY' (not a target folder and not in $REGISTRY)" >&2
exit 1
