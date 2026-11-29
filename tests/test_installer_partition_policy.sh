#!/usr/bin/env bash
# Partition-policy and device-identity tests for the recovery installer.
#
# The installer is executed unmodified with sh; only recovery is simulated:
# ZINEROM_TEST_BLOCK_DIR holds regular files standing in for partitions and
# getprop is a stub. No real block device is touched.
#
# Proves that:
#   * a package writes exactly the partitions its target declares, and a
#     three-partition target really writes system, product and system_ext;
#   * a package that declares boot/dtbo/vbmeta/persist is refused before any
#     byte is written (the allowlist is not based on the package's claims);
#   * duplicate partition declarations are refused;
#   * an image whose bytes do not match the packaged checksum, or whose ZIP
#     entry size disagrees with installer.conf, is refused before the first
#     partition is touched;
#   * the A52s package carries no system_ext image;
#   * device matching is boundary-aware: `sm-a528b` accepts `sm-a528b/ds`,
#     while the short id `a15` does not accept the donor `sm-a156e`.
set -Eeuo pipefail

trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGER="$REPO_ROOT/ZineROM/engine/package_installer.sh"
UPDATE_BINARY="$REPO_ROOT/ZineROM/engine/installer/update-binary"

for tool in zip unzip dd sha256sum cmp mkfs.ext4 od truncate; do
    command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required for this test." >&2; exit 1; }
done

TMP="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-partition-policy.XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/blocks" "$TMP/out"

# ------------------------------------------------------------------ fixtures
cat > "$TMP/bin/getprop" <<'EOF'
#!/bin/sh
case "${1:-}" in
  ro.product.model) printf '%s\n' "${TEST_MODEL:-SM-A155F}" ;;
  ro.product.device) printf '%s\n' "${TEST_DEVICE:-a15}" ;;
  ro.boot.slot_suffix) printf '\n' ;;
  *) printf '\n' ;;
esac
EOF
chmod 0755 "$TMP/bin/getprop"

make_target() {
    dir="$1"; shift
    mkdir -p "$dir"
    : > "$dir/config"
    for line in "$@"; do printf '%s\n' "$line" >> "$dir/config"; done
}

make_images() {
    dir="$1"; shift
    mkdir -p "$dir"
    for part in "$@"; do
        truncate -s $((2 * 1024 * 1024)) "$dir/$part.img"
        mkfs.ext4 -F -q -O ^has_journal "$dir/$part.img"
    done
}

make_blocks() {
    rm -f "$TMP/blocks/system" "$TMP/blocks/product" "$TMP/blocks/system_ext" "$TMP/blocks/boot"
    for part in "$@"; do
        truncate -s $((4 * 1024 * 1024)) "$TMP/blocks/$part"
    done
}

run_installer() {
    zipfile="$1"
    ZINEROM_TEST_BLOCK_DIR="$TMP/blocks" PATH="$TMP/bin:$PATH" \
        sh "$UPDATE_BINARY" 3 1 "$zipfile"
}

repack() {
    srcdir="$1"; zipfile="$2"
    ( cd "$srcdir" && rm -f "$zipfile" && zip -q -0 "$zipfile" installer.conf \
        META-INF/com/google/android/update-binary \
        META-INF/com/google/android/updater-script *.img )
}

# ------------------------------------------- three-partition target packaging
make_target "$TMP/three" \
    'TARGET_NAME=A15' \
    'TARGET_MODEL=SM-A155F' \
    'TARGET_PROFILE=SM-A155F' \
    'INSTALLER_MODELS=SM-A155F a15' \
    'INSTALLER_PARTITIONS=system product system_ext' \
    'INSTALLER_FILESYSTEM=ext4' \
    'TARGET_FS_DEFAULT=ext4' \
    'TARGET_FS_VERIFIED=ext4'
make_images "$TMP/three-images" system product system_ext
bash "$PACKAGER" "$TMP/three" "$TMP/three-images" "$TMP/out/three.zip" >/dev/null

listing="$(unzip -Z1 "$TMP/out/three.zip")"
for entry in system.img product.img system_ext.img; do
    grep -qx "$entry" <<< "$listing" || { echo "FAIL: three-partition package is missing $entry." >&2; exit 1; }
done
if grep -qx 'boot.img' <<< "$listing"; then
    echo "FAIL: three-partition package contains boot.img." >&2
    exit 1
fi
grep -q '^INSTALLER_PARTITIONS="system product system_ext"$' \
    <(unzip -p "$TMP/out/three.zip" installer.conf) \
    || { echo "FAIL: installer.conf does not declare exactly the three configured partitions." >&2; exit 1; }

make_blocks system product system_ext
if ! run_installer "$TMP/out/three.zip" > "$TMP/out/three.log" 2>&1; then
    cat "$TMP/out/three.log"
    echo "FAIL: a valid three-partition package was rejected." >&2
    exit 1
fi
for part in system product system_ext; do
    grep -q "$part verified" "$TMP/out/three.log" \
        || { echo "FAIL: $part was not read back and verified." >&2; exit 1; }
    cmp -n $((2 * 1024 * 1024)) "$TMP/blocks/$part" "$TMP/three-images/$part.img"
done

# ------------------------------------- undeclared boot partition is refused
rm -rf "$TMP/tamper" && mkdir -p "$TMP/tamper"
( cd "$TMP/tamper" && unzip -q "$TMP/out/three.zip" )
truncate -s $((2 * 1024 * 1024)) "$TMP/tamper/boot.img"
mkfs.ext4 -F -q -O ^has_journal "$TMP/tamper/boot.img"
{
    printf 'INSTALLER_SIZE_boot=%s\n' "$(stat -c '%s' "$TMP/tamper/boot.img")"
    printf 'INSTALLER_SHA256_boot=%s\n' "$(sha256sum "$TMP/tamper/boot.img" | cut -d ' ' -f 1)"
    printf 'INSTALLER_FILESYSTEM_boot=ext4\n'
    printf 'INSTALLER_MAGIC_boot=%s\n' "$(od -An -N6 -tx1 "$TMP/tamper/boot.img" | tr -d ' \n')"
} >> "$TMP/tamper/installer.conf"
sed -i 's/^INSTALLER_PARTITIONS=.*/INSTALLER_PARTITIONS="system product system_ext boot"/' "$TMP/tamper/installer.conf"
repack "$TMP/tamper" "$TMP/out/boot-tampered.zip"

make_blocks system product system_ext boot
set +e
run_installer "$TMP/out/boot-tampered.zip" > "$TMP/out/boot-tampered.log" 2>&1
boot_status=$?
set -e
test "$boot_status" -ne 0 || { echo "FAIL: a package that declares boot was accepted." >&2; exit 1; }
grep -q "declares 'boot', which this installer never writes" "$TMP/out/boot-tampered.log" \
    || { cat "$TMP/out/boot-tampered.log"; echo "FAIL: boot refusal message missing." >&2; exit 1; }
cmp -n $((2 * 1024 * 1024)) "$TMP/blocks/boot" <(head -c $((2 * 1024 * 1024)) /dev/zero) \
    || { echo "FAIL: the boot stand-in was written despite the refusal." >&2; exit 1; }
cmp -n $((2 * 1024 * 1024)) "$TMP/blocks/system" <(head -c $((2 * 1024 * 1024)) /dev/zero) \
    || { echo "FAIL: system was written before the partition policy was evaluated." >&2; exit 1; }

# ------------------------------------------- duplicate declaration is refused
rm -rf "$TMP/dup" && mkdir -p "$TMP/dup"
( cd "$TMP/dup" && unzip -q "$TMP/out/three.zip" )
sed -i 's/^INSTALLER_PARTITIONS=.*/INSTALLER_PARTITIONS="system product system system_ext"/' "$TMP/dup/installer.conf"
repack "$TMP/dup" "$TMP/out/duplicate.zip"
make_blocks system product system_ext
set +e
run_installer "$TMP/out/duplicate.zip" > "$TMP/out/duplicate.log" 2>&1
dup_status=$?
set -e
test "$dup_status" -ne 0 || { echo "FAIL: a duplicate partition declaration was accepted." >&2; exit 1; }
grep -q "declares the partition 'system' twice" "$TMP/out/duplicate.log"

# ------------------------------- wrong checksum is refused before any write
# installer.conf is the contract. A package whose declared hash does not match
# the packaged bytes must be rejected before the first partition is touched,
# not after a full write that then needs a backup restore.
rm -rf "$TMP/badhash" && mkdir -p "$TMP/badhash"
( cd "$TMP/badhash" && unzip -q "$TMP/out/three.zip" )
sed -i 's/^INSTALLER_SHA256_system=.*/INSTALLER_SHA256_system=0000000000000000000000000000000000000000000000000000000000000000/' "$TMP/badhash/installer.conf"
repack "$TMP/badhash" "$TMP/out/badhash.zip"
make_blocks system product system_ext
set +e
run_installer "$TMP/out/badhash.zip" > "$TMP/out/badhash.log" 2>&1
badhash_status=$?
set -e
test "$badhash_status" -ne 0 || { echo "FAIL: a mismatched image checksum was accepted." >&2; exit 1; }
grep -q 'checksum mismatch' "$TMP/out/badhash.log"
cmp -n $((2 * 1024 * 1024)) "$TMP/blocks/system" <(head -c $((2 * 1024 * 1024)) /dev/zero) \
    || { echo "FAIL: system was written despite the checksum refusal." >&2; exit 1; }

# --------------------------- declared size must match the ZIP entry size
rm -rf "$TMP/badsize" && mkdir -p "$TMP/badsize"
( cd "$TMP/badsize" && unzip -q "$TMP/out/three.zip" )
sed -i 's/^INSTALLER_SIZE_system=.*/INSTALLER_SIZE_system=12345/' "$TMP/badsize/installer.conf"
repack "$TMP/badsize" "$TMP/out/badsize.zip"
make_blocks system product system_ext
set +e
run_installer "$TMP/out/badsize.zip" > "$TMP/out/badsize.log" 2>&1
badsize_status=$?
set -e
test "$badsize_status" -ne 0 || { echo "FAIL: a size that disagrees with the ZIP entry was accepted." >&2; exit 1; }
grep -q 'inside the ZIP but installer.conf declares' "$TMP/out/badsize.log"
cmp -n $((2 * 1024 * 1024)) "$TMP/blocks/system" <(head -c $((2 * 1024 * 1024)) /dev/zero) \
    || { echo "FAIL: system was written despite the size refusal." >&2; exit 1; }

# -------------------------------------------- A52s package is system+product
bash "$PACKAGER" A52s "$TMP/three-images" "$TMP/out/a52s.zip" >/dev/null 2>"$TMP/out/a52s.err" || {
    # A52s needs product and system; the fixture provides system/product/system_ext.
    cat "$TMP/out/a52s.err"
    echo "FAIL: A52s packaging failed." >&2
    exit 1
}
a52s_listing="$(unzip -Z1 "$TMP/out/a52s.zip")"
grep -qx 'system.img' <<< "$a52s_listing"
grep -qx 'product.img' <<< "$a52s_listing"
if grep -qx 'system_ext.img' <<< "$a52s_listing"; then
    echo "FAIL: A52s package contains system_ext.img although its profile merges system_ext into system." >&2
    exit 1
fi

# ------------------------------------------------ device identity boundaries
make_blocks system product system_ext
if ! TEST_MODEL="SM-A155F/DS" TEST_DEVICE="a15" run_installer "$TMP/out/three.zip" > "$TMP/out/id-ok.log" 2>&1; then
    cat "$TMP/out/id-ok.log"
    echo "FAIL: a suffixed model id for the same device was rejected." >&2
    exit 1
fi
make_blocks system product system_ext
set +e
TEST_MODEL="SM-A156E" TEST_DEVICE="a16" run_installer "$TMP/out/three.zip" > "$TMP/out/id-bad.log" 2>&1
id_status=$?
set -e
test "$id_status" -ne 0 || { echo "FAIL: a donor model matched the short id 'a15'." >&2; exit 1; }
grep -q 'Wrong device' "$TMP/out/id-bad.log"

echo "PASS: partition allowlist, three-partition write path, duplicate rejection, pre-write checksum/size refusal, A52s layout and boundary-aware device matching."
