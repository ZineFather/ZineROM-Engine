#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WF="$ROOT/.github/workflows/zinerom-build.yml"

fail() { echo "FAIL: $*" >&2; exit 1; }
need() { grep -Fq -- "$1" "$WF" || fail "Missing workflow contract: $1"; }

for option in \
  ADD_CHINA_SMART_MANAGER \
  ADD_SAMSUNG_FLAGSHIP_APPS \
  ADD_CUSTOM_FEATURES \
  ADD_ZINEROM_INFO_APP \
  ADD_ZINDEX_APP; do
  need "      $option:"
  need "echo \"$option=\${{ inputs.$option }}\""
done

! grep -Fq 'ADD_SAMSUNG_APP_PACK' "$WF" || fail "Legacy combined app-pack toggle must not replace independent controls."

need '      ROM_NAME:'
need 'echo "ROM_NAME=${{ inputs.ROM_NAME }}"'
need '      ADVANCED_SECURITY_PATCHES:'
need 'ADVANCED_SECURITY_PATCHES: ${{ inputs.ADVANCED_SECURITY_PATCHES }}'
need 'PATCH_PRIVATE_SHARE|PATCH_SHARED_USER_ID_BYPASS|LOWER_APK_SIGNATURE_SCHEME|PATCH_KNOX_GUARD|PATCH_SELINUX_COMPAT|DISABLE_SECURITY_FEATURES'

input_count="$(awk '/^permissions:/{exit} /^      [A-Z][A-Z0-9_]+:/{count++} END{print count+0}' "$WF")"
[ "$input_count" -le 25 ] || fail "workflow_dispatch has $input_count inputs; GitHub allows at most 25."

need 'bash ZineROM/engine/install_optional_apps.sh "$FIRM_DIR/$TARGET_DEVICE" "$ADD_ZINEROM_INFO_APP" "$ADD_ZINDEX_APP"'
need 'ADD_ZINEROM_INFO_APP="${ADD_ZINEROM_INFO_APP:-true}"'
need 'ADD_ZINDEX_APP="${ADD_ZINDEX_APP:-false}"'

# Keep all existing output contracts intact while restoring the feature toggles.
need '"DSU System Image"'
need '"Three-Image Recovery ZIP"'
need '"Full Integrated Installer ZIP"'
need 'package_image_bundle.sh'
need 'package_installer.sh'

echo "PASS: independent legacy ZineROM feature toggles are exposed and wired without removing current output modes."
