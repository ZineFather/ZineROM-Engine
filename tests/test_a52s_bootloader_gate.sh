#!/usr/bin/env bash
# Static contract for the A52s installer bootloader gate.
#
# The gate is exercised at runtime by tests/test_installer_safety.sh, which needs
# zip/mkfs.ext4/dd. This test asserts the wiring itself, so a regression in the
# config -> packager -> installer chain is caught even in a minimal environment.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="target/A52s/config"
PACKAGER="ZineROM/engine/package_installer.sh"
INSTALLER="ZineROM/engine/installer/update-binary"
SAFETY="tests/test_installer_safety.sh"

# 1. The A52s profile declares the SM-A528B bootloader prefix.
grep -qx 'INSTALLER_BOOTLOADER_PREFIX=A528B' "$CONFIG"

# 2. No other target claims a bootloader prefix it has not verified. Only the
#    A52s has real boot-chain evidence for a prefix; a copy-paste into another
#    profile would make that package refuse a correct device.
other_targets="$(grep -rl '^INSTALLER_BOOTLOADER_PREFIX=' target --include=config 2>/dev/null | grep -v "^$CONFIG$" || true)"
if [ -n "$other_targets" ]; then
    echo "FAIL: only target/A52s/config may declare INSTALLER_BOOTLOADER_PREFIX; found:" >&2
    printf '%s\n' "$other_targets" >&2
    exit 1
fi

# 3. The packager reads the config value and writes it into installer.conf.
grep -q 'BOOTLOADER_PREFIX="$(get_config INSTALLER_BOOTLOADER_PREFIX)"' "$PACKAGER"
grep -q "printf 'INSTALLER_BOOTLOADER_PREFIX=%s" "$PACKAGER"

# 4. The installer reads it, warns when the recovery omits the property, and
#    fails closed on a mismatch.
grep -q 'BOOTLOADER_PREFIX="$(value_of INSTALLER_BOOTLOADER_PREFIX)"' "$INSTALLER"
grep -q 'did not report ro.boot.bootloader' "$INSTALLER"
grep -q 'Wrong bootloader' "$INSTALLER"
# A missing property must not abort: the warning is emitted and the flow
# continues. An unconditional fail on an empty value would break recoveries
# that do not expose the property.
if grep -q 'fail ".*did not report ro.boot.bootloader' "$INSTALLER"; then
    echo "FAIL: an absent ro.boot.bootloader must warn, not fail." >&2
    exit 1
fi

# 5. The runtime test covers both a foreign bootloader and an absent property.
grep -q "TEST_BOOTLOADER='A528NKSU2FWL2'" "$SAFETY"
grep -q "TEST_BOOTLOADER=''" "$SAFETY"
grep -q 'Wrong bootloader' "$SAFETY"

echo "PASS: A52s bootloader-prefix gate is declared, packaged, enforced on mismatch, and tolerant of a missing property."
