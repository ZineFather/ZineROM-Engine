#!/usr/bin/env bash
#
# ZineROM One UI version identity (single source of truth).
#
# Samsung encodes the One UI version in ro.build.version.oneui as
#
#   major * 10000 + minor * 100 + patch
#
# so 60100 is One UI 6.1, 60101 is One UI 6.1.1, 60110 is 6.1.10,
# 70000 is One UI 7.0 and 80500 is One UI 8.5. Reading only the major
# digit (or dropping the patch digits) collapses a 6.1.1 firmware into
# "6.1": that is exactly how a real One UI 6.1.1 source used to be
# selected as 6.1, matched against a 60100 expectation and failed later
# in the pipeline with an opaque error. Every gate, resolver, workflow and
# test now asks this file instead of keeping its own private table.
#
# Usage:
#   oneui-version.sh list
#       print every selectable generation, in ascending order
#   oneui-version.sh check <generation>
#       exit 0 only for a selectable generation
#   oneui-version.sh code <generation>
#       print the ro.build.version.oneui value (60100, 60101, ...)
#   oneui-version.sh android <generation>
#       print the Android release (14, 15, 16, 17)
#   oneui-version.sh sdk <generation>
#       print the Android SDK level (34, 35, 36, 37)
#   oneui-version.sh label <generation>
#       print "One UI <generation>"
#   oneui-version.sh decode <raw>
#       decode a ro.build.version.oneui value; prints the exact generation,
#       including a revision this engine does not select (e.g. 70001 -> 7.0.1),
#       so a mismatch can name what the firmware really reports
#   oneui-version.sh normalize <raw|generation>
#       accept either form and print a selectable generation, or fail
#   oneui-version.sh from-prop <build.prop> [...]
#       decode the last ro.build.version.oneui value in the files; prints the
#       generation and the raw value on stderr
#
# Exit codes: 0 success, 1 failure/unknown value.
set -Eeuo pipefail

GENERATIONS="6.1 6.1.1 7.0 8.0 8.5 9.0"

usage() {
    cat >&2 <<'EOF'
Usage: oneui-version.sh list|check <gen>|code <gen>|android <gen>|sdk <gen>
                        |label <gen>|decode <raw>|normalize <raw|gen>
                        |from-prop <build.prop> [...]
Exit codes: 0 success, 1 failure/unknown value.
EOF
    exit 2
}

known() {
    case " $GENERATIONS " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

code_of() {
    case "$1" in
        6.1) printf '60100' ;;
        6.1.1) printf '60101' ;;
        7.0) printf '70000' ;;
        8.0) printf '80000' ;;
        8.5) printf '80500' ;;
        9.0) printf '90000' ;;
        *) return 1 ;;
    esac
}

android_of() {
    case "$1" in
        6.1|6.1.1) printf '14' ;;
        7.0) printf '15' ;;
        8.0|8.5) printf '16' ;;
        9.0) printf '17' ;;
        *) return 1 ;;
    esac
}

sdk_of() {
    case "$1" in
        6.1|6.1.1) printf '34' ;;
        7.0) printf '35' ;;
        8.0|8.5) printf '36' ;;
        9.0) printf '37' ;;
        *) return 1 ;;
    esac
}

# Pure decoder: keeps every digit Samsung encoded. It deliberately does not
# round to a selectable generation, so a caller can report "reports 6.1.1
# (60101), which is not supported" instead of silently selecting 6.1.
decode() {
    local raw="$1" major minor patch
    [[ "$raw" =~ ^[0-9]{5,6}$ ]] || return 1
    major=$((10#$raw / 10000))
    minor=$((10#$raw % 10000 / 100))
    patch=$((10#$raw % 100))
    if [ "$patch" -gt 0 ]; then
        printf '%s.%s.%s\n' "$major" "$minor" "$patch"
    else
        printf '%s.%s\n' "$major" "$minor"
    fi
}

normalize() {
    local value="$1" decoded
    if known "$value"; then
        printf '%s\n' "$value"
        return 0
    fi
    [[ "$value" =~ ^[0-9]{5,6}$ ]] || return 1
    decoded="$(decode "$value")" || return 1
    # "6.1.0" is the same release as "6.1"; a non-zero patch is a distinct
    # generation (6.1.1) and is never rounded away.
    case "$decoded" in
        *.*.0) decoded="${decoded%.0}" ;;
    esac
    known "$decoded" || return 1
    printf '%s\n' "$decoded"
}

# The engines read build properties with "last non-empty value wins", so the
# same rule is used here. The vendor partition is not consulted: this file
# describes the system identity the build selects.
from_prop() {
    local file="$1" line key value="" raw
    for file in "$@"; do
        [ -f "$file" ] || continue
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%$'\r'}"
            case "$line" in
                ro.build.version.oneui=*)
                    value="${line#ro.build.version.oneui=}"
                    ;;
            esac
        done < "$file"
    done
    [ -n "$value" ] || { echo "ERROR: no ro.build.version.oneui in: $*" >&2; return 1; }
    raw="$value"
    value="$(decode "$raw")" || { echo "ERROR: ro.build.version.oneui=$raw is not a numeric One UI version." >&2; return 1; }
    if ! known "$value"; then
        printf '%s\n' "$value"
        echo "ERROR: firmware reports One UI $value (ro.build.version.oneui=$raw), which this engine does not select." >&2
        return 1
    fi
    echo "Firmware reports One UI $value (ro.build.version.oneui=$raw)." >&2
    printf '%s\n' "$value"
}

[ "$#" -ge 1 ] || usage

case "$1" in
    list)
        [ "$#" -eq 1 ] || usage
        printf '%s\n' "$GENERATIONS"
        ;;
    check)
        [ "$#" -eq 2 ] || usage
        known "$2" || { echo "ERROR: unsupported One UI generation '$2' (allowed: $GENERATIONS)." >&2; exit 1; }
        printf '%s\n' "$2"
        ;;
    code)
        [ "$#" -eq 2 ] || usage
        code_of "$2" || { echo "ERROR: unsupported One UI generation '$2' (allowed: $GENERATIONS)." >&2; exit 1; }
        printf '\n'
        ;;
    android)
        [ "$#" -eq 2 ] || usage
        android_of "$2" || { echo "ERROR: unsupported One UI generation '$2' (allowed: $GENERATIONS)." >&2; exit 1; }
        printf '\n'
        ;;
    sdk)
        [ "$#" -eq 2 ] || usage
        sdk_of "$2" || { echo "ERROR: unsupported One UI generation '$2' (allowed: $GENERATIONS)." >&2; exit 1; }
        printf '\n'
        ;;
    label)
        [ "$#" -eq 2 ] || usage
        known "$2" || { echo "ERROR: unsupported One UI generation '$2' (allowed: $GENERATIONS)." >&2; exit 1; }
        printf 'One UI %s\n' "$2"
        ;;
    decode)
        [ "$#" -eq 2 ] || usage
        decode "$2" || { echo "ERROR: '$2' is not a numeric ro.build.version.oneui value." >&2; exit 1; }
        printf '\n'
        ;;
    normalize)
        [ "$#" -eq 2 ] || usage
        normalize "$2" || { echo "ERROR: unsupported One UI generation or code '$2' (allowed: $GENERATIONS)." >&2; exit 1; }
        ;;
    from-prop)
        [ "$#" -ge 2 ] || usage
        from_prop "$@"
        ;;
    *)
        usage
        ;;
esac
