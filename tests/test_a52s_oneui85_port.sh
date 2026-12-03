#!/usr/bin/env bash
# Tests for the A52s One UI 8.5 donor-port profile.
#
# The profile records what the referenced A52s One UI 8.5 port actually
# established (donor model, firmware pin, partition sizes, blockers) and what
# it did not (a device boot). The test proves the profile stays honest and
# that the build guard uses it instead of inheriting the stock 6.1 stack.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="$ROOT/target/A52s/ports/s711b-oneui85-port.conf"
GUIDE="$ROOT/docs/ports/S711B-OneUI85-to-A52s.md"
GUARD="$ROOT/ZineROM/engine/validate-build-profile.sh"
GENERATIONS="$ROOT/ZineROM/engine/generation-profile.sh"
DONORS="$ROOT/ZineROM/engine/resolve-donor.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

[[ -s "$PROFILE" && -s "$GUIDE" ]] || { echo "FAIL: the A52s One UI 8.5 profile or guide is missing." >&2; exit 1; }

# ---------------------------------------------------------------- the record
expect_key() {
    grep -Fqx "$1" "$PROFILE" || { echo "FAIL: profile is missing the exact declaration '$1'." >&2; exit 1; }
}
expect_key 'PORT_STATUS=EXPERIMENTAL'
expect_key 'DONOR_MODEL=SM-S711B'
expect_key 'DONOR_CSC=EUX'
expect_key 'DONOR_ONE_UI=8.5'
expect_key 'DONOR_ANDROID=16'
expect_key 'DONOR_FIRMWARE=S711BXXSFGZE2/S711BOXMFGZE2/S711BXXSFGZE2/S711BXXSFGZE2'
expect_key 'TARGET_MODEL=SM-A528B'
expect_key 'TARGET_STOCK_KERNEL=5.4.254'
expect_key 'DONOR_BOOT_SOURCE=FORBIDDEN'
expect_key 'DONOR_BOOTLOADER_SOURCE=FORBIDDEN'
expect_key 'DONOR_MODEM_SOURCE=FORBIDDEN'
expect_key 'OUTPUT_FILESYSTEM=ext4'
expect_key 'SUPER_PARTITION_SIZE=10643046400'
expect_key 'DYNAMIC_PARTITION_GROUP_SIZE=10638852096'

# The three blockers observed in the referenced port must stay declared, or a
# later edit could quietly drop the requirement that explains a bootloop.
for check in SCHEDTUNE_CGROUPS_COMPAT LPM_64BIT_BACKED_BLOCK_LEN EXT4_OUTPUT; do
    grep -q "$check" "$PROFILE" || { echo "FAIL: $check is not a required check." >&2; exit 1; }
done

# A boot claim must agree with the evidence registry in both directions.
if grep -Eq '^A52s\|8\.5\|boot-verified\|' "$ROOT/ZineROM/configs/boot-evidence.conf"; then
    grep -Fqx 'BOOT_VERIFIED=true' "$PROFILE" \
        || { echo "FAIL: a boot report exists but the profile says BOOT_VERIFIED=false." >&2; exit 1; }
else
    grep -Fqx 'BOOT_VERIFIED=false' "$PROFILE" \
        || { echo "FAIL: no boot report exists but the profile claims one." >&2; exit 1; }
fi

# --------------------------------------------- guard: experimental, gated
if bash "$GUARD" A52s 8.5 full-installer >"$TMP/noack.out" 2>&1; then
    echo "FAIL: A52s One UI 8.5 built without acknowledging the experimental port." >&2
    exit 1
fi
grep -q 'EXPERIMENTAL' "$TMP/noack.out"

bash "$GUARD" A52s 8.5 full-installer true >"$TMP/ack.out" 2>&1
grep -q 'uses the declared port profile s711b-oneui85-a52s' "$TMP/ack.out"
grep -q 'Boot evidence: none' "$TMP/ack.out"

# A profile that claims a boot with no recorded evidence must be refused, so a
# copy with BOOT_VERIFIED=true and an empty evidence registry is the negative
# case.
ports="$TMP/ports"
mkdir -p "$ports"
sed 's/^BOOT_VERIFIED=false$/BOOT_VERIFIED=true/' "$PROFILE" > "$ports/s711b-oneui85-port.conf"
: > "$TMP/no-evidence.conf"
if ZINEROM_A52S_PORTS_DIR="$ports" ZINEROM_BOOT_EVIDENCE="$TMP/no-evidence.conf" \
    bash "$GUARD" A52s 8.5 full-installer true >"$TMP/claim.out" 2>&1; then
    echo "FAIL: a profile claiming a boot without recorded evidence was accepted." >&2
    exit 1
fi
grep -q 'claims BOOT_VERIFIED=true' "$TMP/claim.out"

# ---------------------------------- generation profile and donor resolver
for component in framework vendor kernel hal selinux; do
    [[ "$(bash "$GENERATIONS" state A52s 8.5 "$component")" == declared ]] \
        || { echo "FAIL: One UI 8.5 $component should be declared from the donor port." >&2; exit 1; }
done
[[ "$(bash "$DONORS" A52s 8.5 2>/dev/null)" == "SM-S711B" ]] \
    || { echo "FAIL: One UI 8.5 donor selection did not resolve to SM-S711B." >&2; exit 1; }

# The guide must state the real blockers and that no boot is proven.
for topic in 'schedtune' 'backed_block.len' 'ext4' 'SM-S711B' 'not boot-verified'; do
    grep -Fq "$topic" "$GUIDE" || { echo "FAIL: the guide is missing '$topic'." >&2; exit 1; }
done

echo "PASS: the A52s One UI 8.5 donor port is declared with its real blockers, builds only as an acknowledged experimental port, and is never reported as booted."
