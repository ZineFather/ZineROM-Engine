#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGER="$ROOT/ZineROM/engine/package_image_bundle.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/target" "$TMP/images" "$TMP/out"
cat > "$TMP/target/config" <<'EOF'
TARGET_NAME=A15
TARGET_MODEL=SM-A155F
TARGET_PROFILE=SM-A155F
INSTALLER_PARTITIONS=system product system_ext
EOF
for part in system product system_ext; do
  head -c 8192 /dev/urandom > "$TMP/images/$part.img"
done
bash "$PACKAGER" "$TMP/target" "$TMP/images" "$TMP/out/recovery-bundle.zip" >/dev/null
unzip -tqq "$TMP/out/recovery-bundle.zip"
for entry in installer.conf META-INF/com/google/android/update-binary META-INF/com/google/android/updater-script system.img product.img system_ext.img; do
  grep -qx "$entry" <<< "$(unzip -Z1 "$TMP/out/recovery-bundle.zip")" || {
    echo "ERROR: flashable recovery ZIP is missing $entry." >&2; exit 1;
  }
done
grep -q '^INSTALLER_PARTITIONS="system product system_ext"$' <<< "$(unzip -p "$TMP/out/recovery-bundle.zip" installer.conf)"
grep -q 'verify_partition' <<< "$(unzip -p "$TMP/out/recovery-bundle.zip" META-INF/com/google/android/update-binary)"
grep -q 'partition_bytes' <<< "$(unzip -p "$TMP/out/recovery-bundle.zip" META-INF/com/google/android/update-binary)"
(cd "$TMP/out" && sha256sum -c recovery-bundle.zip.sha256 >/dev/null)

# Two-partition layouts must not be mislabeled as a three-image package.
sed -i 's/ system_ext//' "$TMP/target/config"
if bash "$PACKAGER" "$TMP/target" "$TMP/images" "$TMP/out/invalid.zip" >/dev/null 2>&1; then
  echo "ERROR: two-partition target passed three-image bundle validation." >&2; exit 1
fi
# This test only packages and inspects a ZIP. It never executes the recovery
# updater or writes to a block device.
echo "PASS: three-image flashable recovery ZIP, device-gated installer, checksum and layout guards."
