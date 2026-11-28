#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/ZineROM/engine/fix_camera_cross_soc.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

make_firmware() {
  local root=$1
  mkdir -p "$root/system/system/etc" "$root/system/system/priv-app/SamsungCamera" "$root/system/system/cameradata"
  printf 'ro.system.build.version.release=14\n' > "$root/system/system/build.prop"
  cat > "$root/system/system/etc/floating_feature.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<SecFloatingFeatureSet>
    <SEC_FLOATING_FEATURE_CAMERA_SUPPORT_TEST>FALSE</SEC_FLOATING_FEATURE_CAMERA_SUPPORT_TEST>
    <SEC_FLOATING_FEATURE_COMMON_CONFIG_TEST>TRUE</SEC_FLOATING_FEATURE_COMMON_CONFIG_TEST>
</SecFloatingFeatureSet>
XML
  printf 'keep-camera-app\n' > "$root/system/system/priv-app/SamsungCamera/keep.txt"
  printf 'keep-camera-data\n' > "$root/system/system/cameradata/keep.txt"
}
make_manifest() {
  local zip=$1 out=$2
  printf '14|%s|https://invalid.example/payload.zip\n' "$(sha256sum "$zip" | awk '{print $1}')" > "$out"
}

# Non-cross-SoC requests are no-op and keep every camera file intact.
root="$TMP/noop"
make_firmware "$root"
cp "$root/system/system/etc/floating_feature.xml" "$TMP/noop.before"
"$SCRIPT" "$root" Qualcomm Qualcomm "$TMP/assets-noop" "$ROOT/ZineROM/configs/mtk-camera-assets.conf"
cmp "$TMP/noop.before" "$root/system/system/etc/floating_feature.xml"
[[ -e "$root/system/system/priv-app/SamsungCamera/keep.txt" ]]

# A valid pinned fixture updates camera feature values, retains unrelated XML,
# overlays a staged file, and never deletes existing camera app/data files.
root="$TMP/good"
make_firmware "$root"
mkdir -p "$TMP/assets-good"
python3 - "$TMP/assets-good/MTK_Camera_Files_Android_14.zip" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], 'w', compression=zipfile.ZIP_DEFLATED) as z:
    z.writestr('system/etc/floating_feature.xml', '''<?xml version="1.0"?><SecFloatingFeatureSet><SEC_FLOATING_FEATURE_CAMERA_SUPPORT_TEST>TRUE</SEC_FLOATING_FEATURE_CAMERA_SUPPORT_TEST></SecFloatingFeatureSet>''')
    z.writestr('system/priv-app/SamsungCameraCrossSoc/marker.txt', 'staged-camera-payload')
PY
make_manifest "$TMP/assets-good/MTK_Camera_Files_Android_14.zip" "$TMP/good-manifest"
"$SCRIPT" "$root" MediaTek Qualcomm "$TMP/assets-good" "$TMP/good-manifest" > "$TMP/good.out" 2>&1
grep -q '<SEC_FLOATING_FEATURE_CAMERA_SUPPORT_TEST>TRUE</SEC_FLOATING_FEATURE_CAMERA_SUPPORT_TEST>' "$root/system/system/etc/floating_feature.xml"
grep -q '<SEC_FLOATING_FEATURE_COMMON_CONFIG_TEST>TRUE</SEC_FLOATING_FEATURE_COMMON_CONFIG_TEST>' "$root/system/system/etc/floating_feature.xml"
[[ "$(cat "$root/system/system/priv-app/SamsungCameraCrossSoc/marker.txt")" == staged-camera-payload ]]
[[ -e "$root/system/system/priv-app/SamsungCamera/keep.txt" ]]
[[ -e "$root/system/system/cameradata/keep.txt" ]]
grep -qi 'not a HAL/ISP conversion' "$TMP/good.out"

# A checksum-pinned but structurally invalid ZIP is rejected before any firmware mutation.
root="$TMP/badzip"
make_firmware "$root"
cp "$root/system/system/etc/floating_feature.xml" "$TMP/badzip.before"
mkdir -p "$TMP/assets-badzip"
printf 'not a zip\n' > "$TMP/assets-badzip/MTK_Camera_Files_Android_14.zip"
make_manifest "$TMP/assets-badzip/MTK_Camera_Files_Android_14.zip" "$TMP/badzip-manifest"
if "$SCRIPT" "$root" MediaTek Qualcomm "$TMP/assets-badzip" "$TMP/badzip-manifest" > "$TMP/badzip.out" 2>&1; then
  echo 'FAIL: invalid archive unexpectedly accepted.' >&2; exit 1
fi
cmp "$TMP/badzip.before" "$root/system/system/etc/floating_feature.xml"
[[ -e "$root/system/system/priv-app/SamsungCamera/keep.txt" ]]
[[ -e "$root/system/system/cameradata/keep.txt" ]]

# A cache with the wrong pinned digest triggers an isolated download attempt;
# a stubbed mismatching response must fail without touching the image.
root="$TMP/badhash"
make_firmware "$root"
cp "$root/system/system/etc/floating_feature.xml" "$TMP/badhash.before"
mkdir -p "$TMP/assets-hash" "$TMP/fakebin"
printf 'wrong bytes\n' > "$TMP/assets-hash/MTK_Camera_Files_Android_14.zip"
cat > "$TMP/fakebin/curl" <<'CURL'
#!/usr/bin/env bash
while (($#)); do
  if [[ "$1" == --output ]]; then shift; printf 'wrong response\n' > "$1"; exit 0; fi
  shift
done
exit 1
CURL
chmod +x "$TMP/fakebin/curl"
if PATH="$TMP/fakebin:$PATH" "$SCRIPT" "$root" MediaTek Qualcomm "$TMP/assets-hash" "$ROOT/ZineROM/configs/mtk-camera-assets.conf" > "$TMP/hash.out" 2>&1; then
  echo 'FAIL: digest mismatch unexpectedly accepted.' >&2; exit 1
fi
cmp "$TMP/badhash.before" "$root/system/system/etc/floating_feature.xml"
[[ -e "$root/system/system/priv-app/SamsungCamera/keep.txt" ]]
[[ -e "$root/system/system/cameradata/keep.txt" ]]

echo 'PASS: chipset gate, pinned assets, XML merge, and no-delete failure safety.'
