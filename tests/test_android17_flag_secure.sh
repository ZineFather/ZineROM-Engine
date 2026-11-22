#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

GET_PROP() {
  [[ "$3" == "ro.system.build.version.release" ]] || return 0
  printf '%s\n' "${TEST_ANDROID_VERSION:-17}"
}

REPLACE_SMALI_METHOD() {
  printf '%s|%s|' "$1" "$2" >> "$PATCH_CALLS"
  printf '%s' "$3" | tr '\n' ' ' >> "$PATCH_CALLS"
  printf '\n' >> "$PATCH_CALLS"
}

sed -n '/^PATCH_FLAG_SECURE() {/,/^}/p' "$ROOT/ZineROM/engine/ZineROM.sh" > "$TMP/patch_flag_secure.sh"
[[ -s "$TMP/patch_flag_secure.sh" ]]
# shellcheck disable=SC1090
source "$TMP/patch_flag_secure.sh"

FIRM="$TMP/firmware"
WORK="$TMP/services"
mkdir -p "$FIRM" "$WORK"
export PATCH_CALLS="$TMP/calls.txt"

# Android 17 must include the ScreenRecordingCallbackController patch.
TEST_ANDROID_VERSION=17
: > "$PATCH_CALLS"
PATCH_FLAG_SECURE "$FIRM" "$WORK"
grep -Fq "$WORK/smali_classes2/com/android/server/wm/ScreenRecordingCallbackController.smali" "$PATCH_CALLS"
grep -Fq '.method public final dispatchCallbacks(Landroid/util/ArraySet;Z)V' "$PATCH_CALLS"
grep -Fq 'mLastInvokedStateByUid' "$PATCH_CALLS"
[[ "$(wc -l < "$PATCH_CALLS")" -eq 4 ]]

# Android 16 must retain its existing three-method patch set.
TEST_ANDROID_VERSION=16
: > "$PATCH_CALLS"
PATCH_FLAG_SECURE "$FIRM" "$WORK"
if grep -q 'ScreenRecordingCallbackController' "$PATCH_CALLS"; then
  echo "FAIL: Android 16 unexpectedly received the Android 17 callback patch." >&2
  exit 1
fi
[[ "$(wc -l < "$PATCH_CALLS")" -eq 3 ]]

echo "PASS: Android 17 applies the callback patch; Android 16 remains unchanged."
