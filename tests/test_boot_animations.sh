#!/usr/bin/env bash
# Verifies that per-target boot/shutdown animations are used when supplied and
# that the stock animation is preserved when they are not.
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENGINE="$REPO_ROOT/ZineROM/engine/ZineROM.sh"

command -v zip >/dev/null 2>&1 || { echo "zip is required for this test." >&2; exit 1; }
command -v unzip >/dev/null 2>&1 || { echo "unzip is required for this test." >&2; exit 1; }

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-bootanim-test.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT

sed -n '/^APPLY_BOOT_ANIMATIONS() {/,/^}/p' "$ENGINE" > "$TEST_DIR/apply_boot_animations.sh"
grep -q 'APPLY_BOOT_ANIMATIONS' "$TEST_DIR/apply_boot_animations.sh"
# shellcheck disable=SC1090
. "$TEST_DIR/apply_boot_animations.sh"

TARGET="$TEST_DIR/target/A52s"
FIRM="$TEST_DIR/firm"
mkdir -p "$TARGET/media/bootanimation" "$FIRM/system/system/media"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# --- 1. Nothing supplied: the stock animation must survive untouched --------
printf 'stock-boot\n' > "$FIRM/system/system/media/bootanimation.zip"
APPLY_BOOT_ANIMATIONS "$TARGET" "$FIRM" > "$TEST_DIR/absent.log" 2>&1 \
    || fail "APPLY_BOOT_ANIMATIONS failed when no animation was supplied"
cmp -s "$FIRM/system/system/media/bootanimation.zip" <(printf 'stock-boot\n') \
    || fail "stock boot animation was modified when no custom file existed"
grep -q 'bootanimation.zip not supplied; stock animation kept' "$TEST_DIR/absent.log"

# --- 2. Valid archives are installed ---------------------------------------
mkdir -p "$TEST_DIR/src/boot/part0"
printf '480 800 30\np 1 0 part0\n' > "$TEST_DIR/src/boot/desc.txt"
printf 'frame\n' > "$TEST_DIR/src/boot/part0/frame.png"
( cd "$TEST_DIR/src/boot" && zip -q -0 "$TARGET/media/bootanimation/bootanimation.zip" desc.txt part0/frame.png )
cp "$TARGET/media/bootanimation/bootanimation.zip" "$TARGET/media/bootanimation/shutdownanimation.zip"

APPLY_BOOT_ANIMATIONS "$TARGET" "$FIRM" > "$TEST_DIR/present.log" 2>&1 \
    || fail "APPLY_BOOT_ANIMATIONS failed with valid archives"
cmp -s "$FIRM/system/system/media/bootanimation.zip" "$TARGET/media/bootanimation/bootanimation.zip" \
    || fail "custom boot animation was not copied into the image"
cmp -s "$FIRM/system/system/media/shutdownanimation.zip" "$TARGET/media/bootanimation/shutdownanimation.zip" \
    || fail "custom shutdown animation was not copied into the image"
grep -q 'Installed custom bootanimation.zip' "$TEST_DIR/present.log"

# --- 3. A broken archive is a hard failure, not a silent skip --------------
printf 'this is not a zip\n' > "$TARGET/media/bootanimation/bootanimation.zip"
set +e
APPLY_BOOT_ANIMATIONS "$TARGET" "$FIRM" > "$TEST_DIR/broken.log" 2>&1
broken_status=$?
set -e
[ "$broken_status" -ne 0 ] || fail "a corrupt bootanimation.zip was accepted"
grep -q 'is not a valid ZIP archive' "$TEST_DIR/broken.log"

# --- 4. An empty archive is rejected too -----------------------------------
: > "$TARGET/media/bootanimation/bootanimation.zip"
set +e
APPLY_BOOT_ANIMATIONS "$TARGET" "$FIRM" > "$TEST_DIR/empty.log" 2>&1
empty_status=$?
set -e
[ "$empty_status" -ne 0 ] || fail "an empty bootanimation.zip was accepted"

echo "PASS: stock kept when absent, valid animation installed, corrupt/empty rejected."
