#!/usr/bin/env bash
# ZineROM Engine donor (source firmware) resolver.
#
#   ZineROM/engine/resolve-donor.sh A52s 6.1              -> SM-A528B   (the target itself)
#   ZineROM/engine/resolve-donor.sh A52s 9.0              -> SM-S911B   (same chipset family)
#   ZineROM/engine/resolve-donor.sh A52s 8.5              -> error (no documented donor)
#   ZineROM/engine/resolve-donor.sh A52s 8.5 SM-S921B     -> SM-S921B   (explicit custom donor)
#
# The build workflow lets TARGET_DEVICE be `Automatic`. In that case the engine
# must pick a download target itself, and the only safe basis for that is a
# table of donors the project actually documents for the requested One UI
# generation. This script owns that decision:
#
#   1. an explicit model is accepted as a custom donor (the user may know a base
#      the catalog does not), but it is reported as undocumented when the table
#      has no row for it;
#   2. `Automatic` only ranks rows declared for the exact One UI generation;
#   3. ranking is deterministic and reported: the target's own model first, then
#      rows whose chipset family matches the target, then the remaining rows by
#      model id;
#   4. no row for the generation is an error naming exactly what is missing;
#   5. it reports whether the chosen model is listed in firmware-bases.conf (the
#      cache workflow's picker). An unlisted donor is still a valid exact download
#      target; the notice exists so the picker gap is visible, not to change the
#      choice.
#
# The chosen model is printed on stdout so callers can use `$(...)`. The ranking
# and its reasons go to stderr. Nothing here is a compatibility or boot claim:
# the extracted firmware is still verified at build time.
set -Eeuo pipefail

usage() {
    echo "Usage: $0 <target-folder|profile-id> <oneui: 6.1|6.1.1|7.0|8.0|8.5|9.0> [model|Automatic]" >&2
    exit 2
}

[[ $# -ge 2 && $# -le 3 ]] || usage
target_arg="$1"
generation="$2"
requested="${3:-Automatic}"

ONEUI_HELPER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/oneui-generation.sh"
if ! bash "$ONEUI_HELPER" known "$generation" >/dev/null 2>&1; then
    echo "ERROR: unsupported One UI generation '$generation' (known: $(bash "$ONEUI_HELPER" list | tr '\n' ' '))." >&2
    exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TABLE="${ZINEROM_DONOR_TABLE:-$ROOT/ZineROM/configs/donor-compatibility.conf}"
BASES="${ZINEROM_FIRMWARE_BASES:-$ROOT/ZineROM/configs/firmware-bases.conf}"

if [[ -d "$target_arg" ]]; then
    TARGET_DIR="$(cd "$target_arg" && pwd)"
else
    TARGET_DIR="$(bash "$ROOT/ZineROM/engine/target-dir.sh" "$target_arg")" || exit 1
fi
CONFIG="$TARGET_DIR/config"
[[ -f "$CONFIG" ]] || { echo "ERROR: target config missing: $CONFIG" >&2; exit 1; }

config() { sed -n "s/^$1=//p" "$CONFIG" | head -n 1 | tr -d '\r'; }
TARGET_NAME="$(config TARGET_NAME)"
[[ -n "$TARGET_NAME" ]] || TARGET_NAME="$(basename "$TARGET_DIR")"
TARGET_MODEL="$(config TARGET_MODEL)"
TARGET_CHIPSET="$(config STOCK_DEVICE_CHIPSET)"
[[ -n "$TARGET_CHIPSET" ]] || TARGET_CHIPSET="Unknown"

# ------------------------------------------------------------- table integrity
# A malformed row would silently remove a generation from consideration, which
# is exactly the kind of quiet failure this script exists to prevent. The
# generation regex comes from the central map so One UI 6.1.1 is accepted here
# the moment it is declared there.
GEN_REGEX="$(bash "$ROOT/ZineROM/engine/oneui-generation.sh" regex)"
if [[ -f "$TABLE" ]]; then
    bad="$(awk -F'|' -v gen_re="$GEN_REGEX" '
        /^[[:space:]]*(#|$)/ { next }
        NF != 5 { print "field count " NF " in: " $0; next }
        $1 !~ /^SM-[A-Z0-9]{5,8}$/ { print "invalid model in: " $0; next }
        $2 !~ gen_re { print "invalid generation in: " $0; next }
        $3 != "Qualcomm" && $3 != "Exynos" && $3 != "MediaTek" && $3 != "Unknown" { print "invalid chipset in: " $0; next }
        $4 != "documented" { print "invalid status in: " $0; next }
        { key = $1 "|" $2; if (seen[key]++) print "duplicate row for " $1 " / " $2 }
    ' "$TABLE")"
    if [[ -n "$bad" ]]; then
        echo "ERROR: $TABLE is malformed:" >&2
        printf '%s\n' "$bad" | sed 's/^/       /' >&2
        exit 1
    fi
fi

is_automatic() {
    case "${1^^}" in
        AUTOMATIC|AUTO|'') return 0 ;;
        *) return 1 ;;
    esac
}

# The donor table decides *which* firmware to download; the catalog only decides
# whether the cache workflow's picker lists it. Automatic may legitimately choose
# a documented donor that the picker does not list, so this is a notice, never a
# reason to change the choice or the build.
catalog_has() {
    [[ -f "$BASES" ]] || return 1
    awk -F'|' -v m="$1" '
        /^[[:space:]]*(#|$)/ { next }
        $1 == m { found = 1 }
        END { exit(found ? 0 : 1) }
    ' "$BASES"
}

catalog_notice() {
    if catalog_has "$1"; then
        echo "  Download catalog: $1 is listed in firmware-bases.conf." >&2
    else
        echo "  WARNING: $1 is not listed in firmware-bases.conf; the cache workflow needs Custom model to warm it. The build still downloads by exact model." >&2
    fi
}

# --------------------------------------------------------------- explicit path
if ! is_automatic "$requested"; then
    model="${requested^^}"
    if [[ ! "$model" =~ ^SM-[A-Z0-9]{5,8}$ ]]; then
        echo "ERROR: donor '$requested' is not a Samsung model id (SM-...), and is not Automatic." >&2
        exit 2
    fi
    declared="no"
    if [[ -f "$TABLE" ]] && awk -F'|' -v m="$model" -v g="$generation" \
        '/^[[:space:]]*(#|$)/ { next } $1 == m && $2 == g { found = 1 } END { exit(found ? 0 : 1) }' "$TABLE"; then
        declared="yes"
    fi
    if [[ "$declared" == "yes" ]]; then
        echo "Donor $model for One UI $generation: documented base (not a compatibility or boot claim)." >&2
    else
        echo "Donor $model for One UI $generation: undocumented custom donor. The build still verifies the extracted One UI version; compatibility and boot remain unverified." >&2
    fi
    catalog_notice "$model"
    printf '%s\n' "$model"
    exit 0
fi

# -------------------------------------------------------------- automatic path
[[ -f "$TABLE" ]] || { echo "ERROR: donor compatibility table not found: $TABLE" >&2; exit 1; }

candidates="$(awk -F'|' -v g="$generation" '
    /^[[:space:]]*(#|$)/ { next }
    $2 == g { printf "%s|%s\n", $1, $3 }
' "$TABLE")"

count="$(printf '%s\n' "$candidates" | sed '/^$/d' | wc -l | tr -d ' ')"
if [[ "$count" -eq 0 ]]; then
    echo "ERROR: no donor model is documented for One UI $generation, so TARGET_DEVICE=Automatic cannot choose one." >&2
    echo "       Enter an exact donor model in TARGET_DEVICE instead; the engine verifies its One UI" >&2
    echo "       version at build time and will not pretend a donor exists." >&2
    exit 1
fi

# Rank: same model (0) > same chipset (1) > different chipset (2), then model id.
ranked="$(printf '%s\n' "$candidates" | awk -F'|' -v tm="$TARGET_MODEL" -v tc="$TARGET_CHIPSET" '
    {
        if ($1 == tm) tier = 0
        else if (tc != "Unknown" && $2 == tc) tier = 1
        else tier = 2
        printf "%d|%s|%s\n", tier, $1, $2
    }
' | sort -t'|' -k1,1n -k2,2)"

chosen="$(printf '%s\n' "$ranked" | head -n 1 | cut -d'|' -f2)"
chosen_chipset="$(printf '%s\n' "$ranked" | head -n 1 | cut -d'|' -f3)"

reason="same model as the target"
case "$(printf '%s\n' "$ranked" | head -n 1 | cut -d'|' -f1)" in
    0) reason="same model as the target" ;;
    1) reason="same chipset family as the target ($TARGET_CHIPSET)" ;;
    *) reason="no same-model or same-chipset donor is documented for this generation" ;;
esac

echo "Donor for $TARGET_NAME / One UI $generation: $chosen ($chosen_chipset), chosen because $reason." >&2
echo "  documented candidates: $(printf '%s\n' "$ranked" | cut -d'|' -f2 | tr '\n' ' ')" >&2
catalog_notice "$chosen"
echo "  This selects a download target only; compatibility and boot remain unverified." >&2

printf '%s\n' "$chosen"
