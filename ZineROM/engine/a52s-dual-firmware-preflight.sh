#!/usr/bin/env bash
# Read-only two-firmware evidence collector for Galaxy A52s ports.
# Usage: a52s-dual-firmware-preflight.sh <target-fw-dir> <donor-fw-dir> <oneui> <report.md>
set -Eeuo pipefail
[[ $# -eq 4 ]] || { echo "Usage: $0 <target-fw-dir> <donor-fw-dir> <oneui> <report.md>" >&2; exit 2; }
TARGET_FW="$1"
DONOR_FW="$2"
REQUESTED_UI="$3"
REPORT="$4"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONFIG="$ROOT/target/A52s/config"

[[ -d "$TARGET_FW" && -d "$DONOR_FW" ]] || { echo "ERROR: both extracted firmware directories are required." >&2; exit 1; }
[[ -s "$CONFIG" ]] || { echo "ERROR: target/A52s/config is missing." >&2; exit 1; }
TARGET_MODEL="$(sed -n 's/^TARGET_MODEL=//p' "$CONFIG" | head -n1 | tr -d '\r')"
[[ "$TARGET_MODEL" == "SM-A528B" ]] || { echo "ERROR: expected A52s target model SM-A528B; got '$TARGET_MODEL'." >&2; exit 1; }

ONEUI_HELPER="$ROOT/ZineROM/engine/oneui-generation.sh"
if ! bash "$ONEUI_HELPER" known "$REQUESTED_UI" >/dev/null 2>&1; then
  echo "ERROR: unsupported donor generation '$REQUESTED_UI' (known: $(bash "$ONEUI_HELPER" list | tr '\n' ' '))." >&2
  exit 1
fi
EXPECTED_UI="$(bash "$ONEUI_HELPER" code "$REQUESTED_UI")" || { echo "ERROR: cannot map One UI '$REQUESTED_UI' to ro.build.version.oneui." >&2; exit 1; }
EXPECTED_ANDROID="$(bash "$ONEUI_HELPER" android "$REQUESTED_UI")" || { echo "ERROR: cannot map One UI '$REQUESTED_UI' to an Android release." >&2; exit 1; }
EXPECTED_SDK="$(bash "$ONEUI_HELPER" sdk "$REQUESTED_UI")" || { echo "ERROR: cannot map One UI '$REQUESTED_UI' to an Android SDK." >&2; exit 1; }

prop() {
  local dir="$1" key="$2" file value
  for file in "$dir/system/system/build.prop" "$dir/system/build.prop" "$dir/product/build.prop" "$dir/vendor/build.prop"; do
    [[ -s "$file" ]] || continue
    value="$(sed -n "s/^$key=//p" "$file" | tail -n1 | tr -d '\r')"
    [[ -n "$value" ]] && { printf '%s' "$value"; return 0; }
  done
  return 0
}
first_existing() {
  local path
  for path in "$@"; do [[ -s "$path" ]] && { printf '%s' "$path"; return 0; }; done
  return 1
}
file_sha() { [[ -s "$1" ]] && sha256sum "$1" | awk '{print $1}' || printf 'missing'; }
file_size() { [[ -s "$1" ]] && stat -c '%s' "$1" || printf 'missing'; }

# Confirm firmware identity from extracted properties, not only workflow labels.
DONOR_MODEL="$(prop "$DONOR_FW" ro.product.model)"
[[ -n "$DONOR_MODEL" ]] || DONOR_MODEL="$(prop "$DONOR_FW" ro.product.vendor.model)"
TARGET_FW_MODEL="$(prop "$TARGET_FW" ro.product.model)"
[[ -n "$TARGET_FW_MODEL" ]] || TARGET_FW_MODEL="$(prop "$TARGET_FW" ro.product.vendor.model)"
[[ "$DONOR_MODEL" == "SM-A736B" ]] || {
  echo "ERROR: A73 donor profile requires extracted model SM-A736B; donor reports '${DONOR_MODEL:-missing}'." >&2
  exit 1
}
[[ "$TARGET_FW_MODEL" == "SM-A528B" ]] || {
  echo "ERROR: A52s hardware firmware requires extracted model SM-A528B; target reports '${TARGET_FW_MODEL:-missing}'." >&2
  exit 1
}
[[ -d "$DONOR_FW/system" && -d "$DONOR_FW/product" ]] || {
  echo "ERROR: A73 donor must provide extracted system and product partitions." >&2
  exit 1
}
[[ -d "$TARGET_FW/vendor" && -s "$TARGET_FW/boot.img" ]] || {
  echo "ERROR: A52s target must provide extracted vendor and boot.img hardware components." >&2
  exit 1
}

DONOR_UI="$(prop "$DONOR_FW" ro.build.version.oneui)"
DONOR_ANDROID="$(prop "$DONOR_FW" ro.system.build.version.release)"
[[ -n "$DONOR_ANDROID" ]] || DONOR_ANDROID="$(prop "$DONOR_FW" ro.build.version.release)"
DONOR_SDK="$(prop "$DONOR_FW" ro.build.version.sdk)"
[[ "$DONOR_UI" == "$EXPECTED_UI" ]] || {
  echo "ERROR: selected One UI $REQUESTED_UI expects ro.build.version.oneui=$EXPECTED_UI; donor reports '${DONOR_UI:-missing}'." >&2
  exit 1
}
[[ "$DONOR_ANDROID" == "$EXPECTED_ANDROID" ]] || {
  echo "ERROR: selected One UI $REQUESTED_UI expects Android $EXPECTED_ANDROID; donor reports '${DONOR_ANDROID:-missing}'." >&2
  exit 1
}
[[ "$DONOR_SDK" == "$EXPECTED_SDK" ]] || {
  echo "ERROR: selected One UI $REQUESTED_UI expects SDK $EXPECTED_SDK; donor reports '${DONOR_SDK:-missing}'." >&2
  exit 1
}

VENDOR_DIR="$TARGET_FW/vendor"
ODM_DIR="$TARGET_FW/odm"
VENDOR_MANIFEST="$(first_existing "$VENDOR_DIR/etc/vintf/manifest.xml" "$VENDOR_DIR/manifest.xml" "$ODM_DIR/etc/vintf/manifest.xml" "$ODM_DIR/manifest.xml" || true)"
[[ -n "$VENDOR_MANIFEST" ]] || { echo "ERROR: A52s target firmware has no extracted vendor VINTF manifest." >&2; exit 1; }
SYSTEM_MATRIX="$(first_existing "$DONOR_FW/system/system/etc/vintf/compatibility_matrix.xml" "$DONOR_FW/system/etc/vintf/compatibility_matrix.xml" || true)"
BOOT_IMAGE="$TARGET_FW/boot.img"
DONOR_VNDK="$(prop "$DONOR_FW" ro.vndk.version)"
TARGET_VNDK="$(prop "$TARGET_FW" ro.vndk.version)"
TARGET_SDK="$(prop "$TARGET_FW" ro.vendor.build.version.sdk)"
[[ -n "$TARGET_SDK" ]] || TARGET_SDK="$(prop "$TARGET_FW" ro.build.version.sdk)"
TARGET_ANDROID="$(prop "$TARGET_FW" ro.vendor.build.version.release)"
[[ -n "$TARGET_ANDROID" ]] || TARGET_ANDROID="$(prop "$TARGET_FW" ro.build.version.release)"
TARGET_ONEUI="$(prop "$TARGET_FW" ro.build.version.oneui)"
VENDOR_SEPOLICY="$(first_existing "$VENDOR_DIR/etc/selinux/vendor_sepolicy.cil" "$VENDOR_DIR/etc/selinux/plat_sepolicy.cil" "$ODM_DIR/etc/selinux/odm_sepolicy.cil" || true)"
PLATFORM_SEPOLICY="$(first_existing "$DONOR_FW/system/system/etc/selinux/plat_sepolicy.cil" "$DONOR_FW/system/etc/selinux/plat_sepolicy.cil" || true)"

HAL_SUMMARY="$(python3 - "$VENDOR_MANIFEST" <<'PY'
import sys, xml.etree.ElementTree as ET
path=sys.argv[1]
try:
    root=ET.parse(path).getroot()
    hals=[]
    for hal in root.findall('.//hal'):
        name=(hal.findtext('name') or '').strip()
        versions=[(x.text or '').strip() for x in hal.findall('version')]
        fqnames=[(x.text or '').strip() for x in hal.findall('fqname')]
        if name or fqnames:
            hals.append(name + ((' [' + ','.join(versions) + ']') if versions else '') + ((' {' + ','.join(fqnames) + '}') if fqnames else ''))
    print(f"{len(hals)} HAL declarations")
    for item in hals[:30]:
        print("- " + item)
    if len(hals) > 30:
        print(f"- ... {len(hals)-30} additional declarations")
except Exception as exc:
    print(f"XML_PARSE_ERROR: {exc}", file=sys.stderr)
    raise SystemExit(1)
PY
)" || { echo "ERROR: target vendor VINTF manifest is not valid XML." >&2; exit 1; }

mkdir -p "$(dirname "$REPORT")"
{
  printf '# A52s dual-firmware compatibility preflight\n\n'
  printf -- '- Result: **EVIDENCE COLLECTION PASSED**; compatibility is not certified.\n'
  printf -- '- Target hardware: Galaxy A52s 5G (SM-A528B, a52sxq, Snapdragon 778G / SM7325).\n'
  printf -- '- Donor generation requested / detected: One UI %s / %s (Android %s).\n' "$REQUESTED_UI" "$DONOR_UI" "$DONOR_ANDROID"
  printf -- '- Donor firmware model: %s (extracted identity verified)\n' "$DONOR_MODEL"
  printf -- '- Target firmware model: %s (extracted identity verified)\n\n' "$TARGET_FW_MODEL"
  printf '## Firmware evidence\n\n| Component | A52s target firmware | Donor firmware |\n|---|---|---|\n'
  printf '| Android release | %s | %s |\n' "${TARGET_ANDROID:-unknown}" "$DONOR_ANDROID"
  printf '| Android SDK | %s | %s |\n' "${TARGET_SDK:-unknown}" "$DONOR_SDK"
  printf '| One UI property | %s | %s |\n' "${TARGET_ONEUI:-unknown}" "$DONOR_UI"
  printf '| VNDK version | %s | %s |\n' "${TARGET_VNDK:-unknown}" "${DONOR_VNDK:-unknown}"
  printf '| Target VINTF manifest | present | not used from donor |\n'
  printf '| Kernel boot image | %s bytes; SHA-256 %s | not selected |\n' "$(file_size "$BOOT_IMAGE")" "$(file_sha "$BOOT_IMAGE")"
  printf '| Platform sepolicy | not selected | %s |\n' "${PLATFORM_SEPOLICY:-missing}"
  printf '| Vendor sepolicy | %s | not selected |\n\n' "${VENDOR_SEPOLICY:-missing}"
  printf '## Target vendor HAL declarations\n\n%s\n\n' "$HAL_SUMMARY"
  printf '## Donor system compatibility metadata\n\n'
  if [[ -n "$SYSTEM_MATRIX" ]]; then
    printf -- '- Donor compatibility matrix: %s (present; semantic VINTF compatibility still requires a proper matrix check).\n' "${SYSTEM_MATRIX#"$DONOR_FW"/}"
  else
    printf -- '- Donor compatibility matrix: **missing** in inspected standard locations.\n'
  fi
  printf -- '- Donor partitions extracted: system=%s, product=%s, system_ext=%s.\n' "$([[ -d "$DONOR_FW/system" ]] && echo present || echo missing)" "$([[ -d "$DONOR_FW/product" ]] && echo present || echo missing)" "$([[ -d "$DONOR_FW/system_ext" ]] && echo present || echo missing)"
  printf -- '- A52s hardware partitions extracted: vendor=%s, odm=%s, vendor_dlkm=%s.\n' "$([[ -d "$VENDOR_DIR" ]] && echo present || echo missing)" "$([[ -d "$ODM_DIR" ]] && echo present || echo missing)" "$([[ -d "$TARGET_FW/vendor_dlkm" ]] && echo present || echo missing)"
  printf -- '- Android SDK comparison: %s.\n' "$([[ -n "$TARGET_SDK" && "$TARGET_SDK" == "$DONOR_SDK" ]] && echo 'same declared SDK' || echo 'different or incomplete; API compatibility work is required')"
  printf -- '- VNDK comparison: %s.\n' "$([[ -n "$TARGET_VNDK" && -n "$DONOR_VNDK" && "$TARGET_VNDK" == "$DONOR_VNDK" ]] && echo 'same declared version' || echo 'different or incomplete; compatibility not established')"
  printf -- '- Android release comparison: %s.\n\n' "$([[ -n "$TARGET_ANDROID" && "$TARGET_ANDROID" == "$DONOR_ANDROID" ]] && echo 'same declared release' || echo 'different or incomplete; compatibility not established')"
  printf '## Engineering status\n\n| Area | Status | Evidence |\n|---|---|---|\n'
  printf '| Donor system generation | VERIFIED | Requested generation matches donor build properties. |\n'
  printf '| Android API level | %s | Donor SDK %s; A52s vendor SDK %s. |\n' "$([[ -n "$TARGET_SDK" && "$TARGET_SDK" == "$DONOR_SDK" ]] && echo MATCHED || echo BLOCKED_MISMATCH_OR_UNKNOWN)" "${DONOR_SDK:-unknown}" "${TARGET_SDK:-unknown}"
  printf '| A52s vendor extraction | VERIFIED | Target vendor partition and VINTF manifest were extracted and parsed. |\n'
  printf '| Kernel compatibility | UNVERIFIED | Boot image hash/size recorded; kernel config and runtime ABI were not validated. |\n'
  printf '| VINTF compatibility | UNVERIFIED | HAL declarations collected; full framework/vendor matrix compatibility is not proven. |\n'
  printf '| SELinux compatibility | UNVERIFIED | Policy file presence recorded; policy compatibility was not compiled or tested. |\n'
  printf '| Firmware requirements | UNVERIFIED | No flashable firmware or boot component is generated by this workflow. |\n'
  printf '| Partition capacity / filesystem | UNVERIFIED | No image is flashed or partition is modified. |\n'
  printf '| Device boot / hardware functions | NOT TESTED | No A52s hardware test was performed. |\n\n'
  printf 'This workflow is read-only with respect to device partitions. It does not merge firmware, build a ROM, or produce a flashable package.\n'
} > "$REPORT"
cat "$REPORT"
