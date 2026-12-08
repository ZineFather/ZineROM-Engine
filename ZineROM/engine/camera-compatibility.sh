#!/usr/bin/env bash
#
# Camera compatibility resolver (ZineROM Engine X).
#
# A camera port is only ever described by an explicit row in
# ZineROM/configs/camera-compatibility.conf. Nothing is inferred from a
# chipset family, an Android release, a One UI generation or another device,
# and a `target/<Short>/profile.conf` CAMERA= declaration must agree with the
# row for the same target/generation.
#
# States:
#   integrated   the target keeps its own stock camera stack
#   config-only  a pinned camera configuration payload is applied; the HAL and
#                ISP are NOT converted
#   unsupported  no camera integration path exists
#
# Exit codes: 0 a camera path is declared, 1 failure, 3 unsupported/missing.

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REGISTRY="${ZINEROM_TARGET_REGISTRY:-$ROOT/ZineROM/configs/targets.conf}"
BASE="${DEVICES_DIR:-$ROOT/target}"
MATRIX="${ZINEROM_CAMERA_MATRIX:-$ROOT/ZineROM/configs/camera-compatibility.conf}"
SUPPORTED_ONEUI="6.1 6.1.1 7.0 8.0 8.5 9.0"
STATES="integrated config-only unsupported"
DEP_TOKENS="camera-hal camera-provider isp-vendor-libs exynos-isp-libs vintf-declarations camera-xml selinux-rules"

fail() {
    echo "FAILURE: $*" >&2
    exit 1
}

unsupported() {
    echo "UNSUPPORTED: $*" >&2
    exit 3
}

usage() {
    cat <<'EOF'
Usage: camera-compatibility.sh [--oneui <generation>] [--donor <model>]
                               [--require] [--validate] <target-folder|model>

Prints the declared camera path for one target and One UI generation from
ZineROM/configs/camera-compatibility.conf.

  --oneui GEN     generation to resolve (default: the target's declared ceiling)
  --donor MODEL    require the row to be written for this exact donor model
  --require        block a production build: exit 3 unless a camera path is
                   declared (`config-only` succeeds with a WARNING)
  --report-only    report the row without blocking; only an acknowledged
                   experimental port may use this instead of --require
  --validate       validate the whole matrix without resolving a target

Exit codes: 0 success, 1 failure, 3 unsupported/missing.
EOF
}

ONEUI=""
REQUIRE=false
REPORT_ONLY=false
VALIDATE=false
DONOR_WANTED=""
TARGET_KEY=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --oneui)
            [ "$#" -ge 2 ] || { echo "Missing value for --oneui" >&2; usage >&2; exit 1; }
            ONEUI="$2"
            shift 2
            ;;
        --donor)
            [ "$#" -ge 2 ] || { echo "Missing value for --donor" >&2; usage >&2; exit 1; }
            DONOR_WANTED="$2"
            shift 2
            ;;
        --require) REQUIRE=true; shift ;;
        --report-only) REPORT_ONLY=true; shift ;;
        --validate) VALIDATE=true; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
        *)
            [ -z "$TARGET_KEY" ] || { echo "Only one target may be selected." >&2; exit 1; }
            TARGET_KEY="$1"
            shift
            ;;
    esac
done

if [ "$REQUIRE" = true ] && [ "$REPORT_ONLY" = true ]; then
    fail "--require and --report-only are mutually exclusive."
fi

[ -f "$MATRIX" ] || fail "camera compatibility matrix not found: $MATRIX"
[ -f "$REGISTRY" ] || fail "target registry not found: $REGISTRY"
FIRMWARE_BASES="${ZINEROM_FIRMWARE_BASES:-$ROOT/ZineROM/configs/firmware-bases.conf}"
FIRMWARE_CHIPSETS="${ZINEROM_FIRMWARE_CHIPSETS:-$ROOT/ZineROM/configs/firmware-chipsets.conf}"

registry_row() {
    awk -F'|' -v k="$1" '
        /^[[:space:]]*#/ { next }
        NF >= 4 && ($1 == k || $2 == k || $3 == k) { print $1 "|" $2 "|" $3 "|" $4; exit }
    ' "$REGISTRY"
}

firmware_donor_row() {
    local model="$1"
    [ -f "$FIRMWARE_BASES" ] || return 0
    awk -F'|' -v k="$model" 'NF >= 1 && $1 == k { print $1; exit }' "$FIRMWARE_BASES"
}

firmware_donor_chipset() {
    local model="$1"
    [ -f "$FIRMWARE_CHIPSETS" ] || return 0
    awk -F'|' -v k="$model" 'NF >= 2 && $1 == k { print $2; exit }' "$FIRMWARE_CHIPSETS"
}

config_value() {
    local key="$1" file="$2"
    [ -f "$file" ] || return 0
    sed -n "s/^${key}=//p" "$file" | head -n 1 | tr -d '\r'
}

in_list() {
    case " $1 " in
        *" $2 "*) return 0 ;;
        *) return 1 ;;
    esac
}

# ------------------------------------------------------------------ validate
# The whole table is validated before any resolution, so a malformed row can
# never be silently skipped and a device can never be described by a typo.
validate_matrix() {
    local line row_target row_oneui row_donor row_state row_deps row_notes
    local fields n=0 seen=" " token target_row donor_row
    local target_chipset target_model donor_chipset donor_model

    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        case "$line" in
            ''|'#'*) continue ;;
        esac
        n=$((n + 1))

        fields="$(printf '%s' "$line" | awk -F'|' '{ print NF }')"
        [ "$fields" -eq 6 ] || fail "camera matrix row $n has $fields fields (expected target|oneui|donor|state|dependencies|notes): $line"

        IFS='|' read -r row_target row_oneui row_donor row_state row_deps row_notes <<< "$line"

        target_row="$(registry_row "$row_target")"
        [ -n "$target_row" ] || fail "camera matrix row $n names an unregistered target '$row_target'."
        IFS='|' read -r _ _ target_model target_chipset <<< "$target_row"

        in_list "$SUPPORTED_ONEUI" "$row_oneui" || fail "camera matrix row $n declares an unknown One UI generation '$row_oneui' (allowed: $SUPPORTED_ONEUI)."
        in_list "$STATES" "$row_state" || fail "camera matrix row $n declares an unknown state '$row_state' (allowed: $STATES)."

        donor_row="$(registry_row "$row_donor")"
        if [ -n "$donor_row" ]; then
            IFS='|' read -r _ _ donor_model donor_chipset <<< "$donor_row"
        else
            donor_model="$(firmware_donor_row "$row_donor")"
            [ -n "$donor_model" ] || fail "camera matrix row $n names an unknown donor model '$row_donor'."
            donor_chipset="$(firmware_donor_chipset "$row_donor")"
            [ -n "$donor_chipset" ] || fail "camera matrix row $n has no chipset catalog entry for donor '$row_donor'."
        fi

        if [ "$row_deps" = "none" ]; then
            [ "$row_state" = "integrated" ] || fail "camera matrix row $n hides its missing dependency: '$row_state' must name dependencies instead of 'none'."
        else
            [ "$row_state" != "integrated" ] || fail "camera matrix row $n is 'integrated' but lists dependencies '$row_deps'; that is not a native stack."
            for token in ${row_deps//,/ }; do
                in_list "$DEP_TOKENS" "$token" || fail "camera matrix row $n lists an unknown dependency '$token' (allowed: $DEP_TOKENS)."
            done
        fi

        # A camera stack is native only when nothing moves between devices.
        if [ "$row_state" = "integrated" ] && { [ "$row_donor" != "$target_model" ] || [ "$donor_chipset" != "$target_chipset" ]; }; then
            fail "camera matrix row $n claims an integrated stack but the donor '$row_donor' is not the target's own '$target_model'."
        fi

        case "$seen" in
            *" $row_target/$row_oneui "*) fail "camera matrix row $n duplicates $row_target for One UI $row_oneui." ;;
        esac
        seen="$seen $row_target/$row_oneui "
    done < "$MATRIX"

    [ "$n" -gt 0 ] || fail "camera compatibility matrix has no rows: $MATRIX"
}

validate_matrix

if [ "$VALIDATE" = true ]; then
    if [ -n "$TARGET_KEY" ]; then
        echo "INFO: --validate ignores the selected target."
    fi
    echo "SUCCESS: the camera compatibility matrix is well-formed; it declares paths, not working camera hardware."
    exit 0
fi

[ -n "$TARGET_KEY" ] || { usage >&2; exit 1; }

TARGET_ROW="$(registry_row "$TARGET_KEY")"
[ -n "$TARGET_ROW" ] || unsupported "target is not registered in targets.conf: $TARGET_KEY"
IFS='|' read -r CODENAME PROFILE_ID REGISTRY_MODEL _ <<< "$TARGET_ROW"

CFG="$BASE/$CODENAME/config"
[ -f "$CFG" ] || fail "target profile is incomplete; $CFG is missing."
PROFILE_CONF="$BASE/$CODENAME/profile.conf"

MODEL="$(config_value TARGET_MODEL "$CFG")"
[ -n "$MODEL" ] || MODEL="$REGISTRY_MODEL"
[[ "$MODEL" =~ ^SM-[A-Z0-9]+$ ]] || fail "no valid Samsung model for $CODENAME (got '$MODEL')."

if [ -z "$ONEUI" ]; then
    ONEUI="$(config_value TARGET_STOCK_ONEUI "$CFG")"
fi
[ -n "$ONEUI" ] || unsupported "no One UI generation is declared for $CODENAME; refusing to guess."
in_list "$SUPPORTED_ONEUI" "$ONEUI" || unsupported "One UI $ONEUI is outside the selectable camera matrix."

ROW=""
ROW_COUNT=0
while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    case "$line" in
        ''|'#'*) continue ;;
    esac
    IFS='|' read -r row_target row_oneui _ _ _ _ <<< "$line"
    if [ "$row_oneui" = "$ONEUI" ] && { [ "$row_target" = "$CODENAME" ] || [ "$row_target" = "$PROFILE_ID" ] || [ "$row_target" = "$MODEL" ]; }; then
        ROW="$line"
        ROW_COUNT=$((ROW_COUNT + 1))
    fi
done < "$MATRIX"

[ "$ROW_COUNT" -le 1 ] || fail "$CODENAME / One UI $ONEUI matches $ROW_COUNT camera matrix rows; the declaration is ambiguous."
[ -n "$ROW" ] || unsupported "$CODENAME has no camera-compatibility row for One UI $ONEUI (missing: camera-hal,camera-provider,camera-xml,selinux-rules, device-specific ISP blobs)."

IFS='|' read -r R_TARGET R_ONEUI R_DONOR R_STATE R_DEPS R_NOTES <<< "$ROW"

if [ -n "$DONOR_WANTED" ] && [ "$DONOR_WANTED" != "$R_DONOR" ]; then
    unsupported "$CODENAME / One UI $ONEUI has no camera path from donor '$DONOR_WANTED' (declared donor: $R_DONOR)."
fi

# The device's own declaration must agree with the matrix row.
DECLARED="$(config_value CAMERA "$PROFILE_CONF")"
if [ -n "$DECLARED" ] && [ "$DECLARED" != "$R_STATE" ]; then
    fail "target/$CODENAME/profile.conf declares CAMERA=$DECLARED but the camera matrix records '$R_STATE' for One UI $ONEUI."
fi

printf 'target=%s\n' "$CODENAME"
printf 'model=%s\n' "$MODEL"
printf 'oneui=%s\n' "$ONEUI"
printf 'state=%s\n' "$R_STATE"
printf 'donor=%s\n' "$R_DONOR"
printf 'dependencies=%s\n' "$R_DEPS"
printf 'notes=%s\n' "$R_NOTES"

case "$R_STATE" in
    integrated)
        echo "SUCCESS: $CODENAME keeps its own stock camera stack for One UI $ONEUI."
        ;;
    config-only)
        echo "WARNING: $CODENAME applies a pinned camera configuration payload for One UI $ONEUI from $R_DONOR; the HAL and ISP are NOT converted (missing: $R_DEPS)." >&2
        echo "SUCCESS: a camera configuration path is declared for $CODENAME / One UI $ONEUI (config-only, hardware not verified)."
        ;;
    unsupported)
        if [ "$REPORT_ONLY" = true ]; then
            echo "WARNING: $CODENAME / One UI $ONEUI has no camera integration path (missing: $R_DEPS); reporting only for an acknowledged experimental port." >&2
            echo "UNSUPPORTED: $CODENAME / One UI $ONEUI declares no camera path; this is an experimental port, not a supported camera." >&2
            exit 0
        fi
        unsupported "$CODENAME / One UI $ONEUI has no camera integration path (missing: $R_DEPS)."
        ;;
esac

echo "Boot and working camera hardware are NOT verified by this declaration."
exit 0
