#!/usr/bin/env bash
set -euo pipefail

usage() { echo "Usage: $0 <enabled:true|false> <camera-feature.xml|target-root>" >&2; exit 2; }
[[ $# -eq 2 ]] || usage
enabled=$1
target=$2
[[ "$enabled" == true || "$enabled" == false ]] || usage

# Disabled mode is a strict no-op, including when the target path is absent.
if [[ "$enabled" == false ]]; then
  exit 0
fi

[[ -e "$target" ]] || { echo "ERROR: target does not exist: $target" >&2; exit 1; }
target=$(realpath -e -- "$target")
if [[ -f "$target" ]]; then
  target_root=$(dirname -- "$target")
  mapfile -d '' files < <(printf '%s\0' "$target")
elif [[ -d "$target" ]]; then
  target_root=$target
  mapfile -d '' files < <(find "$target" -type f -name camera-feature.xml -print0 | sort -z)
else
  echo "ERROR: target must be a regular XML file or directory: $target" >&2
  exit 1
fi

((${#files[@]} > 0)) || { echo "ERROR: no camera-feature.xml found under $target" >&2; exit 1; }

for xml_file in "${files[@]}"; do
  relative_path=${xml_file#"$target_root"/}
  CAMERA_UI_BACKUP_DIR="${CAMERA_UI_BACKUP_DIR:-}" \
  CAMERA_UI_RELATIVE_PATH="$relative_path" \
  python3 - "$xml_file" <<'PY'
import os
import shutil
import stat
import sys
import tempfile
import xml.etree.ElementTree as ET

path = sys.argv[1]
if not os.path.isfile(path):
    raise SystemExit(f"ERROR: not a regular file: {path}")
if not os.access(path, os.R_OK | os.W_OK):
    raise SystemExit(f"ERROR: file must be readable and writable: {path}")
try:
    original_mode = os.stat(path).st_mode
    if not original_mode & (stat.S_IWUSR | stat.S_IWGRP | stat.S_IWOTH):
        raise SystemExit(f"ERROR: file is not writable: {path}")
    tree = ET.parse(path, parser=ET.XMLParser(target=ET.TreeBuilder(insert_comments=True)))
except ET.ParseError as exc:
    raise SystemExit(f"ERROR: malformed XML in {path}: {exc}")
root = tree.getroot()
if root.tag != "resources":
    raise SystemExit(f"ERROR: XML root must be resources in {path}, got {root.tag!r}")

# These are UI-only resolution choices. They are added to each target profile's
# own template XML; they do not add or emulate camera HAL, ISP, sensor or encoder
# capabilities. Existing entries keep their device-specific attributes.
resolution_maps = [
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320",       # 8K / 30 fps label
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320_24FPS",
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160",
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_120FPS",
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_60FPS",
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_3840X2160_30FPS",
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080",
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080_60FPS",
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080_120FPS",
]
ui_flags = [
    "SUPPORT_PRO_VIDEO_8K",
    "SUPPORT_VIDEO_HDR",
    "SUPPORT_AUTO_HDR_MENU",
    "SUPPORT_PRO_VIDEO_WIDE_LENS_120FPS",
    "SUPPORT_PRO_VIDEO_WIDE_LENS_60FPS",
    "SUPPORT_FLASH_IN_WIDE_LENS",
]

entries = {}
for elem in root.iter():
    name = elem.get("name")
    if name:
        entries.setdefault(name, elem)
template = entries.get("BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080")
if template is None:
    raise SystemExit(f"ERROR: required 1920x1080 template is missing in {path}")

for name in resolution_maps:
    elem = entries.get(name)
    if elem is None:
        elem = ET.Element(template.tag, dict(template.attrib))
        elem.set("name", name)
        root.append(elem)
        entries[name] = elem
        supported_modes = elem.get("supported-mode")
        if supported_modes is not None:
            modes = [part.strip() for part in supported_modes.split(",") if part.strip()]
            if "pro_video" not in modes:
                elem.set("supported-mode", ",".join(modes + ["pro_video"]))

        # Apply the same type of high-bandwidth UI conflict guards to new map
        # rows only. Existing target-specific map attributes are preserved.
        if "7680X4320" in name or "120FPS" in name:
            conflicts = ("hdr10", "super-vdis", "object-tracking",
                         "seamless-zoom-support", "physical-zoom-supported",
                         "external-storage-support")
        else:
            conflicts = ("super-vdis", "object-tracking", "seamless-zoom-support")
        for attr in conflicts:
            if attr in elem.attrib:
                elem.set(attr, "false")
    elem.set("value", "true")

for name in ui_flags:
    elem = entries.get(name)
    if elem is None:
        elem = ET.Element("local", {"name": name, "value": "true"})
        root.append(elem)
        entries[name] = elem
    else:
        elem.set("value", "true")

backup_dir = os.environ.get("CAMERA_UI_BACKUP_DIR", "")
relative_path = os.environ.get("CAMERA_UI_RELATIVE_PATH", os.path.basename(path))
if backup_dir:
    backup = os.path.join(backup_dir, relative_path + ".zinerom-original")
else:
    backup = path + ".zinerom-original"
os.makedirs(os.path.dirname(os.path.abspath(backup)), exist_ok=True)
if not os.path.exists(backup):
    shutil.copy2(path, backup)

# Replace atomically only after the complete XML has parsed and transformed.
directory = os.path.dirname(os.path.abspath(path))
fd, temporary = tempfile.mkstemp(prefix=".camera-feature.", dir=directory)
try:
    with os.fdopen(fd, "wb") as out:
        tree.write(out, encoding="utf-8", xml_declaration=True)
        out.flush()
        os.fsync(out.fileno())
    os.chmod(temporary, original_mode & 0o7777)
    os.replace(temporary, path)
except Exception:
    try:
        os.unlink(temporary)
    except FileNotFoundError:
        pass
    raise
PY
done

printf 'Applied experimental UI flags to %s camera-feature.xml file(s).\n' "${#files[@]}"
printf '%s\n' 'WARNING: UI-only flags do not add hardware/ISP/encoder support; unsupported selections may crash Camera or fail recording. Camera app data is not cleared.' >&2
