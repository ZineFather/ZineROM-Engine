#!/usr/bin/env bash
# Build a flashable three-partition recovery ZIP using the shared, device-gated installer.
# Usage: package_image_bundle.sh <target-dir|profile-id> <image-dir> <output-zip>
set -Eeuo pipefail
[[ $# -eq 3 ]] || { echo "Usage: $0 <target-dir|profile-id> <image-dir> <output-zip>" >&2; exit 2; }
TARGET_ARG="$1"
IMAGE_DIR="$2"
OUTPUT_ZIP="$3"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
[[ -d "$IMAGE_DIR" ]] || { echo "ERROR: image directory missing: $IMAGE_DIR" >&2; exit 1; }
if [[ -d "$TARGET_ARG" ]]; then
  TARGET_DIR="$(cd "$TARGET_ARG" && pwd)"
else
  TARGET_DIR="$(bash "$ROOT/ZineROM/engine/target-dir.sh" "$TARGET_ARG")"
fi
[[ -f "$TARGET_DIR/config" ]] || { echo "ERROR: target config missing: $TARGET_DIR/config" >&2; exit 1; }
PARTITIONS="$(sed -n 's/^INSTALLER_PARTITIONS=//p' "$TARGET_DIR/config" | head -n1 | tr -d '\r')"
[[ -n "$PARTITIONS" ]] || { echo "ERROR: INSTALLER_PARTITIONS is missing." >&2; exit 1; }
read -r -a PARTS <<< "$PARTITIONS"
[[ ${#PARTS[@]} -eq 3 ]] || {
  echo "ERROR: Three-Image Recovery ZIP requires exactly three configured partitions; found ${#PARTS[@]}." >&2
  exit 1
}
for required in system product system_ext; do
  found=false
  for part in "${PARTS[@]}"; do [[ "$part" == "$required" ]] && found=true; done
  [[ "$found" == true ]] || { echo "ERROR: Three-Image Recovery ZIP requires system, product and system_ext; missing $required." >&2; exit 1; }
done
# Reuse the same recovery installer core as Full Integrated Installer:
# device gating, pre-write validation, partition-capacity checks, checksums,
# per-partition write/readback verification, progress and persistent logs.
exec bash "$ROOT/ZineROM/engine/package_installer.sh" "$TARGET_DIR" "$IMAGE_DIR" "$OUTPUT_ZIP"
