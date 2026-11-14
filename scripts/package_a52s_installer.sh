#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: $0 <stock-profile> <image-output-dir> <installer-zip>" >&2
  exit 2
fi

STOCK_PROFILE="$1"
IMAGE_DIR="$2"
INSTALLER_ZIP="$3"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER_SRC="$REPO_ROOT/QuantumROM/Devices/A52s5G/extra/META-INF"

if [[ "$STOCK_PROFILE" != "A52s5G" ]]; then
  rm -f -- "$INSTALLER_ZIP"
  echo "Skipping A52s installer: stock profile '$STOCK_PROFILE' is not A52s5G."
  exit 0
fi

for required in "$IMAGE_DIR/system.img" "$IMAGE_DIR/product.img"; do
  if [[ ! -s "$required" ]]; then
    echo "Required A52s installer image is missing or empty: $required" >&2
    exit 1
  fi
done
for required in \
  "$INSTALLER_SRC/com/google/android/update-binary" \
  "$INSTALLER_SRC/com/google/android/updater-script"; do
  if [[ ! -s "$required" ]]; then
    echo "Required recovery installer metadata is missing: $required" >&2
    exit 1
  fi
done

command -v zip >/dev/null 2>&1 || { echo "zip is required to package the installer." >&2; exit 1; }
command -v unzip >/dev/null 2>&1 || { echo "unzip is required to validate the installer." >&2; exit 1; }

INSTALLER_PARENT="$(dirname "$INSTALLER_ZIP")"
mkdir -p "$INSTALLER_PARENT"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-a52s-installer.XXXXXX")"
TMP_ZIP="${INSTALLER_ZIP}.tmp.$$"
cleanup() {
  rm -rf -- "$STAGE"
  rm -f -- "$TMP_ZIP"
}
trap cleanup EXIT

mkdir -p "$STAGE/META-INF"
cp -a "$INSTALLER_SRC/com" "$STAGE/META-INF/"
chmod 0755 "$STAGE/META-INF/com/google/android/update-binary"

for partition in system product; do
  source_image="$IMAGE_DIR/$partition.img"
  destination="$STAGE/$partition.img"
  magic="$(od -An -N4 -tx1 "$source_image" | tr -d ' \n')"
  if [[ "$magic" == "3aff26ed" ]]; then
    command -v simg2img >/dev/null 2>&1 || {
      echo "simg2img is required to convert sparse $partition.img to a recovery-writable raw image." >&2
      exit 1
    }
    simg2img "$source_image" "$destination"
  else
    cp -- "$source_image" "$destination"
  fi
  [[ -s "$destination" ]] || { echo "Raw $partition.img output is empty." >&2; exit 1; }
  output_magic="$(od -An -N4 -tx1 "$destination" | tr -d ' \n')"
  [[ "$output_magic" != "3aff26ed" ]] || { echo "$partition.img remains Android-sparse after conversion." >&2; exit 1; }
  xz_magic="$(od -An -N6 -tx1 "$destination" | tr -d ' \n')"
  [[ "$xz_magic" != "fd377a585a00" ]] || { echo "$partition.img is xz-compressed; the installer requires raw images." >&2; exit 1; }
  echo "$partition: $(stat -c '%s' "$destination") raw bytes"
done

rm -f -- "$TMP_ZIP"
(
  cd "$STAGE"
  zip -X -q -r "$TMP_ZIP" META-INF system.img product.img
)
unzip -t "$TMP_ZIP" >/dev/null
mv -f -- "$TMP_ZIP" "$INSTALLER_ZIP"
echo "Created A52s5G recovery installer: $INSTALLER_ZIP"
sha256sum "$INSTALLER_ZIP"
