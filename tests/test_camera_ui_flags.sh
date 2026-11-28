#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$ROOT/ZineROM/engine/apply_camera_ui_flags.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/camera-feature.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<resources>
  <local name="BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080" value="true" hdr="true" preview-size="1920x1080" />
  <local name="BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160" value="true" />
  <local name="BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1280X720" value="true" />
</resources>
XML
file="$tmp/camera-feature.xml"
cp "$file" "$tmp/expected-original"

# Disabled mode must leave the file byte-for-byte unchanged and make no backup.
"$SCRIPT" false "$file"
cmp "$file" "$tmp/expected-original"
[[ ! -e "$file.zinerom-original" ]]

# Enable, parse, and assert each requested flag/map while retaining unrelated maps.
"$SCRIPT" true "$file" 2>"$tmp/warning"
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
 'SUPPORT_PRO_VIDEO_WIDE_LENS_60FPS', 'SUPPORT_PRO_VIDEO_WIDE_LENS_120FPS',
 'SUPPORT_FLASH_IN_WIDE_LENS',
]
for name in expected:
    assert name in items, name
    assert items[name].get('value') == 'true', name
assert 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160' in items
assert 'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1280X720' in items
assert items['BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320'].get('preview-size') == '1920x1080'
PY
[[ -s "$tmp/warning" ]]
grep -q 'UI-only' "$tmp/warning"
cmp "$file.zinerom-original" "$tmp/expected-original"

# Re-running must not duplicate entries or alter the saved original.
cp "$file" "$tmp/enabled-once"
"$SCRIPT" true "$file" 2>"$tmp/warning2"
cmp "$file" "$tmp/enabled-once"
cmp "$file.zinerom-original" "$tmp/expected-original"

# Malformed XML is rejected before creating a backup or altering source bytes.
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
