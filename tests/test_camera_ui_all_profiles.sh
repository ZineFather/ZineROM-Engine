#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT="$ROOT/ZineROM/engine/apply_camera_ui_flags.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mapfile -t source_xmls < <(find "$ROOT/target" -type f -name camera-feature.xml | sort)
((${#source_xmls[@]} > 0)) || { echo 'No target camera-feature.xml files found.' >&2; exit 1; }
for source in "${source_xmls[@]}"; do
  relative=${source#"$ROOT/target/"}
  mkdir -p "$tmp/targets/$(dirname "$relative")"
  cp -- "$source" "$tmp/targets/$relative"
done

# The explicit No setting is a byte-for-byte no-op for a whole target tree.
find "$tmp/targets" -type f -name camera-feature.xml -print0 | sort -z | xargs -0 sha256sum > "$tmp/before.sha256"
"$SCRIPT" false "$tmp/targets"
find "$tmp/targets" -type f -name camera-feature.xml -print0 | sort -z | xargs -0 sha256sum > "$tmp/disabled.sha256"
cmp "$tmp/before.sha256" "$tmp/disabled.sha256"
[[ -z "$(find "$tmp/targets" -name '*.zinerom-original' -print -quit)" ]]

CAMERA_UI_BACKUP_DIR="$tmp/originals" "$SCRIPT" true "$tmp/targets" 2>"$tmp/warning"
[[ -s "$tmp/warning" ]]
grep -q 'UI-only' "$tmp/warning"

python3 - "$tmp/targets" "${#source_xmls[@]}" <<'PY'
from pathlib import Path
import sys
import xml.etree.ElementTree as ET
root = Path(sys.argv[1])
expected_count = int(sys.argv[2])
files = sorted(root.rglob('camera-feature.xml'))
assert len(files) == expected_count, (len(files), expected_count)
required = {
    'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320',
    'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320_24FPS',
    'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_120FPS',
    'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_60FPS',
    'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_30FPS',
    'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080_120FPS',
    'BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080_60FPS',
    'SUPPORT_PRO_VIDEO_8K', 'SUPPORT_VIDEO_HDR', 'SUPPORT_AUTO_HDR_MENU',
    'SUPPORT_PRO_VIDEO_WIDE_LENS_120FPS', 'SUPPORT_PRO_VIDEO_WIDE_LENS_60FPS',
    'SUPPORT_FLASH_IN_WIDE_LENS',
}
backup_root = Path(sys.argv[1]).parent / 'originals'
for xml_file in files:
    parsed = ET.parse(xml_file).getroot()
    entries = {node.get('name'): node for node in parsed.iter() if node.get('name')}
    missing = sorted(required - entries.keys())
    assert not missing, f'{xml_file}: missing {missing}'
    assert all(entries[name].get('value') == 'true' for name in required), xml_file
    relative = xml_file.relative_to(root)
    backup = backup_root / (str(relative) + '.zinerom-original')
    assert backup.is_file(), f'missing backup for {xml_file}'
PY

backup_count=$(find "$tmp/originals" -type f -name '*.zinerom-original' | wc -l)
[[ "$backup_count" -eq "${#source_xmls[@]}" ]]
printf 'PASS: UI-only flags were applied to all %s target camera profiles with distinct originals.\n' "$backup_count"
printf '%s\n' 'This validates XML visibility only; it does not validate camera hardware, kernel, vendor, recording or boot.'
