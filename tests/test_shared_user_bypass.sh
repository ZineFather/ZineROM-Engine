#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

GET_PROP() {
  printf '%s\n' "${TEST_ANDROID_VERSION:-17}"
}
REPLACE_SMALI_METHOD() {
  printf '%s|%s\n' "$1" "$2" >> "$PATCH_CALLS"
}

sed -n '/^PATCH_APK_SHARED_USER_ID_VERIFICATION() {/,/^}/p' "$ROOT/ZineROM/engine/ZineROM.sh" > "$TMP/patch.sh"
[[ -s "$TMP/patch.sh" ]]
# shellcheck disable=SC1090
source "$TMP/patch.sh"

export PATCH_CALLS="$TMP/calls.txt"
: > "$PATCH_CALLS"
TEST_ANDROID_VERSION=17
PATCH_APK_SHARED_USER_ID_VERIFICATION "$TMP/firmware" "$TMP/services"
grep -Fq 'PackageManagerServiceUtils.smali' "$PATCH_CALLS"
grep -Fq 'canJoinSharedUserId(Ljava/lang/String;Landroid/content/pm/SigningDetails;Lcom/android/server/pm/SharedUserSetting;I)Z' "$PATCH_CALLS"
[[ "$(wc -l < "$PATCH_CALLS")" -eq 1 ]]

: > "$PATCH_CALLS"
TEST_ANDROID_VERSION=16
PATCH_APK_SHARED_USER_ID_VERIFICATION "$TMP/firmware" "$TMP/services"
[[ ! -s "$PATCH_CALLS" ]]

echo "PASS: shared-user bypass is Android 15/17-only and does not affect Android 16."
