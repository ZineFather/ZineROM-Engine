#!/usr/bin/env bash
set -Eeuo pipefail
usage() { echo "Usage: $0 <target-dir> <firmware-dir> <oneui-generation> <output-mode> <filesystem> <report-path>" >&2; exit 2; }
[[ $# -eq 6 ]] || usage
TARGET_DIR="$1"; FIRMWARE_DIR="$2"; REQUESTED_UI="$3"; OUTPUT_MODE="$4"; FILESYSTEM="$5"; REPORT="$6"
[[ -f "$TARGET_DIR/config" ]] || { echo "ERROR: target config missing: $TARGET_DIR/config" >&2; exit 1; }
[[ -d "$FIRMWARE_DIR" ]] || { echo "ERROR: extracted firmware directory missing: $FIRMWARE_DIR" >&2; exit 1; }
config() { sed -n "s/^$1=//p" "$TARGET_DIR/config" | head -n 1 | tr -d '\r'; }
TARGET_NAME="$(config TARGET_NAME)"; [[ -n "$TARGET_NAME" ]] || TARGET_NAME="$(basename "$TARGET_DIR")"
TARGET_MODEL="$(config TARGET_MODEL)"; [[ -n "$TARGET_MODEL" ]] || TARGET_MODEL="$(config PORTED_DEVICE_MODEL)"
CHIPSET="$(config STOCK_DEVICE_CHIPSET)"; VNDK="$(config STOCK_VNDK_VERSION)"
SEPARATE_SYSTEM_EXT="$(config STOCK_HAS_SEPARATE_SYSTEM_EXT)"
PARTITIONS="$(config INSTALLER_PARTITIONS)"; [[ -n "$PARTITIONS" ]] || PARTITIONS="system product"
[[ -n "$TARGET_MODEL" ]] || { echo "ERROR: target has no exact model identity." >&2; exit 1; }
case "$TARGET_NAME" in A52s|A15|A16|A24) ;; *) echo "ERROR: unsupported output target '$TARGET_NAME'." >&2; exit 1 ;; esac
case "$REQUESTED_UI" in 6.1|7.0|8.0|8.5) ;; *) echo "ERROR: unsupported One UI generation '$REQUESTED_UI'." >&2; exit 1 ;; esac
case "$OUTPUT_MODE" in dsu|recovery-images|full-installer) ;; *) echo "ERROR: unsupported output mode '$OUTPUT_MODE'." >&2; exit 1 ;; esac
case "$FILESYSTEM" in erofs|ext4|f2fs) ;; *) echo "ERROR: unsupported filesystem '$FILESYSTEM'." >&2; exit 1 ;; esac
if [[ "$OUTPUT_MODE" == dsu && "$FILESYSTEM" != ext4 ]]; then
 echo "ERROR: DSU output currently requires ext4; got '$FILESYSTEM'." >&2; exit 1
fi
case "$REQUESTED_UI" in
 6.1) EXPECTED_UI=61000; EXPECTED_ANDROID=14 ;;
 7.0) EXPECTED_UI=70000; EXPECTED_ANDROID=15 ;;
 8.0) EXPECTED_UI=80000; EXPECTED_ANDROID=16 ;;
 8.5) EXPECTED_UI=80500; EXPECTED_ANDROID=16 ;;
esac
prop() {
 local key="$1" value=""
 for file in "$FIRMWARE_DIR"/system/system/build.prop "$FIRMWARE_DIR"/system/build.prop "$FIRMWARE_DIR"/product/build.prop "$FIRMWARE_DIR"/vendor/build.prop; do
  [[ -f "$file" ]] || continue
  value="$(sed -n "s/^$key=//p" "$file" | tail -n 1 | tr -d '\r')"
  [[ -n "$value" ]] && { printf '%s' "$value"; return 0; }
 done
 return 0
}
ACTUAL_UI="$(prop ro.build.version.oneui)"
ACTUAL_ANDROID="$(prop ro.system.build.version.release)"
[[ -n "$ACTUAL_ANDROID" ]] || ACTUAL_ANDROID="$(prop ro.build.version.release)"
[[ "$ACTUAL_UI" == "$EXPECTED_UI" ]] || { echo "ERROR: requested One UI $REQUESTED_UI requires ro.build.version.oneui=$EXPECTED_UI; extracted firmware reports '$ACTUAL_UI'." >&2; exit 1; }
[[ "$ACTUAL_ANDROID" == "$EXPECTED_ANDROID" ]] || { echo "ERROR: requested One UI $REQUESTED_UI expects Android $EXPECTED_ANDROID; extracted firmware reports '$ACTUAL_ANDROID'." >&2; exit 1; }
if [[ "$TARGET_NAME" == A52s && "$CHIPSET" != Qualcomm ]]; then
 echo "ERROR: A52s target must identify the Snapdragon platform as Qualcomm; got '$CHIPSET'." >&2; exit 1
fi
case "$SEPARATE_SYSTEM_EXT:$PARTITIONS" in
 TRUE:*system_ext*) ;;
 TRUE:*) echo "ERROR: $TARGET_NAME declares a separate system_ext partition but installer partitions omit it." >&2; exit 1 ;;
 FALSE:*system_ext*) echo "ERROR: $TARGET_NAME has no separate system_ext partition but installer config includes it." >&2; exit 1 ;;
 FALSE:*|:*) ;;
esac
VENDOR_MANIFEST="missing"
for file in "$FIRMWARE_DIR"/vendor/etc/vintf/manifest.xml "$FIRMWARE_DIR"/vendor/manifest.xml; do
 if [[ -s "$file" ]]; then VENDOR_MANIFEST="present (not compatibility-tested)"; break; fi
done
SELINUX="unknown (policy files not compared)"
for file in "$FIRMWARE_DIR"/vendor/etc/selinux/vendor_sepolicy.cil "$FIRMWARE_DIR"/system/etc/selinux/plat_sepolicy.cil; do
 if [[ -s "$file" ]]; then SELINUX="policy files present; cross-version compatibility unverified"; break; fi
done
KERNEL="unverified (kernel version/config not declared in target metadata)"
SOURCE_VNDK="$(prop ro.vndk.version)"; [[ -n "$SOURCE_VNDK" ]] || SOURCE_VNDK="unknown"
[[ -n "$VNDK" ]] || VNDK="unknown"
SOURCE_FIRMWARE="$(printenv TARGET_DEVICE 2>/dev/null || true)"; [[ -n "$SOURCE_FIRMWARE" ]] || SOURCE_FIRMWARE="unspecified"
VERSION_LABEL="$(printenv VERSION 2>/dev/null || true)"
[[ -n "$VERSION_LABEL" ]] && SOURCE_FIRMWARE="$SOURCE_FIRMWARE / $VERSION_LABEL"
[[ -n "$SEPARATE_SYSTEM_EXT" ]] || SEPARATE_SYSTEM_EXT="unspecified"
mkdir -p "$(dirname "$REPORT")"
{
 printf '# ZineROM compatibility preflight\n\n'
 printf -- '- Result: source generation and target layout checks passed\n'
 printf -- '- Target: %s (%s), chipset %s\n' "$TARGET_NAME" "$TARGET_MODEL" "$CHIPSET"
 printf -- '- Requested / detected One UI: %s / %s (ro.build.version.oneui=%s)\n' "$REQUESTED_UI" "$ACTUAL_UI" "$ACTUAL_UI"
 printf -- '- Android: %s; source firmware: %s\n' "$ACTUAL_ANDROID" "$SOURCE_FIRMWARE"
 printf -- '- Output mode: %s; filesystem: %s\n\n' "$OUTPUT_MODE" "$FILESYSTEM"
 printf '| Component | Status | Evidence |\n|---|---|---|\n'
 printf '| Framework | MATCH | Selected generation equals extracted build properties; framework components remain source-version specific. |\n'
 printf '| Kernel/config | UNVERIFIED | %s |\n' "$KERNEL"
 printf '| Vendor interface | UNVERIFIED | Target VNDK %s; donor VNDK %s; no compatibility declaration exists. |\n' "$VNDK" "$SOURCE_VNDK"
 printf '| Firmware | UNVERIFIED | Donor %s; target-specific firmware requirements are not pinned. |\n' "$SOURCE_FIRMWARE"
 printf '| HAL | UNVERIFIED | VINTF manifest: %s. Presence is not proof of cross-version compatibility. |\n' "$VENDOR_MANIFEST"
 printf '| SELinux | UNVERIFIED | %s |\n' "$SELINUX"
 printf '| Partitions | CONFIGURED | Separate system_ext %s; installer writes %s. Device-side capacities are checked by recovery at install time. |\n' "$SEPARATE_SYSTEM_EXT" "$PARTITIONS"
 printf '| Patch compatibility | UNVERIFIED | Existing patch options/modules do not declare generation/device compatibility metadata yet. |\n'
 printf '| Hardware boot / functions | NOT TESTED | No real-device test is represented by this report. |\n\n'
 printf 'This report does not claim a successful build, installer validation, device boot, or hardware functionality.\n'
} > "$REPORT"
cat "$REPORT"
