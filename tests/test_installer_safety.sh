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

for tool in zip unzip dd sha256sum cmp; do
    command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required for this test." >&2; exit 1; }
done

TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-installer-test.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/images" "$TEST_DIR/out" "$TEST_DIR/bin" "$TEST_DIR/blocks"

img_size=$((6 * 1024 * 1024))
prod_size=$((3 * 1024 * 1024))
# Deterministic, non-zero payloads so a partial write cannot pass by accident.
head -c "$img_size" /dev/urandom > "$TEST_DIR/images/system.img"
head -c "$prod_size" /dev/urandom > "$TEST_DIR/images/product.img"

bash "$PACKAGER" A52s "$TEST_DIR/images" "$TEST_DIR/out/installer.zip" >/dev/null

cat > "$TEST_DIR/bin/getprop" <<'EOF'
#!/bin/sh
case "${1:-}" in
  ro.product.model) printf '%s\n' "${TEST_MODEL:-SM-A528B}" ;;
  ro.product.device) printf '%s\n' "${TEST_DEVICE:-a52sxq}" ;;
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
    ZINEROM_TEST_BLOCK_DIR="$TEST_DIR/blocks" PATH="$TEST_DIR/bin:$PATH" \
        sh "$UPDATE_BINARY" 3 1 "$TEST_DIR/out/installer.zip"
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

cmp -n "$img_size" "$TEST_DIR/blocks/system" "$TEST_DIR/images/system.img"
cmp -n "$prod_size" "$TEST_DIR/blocks/product" "$TEST_DIR/images/product.img"

# ------------------------------------------------ exact variant gate
make_blocks
if TEST_MODEL=SM-A528B2 TEST_DEVICE=unknown ZINEROM_TEST_BLOCK_DIR="$TEST_DIR/blocks" PATH="$TEST_DIR/bin:$PATH" \
    sh "$UPDATE_BINARY" 3 1 "$TEST_DIR/out/installer.zip" > "$TEST_DIR/wrong-model.log" 2>&1; then
    echo "FAIL: installer accepted a similar but different model." >&2
    exit 1
fi
grep -q 'Wrong device' "$TEST_DIR/wrong-model.log"
cmp -n "$img_size" "$TEST_DIR/blocks/system" <(head -c "$img_size" /dev/zero)

# -------------------------------------- non-system partition is never written
rm -rf "$TEST_DIR/partition-tamper" && mkdir -p "$TEST_DIR/partition-tamper"
( cd "$TEST_DIR/partition-tamper" && unzip -q "$TEST_DIR/out/installer.zip" )
sed -i 's/^INSTALLER_PARTITIONS=.*/INSTALLER_PARTITIONS="system boot"/' "$TEST_DIR/partition-tamper/installer.conf"
cp "$TEST_DIR/out/installer.zip" "$TEST_DIR/out/partition-tampered.zip"
( cd "$TEST_DIR/partition-tamper" && zip -q -0 "$TEST_DIR/out/partition-tampered.zip" installer.conf )
make_blocks
if ZINEROM_TEST_BLOCK_DIR="$TEST_DIR/blocks" PATH="$TEST_DIR/bin:$PATH" \
    sh "$UPDATE_BINARY" 3 1 "$TEST_DIR/out/partition-tampered.zip" > "$TEST_DIR/partition-tamper.log" 2>&1; then
    echo "FAIL: installer accepted a non-system partition." >&2
    exit 1
fi
grep -q 'not an allowed ZineROM system output' "$TEST_DIR/partition-tamper.log"
cmp -n "$img_size" "$TEST_DIR/blocks/system" <(head -c "$img_size" /dev/zero)

# ------------------------------------------------ oversized image is refused
make_blocks
truncate -s $((2 * 1024 * 1024)) "$TEST_DIR/blocks/product"
if run_installer > "$TEST_DIR/oversize.log" 2>&1; then
    echo "FAIL: installer wrote an image larger than the partition." >&2
    exit 1
fi
grep -q 'partition only holds' "$TEST_DIR/oversize.log"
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

echo "PASS: verified write path, capacity guard, checksum read-back and sparse rejection."
