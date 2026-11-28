#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  echo "Usage: $0 <extracted-firmware-root> <target-chipset> <donor-chipset> <asset-cache-dir> <asset-manifest>" >&2
  exit 2
}
[[ $# -eq 5 ]] || usage
firmware_root=$1
target_chipset=${2,,}
donor_chipset=${3,,}
asset_dir=$4
manifest=$5

if [[ "$target_chipset" != *mediatek* && "$target_chipset" != *mtk* ]]; then
  echo "INFO: camera port step skipped; target chipset '$2' is not MediaTek."
  exit 0
fi
if [[ "$donor_chipset" != *qualcomm* && "$donor_chipset" != *snapdragon* ]]; then
  echo "INFO: camera port step skipped; donor chipset '$3' is not verified Qualcomm/Snapdragon."
  exit 0
fi

sys_root="$firmware_root/system/system"
props="$sys_root/build.prop"
base_ff="$sys_root/etc/floating_feature.xml"
[[ -d "$sys_root" && -f "$props" && -f "$base_ff" ]] || { echo "ERROR: extracted system/build.prop or floating_feature.xml missing; no camera files changed." >&2; exit 1; }
android_version=$(sed -n 's/^ro.system.build.version.release=//p' "$props" | head -n1 | tr -d '\r')
[[ "$android_version" =~ ^(14|15|16|17)$ ]] || { echo "ERROR: no pinned MTK camera payload for Android '${android_version:-unknown}'; preserving existing camera files." >&2; exit 1; }
[[ -s "$manifest" ]] || { echo "ERROR: camera asset manifest missing: $manifest" >&2; exit 1; }
IFS='|' read -r manifest_version expected_sha url < <(awk -F'|' -v v="$android_version" '$1 == v {print; exit}' "$manifest")
[[ "$manifest_version" == "$android_version" && "$expected_sha" =~ ^[a-f0-9]{64}$ && "$url" == https://* ]] || { echo "ERROR: no valid pinned camera asset entry for Android $android_version; no camera files changed." >&2; exit 1; }

archive="$asset_dir/MTK_Camera_Files_Android_${android_version}.zip"
mkdir -p "$asset_dir"
if [[ ! -s "$archive" ]] || [[ "$(sha256sum "$archive" | awk '{print $1}')" != "$expected_sha" ]]; then
  tmp_archive="$archive.part.$$"
  rm -f -- "$tmp_archive"
  echo "Downloading pinned MTK camera payload for Android $android_version with TLS verification."
  if ! curl --fail --location --silent --show-error --retry 3 --connect-timeout 30 --output "$tmp_archive" "$url"; then
    rm -f -- "$tmp_archive"
    echo "ERROR: camera payload download failed; preserving all existing camera files." >&2
    exit 1
  fi
  if [[ ! -s "$tmp_archive" ]] || [[ "$(sha256sum "$tmp_archive" | awk '{print $1}')" != "$expected_sha" ]]; then
    rm -f -- "$tmp_archive"
    echo "ERROR: camera payload SHA-256 mismatch; preserving all existing camera files." >&2
    exit 1
  fi
  mv -f -- "$tmp_archive" "$archive"
fi

if ! unzip -tqq "$archive" >/dev/null 2>&1; then
  echo "ERROR: pinned camera asset is not a valid ZIP; preserving all existing camera files." >&2
  exit 1
fi
python3 - "$archive" <<'PY'
import pathlib, sys, zipfile
p=pathlib.PurePosixPath
with zipfile.ZipFile(sys.argv[1]) as z:
    names=z.namelist()
    if not any(n.startswith('system/') for n in names):
        raise SystemExit('ERROR: camera ZIP has no system/ payload.')
    for info in z.infolist():
        name=info.filename
        path=p(name)
        if path.is_absolute() or '..' in path.parts or '\\' in name or name.startswith('/'):
            raise SystemExit(f'ERROR: unsafe path in camera ZIP: {name!r}')
        mode=(info.external_attr >> 16) & 0o170000
        if mode == 0o120000:
            raise SystemExit(f'ERROR: symlink in camera ZIP is not accepted: {name!r}')
    if 'system/etc/floating_feature.xml' not in names:
        raise SystemExit('ERROR: camera ZIP is missing system/etc/floating_feature.xml.')
PY

work=$(mktemp -d "${TMPDIR:-/tmp}/zinerom-camera.XXXXXX")
cleanup() { rm -rf -- "$work"; }
trap cleanup EXIT
if ! unzip -q "$archive" -d "$work"; then
  echo "ERROR: camera ZIP extraction failed; preserving all existing camera files." >&2
  exit 1
fi
patch_ff="$work/system/etc/floating_feature.xml"
[[ -s "$patch_ff" ]] || { echo "ERROR: camera feature fragment is empty; preserving existing files." >&2; exit 1; }

# Build and validate the merged XML in staging. Existing files stay untouched until
# both source XML files have parsed and the merged file has been written successfully.
merged_ff="$work/floating_feature.merged.xml"
python3 - "$base_ff" "$patch_ff" "$merged_ff" <<'PY'
import copy, sys, xml.etree.ElementTree as ET
base_path, patch_path, out_path = sys.argv[1:]
try:
    base_tree=ET.parse(base_path); patch_tree=ET.parse(patch_path)
except (ET.ParseError, OSError) as e:
    raise SystemExit(f'ERROR: cannot parse camera floating_feature.xml: {e}')
base=base_tree.getroot(); patch=patch_tree.getroot()
if base.tag != patch.tag:
    raise SystemExit(f'ERROR: camera feature root mismatch: {base.tag!r} vs {patch.tag!r}')
updates=[node for node in list(patch) if node.tag.startswith('SEC_FLOATING_FEATURE_CAMERA')]
if not updates:
    raise SystemExit('ERROR: pinned camera feature fragment contains no camera keys.')
for update in updates:
    matches=[node for node in list(base) if node.tag == update.tag]
    if matches:
        for node in matches:
            node.text=update.text
            node.attrib.clear(); node.attrib.update(update.attrib)
    else:
        base.append(copy.deepcopy(update))
try:
    ET.indent(base_tree, space='    ')
    base_tree.write(out_path, encoding='UTF-8', xml_declaration=True)
    ET.parse(out_path)
except (ET.ParseError, OSError) as e:
    raise SystemExit(f'ERROR: merged camera XML did not validate: {e}')
PY

# The ZIP's floating_feature.xml is a fragment, not a replacement for the donor
# file. Remove it from staging after merge so a copy failure cannot leave a raw
# fragment in the system image.
rm -f -- "$patch_ff"
# Only after checksum, ZIP-path, archive, and XML validation do we merge staged files.
# We never delete the stock SamsungCamera app, camera data, or existing libraries.
cp -a "$work/system/." "$sys_root/"
install_tmp="$base_ff.zinerom-new.$$"
cp -p -- "$merged_ff" "$install_tmp"
mv -f -- "$install_tmp" "$base_ff"
echo "WARNING: applied the pinned MediaTek camera compatibility payload to a MediaTek target using a Qualcomm donor. This is a best-effort file/config port, not a HAL/ISP conversion or a guarantee the camera will work. Test camera preview, video, sensors, and logs on the exact device before release."
