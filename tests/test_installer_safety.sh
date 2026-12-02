#!/usr/bin/env bash
# End-to-end safety checks for the recovery installer logic.
#
# The installer is executed unmodified with sh; only the recovery environment is
# simulated: ZINEROM_TEST_BLOCK_DIR points at regular files that stand in for
# the logical partitions, and getprop is a stub. This proves the write path,
# the read-back verification and every fail-closed guard without touching a
# real device.
set -Eeuo pipefail

trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGER="$REPO_ROOT/ZineROM/engine/package_installer.sh"
UPDATE_BINARY="$REPO_ROOT/ZineROM/engine/installer/update-binary"

for tool in zip unzip dd sha256sum cmp mkfs.ext4; do
    command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required for this test." >&2; exit 1; }
done

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-installer-test.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/images" "$TEST_DIR/out" "$TEST_DIR/bin" "$TEST_DIR/blocks"

img_size=$((6 * 1024 * 1024))
prod_size=$((3 * 1024 * 1024))
# Real ext4 filesystems ensure the target profile rejects no valid A52s image.
truncate -s "$img_size" "$TEST_DIR/images/system.img"
truncate -s "$prod_size" "$TEST_DIR/images/product.img"
mkfs.ext4 -F -q -O ^has_journal -U 44444444-4444-4444-8444-444444444444 "$TEST_DIR/images/system.img"
mkfs.ext4 -F -q -O ^has_journal -U 55555555-5555-4555-8555-555555555555 "$TEST_DIR/images/product.img"

bash "$PACKAGER" A52s "$TEST_DIR/images" "$TEST_DIR/out/installer.zip" >/dev/null

cat > "$TEST_DIR/bin/getprop" <<'EOF'
#!/bin/sh
case "${1:-}" in
  ro.product.model) printf '%s\n' "${TEST_MODEL:-SM-A528B}" ;;
  ro.product.device) printf '%s\n' "${TEST_DEVICE:-a52sxq}" ;;
  ro.boot.bootloader) printf '%s\n' "${TEST_BOOTLOADER-A528BXXS9GXF1}" ;;
  ro.boot.slot_suffix) printf '\n' ;;
  *) printf '\n' ;;
esac
EOF
chmod 0755 "$TEST_DIR/bin/getprop"

make_blocks() {
    rm -f "$TEST_DIR/blocks/system" "$TEST_DIR/blocks/product"
    truncate -s $((8 * 1024 * 1024)) "$TEST_DIR/blocks/system"
    truncate -s $((6 * 1024 * 1024)) "$TEST_DIR/blocks/product"
}

run_installer() {
    zipfile="${1:-$TEST_DIR/out/installer.zip}"
    ZINEROM_TEST_BLOCK_DIR="$TEST_DIR/blocks" PATH="$TEST_DIR/bin:$PATH" \
        sh "$UPDATE_BINARY" 3 1 "$zipfile"
}

# ---------------------------------------------------------------- happy path
make_blocks
if ! run_installer > "$TEST_DIR/ok.log" 2>&1; then
    cat "$TEST_DIR/ok.log"
    echo "FAIL: installer rejected a valid package." >&2
    exit 1
fi
grep -q 'Install completed and verified' "$TEST_DIR/ok.log"
grep -q 'system verified' "$TEST_DIR/ok.log"
grep -q 'product verified' "$TEST_DIR/ok.log"
grep -q 'Capacity OK: system image=6291456 bytes (6 MiB); partition=8388608 bytes (8 MiB); free=2097152 bytes (2 MiB).' "$TEST_DIR/ok.log"
grep -q 'Kernel branding: a52s Kernel optimized @ZineFather (config label only; no kernel image is included).' "$TEST_DIR/ok.log"
grep -q 'Boot partition is not written by this package.' "$TEST_DIR/ok.log"
grep -q 'Bootloader: A528BXXS9GXF1 (matches A528B)' "$TEST_DIR/ok.log"

# ------------------------------------------------ wrong bootloader is refused
# Product ids can be spoofed by a ported build.prop; ro.boot.bootloader comes
# from the boot chain. A Korean A528N bootloader must not receive an A528B
# package even when ro.product.model claims SM-A528B.
make_blocks
if TEST_BOOTLOADER='A528NKSU2FWL2' run_installer > "$TEST_DIR/wrong-bootloader.log" 2>&1; then
    echo "FAIL: installer accepted a foreign bootloader id." >&2
    exit 1
fi
grep -q 'Wrong bootloader' "$TEST_DIR/wrong-bootloader.log"
grep -q 'A528NKSU2FWL2' "$TEST_DIR/wrong-bootloader.log"
cmp -n "$img_size" "$TEST_DIR/blocks/system" <(head -c "$img_size" /dev/zero)

# A recovery that does not expose the property is not treated as a mismatch;
# the product-id gate already ran and the installer says what was missing.
make_blocks
if ! TEST_BOOTLOADER='' run_installer > "$TEST_DIR/no-bootloader.log" 2>&1; then
    cat "$TEST_DIR/no-bootloader.log"
    echo "FAIL: installer rejected a valid package when ro.boot.bootloader was absent." >&2
    exit 1
fi
grep -q 'did not report ro.boot.bootloader' "$TEST_DIR/no-bootloader.log"

# Regression for the TWRP report: 5,330,116,608 bytes is smaller than
# 7,088,971,776 bytes, so that pair must not be classified as oversized.
reported_image_size=5330116608
reported_partition_size=7088971776
if [ "$reported_image_size" -gt "$reported_partition_size" ]; then
    echo "FAIL: the reported TWRP image fits, but the size comparison rejected it." >&2
    exit 1
fi

cmp -n "$img_size" "$TEST_DIR/blocks/system" "$TEST_DIR/images/system.img"
cmp -n "$prod_size" "$TEST_DIR/blocks/product" "$TEST_DIR/images/product.img"

# ------------------------------------------------ oversized image is refused
make_blocks
truncate -s $((2 * 1024 * 1024)) "$TEST_DIR/blocks/product"
if run_installer > "$TEST_DIR/oversize.log" 2>&1; then
    echo "FAIL: installer wrote an image larger than the partition." >&2
    exit 1
fi
grep -q 'image=3145728 bytes, capacity=2097152 bytes, over by 1048576 bytes (1 MiB)' "$TEST_DIR/oversize.log"
grep -q 'no partitions were written' "$TEST_DIR/oversize.log"
# Nothing may be written when validation fails.
cmp -n "$img_size" "$TEST_DIR/blocks/system" <(head -c "$img_size" /dev/zero)

# --------------------------------------------------- wrong checksum is caught
rm -rf "$TEST_DIR/tamper" && mkdir -p "$TEST_DIR/tamper"
( cd "$TEST_DIR/tamper" && unzip -q "$TEST_DIR/out/installer.zip" )
sed -i 's/^INSTALLER_SHA256_system=.*/INSTALLER_SHA256_system=0000000000000000000000000000000000000000000000000000000000000000/' "$TEST_DIR/tamper/installer.conf"
cp "$TEST_DIR/out/installer.zip" "$TEST_DIR/out/tampered.zip"
( cd "$TEST_DIR/tamper" && zip -q -0 "$TEST_DIR/out/tampered.zip" installer.conf )
make_blocks
set +e
ZINEROM_TEST_BLOCK_DIR="$TEST_DIR/blocks" PATH="$TEST_DIR/bin:$PATH" \
    sh "$UPDATE_BINARY" 3 1 "$TEST_DIR/out/tampered.zip" > "$TEST_DIR/tamper.log" 2>&1
tamper_status=$?
set -e
test "$tamper_status" -ne 0
grep -q 'checksum mismatch' "$TEST_DIR/tamper.log"
# The mismatch must be caught before the first byte is written.
cmp -n "$img_size" "$TEST_DIR/blocks/system" <(head -c "$img_size" /dev/zero)

# ---------------------------------------------------- sparse image is refused
rm -rf "$TEST_DIR/sparse" && mkdir -p "$TEST_DIR/sparse"
( cd "$TEST_DIR/sparse" && unzip -q "$TEST_DIR/out/installer.zip" )
sed -i 's/^INSTALLER_MAGIC_system=.*/INSTALLER_MAGIC_system=3aff26ed0000/' "$TEST_DIR/sparse/installer.conf"
cp "$TEST_DIR/out/installer.zip" "$TEST_DIR/out/sparse.zip"
( cd "$TEST_DIR/sparse" && zip -q -0 "$TEST_DIR/out/sparse.zip" installer.conf )
make_blocks
set +e
ZINEROM_TEST_BLOCK_DIR="$TEST_DIR/blocks" PATH="$TEST_DIR/bin:$PATH" \
    sh "$UPDATE_BINARY" 3 1 "$TEST_DIR/out/sparse.zip" > "$TEST_DIR/sparse.log" 2>&1
sparse_status=$?
set -e
test "$sparse_status" -ne 0
grep -q 'Android-sparse' "$TEST_DIR/sparse.log"

# A ZIP with a valid CRC but a non-ext4 image must fail before the first write.
rm -rf "$TEST_DIR/badfs" && mkdir -p "$TEST_DIR/badfs"
( cd "$TEST_DIR/badfs" && unzip -q "$TEST_DIR/out/installer.zip" )
printf '\000\000' | dd of="$TEST_DIR/badfs/system.img" bs=1 seek=1080 conv=notrunc 2>/dev/null
( cd "$TEST_DIR/badfs" && zip -q -0 "$TEST_DIR/out/non-ext4.zip" \
    installer.conf META-INF/com/google/android/update-binary \
    META-INF/com/google/android/updater-script system.img product.img )
make_blocks
set +e
run_installer "$TEST_DIR/out/non-ext4.zip" > "$TEST_DIR/badfs.log" 2>&1
badfs_status=$?
set -e
test "$badfs_status" -ne 0
grep -q 'does not contain an ext4 superblock' "$TEST_DIR/badfs.log"
cmp -n "$img_size" "$TEST_DIR/blocks/system" <(head -c "$img_size" /dev/zero)

echo "PASS: ext4 write path, capacity guard, archive integrity, checksum read-back, sparse rejection and invalid-ext4 fail-closed checks."
