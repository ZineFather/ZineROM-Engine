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
read -r -a PARTITION_LIST <<< "$PARTITIONS"
declare -A PARTITION_SEEN=()
for partition in "${PARTITION_LIST[@]}"; do
 [[ "$partition" =~ ^[a-z0-9_]+$ ]] || { echo "ERROR: invalid installer partition '$partition'." >&2; exit 1; }
 [[ -z "${PARTITION_SEEN[$partition]:-}" ]] || { echo "ERROR: duplicate installer partition '$partition'." >&2; exit 1; }
 PARTITION_SEEN[$partition]=1
done
if [[ "$OUTPUT_MODE" == recovery-images && ${#PARTITION_LIST[@]} -ne 3 ]]; then
 echo "ERROR: Three-Image Recovery ZIP requires exactly three configured partitions; target '$TARGET_NAME' has ${#PARTITION_LIST[@]}." >&2
 exit 1
fi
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

REPO_ROOT="${ZINEROM_REPO_ROOT:-$(cd "$TARGET_DIR/../.." && pwd)}"
PATCH_CATALOG="${ZINEROM_PATCH_CATALOG:-$REPO_ROOT/ZineROM/configs/patches.conf}"
[[ -s "$PATCH_CATALOG" ]] || { echo "ERROR: patch compatibility catalog is missing." >&2; exit 1; }
declare -A CATALOG_IDS=()
declare -A CATALOG_ORDERS=()
while IFS= read -r catalog_line; do
 catalog_line="$(printf '%s' "$catalog_line" | tr -d '\r')"
 case "$catalog_line" in ''|'#'*) continue ;; esac
 [[ "$(awk -F'|' '{print NF}' <<< "$catalog_line")" -eq 7 ]] || { echo "ERROR: malformed patch catalog row: $catalog_line" >&2; exit 1; }
 IFS='|' read -r catalog_id catalog_devices catalog_generations catalog_deps catalog_conflicts catalog_paths catalog_order <<< "$catalog_line"
 [[ "$catalog_id" =~ ^[A-Z0-9_]+$ ]] || { echo "ERROR: invalid patch id '$catalog_id'." >&2; exit 1; }
 [[ -z "${CATALOG_IDS[$catalog_id]:-}" ]] || { echo "ERROR: duplicate patch id '$catalog_id'." >&2; exit 1; }
 [[ "$catalog_order" =~ ^[0-9]+$ ]] || { echo "ERROR: invalid order for patch '$catalog_id'." >&2; exit 1; }
 [[ -z "${CATALOG_ORDERS[$catalog_order]:-}" ]] || { echo "ERROR: duplicate patch order '$catalog_order'." >&2; exit 1; }
 CATALOG_IDS[$catalog_id]=1
 CATALOG_ORDERS[$catalog_order]="$catalog_id"
done < "$PATCH_CATALOG"
while IFS= read -r catalog_line; do
 catalog_line="$(printf '%s' "$catalog_line" | tr -d '\r')"
 case "$catalog_line" in ''|'#'*) continue ;; esac
 IFS='|' read -r catalog_id catalog_devices catalog_generations catalog_deps catalog_conflicts catalog_paths catalog_order <<< "$catalog_line"
 for ref in ${catalog_deps//,/ } ${catalog_conflicts//,/ }; do
  [[ -z "$ref" ]] && continue
  [[ -n "${CATALOG_IDS[$ref]:-}" ]] || { echo "ERROR: patch '$catalog_id' references unknown patch '$ref'." >&2; exit 1; }
  [[ "$ref" != "$catalog_id" ]] || { echo "ERROR: patch '$catalog_id' cannot depend on or conflict with itself." >&2; exit 1; }
 done
done < "$PATCH_CATALOG"
list_has() { case ",$1," in *",$2,"*) return 0 ;; *) return 1 ;; esac; }
patch_enabled() {
 case "$1" in
  PATCH_FLAG_SECURE) [[ "$(printenv PATCH_FLAG_SECURE 2>/dev/null || true)" == true || "$(printenv PATCH_FLAG_SECURE 2>/dev/null || true)" == True ]] ;;
  PATCH_SECURE_FOLDER) [[ "$(printenv PATCH_SECURE_FOLDER 2>/dev/null || true)" == true || "$(printenv PATCH_SECURE_FOLDER 2>/dev/null || true)" == True ]] ;;
  PATCH_BLUETOOTH_LIBRARY) [[ "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == true || "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == True ]] ;;
  APPLY_CUSTOM_FEATURES) [[ "$(printenv ADD_CUSTOM_FEATURES 2>/dev/null || true)" == true || "$(printenv ADD_CUSTOM_FEATURES 2>/dev/null || true)" == True ]] ;;
  PATCH_SELINUX|DISABLE_SECURITY) return 0 ;;
  *) return 1 ;;
 esac
}
PATCH_STATUS=""
PREVIOUS_ORDER=0
for patch in APPLY_CUSTOM_FEATURES PATCH_FLAG_SECURE PATCH_SECURE_FOLDER PATCH_BLUETOOTH_LIBRARY PATCH_SELINUX DISABLE_SECURITY; do
 patch_enabled "$patch" || continue
 row="$(awk -F'|' -v id="$patch" '$1 == id { print; exit }' "$PATCH_CATALOG")"
 [[ -n "$row" ]] || { echo "ERROR: selected patch '$patch' has no compatibility declaration." >&2; exit 1; }
 IFS='|' read -r patch_id devices generations dependencies conflicts required_paths order <<< "$row"
 list_has "$devices" "$TARGET_NAME" || { echo "ERROR: patch '$patch' does not support target '$TARGET_NAME' (supports: $devices)." >&2; exit 1; }
 list_has "$generations" "$REQUESTED_UI" || { echo "ERROR: patch '$patch' does not support One UI $REQUESTED_UI (supports: $generations)." >&2; exit 1; }
 [[ "$order" =~ ^[0-9]+$ ]] || { echo "ERROR: patch '$patch' has an invalid order '$order'." >&2; exit 1; }
 (( order > PREVIOUS_ORDER )) || { echo "ERROR: patch order conflict at '$patch' (order $order follows $PREVIOUS_ORDER)." >&2; exit 1; }
 PREVIOUS_ORDER="$order"
 for dependency in ${dependencies//,/ }; do
  patch_enabled "$dependency" || { echo "ERROR: patch '$patch' requires selected patch '$dependency'." >&2; exit 1; }
 done
 for conflict in ${conflicts//,/ }; do
  patch_enabled "$conflict" && { echo "ERROR: selected patches '$patch' and '$conflict' conflict." >&2; exit 1; }
 done
 for source_path in ${required_paths//,/ }; do
  [[ -e "$FIRMWARE_DIR/$source_path" ]] || { echo "ERROR: patch '$patch' requires source component '$source_path'." >&2; exit 1; }
 done
 PATCH_STATUS="${PATCH_STATUS:+$PATCH_STATUS, }$patch"
done
if [[ "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == true || "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == True ]]; then
 compgen -G "$FIRMWARE_DIR/system/system/apex/com.android.bt*.apex" >/dev/null || {
  echo "ERROR: Bluetooth patch selected but source firmware has no Bluetooth APEX." >&2; exit 1;
 }
fi
PATCH_STATUS="${PATCH_STATUS:-none}"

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
 printf '## Compatibility matrix\n\n| Component | One UI 6.1 | One UI 7 | One UI 8 | One UI 8.5 |\n|---|---|---|---|---|\n'
 printf '| Framework generation |'
 for generation in 6.1 7.0 8.0 8.5; do if [[ "$REQUESTED_UI" == "$generation" ]]; then printf ' source property matched; port unverified |'; else printf ' not selected in this run |'; fi; done
 printf '\n| Kernel, firmware, HAL, VINTF, SELinux | unverified | unverified | unverified | unverified |\n'
 printf '| Patch support | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified |\n\n'
 printf '| Component | Status | Evidence |\n|---|---|---|\n'
 printf '| Framework source | SOURCE MATCH | Selected generation equals extracted build properties; target port remains unverified. |\n'
 printf '| Kernel/config | UNVERIFIED | %s |\n' "$KERNEL"
 printf '| Vendor interface | UNVERIFIED | Target VNDK %s; donor VNDK %s; no compatibility declaration exists. |\n' "$VNDK" "$SOURCE_VNDK"
 printf '| Firmware | UNVERIFIED | Donor %s; target-specific firmware requirements are not pinned. |\n' "$SOURCE_FIRMWARE"
 printf '| HAL | UNVERIFIED | VINTF manifest: %s. Presence is not proof of cross-version compatibility. |\n' "$VENDOR_MANIFEST"
 printf '| SELinux | UNVERIFIED | %s |\n' "$SELINUX"
 printf '| Partitions | CONFIGURED | Separate system_ext %s; installer writes %s. Device-side capacities are checked by recovery at install time. |\n' "$SEPARATE_SYSTEM_EXT" "$PARTITIONS"
 printf '| Patch compatibility | DECLARED | Selected patches: %s; generation/device, dependencies, conflicts, order, and source paths checked. Byte-level or hardware behavior remains unverified. |\n' "$PATCH_STATUS"
 printf '| Hardware boot / functions | NOT TESTED | No real-device test is represented by this report. |\n\n'
 printf 'This report does not claim a successful build, installer validation, device boot, or hardware functionality.\n'
} > "$REPORT"
cat "$REPORT"
\\r'}"
 case "$catalog_line" in ''|'#'*) continue ;; esac
 [[ "$(awk -F'|' '{print NF}' <<< "$catalog_line")" -eq 7 ]] || { echo "ERROR: malformed patch catalog row: $catalog_line" >&2; exit 1; }
 IFS='|' read -r catalog_id catalog_devices catalog_generations catalog_deps catalog_conflicts catalog_paths catalog_order <<< "$catalog_line"
 [[ "$catalog_id" =~ ^[A-Z0-9_]+$ ]] || { echo "ERROR: invalid patch id '$catalog_id'." >&2; exit 1; }
 [[ -z "${CATALOG_IDS[$catalog_id]:-}" ]] || { echo "ERROR: duplicate patch id '$catalog_id'." >&2; exit 1; }
 [[ "$catalog_order" =~ ^[0-9]+$ ]] || { echo "ERROR: invalid order for patch '$catalog_id'." >&2; exit 1; }
 [[ -z "${CATALOG_ORDERS[$catalog_order]:-}" ]] || { echo "ERROR: duplicate patch order '$catalog_order'." >&2; exit 1; }
 CATALOG_IDS[$catalog_id]=1
 CATALOG_ORDERS[$catalog_order]="$catalog_id"
done < "$PATCH_CATALOG"
while IFS= read -r catalog_line; do
 catalog_line="${catalog_line%list_has() { case ",$1," in *",$2,"*) return 0 ;; *) return 1 ;; esac; }
patch_enabled() {
 case "$1" in
  PATCH_FLAG_SECURE) [[ "$(printenv PATCH_FLAG_SECURE 2>/dev/null || true)" == true || "$(printenv PATCH_FLAG_SECURE 2>/dev/null || true)" == True ]] ;;
  PATCH_SECURE_FOLDER) [[ "$(printenv PATCH_SECURE_FOLDER 2>/dev/null || true)" == true || "$(printenv PATCH_SECURE_FOLDER 2>/dev/null || true)" == True ]] ;;
  PATCH_BLUETOOTH_LIBRARY) [[ "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == true || "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == True ]] ;;
  APPLY_CUSTOM_FEATURES) [[ "$(printenv ADD_CUSTOM_FEATURES 2>/dev/null || true)" == true || "$(printenv ADD_CUSTOM_FEATURES 2>/dev/null || true)" == True ]] ;;
  PATCH_SELINUX|DISABLE_SECURITY) return 0 ;;
  *) return 1 ;;
 esac
}
PATCH_STATUS=""
PREVIOUS_ORDER=0
for patch in APPLY_CUSTOM_FEATURES PATCH_FLAG_SECURE PATCH_SECURE_FOLDER PATCH_BLUETOOTH_LIBRARY PATCH_SELINUX DISABLE_SECURITY; do
 patch_enabled "$patch" || continue
 row="$(awk -F'|' -v id="$patch" '$1 == id { print; exit }' "$PATCH_CATALOG")"
 [[ -n "$row" ]] || { echo "ERROR: selected patch '$patch' has no compatibility declaration." >&2; exit 1; }
 IFS='|' read -r patch_id devices generations dependencies conflicts required_paths order <<< "$row"
 list_has "$devices" "$TARGET_NAME" || { echo "ERROR: patch '$patch' does not support target '$TARGET_NAME' (supports: $devices)." >&2; exit 1; }
 list_has "$generations" "$REQUESTED_UI" || { echo "ERROR: patch '$patch' does not support One UI $REQUESTED_UI (supports: $generations)." >&2; exit 1; }
 [[ "$order" =~ ^[0-9]+$ ]] || { echo "ERROR: patch '$patch' has an invalid order '$order'." >&2; exit 1; }
 (( order > PREVIOUS_ORDER )) || { echo "ERROR: patch order conflict at '$patch' (order $order follows $PREVIOUS_ORDER)." >&2; exit 1; }
 PREVIOUS_ORDER="$order"
 for dependency in ${dependencies//,/ }; do
  patch_enabled "$dependency" || { echo "ERROR: patch '$patch' requires selected patch '$dependency'." >&2; exit 1; }
 done
 for conflict in ${conflicts//,/ }; do
  patch_enabled "$conflict" && { echo "ERROR: selected patches '$patch' and '$conflict' conflict." >&2; exit 1; }
 done
 for source_path in ${required_paths//,/ }; do
  [[ -e "$FIRMWARE_DIR/$source_path" ]] || { echo "ERROR: patch '$patch' requires source component '$source_path'." >&2; exit 1; }
 done
 PATCH_STATUS="${PATCH_STATUS:+$PATCH_STATUS, }$patch"
done
if [[ "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == true || "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == True ]]; then
 compgen -G "$FIRMWARE_DIR/system/system/apex/com.android.bt*.apex" >/dev/null || {
  echo "ERROR: Bluetooth patch selected but source firmware has no Bluetooth APEX." >&2; exit 1;
 }
fi
PATCH_STATUS="${PATCH_STATUS:-none}"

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
 printf '## Compatibility matrix\n\n| Component | One UI 6.1 | One UI 7 | One UI 8 | One UI 8.5 |\n|---|---|---|---|---|\n'
 printf '| Framework generation |'
 for generation in 6.1 7.0 8.0 8.5; do if [[ "$REQUESTED_UI" == "$generation" ]]; then printf ' source property matched; port unverified |'; else printf ' not selected in this run |'; fi; done
 printf '\n| Kernel, firmware, HAL, VINTF, SELinux | unverified | unverified | unverified | unverified |\n'
 printf '| Patch support | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified |\n\n'
 printf '| Component | Status | Evidence |\n|---|---|---|\n'
 printf '| Framework source | SOURCE MATCH | Selected generation equals extracted build properties; target port remains unverified. |\n'
 printf '| Kernel/config | UNVERIFIED | %s |\n' "$KERNEL"
 printf '| Vendor interface | UNVERIFIED | Target VNDK %s; donor VNDK %s; no compatibility declaration exists. |\n' "$VNDK" "$SOURCE_VNDK"
 printf '| Firmware | UNVERIFIED | Donor %s; target-specific firmware requirements are not pinned. |\n' "$SOURCE_FIRMWARE"
 printf '| HAL | UNVERIFIED | VINTF manifest: %s. Presence is not proof of cross-version compatibility. |\n' "$VENDOR_MANIFEST"
 printf '| SELinux | UNVERIFIED | %s |\n' "$SELINUX"
 printf '| Partitions | CONFIGURED | Separate system_ext %s; installer writes %s. Device-side capacities are checked by recovery at install time. |\n' "$SEPARATE_SYSTEM_EXT" "$PARTITIONS"
 printf '| Patch compatibility | DECLARED | Selected patches: %s; generation/device, dependencies, conflicts, order, and source paths checked. Byte-level or hardware behavior remains unverified. |\n' "$PATCH_STATUS"
 printf '| Hardware boot / functions | NOT TESTED | No real-device test is represented by this report. |\n\n'
 printf 'This report does not claim a successful build, installer validation, device boot, or hardware functionality.\n'
} > "$REPORT"
cat "$REPORT"
\\r'}"
 case "$catalog_line" in ''|'#'*) continue ;; esac
 IFS='|' read -r catalog_id _ _ catalog_deps catalog_conflicts _ _ <<< "$catalog_line"
 for ref in ${catalog_deps//,/ } ${catalog_conflicts//,/ }; do
  [[ -z "$ref" ]] && continue
  [[ -n "${CATALOG_IDS[$ref]:-}" ]] || { echo "ERROR: patch '$catalog_id' references unknown patch '$ref'." >&2; exit 1; }
  [[ "$ref" != "$catalog_id" ]] || { echo "ERROR: patch '$catalog_id' cannot depend on or conflict with itself." >&2; exit 1; }
 done
done < "$PATCH_CATALOG"
list_has() { case ",$1," in *",$2,"*) return 0 ;; *) return 1 ;; esac; }
patch_enabled() {
 case "$1" in
  PATCH_FLAG_SECURE) [[ "$(printenv PATCH_FLAG_SECURE 2>/dev/null || true)" == true || "$(printenv PATCH_FLAG_SECURE 2>/dev/null || true)" == True ]] ;;
  PATCH_SECURE_FOLDER) [[ "$(printenv PATCH_SECURE_FOLDER 2>/dev/null || true)" == true || "$(printenv PATCH_SECURE_FOLDER 2>/dev/null || true)" == True ]] ;;
  PATCH_BLUETOOTH_LIBRARY) [[ "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == true || "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == True ]] ;;
  APPLY_CUSTOM_FEATURES) [[ "$(printenv ADD_CUSTOM_FEATURES 2>/dev/null || true)" == true || "$(printenv ADD_CUSTOM_FEATURES 2>/dev/null || true)" == True ]] ;;
  PATCH_SELINUX|DISABLE_SECURITY) return 0 ;;
  *) return 1 ;;
 esac
}
PATCH_STATUS=""
PREVIOUS_ORDER=0
for patch in APPLY_CUSTOM_FEATURES PATCH_FLAG_SECURE PATCH_SECURE_FOLDER PATCH_BLUETOOTH_LIBRARY PATCH_SELINUX DISABLE_SECURITY; do
 patch_enabled "$patch" || continue
 row="$(awk -F'|' -v id="$patch" '$1 == id { print; exit }' "$PATCH_CATALOG")"
 [[ -n "$row" ]] || { echo "ERROR: selected patch '$patch' has no compatibility declaration." >&2; exit 1; }
 IFS='|' read -r patch_id devices generations dependencies conflicts required_paths order <<< "$row"
 list_has "$devices" "$TARGET_NAME" || { echo "ERROR: patch '$patch' does not support target '$TARGET_NAME' (supports: $devices)." >&2; exit 1; }
 list_has "$generations" "$REQUESTED_UI" || { echo "ERROR: patch '$patch' does not support One UI $REQUESTED_UI (supports: $generations)." >&2; exit 1; }
 [[ "$order" =~ ^[0-9]+$ ]] || { echo "ERROR: patch '$patch' has an invalid order '$order'." >&2; exit 1; }
 (( order > PREVIOUS_ORDER )) || { echo "ERROR: patch order conflict at '$patch' (order $order follows $PREVIOUS_ORDER)." >&2; exit 1; }
 PREVIOUS_ORDER="$order"
 for dependency in ${dependencies//,/ }; do
  patch_enabled "$dependency" || { echo "ERROR: patch '$patch' requires selected patch '$dependency'." >&2; exit 1; }
 done
 for conflict in ${conflicts//,/ }; do
  patch_enabled "$conflict" && { echo "ERROR: selected patches '$patch' and '$conflict' conflict." >&2; exit 1; }
 done
 for source_path in ${required_paths//,/ }; do
  [[ -e "$FIRMWARE_DIR/$source_path" ]] || { echo "ERROR: patch '$patch' requires source component '$source_path'." >&2; exit 1; }
 done
 PATCH_STATUS="${PATCH_STATUS:+$PATCH_STATUS, }$patch"
done
if [[ "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == true || "$(printenv PATCH_BLUETOOTH_LIBRARY 2>/dev/null || true)" == True ]]; then
 compgen -G "$FIRMWARE_DIR/system/system/apex/com.android.bt*.apex" >/dev/null || {
  echo "ERROR: Bluetooth patch selected but source firmware has no Bluetooth APEX." >&2; exit 1;
 }
fi
PATCH_STATUS="${PATCH_STATUS:-none}"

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
 printf '## Compatibility matrix\n\n| Component | One UI 6.1 | One UI 7 | One UI 8 | One UI 8.5 |\n|---|---|---|---|---|\n'
 printf '| Framework generation |'
 for generation in 6.1 7.0 8.0 8.5; do if [[ "$REQUESTED_UI" == "$generation" ]]; then printf ' source property matched; port unverified |'; else printf ' not selected in this run |'; fi; done
 printf '\n| Kernel, firmware, HAL, VINTF, SELinux | unverified | unverified | unverified | unverified |\n'
 printf '| Patch support | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified |\n\n'
 printf '| Component | Status | Evidence |\n|---|---|---|\n'
 printf '| Framework source | SOURCE MATCH | Selected generation equals extracted build properties; target port remains unverified. |\n'
 printf '| Kernel/config | UNVERIFIED | %s |\n' "$KERNEL"
 printf '| Vendor interface | UNVERIFIED | Target VNDK %s; donor VNDK %s; no compatibility declaration exists. |\n' "$VNDK" "$SOURCE_VNDK"
 printf '| Firmware | UNVERIFIED | Donor %s; target-specific firmware requirements are not pinned. |\n' "$SOURCE_FIRMWARE"
 printf '| HAL | UNVERIFIED | VINTF manifest: %s. Presence is not proof of cross-version compatibility. |\n' "$VENDOR_MANIFEST"
 printf '| SELinux | UNVERIFIED | %s |\n' "$SELINUX"
 printf '| Partitions | CONFIGURED | Separate system_ext %s; installer writes %s. Device-side capacities are checked by recovery at install time. |\n' "$SEPARATE_SYSTEM_EXT" "$PARTITIONS"
 printf '| Patch compatibility | DECLARED | Selected patches: %s; generation/device, dependencies, conflicts, order, and source paths checked. Byte-level or hardware behavior remains unverified. |\n' "$PATCH_STATUS"
 printf '| Hardware boot / functions | NOT TESTED | No real-device test is represented by this report. |\n\n'
 printf 'This report does not claim a successful build, installer validation, device boot, or hardware functionality.\n'
} > "$REPORT"
cat "$REPORT"
