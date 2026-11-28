#!/usr/bin/env bash
set -euo pipefail

usage() { echo "Usage: $0 <enabled:true|false> <camera-feature.xml>" >&2; exit 2; }
[[ $# -eq 2 ]] || usage
enabled=$1
xml_file=$2
[[ "$enabled" == true || "$enabled" == false ]] || usage

# Disabling is deliberately a no-op: it never reads, backs up, or changes the file.
if [[ "$enabled" == false ]]; then
  exit 0
fi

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
    mode = os.stat(path).st_mode
    if not mode & (stat.S_IWUSR | stat.S_IWGRP | stat.S_IWOTH):
        raise SystemExit(f"ERROR: file is not writable: {path}")
    tree = ET.parse(path, parser=ET.XMLParser(target=ET.TreeBuilder(insert_comments=True)))
except ET.ParseError as exc:
    raise SystemExit(f"ERROR: malformed XML: {exc}")
root = tree.getroot()
if root.tag != "resources":
    raise SystemExit(f"ERROR: XML root must be resources, got {root.tag!r}")

# UI exposure only. Resolution entries inherit safe UI metadata from the supplied
# 1920x1080 map template; only their names and enabled values are changed.
map_names = [
    "BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_7680X4320",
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
    "SUPPORT_PRO_VIDEO_WIDE_LENS_60FPS",
    "SUPPORT_PRO_VIDEO_WIDE_LENS_120FPS",
    "SUPPORT_FLASH_IN_WIDE_LENS",
]

entries = {}
for elem in root.iter():
    name = elem.get("name")
    if name:
        entries.setdefault(name, elem)
template = entries.get("BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080")
if template is None:
    raise SystemExit("ERROR: required BACK_CAMCORDER_RESOLUTION_FEATURE_MAP_1920X1080 template is missing")

for name in map_names:
    elem = entries.get(name)
    if elem is None:
        elem = ET.Element(template.tag, dict(template.attrib))
        elem.set("name", name)
        root.append(elem)
        entries[name] = elem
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
backup = os.path.join(backup_dir, os.path.basename(path) + ".zinerom-original") if backup_dir else path + ".zinerom-original"
os.makedirs(os.path.dirname(os.path.abspath(backup)), exist_ok=True)
if not os.path.exists(backup):
    shutil.copy2(path, backup)
# Replace atomically after all validation and transformation have succeeded.
directory = os.path.dirname(os.path.abspath(path))
fd, temporary = tempfile.mkstemp(prefix=".camera-feature.", dir=directory)
try:
    with os.fdopen(fd, "wb") as out:
        tree.write(out, encoding="utf-8", xml_declaration=True)
        out.flush()
        os.fsync(out.fileno())
    os.chmod(temporary, mode & 0o7777)
    os.replace(temporary, path)
except Exception:
    try:
        os.unlink(temporary)
    except FileNotFoundError:
        pass
    raise
PY
printf '%s\n' "WARNING: These are UI-only flags; they do not add hardware/ISP/encoder support and enabling them may cause camera crashes or recording failures." >&2
