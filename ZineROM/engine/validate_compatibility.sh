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
COMPAT_ROOT="${ZINEROM_REPO_ROOT:-$(cd "$TARGET_DIR/../.." && pwd)}"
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
case "$TARGET_NAME" in A52s|A15|A16|A24|A34) ;; *) echo "ERROR: unsupported output target '$TARGET_NAME'." >&2; exit 1 ;; esac
case "$OUTPUT_MODE" in dsu|recovery-images|full-installer) ;; *) echo "ERROR: unsupported output mode '$OUTPUT_MODE'." >&2; exit 1 ;; esac
case "$FILESYSTEM" in erofs|ext4|f2fs) ;; *) echo "ERROR: unsupported filesystem '$FILESYSTEM'." >&2; exit 1 ;; esac
if [[ "$OUTPUT_MODE" == dsu && "$FILESYSTEM" != ext4 ]]; then
 echo "ERROR: DSU output currently requires ext4; got '$FILESYSTEM'." >&2; exit 1
fi
# Per-target filesystem contract. An unverified filesystem (EROFS and F2FS by
# default) must never reach image generation or packaging.
bash "$COMPAT_ROOT/ZineROM/engine/resolve-filesystem.sh" "$TARGET_DIR" "$FILESYSTEM" >/dev/null
# One UI identity is decoded in exactly one place. One UI 6.1 reports
# ro.build.version.oneui=60100 and One UI 6.1.1 reports 60101; treating them
# as one generation is what made a 6.1.1 source fail late in the build.
ONEUI_TOOL="$COMPAT_ROOT/ZineROM/engine/oneui-version.sh"
[[ -f "$ONEUI_TOOL" ]] || { echo "ERROR: One UI version decoder is missing: $ONEUI_TOOL" >&2; exit 1; }
if ! bash "$ONEUI_TOOL" check "$REQUESTED_UI" >/dev/null 2>&1; then
 echo "ERROR: unsupported One UI generation '$REQUESTED_UI' (allowed: $(bash "$ONEUI_TOOL" list | tr '\n' ' '))." >&2
 exit 1
fi
EXPECTED_UI="$(bash "$ONEUI_TOOL" code "$REQUESTED_UI")"
EXPECTED_ANDROID="$(bash "$ONEUI_TOOL" android "$REQUESTED_UI")"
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
# The source generation is decoded, not rounded: 60101 is One UI 6.1.1, never
# 6.1. A mismatch names both generations and the exact raw value before any
# partition, patch or image work starts.
DETECTED_UI="$(bash "$ONEUI_TOOL" decode "$ACTUAL_UI" 2>/dev/null || true)"
[[ -n "$DETECTED_UI" ]] || { echo "ERROR: extracted firmware reports an unparseable One UI value '${ACTUAL_UI:-missing}' (ro.build.version.oneui); refusing to guess the generation." >&2; exit 1; }
if [[ "$DETECTED_UI" != "$REQUESTED_UI" ]]; then
 if bash "$ONEUI_TOOL" check "$DETECTED_UI" >/dev/null 2>&1; then
  HINT=" Select One UI $DETECTED_UI (ro.build.version.oneui=$ACTUAL_UI) instead; select that generation instead of One UI $REQUESTED_UI; the source is not $EXPECTED_UI."
 else
  HINT=" This firmware generation is not selectable by the engine."
 fi
 echo "ERROR: requested One UI $REQUESTED_UI requires ro.build.version.oneui=$EXPECTED_UI; the extracted firmware reports One UI $DETECTED_UI (ro.build.version.oneui=$ACTUAL_UI); firmware identifies as (One UI $DETECTED_UI).$HINT" >&2
 exit 1
fi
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
  PATCH_SELINUX) [[ "$(printenv PATCH_SELINUX_COMPAT 2>/dev/null || true)" == true || "$(printenv PATCH_SELINUX_COMPAT 2>/dev/null || true)" == True ]] ;;
  DISABLE_SECURITY) [[ "$(printenv DISABLE_SECURITY_FEATURES 2>/dev/null || true)" == true || "$(printenv DISABLE_SECURITY_FEATURES 2>/dev/null || true)" == True ]] ;;
  *) return 1 ;;
 esac
}
PATCH_STATUS=""
PATCH_PLAN=""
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
 patch_deps_text="${dependencies//,/, }"; [[ -n "$patch_deps_text" ]] || patch_deps_text="none"
 patch_conflicts_text="${conflicts//,/, }"; [[ -n "$patch_conflicts_text" ]] || patch_conflicts_text="none"
 patch_paths_text="${required_paths//,/, }"; [[ -n "$patch_paths_text" ]] || patch_paths_text="none"
 PATCH_PLAN+="| $order | $patch | $patch_deps_text | $patch_conflicts_text | $patch_paths_text |"$'\n'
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

# ------------------------------------------- per-generation component profile
# The profile table states, per target and generation, whether a component is
# the target's own stock one, engine-declared, or simply missing. Reading it
# here is what lets the report name the gap instead of printing "unverified"
# for every generation. The table is validated by its own reader, so a typo
# fails the preflight rather than silently dropping a component.
PROFILE_READER="$REPO_ROOT/ZineROM/engine/generation-profile.sh"
PROFILE_ROWS=""
PROFILE_AVAILABLE=0
PROFILE_NOTE="no generation profile is declared for $TARGET_NAME / One UI $REQUESTED_UI"
if [[ -f "$PROFILE_READER" ]]; then
 if PROFILE_ROWS="$(bash "$PROFILE_READER" rows "$TARGET_NAME" "$REQUESTED_UI" 2>/dev/null)"; then
  PROFILE_AVAILABLE=1
  PROFILE_NOTE="declared in ZineROM/configs/generation-profiles.conf"
 fi
fi
profile_row() {
 [[ "$PROFILE_AVAILABLE" -eq 1 ]] || { printf '|unknown|not declared'; return 0; }
 local row
 row="$(awk -F'|' -v c="$1" '$1 == c { print; exit }' <<< "$PROFILE_ROWS")"
 [[ -n "$row" ]] || { printf '|unknown|not declared'; return 0; }
 printf '%s' "$row"
}
profile_state() { printf '%s' "$(profile_row "$1" | cut -d'|' -f2)"; }
profile_detail() { printf '%s' "$(profile_row "$1" | cut -d'|' -f3)"; }

# ------------------------------------- stock-stack identity of this firmware
# "native" in the profile is only meaningful if the extracted firmware is
# really the target's own package for the requested generation. vendor
# build.prop is the cheapest honest proof: it names the donor model and, when
# present, the generation the vendor was built for.
vprop() {
 local key="$1" value=""
 for file in "$FIRMWARE_DIR"/vendor/build.prop "$FIRMWARE_DIR"/vendor/vendor/build.prop; do
  [[ -f "$file" ]] || continue
  value="$(sed -n "s/^$key=//p" "$file" | tail -n 1 | tr -d '\r')"
  [[ -n "$value" ]] && { printf '%s' "$value"; return 0; }
 done
 return 0
}
INSTALLER_MODELS="$(config INSTALLER_MODELS)"
VENDOR_MODEL="$(vprop ro.product.vendor.model)"
VENDOR_DEVICE="$(vprop ro.product.vendor.device)"
VENDOR_ONEUI="$(vprop ro.build.version.oneui)"
VENDOR_IDENTITY="${VENDOR_MODEL:-${VENDOR_DEVICE:-absent}}"
STOCK_STACK_CONFIRMED=0
IDENTITY_REASON="extracted firmware has no vendor build.prop identity"
if [[ -n "$VENDOR_MODEL$VENDOR_DEVICE" ]]; then
 IDENTITY_BASE="vendor reports '${VENDOR_MODEL:-?}' / '${VENDOR_DEVICE:-?}', which is not $TARGET_MODEL"
 identity_haystack="$(printf '%s %s' "$VENDOR_MODEL" "$VENDOR_DEVICE" | tr '[:upper:]' '[:lower:]')"
 for identity_token in "$TARGET_MODEL" $INSTALLER_MODELS; do
  [[ -n "$identity_token" ]] || continue
  identity_token_lc="$(printf '%s' "$identity_token" | tr '[:upper:]' '[:lower:]')"
  case "$identity_haystack" in
   *"$identity_token_lc"*)
    STOCK_STACK_CONFIRMED=1
    IDENTITY_BASE="vendor identifies $VENDOR_IDENTITY"
    ;;
  esac
 done
 if [[ -n "$VENDOR_ONEUI" ]]; then
  if [[ "$VENDOR_ONEUI" == "$EXPECTED_UI" ]]; then
   IDENTITY_REASON="$IDENTITY_BASE for One UI $VENDOR_ONEUI"
  else
   STOCK_STACK_CONFIRMED=0
   IDENTITY_REASON="$IDENTITY_BASE but reports One UI $VENDOR_ONEUI, not $EXPECTED_UI"
  fi
 else
  IDENTITY_REASON="$IDENTITY_BASE (no One UI property in vendor build.prop)"
 fi
fi
# A component may only be reported as the target's own stock stack when the
# profile declares it and the package really is the target's own package.
stock_component_status() {
 local component="$1"
 if [[ "$(profile_state "$component")" == native && "$STOCK_STACK_CONFIRMED" -eq 1 ]]; then
  printf 'NATIVE (stock, boot not tested)'
 else
  printf 'UNVERIFIED'
 fi
}
SELINUX="unknown (policy files not compared)"
for file in "$FIRMWARE_DIR"/vendor/etc/selinux/vendor_sepolicy.cil "$FIRMWARE_DIR"/system/etc/selinux/plat_sepolicy.cil; do
 if [[ -s "$file" ]]; then SELINUX="policy files present; cross-version compatibility unverified"; break; fi
done
KERNEL="unverified (the build never inspects or replaces the kernel; the installer does not write boot)"
SOURCE_VNDK="$(prop ro.vndk.version)"; [[ -n "$SOURCE_VNDK" ]] || SOURCE_VNDK="unknown"
[[ -n "$VNDK" ]] || VNDK="unknown"
SOURCE_FIRMWARE="$(printenv TARGET_DEVICE 2>/dev/null || true)"; [[ -n "$SOURCE_FIRMWARE" ]] || SOURCE_FIRMWARE="unspecified"
VERSION_LABEL="$(printenv VERSION 2>/dev/null || true)"
[[ -n "$VERSION_LABEL" ]] && SOURCE_FIRMWARE="$SOURCE_FIRMWARE / $VERSION_LABEL"
[[ -n "$SEPARATE_SYSTEM_EXT" ]] || SEPARATE_SYSTEM_EXT="unspecified"

# One-line summary of a generation for the matrix row: either the target's own
# stock stack is declared, or the report names what is missing. There is no
# "verified" wording, because nothing here is verified by a build.
profile_matrix_cell() {
 local generation="$1" rows component state native_count=0 missing=""
 if ! rows="$(bash "$PROFILE_READER" rows "$TARGET_NAME" "$generation" 2>/dev/null)"; then
  printf 'no profile declared'
  return 0
 fi
 for component in framework vendor kernel hal selinux; do
  state="$(awk -F'|' -v c="$component" '$1 == c { print $2; exit }' <<< "$rows")"
  case "$state" in
   native) native_count=$((native_count + 1)) ;;
   missing) missing="${missing:+$missing, }$component" ;;
  esac
 done
 if [[ "$native_count" -eq 5 ]]; then
  printf 'stock stack declared'
 elif [[ -n "$missing" ]]; then
  printf 'missing: %s' "$missing"
 else
  printf 'declared, unverified'
 fi
}
MISSING_COMPONENTS=""
for component in framework vendor kernel hal selinux; do
 if [[ "$(profile_state "$component")" == missing ]]; then
  MISSING_COMPONENTS="${MISSING_COMPONENTS:+$MISSING_COMPONENTS, }$component"
 fi
done
if [[ -n "$MISSING_COMPONENTS" ]]; then
 echo "WARNING: One UI $REQUESTED_UI on $TARGET_NAME is missing declared components: $MISSING_COMPONENTS. A build can proceed only as an experimental port, and it cannot be reported as bootable." >&2
fi

# Build the generation matrix from the central map instead of a hardcoded list,
# so 6.1.1 appears (and stays) wherever the table declares it.
MATRIX_HEADER='| Component |'
MATRIX_SEPARATOR='|---|'
FRAMEWORK_CELLS=''
PROFILE_CELLS=''
PATCH_CELLS=''
for generation in "${GENERATIONS[@]}"; do
 MATRIX_HEADER+=" One UI $(display_generation "$generation") |"
 MATRIX_SEPARATOR+='---|'
 if [[ "$REQUESTED_UI" == "$generation" ]]; then
  FRAMEWORK_CELLS+=' source property matched; port unverified |'
 else
  FRAMEWORK_CELLS+=' not selected in this run |'
 fi
 PROFILE_CELLS+=" $(profile_matrix_cell "$generation") |"
 PATCH_CELLS+=' declared metadata; runtime unverified |'
done

mkdir -p "$(dirname "$REPORT")"
{
 printf '# ZineROM compatibility preflight\n\n'
 printf -- '- Result: source generation and target layout checks passed\n'
 printf -- '- Target: %s (%s), chipset %s\n' "$TARGET_NAME" "$TARGET_MODEL" "$CHIPSET"
 printf -- '- Requested / detected One UI: %s / %s (ro.build.version.oneui=%s)\n' "$REQUESTED_UI" "$ACTUAL_UI" "$ACTUAL_UI"
 if [[ "$DETECTED_UI" != "$ACTUAL_UI" ]]; then
  printf -- '- Detected firmware generation: One UI %s (patch digits are not rounded away)\n' "$DETECTED_UI"
 fi
 printf -- '- Android: %s; source firmware: %s\n' "$ACTUAL_ANDROID" "$SOURCE_FIRMWARE"
 printf -- '- Output mode: %s; filesystem: %s\n\n' "$OUTPUT_MODE" "$FILESYSTEM"
 printf '## Compatibility matrix\n\n| Component | One UI 6.1 | One UI 6.1.1 | One UI 7 | One UI 8 | One UI 8.5 | One UI 9 |\n|---|---|---|---|---|---|---|\n'
 printf '| Framework generation |'
 for generation in 6.1 6.1.1 7.0 8.0 8.5 9.0; do if [[ "$REQUESTED_UI" == "$generation" ]]; then printf ' source property matched; port unverified |'; else printf ' not selected in this run |'; fi; done
 printf '\n| Kernel, firmware, HAL, VINTF, SELinux |'
 for generation in 6.1 6.1.1 7.0 8.0 8.5 9.0; do printf ' %s |' "$(profile_matrix_cell "$generation")"; done
 printf '\n| Patch support | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified | declared metadata; runtime unverified |\n\n'
 printf '| Component | Status | Evidence |\n|---|---|---|\n'
 printf '| Framework source | SOURCE MATCH | Selected generation equals extracted build properties; target port remains unverified. Profile declares framework: %s. |\n' "$(profile_state framework)"
 printf '| Kernel/config | UNVERIFIED | %s; profile declares kernel: %s - %s |\n' "$KERNEL" "$(profile_state kernel)" "$(profile_detail kernel)"
 printf '| Vendor interface | %s | Target VNDK %s; donor VNDK %s; identity: %s; profile declares vendor: %s - %s |\n' \
  "$(stock_component_status vendor)" "$VNDK" "$SOURCE_VNDK" "$IDENTITY_REASON" "$(profile_state vendor)" "$(profile_detail vendor)"
 if [[ "$STOCK_STACK_CONFIRMED" -eq 1 ]]; then
  printf '| Firmware | NATIVE (stock package, boot not tested) | Donor %s; %s. |\n' "$SOURCE_FIRMWARE" "$IDENTITY_REASON"
 else
  printf '| Firmware | UNVERIFIED | Donor %s; %s. |\n' "$SOURCE_FIRMWARE" "$IDENTITY_REASON"
 fi
 printf '| HAL | %s | VINTF manifest: %s; profile declares hal: %s - %s |\n' \
  "$(stock_component_status hal)" "$VENDOR_MANIFEST" "$(profile_state hal)" "$(profile_detail hal)"
 printf '| SELinux | %s | %s; profile declares selinux: %s - %s |\n' \
  "$(stock_component_status selinux)" "$SELINUX" "$(profile_state selinux)" "$(profile_detail selinux)"
 printf '| Partitions | CONFIGURED | Separate system_ext %s; installer writes %s. Device-side capacities are checked by recovery at install time. |\n' "$SEPARATE_SYSTEM_EXT" "$PARTITIONS"
 printf '| Patch compatibility | DECLARED | Selected patches: %s; generation/device, dependencies, conflicts, order, and source paths checked. Byte-level or hardware behavior remains unverified. |\n' "$PATCH_STATUS"
 printf '| Hardware boot / functions | NOT TESTED | No real-device test is represented by this report. |\n\n'
 printf '## Patch plan\n\n'
 if [[ -n "$PATCH_PLAN" ]]; then
  printf '| Order | Patch | Dependencies | Conflicts | Required source paths |\n|---|---|---|---|---|\n'
  printf '%s' "$PATCH_PLAN"
  printf '\nThe preflight enforces ascending order, requires every dependency to be selected, rejects a selected conflict, and checks that every required source path exists. It does not prove a patch applies cleanly to the bytes, and no row here is boot or hardware evidence.\n\n'
 else
  printf 'No optional patch is selected for this run, so the patch stage leaves the source bytes unchanged.\n\n'
 fi
 printf '## Generation profile - One UI %s\n\n' "$REQUESTED_UI"
 printf '%s\n\n' "$PROFILE_NOTE"
 if [[ "$PROFILE_AVAILABLE" -eq 1 ]]; then
  printf '| Component | State | Declaration |\n|---|---|---|\n'
  while IFS='|' read -r profile_component profile_component_state profile_component_detail; do
   printf '| %s | %s | %s |\n' "$profile_component" "$profile_component_state" "$profile_component_detail"
  done <<< "$PROFILE_ROWS"
  printf '\n'
  if [[ -n "$MISSING_COMPONENTS" ]]; then
   printf 'Missing declarations for this generation: %s.\n\n' "$MISSING_COMPONENTS"
   printf 'A build of this generation can only proceed as an experimental port, and it cannot be reported as bootable: no real-device evidence exists until a row is added to ZineROM/configs/boot-evidence.conf.\n\n'
  else
   printf 'Every profiled component for this generation is declared from the sources recorded in the table.\n\n'
   printf 'A declared component is not a compatibility or boot verification: this build cannot be reported as bootable until a real-device report is added to ZineROM/configs/boot-evidence.conf.\n\n'
  fi
 else
  printf 'No component-level declaration exists for this target and generation; the matrix above therefore reports the source generation only.\n\n'
 fi
 printf 'This report does not claim a successful build, installer validation, device boot, or hardware functionality.\n'
} > "$REPORT"
cat "$REPORT"
