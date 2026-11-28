#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$ROOT/ZineROM/engine/apply_camera_ui_flags.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/camera-feature.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<resources>
  <local name="BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080" value="true" hdr="true" hdr10="true" super-vdis="true" object-tracking="true" seamless-zoom-support="true" physical-zoom-supported="true" external-storage-support="true" supported-mode="video" preview-size="1920x1080" />
  <local name="BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160" value="false" />
  <local name="BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1280X720" value="true" />
</resources>
XML
file="$tmp/camera-feature.xml"
cp "$file" "$tmp/expected-original"

# Disabled mode must leave the file byte-for-byte unchanged and make no backup.
"$SCRIPT" false "$file"
cmp "$file" "$tmp/expected-original"
[[ ! -e "$file.zinerom-original" ]]

# Enable and assert the listed UI maps/flags, while retaining unrelated target maps.
CAMERA_UI_BACKUP_DIR="$tmp/backups" "$SCRIPT" true "$file" 2>"$tmp/warning"
python3 - "$file" <<'PY'
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
assert root.tag == 'resources'
items = {e.get('name'): e for e in root.iter() if e.get('name')}
expected = [
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320_24FPS',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_120FPS',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_60FPS',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_30FPS',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080_60FPS',
 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080_120FPS',
 'SUPPORT_PRO_VIDEO_8K', 'SUPPORT_VIDEO_HDR', 'SUPPORT_AUTO_HDR_MENU',
 'SUPPORT_PRO_VIDEO_WIDE_LENS_120FPS', 'SUPPORT_PRO_VIDEO_WIDE_LENS_60FPS',
 'SUPPORT_FLASH_IN_WIDE_LENS',
]
for name in expected:
    assert name in items, name
    assert items[name].get('value') == 'true', name
assert items['BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320'].get('preview-size') == '1920x1080'
assert items['BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320'].get('supported-mode') == 'video,pro_video'
for attr in ['hdr10', 'super-vdis', 'object-tracking', 'seamless-zoom-support', 'physical-zoom-supported', 'external-storage-support']:
    assert items['BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320'].get(attr) == 'false', attr
assert items['BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160'].get('value') == 'true'
assert 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1280X720' in items
PY
[[ -s "$tmp/warning" ]]
grep -q 'UI-only' "$tmp/warning"
cmp "$tmp/backups/camera-feature.xml.zinerom-original" "$tmp/expected-original"

# Re-running must not duplicate entries or replace the saved original.
cp "$file" "$tmp/enabled-once"
CAMERA_UI_BACKUP_DIR="$tmp/backups" "$SCRIPT" true "$file" 2>"$tmp/warning2"
cmp "$file" "$tmp/enabled-once"
cmp "$tmp/backups/camera-feature.xml.zinerom-original" "$tmp/expected-original"

# Directory mode backs up each relative path separately.
mkdir -p "$tmp/tree/device-one/cameradata" "$tmp/tree/device-two/cameradata"
cp "$tmp/expected-original" "$tmp/tree/device-one/cameradata/camera-feature.xml"
cp "$tmp/expected-original" "$tmp/tree/device-two/cameradata/camera-feature.xml"
CAMERA_UI_BACKUP_DIR="$tmp/tree-backups" "$SCRIPT" true "$tmp/tree" 2>"$tmp/tree-warning"
[[ -s "$tmp/tree-backups/device-one/cameradata/camera-feature.xml.zinerom-original" ]]
[[ -s "$tmp/tree-backups/device-two/cameradata/camera-feature.xml.zinerom-original" ]]
for profile in device-one device-two; do
  grep -q 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320' "$tmp/tree/$profile/cameradata/camera-feature.xml"
done

# Malformed XML is rejected before backup creation or source modification.
printf '<resources><local name="broken"></resources>\n' > "$tmp/malformed.xml"
cp "$tmp/malformed.xml" "$tmp/malformed-original"
if "$SCRIPT" true "$tmp/malformed.xml" 2>"$tmp/malformed-error"; then
  echo 'expected malformed XML rejection' >&2
  exit 1
fi
cmp "$tmp/malformed.xml" "$tmp/malformed-original"
[[ ! -e "$tmp/malformed.xml.zinerom-original" ]]
grep -q 'malformed XML' "$tmp/malformed-error"

echo 'camera UI flags tests passed'
