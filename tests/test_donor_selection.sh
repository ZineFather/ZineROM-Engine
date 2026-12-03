#!/usr/bin/env bash
# Donor (source firmware) selection tests.
#
# Proves that `TARGET_DEVICE=Automatic` is a real, deterministic, fail-closed
# decision instead of "pick anything":
#   * the A52s resolves to itself for its stock generation;
#   * a same-chipset donor wins when the target is not a candidate;
#   * a generation with no documented donor fails closed with an actionable
#     message rather than downloading an unrelated device;
#   * an explicit donor is accepted but reported as undocumented;
#   * a malformed or duplicated table entry fails closed.
#
# None of this is a compatibility or boot claim; the test only checks the
# selection logic.
set -Eeuo pipefail

trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOLVER="$ROOT/ZineROM/engine/resolve-donor.sh"
TABLE="$ROOT/ZineROM/configs/donor-compatibility.conf"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-donor.XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT

expect_value() {
    expected="$1"; description="$2"; shift 2
    actual="$("$@" 2>"$TMP/err")"
    if [ "$actual" != "$expected" ]; then
        echo "FAIL: $description resolved '$actual', expected '$expected'." >&2
        cat "$TMP/err" >&2
        exit 1
    fi
}

expect_fail() {
    description="$1"; shift
    if "$@" >"$TMP/out" 2>"$TMP/err"; then
        echo "FAIL: $description was accepted." >&2
        cat "$TMP/out" >&2
        exit 1
    fi
}

# ------------------------------------------------ documented A52s behaviour
expect_value SM-A528B "A52s One UI 6.1 (stock generation)" bash "$RESOLVER" A52s 6.1
grep -q 'same model as the target' "$TMP/err"
grep -q 'compatibility and boot remain unverified' "$TMP/err"
grep -q 'Download catalog: SM-A528B is listed' "$TMP/err"

# A documented donor that the cache picker omits must be reported as a picker
# gap, not silently treated as if it were selectable.
printf '# intentionally empty catalog\n' > "$TMP/empty-catalog.conf"
expect_value SM-A528B "A52s One UI 6.1 with an empty catalog" \
    env ZINEROM_FIRMWARE_BASES="$TMP/empty-catalog.conf" bash "$RESOLVER" A52s 6.1
grep -q 'WARNING: SM-A528B is not listed in firmware-bases.conf' "$TMP/err"
grep -q 'still downloads by exact model' "$TMP/err"

# The profile id must resolve exactly like the folder name.
expect_value SM-A528B "A52s profile id" bash "$RESOLVER" A52s5G 6.1 Automatic

# No Qualcomm donor is documented for 7.0, so the rank falls back to model id
# order among the documented Exynos bases. It must be stable, not random.
expect_value SM-G991B "A52s One UI 7.0" bash "$RESOLVER" A52s 7.0
grep -q 'no same-model or same-chipset donor' "$TMP/err"

# One UI 9.0 has a Qualcomm base, which must outrank the MediaTek/Exynos ones.
expect_value SM-S911B "A52s One UI 9.0" bash "$RESOLVER" A52s 9.0
grep -q 'same chipset family as the target' "$TMP/err"
grep -q 'SM-S911B' "$TMP/err"
grep -q 'Download catalog: SM-S911B is listed' "$TMP/err"

# ------------------------------------------- generations with no donor at all
for generation in 8.0; do
    expect_fail "A52s One UI $generation without a documented donor" bash "$RESOLVER" A52s "$generation"
    grep -q "no donor model is documented for One UI $generation" "$TMP/err"
    grep -q 'Enter an exact donor model' "$TMP/err"
done

# One UI 8.5 has a documented donor, recorded together with the A52s port profile.
expect_value SM-S711B "A52s One UI 8.5" bash "$RESOLVER" A52s 8.5
grep -q 'same chipset family as the target' "$TMP/err"

# ------------------------------------------------------------- explicit donor
expect_value SM-S921B "explicit custom donor" bash "$RESOLVER" A52s 8.5 SM-S921B
grep -q 'undocumented custom donor' "$TMP/err"
grep -q 'WARNING: SM-S921B is not listed in firmware-bases.conf' "$TMP/err"

expect_value SM-S911B "explicit documented donor" bash "$RESOLVER" A52s 9.0 sm-s911b
grep -q 'documented base' "$TMP/err"
grep -q 'Download catalog: SM-S911B is listed' "$TMP/err"

# An explicit donor is still a Samsung model id, not free text.
expect_fail "free-text donor" bash "$RESOLVER" A52s 8.5 not-a-model
grep -q 'is not a Samsung model id' "$TMP/err"

# Invalid arguments are rejected.
expect_fail "unknown generation" bash "$RESOLVER" A52s 10.0
expect_fail "unknown target" bash "$RESOLVER" DoesNotExist 6.1

# ------------------------------------------------------ table integrity gates
cp "$TABLE" "$TMP/good.conf"

awk -F'|' 'BEGIN{print "SM-A528B|6.1|Qualcomm|documented|dup"}' /dev/null > "$TMP/dup-row.txt"
cat "$TMP/good.conf" "$TMP/dup-row.txt" > "$TMP/dup.conf"
expect_fail "duplicate donor row" env ZINEROM_DONOR_TABLE="$TMP/dup.conf" bash "$RESOLVER" A52s 6.1
grep -q 'duplicate row' "$TMP/err"

printf 'SM-A528B|6.1|Snapdragon|documented|bad chipset\n' > "$TMP/bad-chips.txt"
cat "$TMP/good.conf" "$TMP/bad-chips.txt" > "$TMP/bad-chipset.conf"
expect_fail "invalid chipset value" env ZINEROM_DONOR_TABLE="$TMP/bad-chipset.conf" bash "$RESOLVER" A52s 6.1
grep -q 'invalid chipset' "$TMP/err"

printf 'SM-A528B|6.1|Qualcomm|verified|wrong status\n' > "$TMP/bad-status.txt"
cat "$TMP/good.conf" "$TMP/bad-status.txt" > "$TMP/bad-status.conf"
expect_fail "unknown status value" env ZINEROM_DONOR_TABLE="$TMP/bad-status.conf" bash "$RESOLVER" A52s 6.1
grep -q 'invalid status' "$TMP/err"

printf 'SM-A528B|6.1|Qualcomm|documented\n' > "$TMP/short-row.txt"
cat "$TMP/good.conf" "$TMP/short-row.txt" > "$TMP/short.conf"
expect_fail "row with a missing field" env ZINEROM_DONOR_TABLE="$TMP/short.conf" bash "$RESOLVER" A52s 6.1
grep -q 'field count 4' "$TMP/err"

# ------------------------------------- the shipped table stays internally sane
[ -s "$TABLE" ] || { echo "FAIL: donor compatibility table is empty." >&2; exit 1; }
while IFS='|' read -r model generation chipset status notes; do
    case "$model" in ''|'#'*) continue ;; esac
    [[ "$model" =~ ^SM-[A-Z0-9]{5,8}$ ]] || { echo "FAIL: bad model '$model'." >&2; exit 1; }
    case "$generation" in 6.1|6.1.1|7.0|8.0|8.5|9.0) ;; *) echo "FAIL: bad generation '$generation'." >&2; exit 1 ;; esac
    [ "$status" = documented ] || { echo "FAIL: bad status '$status'." >&2; exit 1; }
    [ -n "$notes" ] || { echo "FAIL: row without notes: $model / $generation" >&2; exit 1; }
done < "$TABLE"

echo "PASS: donor selection is deterministic, prefers the same model/chipset, and fails closed when no documented donor exists."
