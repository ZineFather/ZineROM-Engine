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
INSTALLER_PARTITIONS=system product system_ext
EOF
for part in system product system_ext; do
  head -c 8192 /dev/urandom > "$TMP/images/$part.img"
done
bash "$PACKAGER" "$TMP/target" "$TMP/images" "$TMP/out/recovery-bundle.zip" >/dev/null
unzip -tqq "$TMP/out/recovery-bundle.zip"
unzip -l "$TMP/out/recovery-bundle.zip" | grep -q 'images/system.img'
unzip -l "$TMP/out/recovery-bundle.zip" | grep -q 'images/product.img'
unzip -l "$TMP/out/recovery-bundle.zip" | grep -q 'images/system_ext.img'
if unzip -l "$TMP/out/recovery-bundle.zip" | grep -q 'META-INF'; then
  echo "ERROR: image-only bundle unexpectedly contains an installer." >&2; exit 1
fi
(cd "$TMP/out" && sha256sum -c recovery-bundle.zip.sha256 >/dev/null)
sed -i 's/ system_ext//' "$TMP/target/config"
if bash "$PACKAGER" "$TMP/target" "$TMP/images" "$TMP/out/invalid.zip" >/dev/null 2>&1; then
  echo "ERROR: two-partition target passed three-image bundle validation." >&2; exit 1
fi
echo "PASS: three-image bundle contents, checksums and fail-closed partition count."
