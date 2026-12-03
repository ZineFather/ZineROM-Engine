#!/usr/bin/env bash
# CSC resolution and policy-report tests.
#
# Proves that automatic CSC selection comes from the exact firmware pin catalog
# (never from "newest"), that ambiguous or missing pins fail closed, that an
# explicit CSC is only accepted when it is well formed, and that the regional
# feature note is reported as declared/unlisted rather than as a device claim.
set -Eeuo pipefail

trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOLVER="$ROOT/ZineROM/engine/resolve-csc.sh"
PINS="$ROOT/ZineROM/configs/samloader-version-pins.conf"
POLICY="$ROOT/ZineROM/configs/csc-policy.conf"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-csc.XXXXXX")"
trap 'rm -rf -- "$TMP"' EXIT

# An explicit CSC is normalised, not guessed.
resolved="$(bash "$RESOLVER" SM-A528B 6.1 ins 2>/dev/null)"
[ "$resolved" = "INS" ] || { echo "FAIL: explicit CSC resolved to '$resolved', expected INS." >&2; exit 1; }

# Malformed input fails closed.
if bash "$RESOLVER" SM-A528B 6.1 XYZW >/dev/null 2>&1; then
    echo "FAIL: a four-character CSC was accepted." >&2; exit 1
fi
if bash "$RESOLVER" A528B 6.1 INS >/dev/null 2>&1; then
    echo "FAIL: a model without the SM- prefix was accepted." >&2; exit 1
fi
if bash "$RESOLVER" SM-A528B 10.0 INS >/dev/null 2>&1; then
    echo "FAIL: an unsupported One UI generation was accepted." >&2; exit 1
fi

# Automatic selection uses the pinned tuple for that exact model/generation.
resolved="$(bash "$RESOLVER" SM-S911B 6.1 2>/dev/null)"
[ "$resolved" = "EGY" ] || { echo "FAIL: pinned CSC resolved to '$resolved', expected EGY." >&2; exit 1; }

# `Automatic`/`AUTO` is a request to derive from the pins, not a literal CSC.
for auto in Automatic AUTOMATIC auto AUTO; do
    resolved="$(bash "$RESOLVER" SM-S911B 6.1 "$auto" 2>/dev/null)" || {
        echo "FAIL: CSC request '$auto' was rejected instead of deriving from the pin." >&2
        exit 1
    }
    [ "$resolved" = "EGY" ] || { echo "FAIL: '$auto' resolved to '$resolved', expected EGY." >&2; exit 1; }
done
if bash "$RESOLVER" SM-A528B 8.5 Automatic >"$TMP/out" 2>&1; then
    echo "FAIL: automatic CSC was derived for a generation with no pin." >&2
    exit 1
fi
grep -q 'no pinned CSC' "$TMP/out"

# A generation with no pin must not fall back to another generation or to latest.
if bash "$RESOLVER" SM-S911B 8.5 >"$TMP/out" 2>&1; then
    echo "FAIL: automatic CSC was selected without a pin." >&2; exit 1
fi
grep -q 'no pinned CSC' "$TMP/out"

# Two different CSCs for the same model/generation is ambiguous, not a choice.
cat > "$TMP/ambiguous.conf" <<'EOF'
SM-A528B|INS|6.1|A528BXXU1AAAA/A528BOJM1AAAA/A528BXXU1AAAA|https://example.invalid/a
SM-A528B|THL|6.1|A528BXXU1BBBB/A528BOJM1BBBB/A528BXXU1BBBB|https://example.invalid/b
EOF
if ZINEROM_SAMLOADER_PINS="$TMP/ambiguous.conf" bash "$RESOLVER" SM-A528B 6.1 >"$TMP/out" 2>&1; then
    echo "FAIL: an ambiguous pin set was resolved silently." >&2; exit 1
fi
grep -q 'different CSCs are pinned' "$TMP/out"

# One pin is enough, and it must be used verbatim.
cat > "$TMP/single.conf" <<'EOF'
SM-A528B|THL|6.1|A528BXXU1BBBB/A528BOJM1BBBB/A528BXXU1BBBB|https://example.invalid/b
EOF
resolved="$(ZINEROM_SAMLOADER_PINS="$TMP/single.conf" bash "$RESOLVER" SM-A528B 6.1 2>/dev/null)"
[ "$resolved" = "THL" ] || { echo "FAIL: single pinned CSC resolved to '$resolved', expected THL." >&2; exit 1; }

# ------------------------------------------------ regional feature reporting
bash "$RESOLVER" SM-A528B 6.1 INS >/dev/null 2>"$TMP/err"
grep -q 'native call recording: declared' "$TMP/err"
grep -q 'not device-verified' "$TMP/err"

bash "$RESOLVER" SM-A528B 6.1 ZZZ >/dev/null 2>"$TMP/err"
grep -q 'native call recording: unlisted' "$TMP/err"

# ------------------------------------------------ catalog integrity
[ -s "$PINS" ] || { echo "FAIL: the firmware pin catalog is empty." >&2; exit 1; }
while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in ''|'#'*) continue ;; esac
    fields="$(awk -F'|' '{ print NF }' <<< "$line")"
    [ "$fields" -eq 5 ] || { echo "FAIL: pin row does not have 5 fields: $line" >&2; exit 1; }
    model="$(printf '%s' "$line" | awk -F'|' '{ print $1 }')"
    csc="$(printf '%s' "$line" | awk -F'|' '{ print $2 }')"
    generation="$(printf '%s' "$line" | awk -F'|' '{ print $3 }')"
    [[ "$model" =~ ^SM-[A-Z0-9]{5,8}$ ]] || { echo "FAIL: pin model '$model' is not a Samsung model id." >&2; exit 1; }
    [[ "$csc" =~ ^[A-Z0-9]{3}$ ]] || { echo "FAIL: pin CSC '$csc' is not three characters." >&2; exit 1; }
    case "$generation" in 6.1|6.1.1|7.0|8.0|8.5|9.0) ;; *) echo "FAIL: pin generation '$generation' is unsupported." >&2; exit 1 ;; esac
done < "$PINS"

# The policy file must stay parseable and must not claim more than it can show.
while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in ''|'#'*) continue ;; esac
    [ "$(awk -F'|' '{ print NF }' <<< "$line")" -eq 3 ] \
        || { echo "FAIL: CSC policy row does not have 3 fields: $line" >&2; exit 1; }
    csc="$(printf '%s' "$line" | awk -F'|' '{ print $1 }')"
    state="$(printf '%s' "$line" | awk -F'|' '{ print $2 }')"
    [[ "$csc" =~ ^[A-Z0-9]{3}$ ]] || { echo "FAIL: CSC policy code '$csc' is invalid." >&2; exit 1; }
    case "$state" in declared|unlisted) ;; *) echo "FAIL: CSC policy state '$state' must be declared or unlisted." >&2; exit 1 ;; esac
done < "$POLICY"

echo "PASS: CSC resolution from exact pins, fail-closed ambiguity, explicit validation and declared-feature reporting."
