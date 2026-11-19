#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

GET_PROP() {
  case "${3:-}" in
    Build.BRAND) printf '%s\n' "${MOCK_BUILD_BRAND:-samsung}" ;;
    ro.build.version.sdk_full) printf '%s\n' "${MOCK_SDK_FULL:-37.0}" ;;
    ro.build.version.sdk) printf '%s\n' "${MOCK_SDK:-37}" ;;
    *) return 0 ;;
  esac
}

sed -n '/^FIX_BLUETOOTH() {/,/^}/p' "$REPO_ROOT/ZineROM/engine/ZineROM.sh" > "$TEST_ROOT/fix_bluetooth.sh"
# shellcheck disable=SC1090
source "$TEST_ROOT/fix_bluetooth.sh"

ZINEROM_DIR="$TEST_ROOT/rom-data"
export ZINEROM_DIR
SOURCE_APEX="$ZINEROM_DIR/patches/mtk/bt-apex/37.0/BT_APEX/system/apex/com.android.bt.apex"
mkdir -p "$(dirname "$SOURCE_APEX")"
printf 'verified-sdk37-apex\n' > "$SOURCE_APEX"

new_target() {
  local root="$1"
  mkdir -p "$root/system/system/apex"
  printf 'stock-apex\n' > "$root/system/system/apex/com.android.bt.apex"
  printf 'stock-btservices\n' > "$root/system/system/apex/com.android.btservices.apex"
}

# Both profile spellings used in the device catalog must match.
target="$TEST_ROOT/device-mediatek"
new_target "$target"
FIX_BLUETOOTH "$target" "Mediatek"
cmp -s "$SOURCE_APEX" "$target/system/system/apex/com.android.bt.apex"
[[ ! -e "$target/system/system/apex/com.android.btservices.apex" ]]
! compgen -G "$target/system/system/apex/*.tmp" >/dev/null

target="$TEST_ROOT/device-mediaTek"
new_target "$target"
FIX_BLUETOOTH "$target" "MediaTek"
cmp -s "$SOURCE_APEX" "$target/system/system/apex/com.android.bt.apex"

# Non-MTK profiles are left untouched.
target="$TEST_ROOT/device-snapdragon"
new_target "$target"
FIX_BLUETOOTH "$target" "Snapdragon"
[[ "$(cat "$target/system/system/apex/com.android.bt.apex")" == 'stock-apex' ]]
[[ -e "$target/system/system/apex/com.android.btservices.apex" ]]

# A missing SDK-specific source must preserve all stock Bluetooth APEX files.
target="$TEST_ROOT/device-missing-payload"
new_target "$target"
ZINEROM_DIR="$TEST_ROOT/no-payloads" FIX_BLUETOOTH "$target" "MediaTek"
[[ "$(cat "$target/system/system/apex/com.android.bt.apex")" == 'stock-apex' ]]
[[ -e "$target/system/system/apex/com.android.btservices.apex" ]]

# Firmware already branded MTK needs no replacement.
target="$TEST_ROOT/device-mtk-brand"
new_target "$target"
MOCK_BUILD_BRAND=MTK FIX_BLUETOOTH "$target" "MediaTek"
[[ "$(cat "$target/system/system/apex/com.android.bt.apex")" == 'stock-apex' ]]
[[ -e "$target/system/system/apex/com.android.btservices.apex" ]]

echo 'PASS: Android 17 MTK Bluetooth APEX selection, chipset normalization, and fail-safe preservation.'
