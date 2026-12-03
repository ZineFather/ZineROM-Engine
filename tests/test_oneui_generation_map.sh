#!/usr/bin/env bash
# Regression tests for the One UI generation map and the One UI 6.1/6.1.1 bug.
#
# The engine used to hardcode `6.1 -> 60100` in several scripts. One UI 6.1.1
# reports 60101, so selecting it was impossible, and firmware-metadata compared
# the label "6.1" against the code "60100" and warned on every correct build.
# These tests pin the single source of truth and every consumer that matters.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$ROOT/ZineROM/engine/oneui-generation.sh"
PREFLIGHT="$ROOT/ZineROM/engine/validate_compatibility.sh"
PROFILE_GUARD="$ROOT/ZineROM/engine/validate-build-profile.sh"
DONOR="$ROOT/ZineROM/engine/resolve-donor.sh"
CSC="$ROOT/ZineROM/engine/resolve-csc.sh"
SAMLORDER="$ROOT/ZineROM/engine/resolve-samloader-version.sh"
PIN_RECORDER="$ROOT/ZineROM/engine/record-samloader-pin.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/out"

fail() { echo "FAIL: $*" >&2; exit 1; }

# --------------------------------------------------------------- central map
bash "$HELPER" validate >/dev/null
[[ "$(bash "$HELPER" code 6.1)" == "60100" ]] || fail "6.1 must map to 60100."
[[ "$(bash "$HELPER" code 6.1.1)" == "60101" ]] || fail "6.1.1 must map to 60101."
[[ "$(bash "$HELPER" android 6.1.1)" == "14" ]] || fail "6.1.1 must be Android 14."
[[ "$(bash "$HELPER" sdk 6.1.1)" == "34" ]] || fail "6.1.1 must be SDK 34."
[[ "$(bash "$HELPER" generation 60100)" == "6.1" ]] || fail "60100 must resolve to 6.1."
[[ "$(bash "$HELPER" generation 60101)" == "6.1.1" ]] || fail "60101 must resolve to 6.1.1."
# 60110 is not a Samsung One UI 6.1.1 value (a real 6.1.1 firmware reports
# 60101); it must never be accepted as 6.1.1 again.
if bash "$HELPER" generation 60110 >/dev/null 2>&1; then
    fail "60110 must not resolve to any generation."
fi
bash "$HELPER" known 6.1.1 >/dev/null || fail "6.1.1 must be known."
if bash "$HELPER" known 6.5 >/dev/null 2>&1; then fail "6.5 must not be known."; fi
bash "$HELPER" list | grep -qx '6.1.1' || fail "the generation list omits 6.1.1."
[[ "$(bash "$HELPER" regex)" == '^(6[.]1|6[.]1[.]1|7[.]0|8[.]0|8[.]5|9[.]0)$' ]] \
    || fail "the generation regex does not include 6.1.1."

# A malformed or ambiguous map must fail closed.
printf '6.1|60100|14|34\n6.1.1|60100|14|34\n' > "$TMP/duplicate-code.conf"
if ZINEROM_ONEUI_GENERATIONS="$TMP/duplicate-code.conf" bash "$HELPER" validate >/dev/null 2>&1; then
    fail "a duplicate One UI code was accepted."
fi
printf '6.1|60100|14\n' > "$TMP/short.conf"
if ZINEROM_ONEUI_GENERATIONS="$TMP/short.conf" bash "$HELPER" validate >/dev/null 2>&1; then
    fail "a short generation row was accepted."
fi

# ------------------------------------------------ compatibility preflight (6.1 vs 6.1.1)
TARGET="$TMP/target"
FW="$TMP/fw"
mkdir -p "$TARGET" "$FW/system/system/apex" "$FW/vendor/etc/vintf" "$FW/vendor/etc/selinux"
cat > "$TARGET/config" <<'EOF'
TARGET_NAME=A52s
TARGET_MODEL=SM-A528B
STOCK_DEVICE_CHIPSET=Qualcomm
STOCK_VNDK_VERSION=30
STOCK_HAS_SEPARATE_SYSTEM_EXT=FALSE
INSTALLER_PARTITIONS=system product
EOF
: > "$FW/vendor/etc/vintf/manifest.xml"
: > "$FW/vendor/etc/selinux/vendor_sepolicy.cil"
cat > "$FW/vendor/build.prop" <<'EOF'
ro.product.vendor.model=SM-A528B
ro.product.vendor.device=a52sxq
ro.build.version.oneui=60100
EOF
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=60100
ro.system.build.version.release=14
ro.vndk.version=30
EOF
export ZINEROM_REPO_ROOT="$ROOT"
unset PATCH_FLAG_SECURE PATCH_SECURE_FOLDER PATCH_BLUETOOTH_LIBRARY \
      ADD_CUSTOM_FEATURES PATCH_SELINUX_COMPAT DISABLE_SECURITY_FEATURES

# 6.1 / 60100 is correct and must not warn or fail.
bash "$PREFLIGHT" "$TARGET" "$FW" 6.1 full-installer ext4 "$TMP/out/61.md" > "$TMP/out/61.log" 2>&1
grep -q 'Requested / detected One UI: 6.1 / 60100' "$TMP/out/61.md"
grep -q 'One UI 6.1.1' "$TMP/out/61.md" || fail "the report matrix omits One UI 6.1.1."
! grep -q 'unsupported One UI generation' "$TMP/out/61.log" || fail "6.1 was rejected."

# 6.1.1 / 60101 is a distinct generation and must be accepted.
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=60101
ro.system.build.version.release=14
ro.vndk.version=30
EOF
ADD_CUSTOM_FEATURES=true bash "$PREFLIGHT" "$TARGET" "$FW" 6.1.1 full-installer ext4 "$TMP/out/611.md" > "$TMP/out/611.log" 2>&1
grep -q 'Requested / detected One UI: 6.1.1 / 60101' "$TMP/out/611.md"
grep -q '| 5 | APPLY_CUSTOM_FEATURES |' "$TMP/out/611.md" \
    || fail "the patch catalog did not accept One UI 6.1.1."

# Selecting 6.1 against a 60101 package must name 6.1.1, not just print numbers.
if bash "$PREFLIGHT" "$TARGET" "$FW" 6.1 full-installer ext4 "$TMP/out/wrong.md" > "$TMP/out/wrong.log" 2>&1; then
    fail "a 6.1 request against 60101 firmware was accepted."
fi
grep -q "(One UI 6.1.1)" "$TMP/out/wrong.log" || fail "the mismatch message does not name One UI 6.1.1."
grep -q 'select that generation instead' "$TMP/out/wrong.log" || fail "the mismatch message is not actionable."

# And the reverse: selecting 6.1.1 against 60100 names 6.1.
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=60100
ro.system.build.version.release=14
ro.vndk.version=30
EOF
if bash "$PREFLIGHT" "$TARGET" "$FW" 6.1.1 full-installer ext4 "$TMP/out/wrong2.md" > "$TMP/out/wrong2.log" 2>&1; then
    fail "a 6.1.1 request against 60100 firmware was accepted."
fi
grep -q "(One UI 6.1)" "$TMP/out/wrong2.log" || fail "the reverse mismatch does not name One UI 6.1."

# ----------------------------------------------------- build-profile guard
bash "$PROFILE_GUARD" A52s 6.1.1 full-installer true > "$TMP/out/guard611.log" 2>&1 \
    || { cat "$TMP/out/guard611.log"; fail "A52s / One UI 6.1.1 was not accepted as experimental."; }
grep -q 'EXPERIMENTAL' "$TMP/out/guard611.log" || fail "6.1.1 was not reported as experimental."
grep -q 'Boot evidence: none' "$TMP/out/guard611.log" || fail "6.1.1 claimed boot evidence."
if bash "$PROFILE_GUARD" A52s 6.1.1 full-installer > "$TMP/out/guard611-noack.log" 2>&1; then
    fail "6.1.1 was accepted without ALLOW_EXPERIMENTAL_PORT."
fi
grep -q 'ALLOW_EXPERIMENTAL_PORT' "$TMP/out/guard611-noack.log"

# ---------------------------------------------------- resolver consumers
# Automatic donor selection has no documented 6.1.1 donor: fail closed.
if bash "$DONOR" A52s 6.1.1 > "$TMP/out/donor.out" 2> "$TMP/out/donor.err"; then
    fail "Automatic donor selection invented a One UI 6.1.1 donor."
fi
grep -q 'no donor model is documented for One UI 6.1.1' "$TMP/out/donor.err"
# An explicit donor is accepted and labelled undocumented, not verified.
[[ "$(bash "$DONOR" A52s 6.1.1 SM-S911B 2> "$TMP/out/donor-explicit.err")" == "SM-S911B" ]] \
    || fail "an explicit 6.1.1 donor was not returned."
grep -q 'undocumented custom donor' "$TMP/out/donor-explicit.err"

# CSC selection accepts the generation and remains fail-closed without a pin.
[[ "$(bash "$CSC" SM-A528B 6.1.1 INS 2>/dev/null)" == "INS" ]] \
    || fail "an explicit 6.1.1 CSC was rejected."
if bash "$CSC" SM-A528B 6.1.1 > "$TMP/out/csc.out" 2> "$TMP/out/csc.err"; then
    fail "CSC selection invented a One UI 6.1.1 pin."
fi
grep -q 'no pinned CSC for SM-A528B / One UI 6.1.1' "$TMP/out/csc.err"

# Recording and resolving an explicit 6.1.1 tuple works; nothing is invented.
PINS="$TMP/pins.conf"
printf '# test catalog\n' > "$PINS"
bash "$PIN_RECORDER" --model SM-S911B --csc EGY --oneui 6.1.1 \
    --version S911BXXU6CXH7/S911BOXM6CXH7/S911BXXU6CXH7 \
    --source-url https://example.invalid/SM-S911B --pins "$PINS" >/dev/null
grep -qx 'SM-S911B|EGY|6.1.1|S911BXXU6CXH7/S911BOXM6CXH7/S911BXXU6CXH7|https://example.invalid/SM-S911B' "$PINS" \
    || fail "the pin recorder did not record One UI 6.1.1."
[[ "$(ZINEROM_SAMLOADER_PINS="$PINS" bash "$SAMLORDER" SM-S911B EGY 6.1.1)" == \
   'S911BXXU6CXH7/S911BOXM6CXH7/S911BXXU6CXH7' ]] \
    || fail "the Samloader resolver did not return the 6.1.1 pin."
if bash "$SAMLORDER" SM-S911B EGY 6.5 >/dev/null 2>&1; then
    fail "the Samloader resolver accepted an unknown generation."
fi

# An unknown generation fails closed everywhere instead of being coerced.
if bash "$PREFLIGHT" "$TARGET" "$FW" 6.5 full-installer ext4 "$TMP/out/unknown.md" > "$TMP/out/unknown.log" 2>&1; then
    fail "the preflight accepted an unknown generation."
fi
grep -q 'unsupported One UI generation' "$TMP/out/unknown.log"

# ----------------------------------------------------- workflow / config wiring
WORKFLOW="$ROOT/.github/workflows/zinerom-build.yml"
grep -Fq -- '          - "6.1.1"' "$WORKFLOW" || fail "the build workflow does not offer One UI 6.1.1."
grep -Fq 'SHOW_CUSTOM_BUILD_NUMBER' "$WORKFLOW" || fail "the build workflow omits SHOW_CUSTOM_BUILD_NUMBER."
grep -Fq 'TARGET_BUILD_LABEL=A52s' "$ROOT/target/A52s/config" || fail "A52s has no compact build label."

echo "PASS: One UI 6.1 and 6.1.1 are mapped once, the preflight accepts and disambiguates them, and every resolver fails closed for unknown or unpinned generations."
