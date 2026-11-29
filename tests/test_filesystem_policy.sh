#!/usr/bin/env bash
# Filesystem contract tests.
#
# Proves that:
#   * the A52s resolves to ext4 and refuses EROFS/F2FS;
#   * a filesystem is only accepted when the target declares it verified;
#   * a verified declaration can opt a target in (no hard-coded device list);
#   * the installer packager refuses to package an unverified filesystem;
#   * the compatibility preflight applies the same rule.
#
# Nothing here builds an image or touches a device: the checks are static and
# fail before any image generation or packaging work happens.
set -Eeuo pipefail

trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOLVER="$ROOT/ZineROM/engine/resolve-filesystem.sh"
PACKAGER="$ROOT/ZineROM/engine/package_installer.sh"
PREFLIGHT="$ROOT/ZineROM/engine/validate_compatibility.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-fs-policy.XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT

expect_fail() {
    description="$1"; shift
    stdout="$TMP/expect-fail.out"
    if "$@" >"$stdout" 2>&1; then
        echo "FAIL: $description was accepted." >&2
        cat "$stdout" >&2
        exit 1
    fi
}

expect_value() {
    expected="$1"; description="$2"; shift 2
    actual="$("$@")"
    if [ "$actual" != "$expected" ]; then
        echo "FAIL: $description resolved '$actual', expected '$expected'." >&2
        exit 1
    fi
}

make_target() {
    dir="$1"; shift
    mkdir -p "$dir"
    : > "$dir/config"
    for line in "$@"; do
        printf '%s\n' "$line" >> "$dir/config"
    done
}

# ------------------------------------------------------- real A52s contract
expect_value ext4 "A52s target-default" bash "$RESOLVER" A52s
expect_value ext4 "A52s explicit ext4" bash "$RESOLVER" A52s ext4
# The profile id must resolve exactly like the folder name.
expect_value ext4 "A52s profile id" bash "$RESOLVER" A52s5G target-default
expect_fail "A52s EROFS" bash "$RESOLVER" A52s erofs
grep -q "not verified for target 'A52s'" "$TMP/expect-fail.out"
grep -q 'EROFS/F2FS stay disabled' "$TMP/expect-fail.out"
expect_fail "A52s F2FS" bash "$RESOLVER" A52s f2fs
expect_fail "A52s unknown filesystem" bash "$RESOLVER" A52s btrfs
expect_fail "unknown target" bash "$RESOLVER" DoesNotExist

# ------------------------------------------- opt-in requires real evidence
make_target "$TMP/optin" \
    'TARGET_NAME=OptIn' \
    'TARGET_MODEL=SM-T000X' \
    'TARGET_FS_DEFAULT=erofs' \
    'TARGET_FS_VERIFIED=ext4 erofs' \
    'INSTALLER_FILESYSTEM=erofs'
expect_value erofs "verified opt-in default" bash "$RESOLVER" "$TMP/optin"

# Declaring erofs as the default is not evidence that it is verified.
make_target "$TMP/unverified-default" \
    'TARGET_NAME=UnverifiedDefault' \
    'TARGET_FS_DEFAULT=erofs'
expect_fail "unverified EROFS default" bash "$RESOLVER" "$TMP/unverified-default"
grep -q "not verified for target 'UnverifiedDefault'" "$TMP/expect-fail.out"

# The package contract must match what was actually built.
make_target "$TMP/mismatch" \
    'TARGET_NAME=Mismatch' \
    'TARGET_FS_DEFAULT=ext4' \
    'TARGET_FS_VERIFIED=ext4 erofs' \
    'INSTALLER_FILESYSTEM=ext4'
expect_fail "verified build that disagrees with the installer" bash "$RESOLVER" "$TMP/mismatch" erofs
grep -q "would enforce a different filesystem" "$TMP/expect-fail.out"

# A target with no filesystem declaration keeps the conservative ext4 default.
make_target "$TMP/undeclared" 'TARGET_NAME=Undeclared' 'TARGET_MODEL=SM-T001X'
expect_value ext4 "undeclared target default" bash "$RESOLVER" "$TMP/undeclared"
expect_fail "undeclared target EROFS" bash "$RESOLVER" "$TMP/undeclared" erofs

# ------------------------------------------------ registry-wide invariants
a52s_default="$(sed -n 's/^TARGET_FS_DEFAULT=//p' "$ROOT/target/A52s/config" | head -n1 | tr -d '\r')"
[ "$a52s_default" = "ext4" ] || { echo "FAIL: target/A52s/config TARGET_FS_DEFAULT is '$a52s_default', expected ext4." >&2; exit 1; }
a52s_verified="$(sed -n 's/^TARGET_FS_VERIFIED=//p' "$ROOT/target/A52s/config" | head -n1 | tr -d '\r')"
case " ${a52s_verified//,/ } " in
    *' ext4 '*) ;;
    *) echo "FAIL: target/A52s/config does not verify ext4." >&2; exit 1 ;;
esac
case " ${a52s_verified//,/ } " in
    *' erofs '*|*' f2fs '*)
        echo "FAIL: target/A52s/config verifies a filesystem that has no boot evidence." >&2
        exit 1 ;;
esac

checked=0
for config in "$ROOT"/target/*/config; do
    [ -f "$config" ] || continue
    checked=$((checked + 1))
    name="$(sed -n 's/^TARGET_NAME=//p' "$config" | head -n1 | tr -d '\r')"
    [ -n "$name" ] || name="$(basename "$(dirname "$config")")"
    installer_fs="$(sed -n 's/^INSTALLER_FILESYSTEM=//p' "$config" | head -n1 | tr -d '\r')"
    case "$installer_fs" in
        ''|any) continue ;;
    esac
    verified="$(sed -n 's/^TARGET_FS_VERIFIED=//p' "$config" | head -n1 | tr -d '\r')"
    case " ${verified//,/ } " in
        *" $installer_fs "*) ;;
        *)
            echo "FAIL: target '$name' packages INSTALLER_FILESYSTEM='$installer_fs' but does not list it in TARGET_FS_VERIFIED." >&2
            exit 1 ;;
    esac
done
[ "$checked" -ge 4 ] || { echo "FAIL: only $checked target configs were inspected." >&2; exit 1; }

# ------------------------------------------- packager refuses unverified FS
# The filesystem gate runs before tool discovery and image inspection, so a
# missing image directory is never reported instead of the real reason.
expect_fail "A52s installer packaging with EROFS" \
    env OUTPUT_FILESYSTEM=erofs bash "$PACKAGER" A52s "$TMP/no-images" "$TMP/out/erofs.zip"
grep -q "not verified for 'A52s'" "$TMP/expect-fail.out"
grep -q 'Refusing to package an unverified filesystem' "$TMP/expect-fail.out"
expect_fail "A52s installer packaging with F2FS" \
    env OUTPUT_FILESYSTEM=f2fs bash "$PACKAGER" A52s "$TMP/no-images" "$TMP/out/f2fs.zip"
# ext4 passes the gate and stops at the real, later problem instead.
expect_fail "A52s installer packaging without images" \
    env OUTPUT_FILESYSTEM=ext4 bash "$PACKAGER" A52s "$TMP/no-images" "$TMP/out/ext4.zip"
grep -q 'Image directory not found' "$TMP/expect-fail.out"

# --------------------------------------- compatibility preflight agrees
mkdir -p "$TMP/fw"
make_target "$TMP/preflight-target" \
    'TARGET_NAME=A52s' \
    'TARGET_MODEL=SM-A528B' \
    'TARGET_FS_DEFAULT=ext4' \
    'TARGET_FS_VERIFIED=ext4'
expect_fail "preflight with EROFS" env ZINEROM_REPO_ROOT="$ROOT" \
    bash "$PREFLIGHT" "$TMP/preflight-target" "$TMP/fw" 8.5 full-installer erofs "$TMP/report.md"
grep -q 'not verified for target' "$TMP/expect-fail.out"

echo "PASS: filesystem policy (${checked} target configs) keeps EROFS/F2FS disabled unless a target verifies them."
