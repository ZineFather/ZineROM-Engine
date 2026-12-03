#!/usr/bin/env bash
# Tests for the per-generation component profile table and its reader.
#
# The table is the answer to "what is actually missing for One UI N on this
# target?", so the test proves both directions: the shipped table is complete
# and coherent, and a malformed table is rejected instead of rendering an
# incomplete report.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="$ROOT/ZineROM/engine/generation-profile.sh"
TABLE="$ROOT/ZineROM/configs/generation-profiles.conf"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ------------------------------------------------------------ shipped table
out="$(bash "$PROFILE" validate)"
grep -q 'all 8 components present' <<< "$out"
grep -q 'A52s|6.1|vendor|native|' "$TABLE"

rows="$(bash "$PROFILE" rows A52s 6.1)"
[[ "$(wc -l <<< "$rows" | tr -d ' ')" -eq 8 ]] \
    || { echo "FAIL: A52s / One UI 6.1 should declare 8 components." >&2; exit 1; }
[[ "$(cut -d'|' -f1 <<< "$rows" | tr '\n' ' ')" == "android framework vendor kernel hal selinux partitions patches " ]] \
    || { echo "FAIL: components are not reported in canonical order." >&2; exit 1; }
# The stock generation is the only one whose vendor/kernel/HAL come from the
# device itself.
for component in vendor kernel hal selinux framework; do
    [[ "$(bash "$PROFILE" state A52s 6.1 "$component")" == native ]] \
        || { echo "FAIL: One UI 6.1 $component should be native." >&2; exit 1; }
done

# Newer generations must name their missing components instead of claiming a
# verified stack.
for generation in 7.0 8.0 9.0; do
    for component in vendor kernel hal selinux framework; do
        [[ "$(bash "$PROFILE" state A52s "$generation" "$component")" == missing ]] \
            || { echo "FAIL: One UI $generation $component should be declared missing." >&2; exit 1; }
    done
    rows="$(bash "$PROFILE" rows A52s "$generation")"
    [[ "$(wc -l <<< "$rows" | tr -d ' ')" -eq 8 ]] \
        || { echo "FAIL: One UI $generation must declare all 8 components." >&2; exit 1; }
    # Partitions are physical, so they stay declared on every generation.
    [[ "$(bash "$PROFILE" state A52s "$generation" partitions)" == declared ]] \
        || { echo "FAIL: One UI $generation partitions should be declared." >&2; exit 1; }
    grep -q "One UI $generation requires Android" <<< "$rows" \
        || { echo "FAIL: One UI $generation does not declare its Android release." >&2; exit 1; }
done

# One UI 8.5 has a documented donor port profile, so its components are
# declared from that donor - still not a boot or hardware verification.
for component in vendor kernel hal selinux framework; do
    [[ "$(bash "$PROFILE" state A52s 8.5 "$component")" == declared ]] \
        || { echo "FAIL: One UI 8.5 $component should be declared from the donor port." >&2; exit 1; }
done
rows="$(bash "$PROFILE" rows A52s 8.5)"
[[ "$(wc -l <<< "$rows" | tr -d ' ')" -eq 8 ]] \
    || { echo "FAIL: One UI 8.5 must declare all 8 components." >&2; exit 1; }
grep -q 'SM-S711B' <<< "$rows"
grep -q 'schedtune' <<< "$rows"
grep -q 'One UI 8.5 requires Android' <<< "$rows"
[[ "$(bash "$PROFILE" state A52s 8.5 partitions)" == declared ]] \
    || { echo "FAIL: One UI 8.5 partitions should be declared." >&2; exit 1; }

# A target with no profile is a distinct outcome, not an empty success.
set +e
bash "$PROFILE" rows A15 8.5 > "$TMP/none.out" 2> "$TMP/none.err"
none_status=$?
set -e
[[ "$none_status" -eq 3 ]] || { echo "FAIL: a target without a profile must exit 3, got $none_status." >&2; exit 1; }
grep -q 'no generation profile is declared for A15 / One UI 8.5' "$TMP/none.err"
[[ ! -s "$TMP/none.out" ]] || { echo "FAIL: a missing profile printed rows." >&2; exit 1; }

# ------------------------------------------------------ malformed tables fail
expect_invalid() {
    name="$1"; fragment="$2"
    set +e
    ZINEROM_GENERATION_PROFILES="$TMP/$name.conf" bash "$PROFILE" validate > "$TMP/$name.out" 2> "$TMP/$name.err"
    status=$?
    set -e
    [[ "$status" -ne 0 ]] || { echo "FAIL: $name table was accepted." >&2; exit 1; }
    grep -q "$fragment" "$TMP/$name.err" \
        || { cat "$TMP/$name.err"; echo "FAIL: $name did not report '$fragment'." >&2; exit 1; }
}

# Four fields.
printf 'A52s|6.1|vendor|native\n' > "$TMP/fields.conf"
expect_invalid fields 'expected 5 fields'

# Unknown state.
sed 's/^A52s|6.1|vendor|native|/A52s|6.1|vendor|probably|/' "$TABLE" > "$TMP/state.conf"
expect_invalid state "invalid state 'probably'"

# Unknown component.
sed 's/^A52s|6.1|vendor|/A52s|6.1|camera|/' "$TABLE" > "$TMP/component.conf"
expect_invalid component "invalid component 'camera'"

# Unknown generation.
sed 's/^A52s|6.1|/A52s|6.5|/' "$TABLE" > "$TMP/generation.conf"
expect_invalid generation "invalid One UI generation '6.5'"

# Duplicate component inside one profile.
sed 's/^A52s|6.1|hal|native|/A52s|6.1|vendor|native|/' "$TABLE" > "$TMP/duplicate.conf"
expect_invalid duplicate 'duplicate row for A52s/6.1/vendor'

# A profile that omits a component must not silently render as complete.
grep -v '^A52s|6.1|selinux|' "$TABLE" > "$TMP/incomplete.conf"
expect_invalid incomplete "A52s/6.1 is missing the 'selinux' row"

echo "PASS: generation profiles are complete per target/generation, the stock generation is native, newer generations name their missing components, and malformed tables fail closed."
