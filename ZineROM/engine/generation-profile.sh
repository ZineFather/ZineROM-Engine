#!/usr/bin/env bash
# ZineROM per-generation component profile reader.
#
#   generation-profile.sh validate
#       Validates ZineROM/configs/generation-profiles.conf as a whole.
#
#   generation-profile.sh rows <target> <oneui>
#       Prints `component|state|detail` for that target/generation in canonical
#       component order. Exits 3 when the target has no profile for it, so a
#       caller can distinguish "declared nothing" from "declared it missing".
#
#   generation-profile.sh state <target> <oneui> <component>
#       Prints just the state word (native|declared|missing|unknown).
#
# Why a separate reader: the compatibility preflight must name the component
# that is actually missing for One UI N on a target. Keeping that knowledge in
# one validated table means the preflight, its tests and the docs cannot drift
# apart, and a malformed table is rejected instead of silently rendering.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROFILES="${ZINEROM_GENERATION_PROFILES:-$ROOT/ZineROM/configs/generation-profiles.conf}"

COMPONENTS="android framework vendor kernel hal selinux partitions patches"
GENERATIONS="6.1 6.1.1 7.0 8.0 8.5 9.0"

die() { echo "ERROR: $*" >&2; exit 1; }

# The generation list is owned by configs/oneui-generations.conf, so adding One
# UI 6.1.1 there makes this validator accept it without a second edit.
ONEUI_HELPER="$ROOT/ZineROM/engine/oneui-generation.sh"
[[ -f "$ONEUI_HELPER" ]] || die "One UI generation reader not found: $ONEUI_HELPER"
GENERATIONS="$(bash "$ONEUI_HELPER" list | tr '\n' ' ' | sed 's/[[:space:]]*$//')"

[[ -f "$PROFILES" ]] || die "generation profile table not found: $PROFILES"

component_known() {
    case " $COMPONENTS " in *" $1 "*) return 0 ;; esac
    return 1
}

generation_known() {
    case " $GENERATIONS " in *" $1 "*) return 0 ;; esac
    return 1
}

# A row is 5 pipe-separated fields with a non-empty detail. Anything else is a
# typo that would otherwise silently drop a component from the report.
validate_table() {
    local errors=0 line lineno=0 target oneui component state detail pair
    declare -A seen=()
    declare -A pairs=()
    while IFS= read -r line || [[ -n "$line" ]]; do
        lineno=$((lineno + 1))
        line="${line%$'\r'}"
        case "$line" in ''|'#'*) continue ;; esac
        if [[ "$(awk -F'|' '{ print NF }' <<< "$line")" -ne 5 ]]; then
            echo "ERROR: $PROFILES:$lineno: expected 5 fields (target|oneui|component|state|detail)." >&2
            errors=$((errors + 1))
            continue
        fi
        IFS='|' read -r target oneui component state detail <<< "$line"
        [[ "$target" =~ ^[A-Za-z0-9]+$ ]] \
            || { echo "ERROR: $PROFILES:$lineno: invalid target '$target'." >&2; errors=$((errors + 1)); }
        generation_known "$oneui" \
            || { echo "ERROR: $PROFILES:$lineno: invalid One UI generation '$oneui'." >&2; errors=$((errors + 1)); }
        component_known "$component" \
            || { echo "ERROR: $PROFILES:$lineno: invalid component '$component' (allowed: $COMPONENTS)." >&2; errors=$((errors + 1)); }
        case "$state" in
            native|declared|missing|unknown) ;;
            *) echo "ERROR: $PROFILES:$lineno: invalid state '$state' (allowed: native, declared, missing, unknown)." >&2; errors=$((errors + 1)) ;;
        esac
        [[ -n "$detail" ]] \
            || { echo "ERROR: $PROFILES:$lineno: empty detail." >&2; errors=$((errors + 1)); }
        pair="$target/$oneui"
        pairs[$pair]=1
        if [[ -n "${seen[$pair/$component]:-}" ]]; then
            echo "ERROR: $PROFILES:$lineno: duplicate row for $pair/$component." >&2
            errors=$((errors + 1))
        fi
        seen[$pair/$component]=1
    done < "$PROFILES"

    # A profile with a component missing is worse than no profile: the report
    # would look complete while silently omitting a requirement.
    for pair in "${!pairs[@]}"; do
        for component in $COMPONENTS; do
            [[ -n "${seen[$pair/$component]:-}" ]] && continue
            echo "ERROR: $PROFILES: $pair is missing the '$component' row." >&2
            errors=$((errors + 1))
        done
    done

    (( errors == 0 )) || return 1
    printf 'generation profiles: %s rows over %s target/generation pairs, all %s components present.\n' \
        "${#seen[@]}" "${#pairs[@]}" "$(wc -w <<< "$COMPONENTS" | tr -d ' ')"
}

usage() {
    cat >&2 <<'EOF'
Usage:
  generation-profile.sh validate
  generation-profile.sh rows <target> <oneui>
  generation-profile.sh state <target> <oneui> <component>
EOF
    exit 2
}

case "${1:-}" in
    validate)
        [[ $# -eq 1 ]] || usage
        validate_table
        ;;
    rows)
        [[ $# -eq 3 ]] || usage
        validate_table >/dev/null || die "generation profile table is invalid; see the errors above."
        target="$2"; oneui="$3"
        generation_known "$oneui" || die "unsupported One UI generation '$oneui'."
        found=0
        for component in $COMPONENTS; do
            row="$(awk -F'|' -v t="$target" -v g="$oneui" -v c="$component" \
                '$1 == t && $2 == g && $3 == c { print $3 "|" $4 "|" $5; exit }' "$PROFILES")"
            [[ -n "$row" ]] || continue
            found=1
            printf '%s\n' "$row"
        done
        if [[ "$found" -eq 0 ]]; then
            echo "no generation profile is declared for $target / One UI $oneui" >&2
            exit 3
        fi
        ;;
    state)
        [[ $# -eq 4 ]] || usage
        validate_table >/dev/null || die "generation profile table is invalid; see the errors above."
        component="$4"
        component_known "$component" || die "invalid component '$component'."
        state="$(awk -F'|' -v t="$2" -v g="$3" -v c="$component" \
            '$1 == t && $2 == g && $3 == c { print $4; exit }' "$PROFILES")"
        printf '%s\n' "${state:-unknown}"
        ;;
    *)
        usage
        ;;
esac
