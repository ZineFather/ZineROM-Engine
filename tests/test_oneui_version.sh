#!/usr/bin/env bash
# Tests for the single One UI version decoder and its wiring into the build
# preflight.
#
# The reported failure: a One UI 6.1.1 source (ro.build.version.oneui=60101)
# was displayed and selected as "6.1", and the build then failed late in the
# pipeline. These tests prove that 6.1 and 6.1.1 are never collapsed, that an
# unknown revision is named instead of guessed, and that the preflight refuses
# a 6.1 request for a 6.1.1 source with the detected generation in the error.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/ZineROM/engine/oneui-version.sh"
COMPAT="$ROOT/ZineROM/engine/validate_compatibility.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
expect_fail() {
    local name="$1" fragment="$2"
    shift 2
    if "$@" > "$TMP/$name.out" 2> "$TMP/$name.err"; then
        fail "$name was accepted"
    fi
    grep -q "$fragment" "$TMP/$name.err" \
        || { cat "$TMP/$name.err" >&2; fail "$name did not report '$fragment'"; }
}

# ------------------------------------------------------------- selectable set
[[ "$(bash "$TOOL" list)" == "6.1 6.1.1 7.0 8.0 8.5 9.0" ]] \
    || fail "the selectable generation list changed unexpectedly"

for generation in 6.1 6.1.1 7.0 8.0 8.5 9.0; do
    bash "$TOOL" check "$generation" >/dev/null || fail "generation '$generation' is not selectable"
    code="$(bash "$TOOL" code "$generation")"
    [[ "$(bash "$TOOL" decode "$code")" == "$generation" ]] \
        || fail "generation '$generation' does not round-trip through its code $code"
    [[ -n "$(bash "$TOOL" android "$generation")" ]] || fail "no Android release for '$generation'"
    [[ -n "$(bash "$TOOL" sdk "$generation")" ]] || fail "no SDK level for '$generation'"
done

[[ "$(bash "$TOOL" label 6.1.1)" == "One UI 6.1.1" ]] || fail "wrong label for 6.1.1"

# -------------------------------------------------- 6.1 and 6.1.1 are distinct
[[ "$(bash "$TOOL" code 6.1)" == "60100" ]] || fail "One UI 6.1 must map to 60100"
[[ "$(bash "$TOOL" code 6.1.1)" == "60101" ]] || fail "One UI 6.1.1 must map to 60101"
[[ "$(bash "$TOOL" decode 60100)" == "6.1" ]] || fail "60100 must decode to 6.1"
[[ "$(bash "$TOOL" decode 60101)" == "6.1.1" ]] || fail "60101 must decode to 6.1.1, not 6.1"
[[ "$(bash "$TOOL" decode 60100)" != "$(bash "$TOOL" decode 60101)" ]] \
    || fail "6.1 and 6.1.1 decode to the same generation"
[[ "$(bash "$TOOL" android 6.1.1)" == "14" ]] || fail "One UI 6.1.1 is Android 14"
[[ "$(bash "$TOOL" sdk 6.1.1)" == "34" ]] || fail "One UI 6.1.1 is SDK 34"
[[ "$(bash "$TOOL" android 7.0)" == "15" ]] || fail "One UI 7.0 is Android 15"
[[ "$(bash "$TOOL" android 8.5)" == "16" ]] || fail "One UI 8.5 is Android 16"

# --------------------------------------- unknown revisions are named, not guessed
[[ "$(bash "$TOOL" decode 70001)" == "7.0.1" ]] || fail "70001 must decode to 7.0.1"
expect_fail check-701 'unsupported One UI generation' bash "$TOOL" check 7.0.1
expect_fail check-raw 'unsupported One UI generation' bash "$TOOL" check 60101
expect_fail decode-text 'not a numeric ro.build.version.oneui' bash "$TOOL" decode abc
expect_fail decode-short 'not a numeric ro.build.version.oneui' bash "$TOOL" decode 601
expect_fail normalize-unknown 'unsupported One UI generation' bash "$TOOL" normalize 70001
expect_fail code-unknown 'unsupported One UI generation' bash "$TOOL" code 6.5

[[ "$(bash "$TOOL" normalize 6.1.1)" == "6.1.1" ]] || fail "normalize changed a generation name"
[[ "$(bash "$TOOL" normalize 60101)" == "6.1.1" ]] || fail "normalize did not decode 60101"
[[ "$(bash "$TOOL" normalize 60100)" == "6.1" ]] || fail "normalize did not decode 60100"
[[ "$(bash "$TOOL" normalize 6.1)" == "6.1" ]] || fail "normalize rejected a generation name"

# --------------------------------------------------- detection from build.prop
printf 'ro.build.version.oneui=60101\n' > "$TMP/system.prop"
[[ "$(bash "$TOOL" from-prop "$TMP/system.prop" 2>/dev/null)" == "6.1.1" ]] \
    || fail "from-prop did not detect One UI 6.1.1"
grep -q 'ro.build.version.oneui=60101' <(bash "$TOOL" from-prop "$TMP/system.prop" 2>&1) \
    || fail "from-prop did not report the raw value"
printf 'ro.build.version.oneui=60100\n' > "$TMP/system-61.prop"
[[ "$(bash "$TOOL" from-prop "$TMP/system-61.prop" 2>/dev/null)" == "6.1" ]] \
    || fail "from-prop did not detect One UI 6.1"
expect_fail from-prop-unknown 'no ro.build.version.oneui' bash "$TOOL" from-prop "$TMP/nonexistent.prop"
printf 'ro.build.version.oneui=70001\n' > "$TMP/system-701.prop"
expect_fail from-prop-unsupported 'does not select' bash "$TOOL" from-prop "$TMP/system-701.prop"

# ---------------------------------------- the preflight names the real source
TARGET="$TMP/A52s"
FW="$TMP/fw"
mkdir -p "$TARGET" "$FW/system/system" "$FW/vendor" "$TMP/out"
cat > "$TARGET/config" <<'EOF'
TARGET_NAME=A52s
TARGET_MODEL=SM-A528B
STOCK_DEVICE_CHIPSET=Qualcomm
STOCK_VNDK_VERSION=30
STOCK_HAS_SEPARATE_SYSTEM_EXT=FALSE
TARGET_STOCK_ONEUI=6.1
INSTALLER_PARTITIONS=system product
TARGET_FS_DEFAULT=ext4
TARGET_FS_VERIFIED=ext4
EOF
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=60101
ro.system.build.version.release=14
EOF
cat > "$FW/vendor/build.prop" <<'EOF'
ro.product.vendor.model=SM-A528B
ro.product.vendor.device=a52sxq
ro.build.version.oneui=60101
EOF
export ZINEROM_REPO_ROOT="$ROOT"
export ZINEROM_PATCH_CATALOG="$ROOT/ZineROM/configs/patches.conf"
unset PATCH_FLAG_SECURE PATCH_SECURE_FOLDER PATCH_BLUETOOTH_LIBRARY \
      ADD_CUSTOM_FEATURES PATCH_SELINUX_COMPAT DISABLE_SECURITY_FEATURES

# The reported bug: a 6.1.1 source selected as 6.1 must fail with the real
# generation in the message, before any patch or image work.
if bash "$COMPAT" "$TARGET" "$FW" 6.1 full-installer ext4 "$TMP/out/wrong.md" \
    > "$TMP/out/wrong.out" 2> "$TMP/out/wrong.err"; then
    fail "a One UI 6.1.1 source was accepted as One UI 6.1"
fi
grep -q 'reports One UI 6.1.1 (ro.build.version.oneui=60101)' "$TMP/out/wrong.err" \
    || { cat "$TMP/out/wrong.err" >&2; fail "the mismatch does not name the detected One UI 6.1.1"; }
grep -q 'Select One UI 6.1.1' "$TMP/out/wrong.err" \
    || fail "the mismatch does not tell the user which generation to select"

# Selecting the detected generation must get past the identity check.
bash "$COMPAT" "$TARGET" "$FW" 6.1.1 full-installer ext4 "$TMP/out/right.md" \
    > "$TMP/out/right.out" 2> "$TMP/out/right.err" \
    || { cat "$TMP/out/right.err" >&2; fail "One UI 6.1.1 was refused after detection"; }
grep -q 'Requested / detected One UI: 6.1.1 / 60101' "$TMP/out/right.md" \
    || fail "the report does not record the detected One UI 6.1.1 raw value"
grep -q 'Detected firmware generation: One UI 6.1.1' "$TMP/out/right.md" \
    || fail "the report does not record the decoded One UI 6.1.1"
grep -q 'Missing declarations for this generation: framework, vendor, kernel, hal, selinux' \
    "$TMP/out/right.md" \
    || { cat "$TMP/out/right.md" >&2; fail "the report does not name the missing 6.1.1 components"; }

# The existing One UI 6.1 path keeps working with a 60100 source.
sed 's/^ro.build.version.oneui=60101/ro.build.version.oneui=60100/' \
    "$FW/system/system/build.prop" > "$TMP/build-61.prop"
cp "$TMP/build-61.prop" "$FW/system/system/build.prop"
sed 's/^ro.build.version.oneui=60101/ro.build.version.oneui=60100/' \
    "$FW/vendor/build.prop" > "$TMP/vendor-61.prop"
cp "$TMP/vendor-61.prop" "$FW/vendor/build.prop"
bash "$COMPAT" "$TARGET" "$FW" 6.1 full-installer ext4 "$TMP/out/stock-61.md" \
    > "$TMP/out/stock-61.out" 2> "$TMP/out/stock-61.err" \
    || { cat "$TMP/out/stock-61.err" >&2; fail "the One UI 6.1 path regressed"; }
grep -q 'Requested / detected One UI: 6.1 / 60100' "$TMP/out/stock-61.md" \
    || fail "the report does not record One UI 6.1"

# ------------------------------------------------------------- wiring checks
grep -q 'oneui-version.sh' "$COMPAT" || fail "the preflight does not use the decoder"
grep -q '^A52s|6.1.1|vendor|missing|' "$ROOT/ZineROM/configs/generation-profiles.conf" \
    || fail "the generation profile table does not declare A52s One UI 6.1.1"
grep -q '^A52s|6.1.1|experimental|' "$ROOT/ZineROM/configs/compatibility.conf" \
    || fail "the compatibility registry does not declare One UI 6.1.1"
grep -q '^A52s|6.1.1|SM-A528B|unsupported|' "$ROOT/ZineROM/configs/camera-compatibility.conf" \
    || fail "the camera matrix does not declare One UI 6.1.1"
grep -q '"6.1.1"' "$ROOT/.github/workflows/zinerom-build.yml" \
    || fail "the build selector does not offer One UI 6.1.1"
for script in generation-profile.sh vendor-inclusion.sh camera-compatibility.sh ota-package.sh \
              validate-build-profile.sh resolve-donor.sh resolve-csc.sh resolve-samloader-version.sh \
              a52s-dual-firmware-preflight.sh; do
    grep -q '6\.1\.1' "$ROOT/ZineROM/engine/$script" \
        || fail "$script does not accept One UI 6.1.1"
done

echo "PASS: One UI 6.1 and 6.1.1 decode distinctly, unknown revisions are named, the build selector offers both, and a 6.1.1 source is refused as 6.1 with the detected generation instead of failing later."
