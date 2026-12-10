#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WF="$ROOT/.github/workflows/zinerom-build.yml"
RUN_SCRIPT="$ROOT/build/run.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
need() { grep -Fq -- "$1" "$WF" || fail "Missing workflow contract: $1"; }
need_run() { grep -Fq -- "$1" "$RUN_SCRIPT" || fail "Missing local runner contract: $1"; }

for rom in ZineROM HiroROM KryptonROM UN1CA Fred0X1 "Fred's Ports"; do
  grep -Fq -- "$rom" "$WF" || fail "Workflow omits ROM branding choice: $rom"
  grep -Fq -- "$rom" "$RUN_SCRIPT" || fail "Local runner omits ROM branding choice: $rom"
done
need_run 'case "$ROM_NAME" in'

for option in APP_ADDONS INFO_APPS EXPERIMENTAL_FEATURES FIRMWARE_CHIPSET; do
  need "      $option:"
done
need '      CAMERA_ENCHANTMENT:'
need 'case "$APP_ADDONS_INPUT" in'
need 'case "$INFO_APPS_INPUT" in'
need 'case "$EXPERIMENTAL_FEATURES_INPUT" in'
need 'case "$CAMERA_ENCHANTMENT_INPUT" in'
need 'case "$FIRMWARE_CHIPSET_INPUT" in'
need '"No") ENABLE_EXPERIMENTAL_CAMERA_UI=false; ENABLE_NOW_BRIEF_CHECK=false ;;'
need '"Yes") ENABLE_EXPERIMENTAL_CAMERA_UI=true; ENABLE_NOW_BRIEF_CHECK=false ;;'
need '"No + Now Brief Check") ENABLE_EXPERIMENTAL_CAMERA_UI=false; ENABLE_NOW_BRIEF_CHECK=true ;;'
need '"Yes + Now Brief Check") ENABLE_EXPERIMENTAL_CAMERA_UI=true; ENABLE_NOW_BRIEF_CHECK=true ;;'
need '          - "No"'
need '          - "Yes"'
need '          - "No + Now Brief Preserve"'
need '          - "Yes + Now Brief Preserve"'
need 'default: "No + Now Brief Preserve"'
need '          - "Default (Enabled)"'
need '          - "Disabled"'
need 'default: "Default (Enabled)"'
need 'ENABLE_CAMERA_ENCHANTMENT=true'
need 'ENABLE_CAMERA_ENCHANTMENT=false'
need 'if [[ "$ENABLE_CAMERA_ENCHANTMENT" == "true" || "$ENABLE_EXPERIMENTAL_CAMERA_UI" == "true" ]]; then'
need 'ENABLE_NOW_BRIEF_PRESERVE=true'
need 'bash ZineROM/engine/preserve_now_brief.sh save'
need 'bash ZineROM/engine/preserve_now_brief.sh restore'
need 'bash ZineROM/engine/preserve_now_brief.sh verify'
need 'bash ZineROM/engine/apply_camera_ui_flags.sh true "$BUILT_CAMERA"'
need 'bash ZineROM/engine/verify_now_brief.sh "$FIRM_DIR/$TARGET_DEVICE" "$ONE_UI_GENERATION" "$TARGET_MODEL"'
need 'FIRMWARE_CHIPSET=$FIRMWARE_CHIPSET'

! grep -Fq '      ADD_SAMSUNG_APP_PACK:' "$WF" || fail "Legacy combined app-pack toggle must not replace the grouped controls."
! grep -Fq 'inputs.ADD_CHINA_SMART_MANAGER' "$WF" || fail "Old standalone app toggles remain referenced."
! grep -Fq 'inputs.ADD_ZINDEX_APP' "$WF" || fail "Old standalone info-app toggles remain referenced."

input_count="$(awk '/^permissions:/{exit} /^      [A-Z][A-Z0-9_]+:/{count++} END{print count+0}' "$WF")"
[ "$input_count" -le 25 ] || fail "workflow_dispatch has $input_count inputs; GitHub allows at most 25."
need 'bash ZineROM/engine/install_optional_apps.sh "$FIRM_DIR/$TARGET_DEVICE" "$ADD_ZINEROM_INFO_APP" "$ADD_ZINDEX_APP"'
need 'ADD_ZINEROM_INFO_APP="${ADD_ZINEROM_INFO_APP:-true}"'
need 'ADD_ZINDEX_APP="${ADD_ZINDEX_APP:-false}"'
need '"DSU System Image"'
need '"Three-Image Recovery ZIP"'
need '"Full Integrated Installer ZIP"'
need 'package_image_bundle.sh'
need 'package_installer.sh'
# One UI 6.1.1 must be selectable, and the build-number control replaces the old
# manual tethering toggle so the workflow stays within GitHub's 25-input cap.
need '      SHOW_CUSTOM_BUILD_NUMBER:'
need '          - "6.1.1"'
need '8.0|8.5) USE_UI_8_TETHERING_APEX=True ;;'
need 'SHOW_CUSTOM_BUILD_NUMBER=${{ inputs.SHOW_CUSTOM_BUILD_NUMBER }}'
if grep -Fq 'inputs.USE_UI_8_TETHERING_APEX' "$WF"; then
  fail "USE_UI_8_TETHERING_APEX must be derived from the generation, not a dispatch input."
fi
echo "PASS: Camera Enchantment defaults enabled; Now Brief remains optional; workflow_dispatch has $input_count inputs."
