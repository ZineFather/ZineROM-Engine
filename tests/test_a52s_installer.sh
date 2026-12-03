#!/usr/bin/env bash
# Packaging-level checks for the per-target recovery installer.
set -Eeuo pipefail

trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGER="$REPO_ROOT/ZineROM/engine/package_a52s_installer.sh"
GENERIC="$REPO_ROOT/ZineROM/engine/package_installer.sh"
UPDATE_BINARY="$REPO_ROOT/ZineROM/engine/installer/update-binary"
command -v img2simg >/dev/null 2>&1 || { echo "img2simg is required for this test." >&2; exit 1; }
command -v simg2img >/dev/null 2>&1 || { echo "simg2img is required for this test." >&2; exit 1; }
command -v mkfs.ext4 >/dev/null 2>&1 || { echo "mkfs.ext4 is required for this test." >&2; exit 1; }

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-a52s-test.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/images" "$TEST_DIR/out" "$TEST_DIR/bin"

# Use real ext4 filesystems, not arbitrary bytes, for the A52s profile.
truncate -s 6M "$TEST_DIR/images/system.img" "$TEST_DIR/images/product.img"
mkfs.ext4 -F -q -O ^has_journal -U 11111111-1111-4111-8111-111111111111 "$TEST_DIR/images/system.img"
mkfs.ext4 -F -q -O ^has_journal -U 22222222-2222-4222-8222-222222222222 "$TEST_DIR/images/product.img"
cp "$TEST_DIR/images/system.img" "$TEST_DIR/expected-system.img"
cp "$TEST_DIR/images/product.img" "$TEST_DIR/expected-product.img"

bash "$PACKAGER" A52s5G "$TEST_DIR/images" "$TEST_DIR/out/raw.zip" >/dev/null
unzip -p "$TEST_DIR/out/raw.zip" system.img | cmp - "$TEST_DIR/images/system.img"
unzip -p "$TEST_DIR/out/raw.zip" product.img | cmp - "$TEST_DIR/images/product.img"
test -s "$TEST_DIR/out/raw.zip.sha256"
grep -q '^INSTALLER_SHA256_system=' <(unzip -p "$TEST_DIR/out/raw.zip" installer.conf)
grep -q '^INSTALLER_PARTITIONS="system product"' <(unzip -p "$TEST_DIR/out/raw.zip" installer.conf)
grep -q '^INSTALLER_FILESYSTEM=ext4' <(unzip -p "$TEST_DIR/out/raw.zip" installer.conf)
grep -q '^INSTALLER_FILESYSTEM_system=ext4' <(unzip -p "$TEST_DIR/out/raw.zip" installer.conf)
grep -q '^INSTALLER_BOOTLOADER_PREFIX=A528B' <(unzip -p "$TEST_DIR/out/raw.zip" installer.conf)

# A52s packaging must reject an image whose raw bytes are not ext4.
mkdir -p "$TEST_DIR/non-ext4"
dd if=/dev/zero of="$TEST_DIR/non-ext4/system.img" bs=1M count=6 status=none
dd if=/dev/zero of="$TEST_DIR/non-ext4/product.img" bs=1M count=6 status=none
if bash "$PACKAGER" A52s5G "$TEST_DIR/non-ext4" "$TEST_DIR/out/non-ext4.zip" >"$TEST_DIR/non-ext4.log" 2>&1; then
    echo "FAIL: A52s packager accepted non-ext4 images." >&2
    exit 1
fi
grep -q 'not an ext4 filesystem image' "$TEST_DIR/non-ext4.log"

# The generic packager must accept a profile id as well as a target folder.
bash "$GENERIC" A52s5G "$TEST_DIR/images" "$TEST_DIR/out/generic.zip" >/dev/null
( cd "$TEST_DIR/out" && sha256sum -c generic.zip.sha256 >/dev/null )
grep -q '^ZINEROM_TARGET=A52s$' <<< "$(unzip -p "$TEST_DIR/out/generic.zip" installer.conf)"

# Android sparse images must be expanded to raw bytes for recovery dd.
img2simg "$TEST_DIR/images/system.img" "$TEST_DIR/images/system.sparse"
img2simg "$TEST_DIR/images/product.img" "$TEST_DIR/images/product.sparse"
mv "$TEST_DIR/images/system.sparse" "$TEST_DIR/images/system.img"
mv "$TEST_DIR/images/product.sparse" "$TEST_DIR/images/product.img"
bash "$PACKAGER" A52s5G "$TEST_DIR/images" "$TEST_DIR/out/sparse.zip" >/dev/null
unzip -p "$TEST_DIR/out/sparse.zip" system.img | cmp - "$TEST_DIR/expected-system.img"
unzip -p "$TEST_DIR/out/sparse.zip" product.img | cmp - "$TEST_DIR/expected-product.img"

# A different stock profile must not produce a device-specific installer.
bash "$PACKAGER" SM-A536B "$TEST_DIR/images" "$TEST_DIR/out/other-device.zip" >/dev/null
test ! -e "$TEST_DIR/out/other-device.zip"

# The recovery updater must reject a clearly wrong model before any write.
cat > "$TEST_DIR/bin/getprop" <<'EOF'
#!/bin/sh
case "${1:-}" in
  ro.product.device|ro.build.product|ro.product.vendor.device|ro.product.model) printf '%s\n' "${TEST_DEVICE:-SM-A536B}" ;;
  ro.boot.slot_suffix) printf '\n' ;;
  *) printf '\n' ;;
esac
EOF
chmod 0755 "$TEST_DIR/bin/getprop"

set +e
TEST_DEVICE=SM-A536B PATH="$TEST_DIR/bin:$PATH" sh "$UPDATE_BINARY" 3 1 "$TEST_DIR/out/raw.zip" >"$TEST_DIR/wrong-device.log" 2>&1
wrong_device_status=$?
set -e
test "$wrong_device_status" -ne 0
if ! grep -q 'Wrong device' "$TEST_DIR/wrong-device.log"; then
    echo "Installer exited $wrong_device_status without the expected rejection:" >&2
    cat "$TEST_DIR/wrong-device.log" >&2
    exit 1
fi

# A recognized model must still fail safely when recovery has not exposed system.
set +e
TEST_DEVICE=a52sxq PATH="$TEST_DIR/bin:$PATH" sh "$UPDATE_BINARY" 3 1 "$TEST_DIR/out/raw.zip" >"$TEST_DIR/no-mapper.log" 2>&1
no_mapper_status=$?
set -e
test "$no_mapper_status" -ne 0
if ! grep -q 'system partition is not available' "$TEST_DIR/no-mapper.log"; then
    echo "Installer exited $no_mapper_status without naming the missing partition:" >&2
    cat "$TEST_DIR/no-mapper.log" >&2
    exit 1
fi

echo "PASS: raw ZIP, sparse-to-raw conversion, wrong-profile skip, wrong-device rejection, and missing-partition fail-closed checks."
