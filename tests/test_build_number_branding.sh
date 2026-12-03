#!/usr/bin/env bash
# Regression tests for the build number / firmware identity contract.
#
# SHOW_CUSTOM_BUILD_NUMBER=true must preserve the original firmware display ID
# and append the ROM branding; false must leave ro.build.display.id exactly as
# the firmware shipped it. Neither mode may touch firmware provenance, and the
# ROM version must be stored independently.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# ZineROM.sh chmods binary tools at source time; they are not needed for this
# function and may not be present in a lightweight test checkout.
chmod() { :; }
# shellcheck disable=SC1091
source "$ROOT/ZineROM/engine/ZineROM.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/out"

fail() { echo "FAIL: $*" >&2; exit 1; }

make_fw() {
    rm -rf "$TMP/fw"
    mkdir -p "$TMP/fw/system/system" "$TMP/fw/product/etc"
    cat > "$TMP/fw/system/system/build.prop" <<'EOF'
ro.build.display.id=S711BXXU6CXH7
ro.build.id=UP1A.231005.007
ro.build.version.incremental=S711BXXU6CXH7
ro.build.version.security_patch=2025-09-01
ro.build.fingerprint=samsung/dm3qxx/dm3q:14/UP1A.231005.007/S711BXXU6CXH7:user/release-keys
ro.build.PDA=S711BXXU6CXH7
ro.build.version.oneui=60110
ro.system.build.version.release=14
EOF
    cat > "$TMP/fw/product/etc/build.prop" <<'EOF'
ro.build.display.id=S711BXXU6CXH7
EOF
}

read_prop() {
    local file="$1" key="$2"
    sed -n "s/^$key=//p" "$file" | head -n 1 | tr -d '\r'
}

assert_provenance() {
    local dir="$1"
    local system="$dir/system/system/build.prop"
    [[ "$(read_prop "$system" ro.build.id)" == "UP1A.231005.007" ]] || fail "ro.build.id changed."
    [[ "$(read_prop "$system" ro.build.version.incremental)" == "S711BXXU6CXH7" ]] || fail "incremental changed."
    [[ "$(read_prop "$system" ro.build.version.security_patch)" == "2025-09-01" ]] || fail "security patch changed."
    [[ "$(read_prop "$system" ro.build.fingerprint)" == "samsung/dm3qxx/dm3q:14/UP1A.231005.007/S711BXXU6CXH7:user/release-keys" ]] || fail "fingerprint changed."
    [[ "$(read_prop "$system" ro.build.PDA)" == "S711BXXU6CXH7" ]] || fail "PDA changed."
    [[ "$(read_prop "$system" ro.build.version.oneui)" == "60110" ]] || fail "One UI property changed."
}

export ROM_NAME=ZineROM
export ROM_VERSION=4.0
export PORTED_DEVICE_MODEL=SM-S711B
export PORTED_DEVICE_LABEL=S23FE

# ---------------------------------------------------------- true: append only
make_fw
SHOW_CUSTOM_BUILD_NUMBER=true SET_ROM_BUILD_ID "$TMP/fw" > "$TMP/out/true.log"
expected='S711BXXU6CXH7 | ZineROM V4.0 | S23FE'
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.build.display.id)" == "$expected" ]] \
    || fail "system ro.build.display.id was not branded correctly."
[[ "$(read_prop "$TMP/fw/product/etc/build.prop" ro.build.display.id)" == "$expected" ]] \
    || fail "product ro.build.display.id was not branded correctly."
[[ "$CUSTOM_BUILD_ID" == "$expected" ]] || fail "CUSTOM_BUILD_ID does not match the on-device value."
[[ "$ORIGINAL_FIRMWARE_DISPLAY_ID" == "S711BXXU6CXH7" ]] || fail "original display ID was not retained."
[[ "$ZINEROM_ROM_VERSION" == "4.0" ]] || fail "ROM version was not exported independently."
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.zinerom.version)" == "4.0" ]] \
    || fail "ro.zinerom.version was not written."
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.zinerom.firmware.display.id)" == "S711BXXU6CXH7" ]] \
    || fail "the original firmware display ID was not stored independently."
assert_provenance "$TMP/fw"
grep -q 'SHOW_CUSTOM_BUILD_NUMBER=true' "$TMP/out/true.log"

# ------------------------------------------------------- false: preserve exactly
make_fw
SHOW_CUSTOM_BUILD_NUMBER=false SET_ROM_BUILD_ID "$TMP/fw" > "$TMP/out/false.log"
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.build.display.id)" == "S711BXXU6CXH7" ]] \
    || fail "SHOW_CUSTOM_BUILD_NUMBER=false changed ro.build.display.id."
[[ "$(read_prop "$TMP/fw/product/etc/build.prop" ro.build.display.id)" == "S711BXXU6CXH7" ]] \
    || fail "SHOW_CUSTOM_BUILD_NUMBER=false changed product ro.build.display.id."
[[ "$CUSTOM_BUILD_ID" == "S711BXXU6CXH7" ]] || fail "CUSTOM_BUILD_ID is not the preserved firmware ID."
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.zinerom.version)" == "4.0" ]] \
    || fail "the ROM version was not stored independently when branding is off."
assert_provenance "$TMP/fw"

# ------------------------------------------------------------ default: preserve
make_fw
env -u SHOW_CUSTOM_BUILD_NUMBER bash -c '
    cd "$1"; chmod() { :; }; source "$1/ZineROM/engine/ZineROM.sh"
    ROM_NAME=ZineROM ROM_VERSION=4.0 PORTED_DEVICE_MODEL=SM-S711B PORTED_DEVICE_LABEL=S23FE
    SET_ROM_BUILD_ID "$2"
' _ "$ROOT" "$TMP/fw" > "$TMP/out/default.log"
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.build.display.id)" == "S711BXXU6CXH7" ]] \
    || fail "an unset SHOW_CUSTOM_BUILD_NUMBER did not default to preserving the firmware ID."

# --------------------------------------------------------------- invalid value
make_fw
if SHOW_CUSTOM_BUILD_NUMBER=maybe SET_ROM_BUILD_ID "$TMP/fw" > "$TMP/out/invalid.log" 2>&1; then
    fail "an invalid SHOW_CUSTOM_BUILD_NUMBER was accepted."
fi
grep -q 'Invalid SHOW_CUSTOM_BUILD_NUMBER' "$TMP/out/invalid.log"
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.build.display.id)" == "S711BXXU6CXH7" ]] \
    || fail "an invalid option still modified the firmware."

# ------------------------------------------------------------------ idempotent
make_fw
SHOW_CUSTOM_BUILD_NUMBER=true SET_ROM_BUILD_ID "$TMP/fw" >/dev/null
SHOW_CUSTOM_BUILD_NUMBER=true SET_ROM_BUILD_ID "$TMP/fw" >/dev/null
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.build.display.id)" == "$expected" ]] \
    || fail "a second branding pass stacked the suffix."
[[ "$(grep -o ' | ZineROM V' "$TMP/fw/system/system/build.prop" | wc -l | tr -d ' ')" -eq 1 ]] \
    || fail "the branded suffix appears more than once."

# ------------------------------------------------------- missing original ID
rm -rf "$TMP/fw"
mkdir -p "$TMP/fw/system/system"
printf 'ro.build.id=UP1A.231005.007\n' > "$TMP/fw/system/system/build.prop"
if SHOW_CUSTOM_BUILD_NUMBER=true SET_ROM_BUILD_ID "$TMP/fw" > "$TMP/out/missing.log" 2>&1; then
    fail "a firmware with no ro.build.display.id was accepted."
fi
grep -q 'refusing to invent a firmware identifier' "$TMP/out/missing.log"
! grep -q '^ro.build.display.id=' "$TMP/fw/system/system/build.prop" \
    || fail "a firmware identifier was invented."

# ------------------------------------------------ GITHUB_ENV + label fallback
make_fw
GITHUB_ENV="$TMP/out/github_env" SHOW_CUSTOM_BUILD_NUMBER=true PORTED_DEVICE_LABEL= \
    SET_ROM_BUILD_ID "$TMP/fw" >/dev/null
grep -qx 'CUSTOM_BUILD_ID=S711BXXU6CXH7 | ZineROM V4.0 | S711B' "$TMP/out/github_env" \
    || fail "the GITHUB_ENV build ID is wrong or the model fallback did not apply."
grep -qx 'ZINEROM_ROM_VERSION=4.0' "$TMP/out/github_env" \
    || fail "the independent ROM version was not exported to GITHUB_ENV."

# ---------------------------------- BUILD_PROP handles separators and ampersands
make_fw
BUILD_PROP "$TMP/fw" system ro.test.separators 'a | b & c' >/dev/null
[[ "$(read_prop "$TMP/fw/system/system/build.prop" ro.test.separators)" == 'a | b & c' ]] \
    || fail "BUILD_PROP mangled a value containing | or &."

# The stock product partition has no display.id: the engine must not invent one.
make_fw
printf 'ro.product.name=dm3qxx\n' > "$TMP/fw/product/etc/build.prop"
SHOW_CUSTOM_BUILD_NUMBER=true SET_ROM_BUILD_ID "$TMP/fw" >/dev/null
! grep -q '^ro.build.display.id=' "$TMP/fw/product/etc/build.prop" \
    || fail "the engine invented a product ro.build.display.id."

echo "PASS: SHOW_CUSTOM_BUILD_NUMBER=true appends branding, false preserves the original firmware display ID, firmware provenance is unchanged, and the ROM version is stored independently."
