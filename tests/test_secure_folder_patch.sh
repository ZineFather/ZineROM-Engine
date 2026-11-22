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

sed -n '/^PATCH_SECURE_FOLDER() {/,/^}/p' "$ROOT/ZineROM/engine/ZineROM.sh" > "$TMP/patch.sh"
[[ -s "$TMP/patch.sh" ]]
# shellcheck disable=SC1090
source "$TMP/patch.sh"

export PATCH_CALLS="$TMP/calls.txt"
: > "$PATCH_CALLS"
TEST_ANDROID_VERSION=17
PATCH_SECURE_FOLDER "$TMP/firmware" "$TMP/services"
grep -Fq 'smali/com/android/server/knox/dar/DarManagerService.smali' "$PATCH_CALLS"
grep -Fq '.method public final isDeviceRootKeyInstalled()Z' "$PATCH_CALLS"
grep -Fq '.method public final isKnoxKeyInstallable()Z' "$PATCH_CALLS"
[[ "$(wc -l < "$PATCH_CALLS")" -eq 2 ]]

: > "$PATCH_CALLS"
TEST_ANDROID_VERSION=16
PATCH_SECURE_FOLDER "$TMP/firmware" "$TMP/services"
grep -Fq 'smali/com/android/server/knox/dar/DarManagerService.smali' "$PATCH_CALLS"
grep -Fq '.method public final isDeviceRootKeyInstalled()Z' "$PATCH_CALLS"
grep -Fq '.method public final isKnoxKeyInstallable()Z' "$PATCH_CALLS"
[[ "$(wc -l < "$PATCH_CALLS")" -eq 2 ]]

echo "PASS: Secure Folder DAR compatibility patch selects the expected Android 16/17 methods."
