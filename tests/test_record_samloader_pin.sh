#!/usr/bin/env bash
# Tests for the Samloader pin recorder.
#
# The recorder is deliberately a text editor with rules: it must never invent a
# tuple, never silently create a second row for one model/CSC/generation, and
# never change the catalog when an input is invalid.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/ZineROM/engine/record-samloader-pin.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PINS="$TMP/pins.conf"
S911='SM-S911B|EGY|6.1|S911BXXS6CXHA/S911BOXM6CXH7/S911BXXU6CXH7|https://samfw.com/firmware/SM-S911B/EGY/S911BXXS6CXHA'
A52S='SM-A528B|INS|6.1|A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1|https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1'
A52S_NEW='SM-A528B|INS|6.1|A528BXXS9GXF2/A528BOXM9GXF2/A528BXXS9GXF2|https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF2'

reset_catalog() {
    printf '# ZineROM Samloader pin catalog\n%s\n' "$S911" > "$PINS"
}

reset_catalog
bash "$TOOL" --model SM-A528B --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1' \
    --pins "$PINS" > "$TMP/record.log" 2>&1
grep -qxF "$A52S" "$PINS"
grep -qxF "$S911" "$PINS"
[[ "$(grep -c '^SM-A528B|INS|6.1|' "$PINS")" -eq 1 ]]

# samloader-rs returns a 4-part PDA/CSC/CP/AP tuple; it must be recorded as-is.
A52S_FOUR='SM-A528B|NPB|6.1|A528BXXSBGYI3/A528BODMBGYC1/A528BXXSBGYI5/A528BXXSBGYI3|https://samfw.com/firmware/SM-A528B/NPB/A528BXXSBGYI3'
bash "$TOOL" --model SM-A528B --csc NPB --oneui 6.1 \
    --version 'A528BXXSBGYI3/A528BODMBGYC1/A528BXXSBGYI5/A528BXXSBGYI3' \
    --source-url 'https://samfw.com/firmware/SM-A528B/NPB/A528BXXSBGYI3' \
    --pins "$PINS" > "$TMP/four-part.log" 2>&1
grep -qxF "$A52S_FOUR" "$PINS"

# CSC is normalised to upper case, the stored row is exact.
bash "$TOOL" --model SM-A528B --csc ins --oneui 6.1 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1' \
    --pins "$PINS" > "$TMP/again.log" 2>&1
grep -q 'Already recorded' "$TMP/again.log"
[[ "$(grep -c '^SM-A528B|INS|6.1|' "$PINS")" -eq 1 ]]

# A different tuple for an occupied key needs an explicit --replace.
cp "$PINS" "$TMP/before.conf"
if bash "$TOOL" --model SM-A528B --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF2/A528BOXM9GXF2/A528BXXS9GXF2' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF2' \
    --pins "$PINS" > "$TMP/conflict.log" 2>&1; then
    echo "FAIL: a conflicting pin was accepted without --replace." >&2
    exit 1
fi
if ! cmp -s "$TMP/before.conf" "$PINS"; then
    echo "FAIL: a refused conflicting pin still changed the catalog." >&2
    exit 1
fi
grep -q 'already pinned' "$TMP/conflict.log"

bash "$TOOL" --model SM-A528B --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF2/A528BOXM9GXF2/A528BXXS9GXF2' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF2' \
    --replace --pins "$PINS" > "$TMP/replace.log" 2>&1
grep -qxF "$A52S_NEW" "$PINS"
grep -qxF "$S911" "$PINS"
if grep -qxF "$A52S" "$PINS"; then
    echo "FAIL: --replace left the old tuple behind." >&2
    exit 1
fi
[[ "$(grep -c '^SM-A528B|INS|6.1|' "$PINS")" -eq 1 ]]

# Invalid input must not rewrite the catalog.
reset_catalog
cp "$PINS" "$TMP/valid.conf"
invalid_case() {
    local label="$1"; shift
    cp "$TMP/valid.conf" "$PINS"
    if bash "$TOOL" "$@" --pins "$PINS" > "$TMP/invalid.log" 2>&1; then
        echo "FAIL: invalid input was accepted: $label" >&2
        exit 1
    fi
    if ! cmp -s "$TMP/valid.conf" "$PINS"; then
        echo "FAIL: invalid input changed the catalog: $label" >&2
        exit 1
    fi
}
invalid_case 'lower-case model' --model sm-a528b --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1'
invalid_case 'short CSC' --model SM-A528B --csc IN --oneui 6.1 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1'
invalid_case 'unknown generation' --model SM-A528B --csc INS --oneui 6 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1'
invalid_case 'foreign tuple prefix' --model SM-A528B --csc INS --oneui 6.1 \
    --version 'S911BXXS6CXHA/S911BOXM6CXH7/S911BXXU6CXH7' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1'
invalid_case 'two-part tuple' --model SM-A528B --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1'
invalid_case 'plain http source' --model SM-A528B --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1' \
    --source-url 'http://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1'

# An ambiguous or malformed catalog is refused instead of appended to.
printf '%s\n%s\n' "$A52S" "$A52S_NEW" > "$PINS"
cp "$PINS" "$TMP/duplicate.conf"
if bash "$TOOL" --model SM-A528B --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF3/A528BOXM9GXF3/A528BXXS9GXF3' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF3' \
    --pins "$PINS" > "$TMP/duplicate.log" 2>&1; then
    echo "FAIL: an ambiguous catalog was accepted." >&2
    exit 1
fi
grep -q 'different rows' "$TMP/duplicate.log"
cmp -s "$TMP/duplicate.conf" "$PINS"

printf 'SM-A528B|INS|6.1|A528BXXS9GXF1\n' > "$PINS"
cp "$PINS" "$TMP/malformed.conf"
if bash "$TOOL" --model SM-A528B --csc INS --oneui 6.1 \
    --version 'A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1' \
    --source-url 'https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1' \
    --pins "$PINS" > "$TMP/malformed.log" 2>&1; then
    echo "FAIL: a malformed catalog was accepted." >&2
    exit 1
fi
grep -q 'malformed' "$TMP/malformed.log"
cmp -s "$TMP/malformed.conf" "$PINS"

echo "PASS: pin recorder appends only an explicit valid tuple (3- or 4-part), is idempotent, requires --replace for a conflict, and leaves the catalog untouched on invalid or ambiguous input."
