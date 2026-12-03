#!/usr/bin/env bash
# ZineROM One UI generation map reader.
#
#   oneui-generation.sh validate            Validate the shipped table.
#   oneui-generation.sh list                Print generations in table order.
#   oneui-generation.sh known <generation>  Exit 0 when declared, 1 otherwise.
#   oneui-generation.sh code <generation>   Print ro.build.version.oneui code.
#   oneui-generation.sh android <generation> Print the Android release.
#   oneui-generation.sh sdk <generation>    Print the Android SDK level.
#   oneui-generation.sh generation <code>   Print the generation for a code.
#   oneui-generation.sh regex               Print an anchored awk/sed regex.
#
# Why a reader instead of a case statement in every script: the engine used to
# hardcode `6.1 -> 60100` in the compatibility preflight, the A52s preflight,
# the build-profile guard, the pin recorder, the CSC resolver and the donor
# resolver. One UI 6.1.1 (60101) was therefore either rejected or compared as a
# string ("6.1" != "60100"), which produced a false warning on a perfectly valid
# 6.1 build. This file makes the map editable once and keeps every consumer in
# agreement.
#
# The table is data, not a compatibility claim. A generation being known only
# means the engine can validate it; per-target support is decided by
# compatibility.conf, generation-profiles.conf and boot-evidence.conf.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TABLE="${ZINEROM_ONEUI_GENERATIONS:-$ROOT/ZineROM/configs/oneui-generations.conf}"

die() { echo "ERROR: $*" >&2; exit 1; }

[[ -f "$TABLE" ]] || die "One UI generation table not found: $TABLE"

# Strip CR from files authored on Windows so `6.1\r` never becomes a lookup miss.
rows() {
    awk '{ sub(/\r$/, ""); print }' "$TABLE"
}

validate_table() {
    local line lineno=0 generation code android sdk extra errors=0
    declare -A seen_generation=()
    declare -A seen_code=()
    while IFS= read -r line; do
        lineno=$((lineno + 1))
        case "$line" in ''|'#'*) continue ;; esac
        IFS='|' read -r generation code android sdk extra <<< "$line"
        if [[ -n "${extra:-}" ]]; then
            echo "ERROR: $TABLE:$lineno: expected 4 fields (generation|code|android|sdk)." >&2
            errors=$((errors + 1))
            continue
        fi
        [[ "$generation" =~ ^[0-9]+(\.[0-9]+)*$ ]] \
            || { echo "ERROR: $TABLE:$lineno: invalid generation '$generation'." >&2; errors=$((errors + 1)); }
        [[ "$code" =~ ^[0-9]{5}$ ]] \
            || { echo "ERROR: $TABLE:$lineno: invalid One UI code '$code' (expected 5 digits)." >&2; errors=$((errors + 1)); }
        [[ "$android" =~ ^[0-9]{1,2}$ ]] \
            || { echo "ERROR: $TABLE:$lineno: invalid Android release '$android'." >&2; errors=$((errors + 1)); }
        [[ "$sdk" =~ ^[0-9]{2}$ ]] \
            || { echo "ERROR: $TABLE:$lineno: invalid Android SDK '$sdk'." >&2; errors=$((errors + 1)); }
        if [[ -n "${seen_generation[$generation]:-}" ]]; then
            echo "ERROR: $TABLE:$lineno: duplicate generation '$generation'." >&2
            errors=$((errors + 1))
        fi
        if [[ -n "${seen_code[$code]:-}" ]]; then
            echo "ERROR: $TABLE:$lineno: duplicate One UI code '$code'." >&2
            errors=$((errors + 1))
        fi
        seen_generation[$generation]=1
        seen_code[$code]=1
    done < <(rows)
    (( errors == 0 )) || return 1
    printf 'One UI generation map: %s generations, codes unique and complete.\n' "${#seen_generation[@]}"
}

list_generations() {
    rows | awk -F'|' '!/^[[:space:]]*(#|$)/ { print $1 }'
}

lookup() {
    local generation="$1" field="$2" value
    value="$(rows | awk -F'|' -v g="$generation" -v f="$field" '
        !/^[[:space:]]*(#|$)/ && $1 == g { print $f; found = 1 }
        END { exit(found ? 0 : 1) }
    ')" || return 1
    printf '%s\n' "$value"
}

code_for() {
    lookup "$1" 2
}

generation_for_code() {
    local code="$1" generation
    generation="$(rows | awk -F'|' -v c="$code" '
        !/^[[:space:]]*(#|$)/ && $2 == c { print $1; found = 1 }
        END { exit(found ? 0 : 1) }
    ')" || return 1
    printf '%s\n' "$generation"
}

generation_regex() {
    local first=1 generation escaped
    printf '^('
    while IFS= read -r generation; do
        [[ -n "$generation" ]] || continue
        # Use a bracket expression for the dot so the pattern survives awk -v,
        # which processes backslash escapes in its assignment.
        escaped="${generation//./[.]}"
        if [[ "$first" -eq 0 ]]; then printf '|'; fi
        printf '%s' "$escaped"
        first=0
    done < <(list_generations)
    printf ')$\n'
}

usage() {
    cat >&2 <<'EOF'
Usage:
  oneui-generation.sh validate
  oneui-generation.sh list
  oneui-generation.sh known <generation>
  oneui-generation.sh code <generation>
  oneui-generation.sh android <generation>
  oneui-generation.sh sdk <generation>
  oneui-generation.sh generation <oneui-code>
  oneui-generation.sh regex
EOF
    exit 2
}

case "${1:-}" in
    validate)
        [[ $# -eq 1 ]] || usage
        validate_table
        ;;
    list)
        [[ $# -eq 1 ]] || usage
        validate_table >/dev/null
        list_generations
        ;;
    known)
        [[ $# -eq 2 ]] || usage
        validate_table >/dev/null
        lookup "$2" 1 >/dev/null
        ;;
    code)
        [[ $# -eq 2 ]] || usage
        validate_table >/dev/null
        code_for "$2" || die "unsupported One UI generation '$2' (known: $(list_generations | tr '\n' ' '))"
        ;;
    android)
        [[ $# -eq 2 ]] || usage
        validate_table >/dev/null
        lookup "$2" 3 || die "unsupported One UI generation '$2'"
        ;;
    sdk)
        [[ $# -eq 2 ]] || usage
        validate_table >/dev/null
        lookup "$2" 4 || die "unsupported One UI generation '$2'"
        ;;
    generation)
        [[ $# -eq 2 ]] || usage
        validate_table >/dev/null
        generation_for_code "$2" || die "unknown One UI code '$2'"
        ;;
    regex)
        [[ $# -eq 1 ]] || usage
        validate_table >/dev/null
        generation_regex
        ;;
    *)
        usage
        ;;
esac
