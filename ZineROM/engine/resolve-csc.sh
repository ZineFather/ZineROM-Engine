#!/usr/bin/env bash
# ZineROM Engine CSC resolver.
#
#   ZineROM/engine/resolve-csc.sh SM-S911B 6.1          -> EGY   (from the pin catalog)
#   ZineROM/engine/resolve-csc.sh SM-A528B 6.1 INS      -> INS   (explicit request)
#   ZineROM/engine/resolve-csc.sh SM-A528B 6.1 Automatic-> EGY/... (same as no argument)
#   ZineROM/engine/resolve-csc.sh SM-A528B 8.5          -> error (no pinned CSC)
#
# Rationale: a CSC is only safe when it actually has firmware for the exact
# model and One UI generation. Guessing "the newest CSC" produces a download
# that fails minutes later, or a mismatched tuple that samloader rejects. The
# existing fail-closed pin catalog (ZineROM/configs/samloader-version-pins.conf)
# already knows which (model, generation) tuples exist, so automatic selection
# is derived from it instead of from a separate, drifting list.
#
# Rules:
#   * an explicit CSC is validated syntactically and printed as-is (uppercased);
#   * `Automatic`/`AUTO` is the same as omitting the CSC;
#   * every pin for (model, generation) must agree on exactly one CSC,
#     otherwise the request is ambiguous and fails closed;
#   * no pin at all is an error: supply TARGET_DEVICE_CSC explicitly.
#
# On success the CSC is printed on stdout. A one-line advisory describing
# declared (never verified) regional features is printed on stderr, so callers
# can keep stdout clean for `$(...)`.
set -Eeuo pipefail

usage() {
    echo "Usage: $0 <model> <oneui: 6.1|6.1.1|7.0|8.0|8.5|9.0> [CSC]" >&2
    exit 2
}

[[ $# -ge 2 && $# -le 3 ]] || usage
model="$1"
generation="$2"
requested="${3:-}"

if [[ ! "$model" =~ ^SM-[A-Z0-9]{5,8}$ ]]; then
    echo "ERROR: invalid Samsung model '$model'." >&2
    exit 2
fi
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if ! bash "$ROOT/ZineROM/engine/oneui-generation.sh" known "$generation" >/dev/null 2>&1; then
    echo "ERROR: unsupported One UI generation '$generation' (known: $(bash "$ROOT/ZineROM/engine/oneui-generation.sh" list | tr '\n' ' '))." >&2
    exit 2
fi
# `Automatic` (any casing) is a request to derive the CSC from the pins, which
# is what an empty argument already does. It is accepted explicitly because the
# build workflow passes TARGET_DEVICE_CSC through verbatim, and a user typing
# "Automatic" must not be rejected as a malformed CSC.
case "${requested^^}" in
    AUTOMATIC|AUTO) requested="" ;;
esac
if [[ -n "$requested" && ! "$requested" =~ ^[A-Za-z0-9]{3}$ ]]; then
    echo "ERROR: CSC '$requested' must be exactly three alphanumeric characters, or Automatic." >&2
    exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PINS="${ZINEROM_SAMLOADER_PINS:-$ROOT/ZineROM/configs/samloader-version-pins.conf}"
POLICY="${ZINEROM_CSC_POLICY:-$ROOT/ZineROM/configs/csc-policy.conf}"

if [[ -n "$requested" ]]; then
    csc="${requested^^}"
    source_kind="requested"
else
    [[ -f "$PINS" ]] || { echo "ERROR: Samloader pin catalog not found: $PINS" >&2; exit 1; }
    candidates="$(awk -F'|' -v m="$model" -v g="$generation" '
        /^[[:space:]]*(#|$)/ { next }
        $1 == m && $3 == g && $2 != "" { print $2 }
    ' "$PINS" | sort -u)"
    count="$(printf '%s\n' "$candidates" | sed '/^$/d' | wc -l | tr -d ' ')"
    if [[ "$count" -eq 0 ]]; then
        echo "ERROR: no pinned CSC for $model / One UI $generation. Set TARGET_DEVICE_CSC explicitly, or add an exact firmware pin first." >&2
        exit 1
    fi
    if [[ "$count" -ne 1 ]]; then
        echo "ERROR: $count different CSCs are pinned for $model / One UI $generation ($(printf '%s' "$candidates" | tr '\n' ' ')). Set TARGET_DEVICE_CSC explicitly." >&2
        exit 1
    fi
    csc="$candidates"
    source_kind="pin"
fi

# ------------------------------------------------ declared regional feature note
# This is a documentation lookup, not a device test. A CSC missing from the
# policy file is reported as unlisted rather than assumed to have or lack a
# feature.
call_recording="unlisted"
if [[ -f "$POLICY" ]]; then
    row="$(awk -F'|' -v c="$csc" '
        /^[[:space:]]*(#|$)/ { next }
        $1 == c { print; exit }
    ' "$POLICY")"
    if [[ -n "$row" ]]; then
        call_recording="$(printf '%s' "$row" | awk -F'|' '{ print $2 }')"
    fi
fi
echo "CSC $csc for $model / One UI $generation (source: $source_kind); native call recording: $call_recording (declared, not device-verified)." >&2

printf '%s\n' "$csc"
