#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER="$REPO_ROOT/ZineROM/engine/install_optional_apps.sh"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-apps-test.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT
TARGET_ROOT="$TEST_DIR/target"
SYSTEM_ROOT="$TARGET_ROOT/system/system"
mkdir -p "$SYSTEM_ROOT"
INFO_SOURCE="$REPO_ROOT/ZineROM/patches/mods/Apps/ZineROM-Info/system/system/app/ZineROM-Info/ZineROM-Info-3.3.apk"
ZINDEX_SOURCE="$REPO_ROOT/ZineROM/patches/mods/Apps/ZinDeX/ZinDeX.apk"
PERMISSION_SOURCE="$REPO_ROOT/ZineROM/patches/mods/Apps/ZinDeX/privapp-permissions-zindex.xml"
INFO_DEST="$SYSTEM_ROOT/app/ZineROM-Info/ZineROM-Info.apk"
ZINDEX_DEST="$SYSTEM_ROOT/priv-app/ZinDeX/ZinDeX.apk"
PERMISSION_DEST="$SYSTEM_ROOT/etc/permissions/privapp-permissions-zindex.xml"

bash "$INSTALLER" "$TARGET_ROOT" false false > "$TEST_DIR/none.log"
test ! -e "$INFO_DEST"
test ! -e "$ZINDEX_DEST"
test ! -e "$PERMISSION_DEST"

bash "$INSTALLER" "$TARGET_ROOT" true false > "$TEST_DIR/info.log"
cmp "$INFO_SOURCE" "$INFO_DEST"
test ! -e "$ZINDEX_DEST"
test ! -e "$PERMISSION_DEST"

rm -rf "$SYSTEM_ROOT/app/ZineROM-Info"
bash "$INSTALLER" "$TARGET_ROOT" false true > "$TEST_DIR/zindex.log"
cmp "$ZINDEX_SOURCE" "$ZINDEX_DEST"
cmp "$PERMISSION_SOURCE" "$PERMISSION_DEST"
test ! -e "$INFO_DEST"

rm -rf "$SYSTEM_ROOT/priv-app/ZinDeX" "$PERMISSION_DEST"
bash "$INSTALLER" "$TARGET_ROOT" true true > "$TEST_DIR/both.log"
cmp "$INFO_SOURCE" "$INFO_DEST"
cmp "$ZINDEX_SOURCE" "$ZINDEX_DEST"
cmp "$PERMISSION_SOURCE" "$PERMISSION_DEST"

# The helper must fail if called before partition extraction, not create a fake system tree.
set +e
bash "$INSTALLER" "$TEST_DIR/missing-target" false true > "$TEST_DIR/missing.log" 2>&1
missing_status=$?
set -e
test "$missing_status" -ne 0
grep -q 'Run this helper after EXTRACT_FIRMWARE_IMG' "$TEST_DIR/missing.log"
test ! -e "$TEST_DIR/missing-target"

echo 'PASS: all optional-app toggle combinations, exact APK/allowlist content, and post-extraction guard.'
