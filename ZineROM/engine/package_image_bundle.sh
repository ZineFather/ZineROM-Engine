#!/usr/bin/env bash
# Build an image-only three-partition bundle. This is NOT a flashable installer.
# Usage: package_image_bundle.sh <target-dir> <image-dir> <output-zip>
set -Eeuo pipefail
[[ $# -eq 3 ]] || { echo "Usage: $0 <target-dir> <image-dir> <output-zip>" >&2; exit 2; }
TARGET_DIR="$1"; IMAGE_DIR="$2"; OUTPUT_ZIP="$3"
[[ -f "$TARGET_DIR/config" ]] || { echo "ERROR: target config missing." >&2; exit 1; }
[[ -d "$IMAGE_DIR" ]] || { echo "ERROR: image directory missing." >&2; exit 1; }
config() { sed -n "s/^$1=//p" "$TARGET_DIR/config" | head -n 1 | tr -d '\r'; }
TARGET_NAME="$(config TARGET_NAME)"; TARGET_MODEL="$(config TARGET_MODEL)"
TARGET_NAME="${TARGET_NAME:-$(basename "$TARGET_DIR")}"
TARGET_MODEL="${TARGET_MODEL:-$(config PORTED_DEVICE_MODEL)}"
PARTITIONS="$(config INSTALLER_PARTITIONS)"
[[ -n "$TARGET_MODEL" ]] || { echo "ERROR: target model is missing." >&2; exit 1; }
[[ -n "$PARTITIONS" ]] || { echo "ERROR: INSTALLER_PARTITIONS is missing." >&2; exit 1; }
read -r -a PARTS <<< "$PARTITIONS"
[[ ${#PARTS[@]} -eq 3 ]] || { echo "ERROR: Three-Image Recovery ZIP requires exactly three configured partitions; found ${#PARTS[@]}." >&2; exit 1; }
declare -A SEEN=()
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-image-bundle.XXXXXX")"
TMP_ZIP="${OUTPUT_ZIP}.tmp.$$"
cleanup(){ rm -rf -- "$STAGE"; rm -f -- "$TMP_ZIP"; }
trap cleanup EXIT
mkdir -p "$STAGE/images" "$(dirname "$OUTPUT_ZIP")"
MANIFEST="$STAGE/ZineROM-image-bundle.txt"
{
  echo "ZineROM Engine - Three-Image Recovery Bundle"
  echo "Target: $TARGET_NAME"
  echo "Model: $TARGET_MODEL"
  echo "Mode: IMAGE_ONLY_MANUAL_RECOVERY"
  echo "Automatic flashing: NO"
  echo "Partitions: $PARTITIONS"
  echo
} > "$MANIFEST"
for part in "${PARTS[@]}"; do
  [[ "$part" =~ ^[a-z0-9_]+$ ]] || { echo "ERROR: invalid partition name '$part'." >&2; exit 1; }
  [[ -z "${SEEN[$part]:-}" ]] || { echo "ERROR: duplicate partition '$part'." >&2; exit 1; }
  SEEN[$part]=1
  source_image="$IMAGE_DIR/$part.img"
  [[ -s "$source_image" ]] || { echo "ERROR: required image missing or empty: $source_image" >&2; exit 1; }
  magic="$(od -An -N6 -tx1 "$source_image" | tr -d ' \n')"
  case "$magic" in
    fd377a585a00) echo "ERROR: $part.img is xz-compressed; bundle raw images only." >&2; exit 1 ;;
  esac
  if [[ "$magic" == 3aff26ed* ]]; then
    command -v simg2img >/dev/null 2>&1 || { echo "ERROR: simg2img is required for sparse $part.img." >&2; exit 1; }
    simg2img "$source_image" "$STAGE/images/$part.img"
  else
    cp -- "$source_image" "$STAGE/images/$part.img"
  fi
  raw="$STAGE/images/$part.img"
  raw_magic="$(od -An -N6 -tx1 "$raw" | tr -d ' \n')"
  [[ "$raw_magic" != 3aff26ed* && "$raw_magic" != fd377a585a00 ]] || { echo "ERROR: $part.img is not a raw image after conversion." >&2; exit 1; }
  size="$(stat -c '%s' "$raw")"
  [[ "$size" -gt 4096 ]] || { echo "ERROR: $part.img is unexpectedly small ($size bytes)." >&2; exit 1; }
  checksum="$(sha256sum "$raw" | awk '{print $1}')"
  printf '%s|%s|%s\n' "$part" "$size" "$checksum" >> "$MANIFEST"
done
cat > "$STAGE/README.txt" <<'EOF'
This archive contains three raw partition images and a checksum manifest.
It does not contain an updater-binary and cannot be installed through the
recovery ZIP installer interface. It does not flash anything automatically.
Use only with a recovery that supports manual image flashing, after confirming
the exact device, partition names, partition sizes, and a restorable backup.
If any of those checks are uncertain, do not flash these images.
EOF
(
  cd "$STAGE"
  zip -X -q -0 "$TMP_ZIP" README.txt ZineROM-image-bundle.txt images/*.img
)
unzip -tqq "$TMP_ZIP" || { echo "ERROR: generated ZIP failed integrity validation." >&2; exit 1; }
for part in "${PARTS[@]}"; do
  expected="$(awk -F'|' -v p="$part" '$1==p {print $3; exit}' "$MANIFEST")"
  actual="$(unzip -p "$TMP_ZIP" "images/$part.img" | sha256sum | awk '{print $1}')"
  [[ -n "$expected" && "$actual" == "$expected" ]] || { echo "ERROR: packaged $part.img checksum mismatch." >&2; exit 1; }
done
mv -f -- "$TMP_ZIP" "$OUTPUT_ZIP"
( cd "$(dirname "$OUTPUT_ZIP")" && sha256sum "$(basename "$OUTPUT_ZIP")" ) > "${OUTPUT_ZIP}.sha256"
echo "Created image-only recovery bundle: $OUTPUT_ZIP"
echo "Target: $TARGET_NAME ($TARGET_MODEL)"
echo "WARNING: this bundle is not an automatic or flashable recovery installer."
cat "${OUTPUT_ZIP}.sha256"
