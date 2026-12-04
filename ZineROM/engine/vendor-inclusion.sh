#!/usr/bin/env bash
#
# Vendor partition inclusion resolver (ZineROM Engine X).
#
# The packaged output is system/product only by default; the phone keeps its
# own vendor partition untouched. Including the vendor partitions is an
# explicit per-device declaration in target/<Short>/profile.conf:
#
#   VENDOR=none      keep the default: vendor, odm, vendor_dlkm, odm_dlkm,
#                    system_dlkm and optics stay on the device, unpackaged
#   VENDOR=include   package those images as well
#
# `include` is never accepted on a claim alone. It requires all of:
#   * a generation row with state `native` for that exact target and
#     generation in ZineROM/configs/generation-profiles.conf, i.e. a vendor
#     stack that a device in this repository actually shipped;
#   * the extracted firmware identifying itself as the target's own vendor
#     build (ro.product.vendor.model / ro.product.vendor.device) for exactly
#     that One UI generation;
#   * a vendor VINTF manifest and an SELinux policy in the extracted vendor.
#
# A donor vendor stack from another model, chipset or generation is refused:
# packaging it would replace the phone's own vendor partition with another
# device's. That is not a port, it is a brick.
#
# Nothing here is evidence that a build boots, that recovery accepts a
# package, or that any hardware works.
#
# Exit codes: 0 success, 1 failure, 3 unsupported/unverifiable.

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REGISTRY="${ZINEROM_TARGET_REGISTRY:-$ROOT/ZineROM/configs/targets.conf}"
BASE="${DEVICES_DIR:-$ROOT/target}"
GENERATIONS="${ZINEROM_GENERATION_PROFILES:-$ROOT/ZineROM/configs/generation-profiles.conf}"
SUPPORTED_ONEUI="6.1 6.1.1 7.0 8.0 8.5 9.0"
STATES="native declared missing unknown"
VENDOR_PARTITIONS="vendor odm vendor_dlkm odm_dlkm system_dlkm optics"

fail() {
    echo "FAILURE: $*" >&2
    exit 1
}

unsupported() {
    # An acknowledged experimental port reports the same UNSUPPORTED resolution
    # instead of blocking; it never becomes a supported vendor source.
    if [ "${REPORT_ONLY:-false}" = true ]; then
        echo "WARNING: $*" >&2
        echo "UNSUPPORTED: $*" >&2
        exit 0
    fi
    echo "UNSUPPORTED: $*" >&2
    exit 3
}

usage() {
    cat <<'EOF'
Usage: vendor-inclusion.sh [--oneui <generation>] [--firmware <extracted-firmware-dir>]
                           [--partitions <partitions-only>] [--require]
                           [--report-only] [--validate] <target-folder|model>

Prints the declared vendor inclusion path for one target.

  --oneui GEN     generation to resolve (default: the target's declared ceiling)
  --firmware DIR  extracted firmware the build would package; required for the
                  identity, VINTF and SELinux checks of VENDOR=include
  --partitions    print only the extra partition names an include declaration
                  keeps (empty output for VENDOR=none), for the engine's
                  partition preparation step; never fails on a declaration
  --require       block a production build: exit 3 unless vendor inclusion is
                  declared and verified (`none` always succeeds)
  --report-only   report the resolution without blocking
  --validate      validate every target/<Short>/profile.conf VENDOR declaration
                  and every vendor row of the generation registry

Exit codes: 0 success, 1 failure, 3 unsupported/unverifiable.
EOF
}

ONEUI=""
FIRMWARE_DIR=""
PARTITIONS_ONLY=false
REQUIRE=false
REPORT_ONLY=false
VALIDATE=false
TARGET_KEY=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --oneui)
            [ "$#" -ge 2 ] || { echo "Missing value for --oneui" >&2; usage >&2; exit 1; }
            ONEUI="$2"
            shift 2
            ;;
        --firmware)
            [ "$#" -ge 2 ] || { echo "Missing value for --firmware" >&2; usage >&2; exit 1; }
            FIRMWARE_DIR="$2"
            shift 2
            ;;
        --partitions) PARTITIONS_ONLY=true; shift ;;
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

[ -f "$GENERATIONS" ] || fail "generation profile registry not found: $GENERATIONS"
[ -f "$REGISTRY" ] || fail "target registry not found: $REGISTRY"

registry_row() {
    awk -F'|' -v k="$1" '
        /^[[:space:]]*#/ { next }
        NF >= 4 && ($1 == k || $2 == k || $3 == k) { print $1 "|" $2 "|" $3 "|" $4; exit }
    ' "$REGISTRY"
}

config_value() {
    local key="$1" file="$2"

    [ -f "$file" ] || return 0
    sed -n "s/^${key}=//p" "$file" | head -n 1 | tr -d '\r'
}

vprop() {
    local key="$1"

    [ -f "$VENDOR_PROP" ] || return 0
    sed -n "s/^${key}=//p" "$VENDOR_PROP" | head -n 1 | tr -d '\r'
}

in_list() {
    case " $1 " in
        *" $2 "*) return 0 ;;
        *) return 1 ;;
    esac
}

expected_ui_digits() {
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

# The explicit vendor-source row for one target and generation, if declared.
generation_vendor_row() {
    awk -F'|' -v t="$1" -v g="$2" '
        /^[[:space:]]*#/ { next }
        NF >= 5 && $1 == t && $2 == g && $3 == "vendor" { print; exit }
    ' "$GENERATIONS"
}

declaration_for() {
    local key="$1" row folder

    row="$(registry_row "$key")"
    if [ -n "$row" ]; then
        IFS='|' read -r folder _ _ _ <<< "$row"
    else
        folder="$key"
    fi
    config_value VENDOR "$BASE/$folder/profile.conf"
}

# ------------------------------------------------------------------ validate
# Every declaration and every vendor row is validated before any resolution, so
# a malformed declaration can never be skipped and a target can never include a
# vendor stack that no device in this repository shipped.
validate_declarations() {
    local file target target_cfg declaration ceiling row state detail line
    local n=0 rows=0 row_target row_gen row_component row_state

    for file in "$BASE"/*/profile.conf; do
        [ -f "$file" ] || continue
        target="$(basename "$(dirname "$file")")"
        n=$((n + 1))

        declaration="$(config_value VENDOR "$file")"
        if [ -z "$declaration" ]; then
            fail "target/$target/profile.conf declares no VENDOR capability; add VENDOR=none (default output) or VENDOR=include."
        fi
        case "$declaration" in
            none) continue ;;
            include) ;;
            *) fail "target/$target/profile.conf declares an unsupported VENDOR value '$declaration' (allowed: none, include)." ;;
        esac

        target_cfg="$BASE/$target/config"
        [ -f "$target_cfg" ] || fail "target/$target declares VENDOR=include without $target_cfg."
        ceiling="$(config_value TARGET_STOCK_ONEUI "$target_cfg")"
        [ -n "$ceiling" ] || fail "target/$target declares VENDOR=include without TARGET_STOCK_ONEUI; the vendor generation cannot be established."
        in_list "$SUPPORTED_ONEUI" "$ceiling" || fail "target/$target declares TARGET_STOCK_ONEUI=$ceiling, which is outside the selectable vendor matrix ($SUPPORTED_ONEUI)."

        row="$(generation_vendor_row "$target" "$ceiling")"
        [ -n "$row" ] || fail "target/$target declares VENDOR=include but generation-profiles.conf has no vendor row for $target / One UI $ceiling."
        IFS='|' read -r _ _ _ state _ <<< "$row"
        [ "$state" = "native" ] || fail "target/$target declares VENDOR=include but the $target / One UI $ceiling vendor source is '$state', not native."
    done

    [ "$n" -gt 0 ] || fail "no target/<Short>/profile.conf declarations found under $BASE."

    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        case "$line" in
            ''|'#'*) continue ;;
        esac
        IFS='|' read -r row_target row_gen row_component row_state detail <<< "$line"
        [ "$row_component" = "vendor" ] || continue
        rows=$((rows + 1))

        [ -n "$(registry_row "$row_target")" ] || fail "generation-profiles.conf names an unregistered target '$row_target' in a vendor row."
        in_list "$SUPPORTED_ONEUI" "$row_gen" || fail "generation-profiles.conf vendor row for $row_target declares an unknown One UI generation '$row_gen'."
        in_list "$STATES" "$row_state" || fail "generation-profiles.conf vendor row for $row_target / One UI $row_gen has an unknown state '$row_state' (allowed: $STATES)."
        [ -n "$detail" ] || fail "generation-profiles.conf vendor row for $row_target / One UI $row_gen has no detail."
    done < "$GENERATIONS"

    [ "$rows" -gt 0 ] || fail "generation-profiles.conf declares no vendor rows: $GENERATIONS"
}

validate_declarations

if [ "$VALIDATE" = true ]; then
    if [ -n "$TARGET_KEY" ]; then
        echo "INFO: --validate ignores the selected target."
    fi
    echo "SUCCESS: vendor inclusion is declared per device and every include declaration has a native vendor source; this declares packaging, not a working vendor partition on a phone."
    exit 0
fi

# ------------------------------------------------- engine partition prepared
# The engine resolves the keep-list before the images are extracted, so this
# mode reads the declaration only. The identity checks run later, once the
# vendor files exist, and they still block the build.
if [ "$PARTITIONS_ONLY" = true ]; then
    [ -n "$TARGET_KEY" ] || { usage >&2; exit 1; }

    if [ "$(declaration_for "$TARGET_KEY")" != "include" ]; then
        exit 0
    fi
    # A donor port must never package the donor's vendor into the target.
    if [ -n "${STOCK_DEVICE:-}" ] && [ "$STOCK_DEVICE" != "None" ] && [ "$STOCK_DEVICE" != "$TARGET_KEY" ]; then
        exit 0
    fi
    printf '%s\n' "$VENDOR_PARTITIONS"
    exit 0
fi

[ -n "$TARGET_KEY" ] || { usage >&2; exit 1; }

TARGET_ROW="$(registry_row "$TARGET_KEY")"
if [ -z "$TARGET_ROW" ]; then
    # An unregistered target declares nothing, and the default output does not
    # include the vendor partition, so the safe direction is unchanged.
    printf 'target=%s\n' "$TARGET_KEY"
    printf 'state=undeclared\n'
    printf 'partitions=\n'
    echo "INFO: $TARGET_KEY is not registered in targets.conf; vendor stays unpackaged (default output)."
    exit 0
fi
IFS='|' read -r CODENAME PROFILE_ID REGISTRY_MODEL _ <<< "$TARGET_ROW"

CFG="$BASE/$CODENAME/config"
[ -f "$CFG" ] || fail "target profile is incomplete; $CFG is missing."
PROFILE_CONF="$BASE/$CODENAME/profile.conf"

MODEL="$(config_value TARGET_MODEL "$CFG")"
[ -n "$MODEL" ] || MODEL="$REGISTRY_MODEL"
[[ "$MODEL" =~ ^SM-[A-Z0-9]+$ ]] || fail "no valid Samsung model for $CODENAME (got '$MODEL')."

VENDOR_DECL="$(config_value VENDOR "$PROFILE_CONF")"
if [ -z "$VENDOR_DECL" ]; then
    unsupported "$CODENAME declares no VENDOR capability; add 'VENDOR=none' (default output) or 'VENDOR=include' to target/$CODENAME/profile.conf."
fi
case "$VENDOR_DECL" in
    none)
        printf 'target=%s\n' "$CODENAME"
        printf 'model=%s\n' "$MODEL"
        printf 'state=none\n'
        printf 'partitions=\n'
        echo "SUCCESS: $CODENAME keeps its vendor partition unpackaged (system/product only), which is the default."
        exit 0
        ;;
    include) ;;
    *) fail "target/$CODENAME/profile.conf declares an unsupported VENDOR value '$VENDOR_DECL' (allowed: none, include)." ;;
esac

GEN="$ONEUI"
if [ -z "$GEN" ]; then
    GEN="$(config_value TARGET_STOCK_ONEUI "$CFG")"
fi
[ -n "$GEN" ] || unsupported "no One UI generation is declared for $CODENAME; refusing to guess."
in_list "$SUPPORTED_ONEUI" "$GEN" || unsupported "One UI $GEN is outside the selectable vendor inclusion matrix."

GEN_ROW="$(generation_vendor_row "$CODENAME" "$GEN")"
[ -n "$GEN_ROW" ] || unsupported "$CODENAME has no declared vendor-source row for One UI $GEN (missing: vendor, odm, vendor_dlkm, system_dlkm, optics). Add a generation-profiles.conf row only after a device really shipped that vendor stack."
IFS='|' read -r _ _ _ GEN_STATE GEN_DETAIL <<< "$GEN_ROW"

if [ "$GEN_STATE" != "native" ]; then
    unsupported "$CODENAME / One UI $GEN has no native vendor source (state: $GEN_STATE; $GEN_DETAIL). Packaging a donor vendor partition is refused."
fi

[ -n "$FIRMWARE_DIR" ] || unsupported "vendor inclusion cannot be verified without the extracted firmware; pass --firmware <extracted-firmware-dir>."
[ -d "$FIRMWARE_DIR" ] || fail "firmware directory not found: $FIRMWARE_DIR"

VENDOR_DIR="$FIRMWARE_DIR/vendor"
VENDOR_PROP="$VENDOR_DIR/build.prop"
[ -d "$VENDOR_DIR" ] || unsupported "the extracted firmware has no vendor partition; VENDOR=include would package nothing."
[ -s "$VENDOR_PROP" ] || unsupported "the extracted firmware vendor has no build.prop; the vendor identity cannot be established."

VENDOR_MODEL="$(vprop ro.product.vendor.model)"
VENDOR_DEVICE="$(vprop ro.product.vendor.device)"
if [ -z "$VENDOR_MODEL$VENDOR_DEVICE" ]; then
    unsupported "the extracted vendor declares no vendor identity (ro.product.vendor.model / ro.product.vendor.device)."
fi
VENDOR_IDENTITY_LOWER="$(printf '%s %s' "$VENDOR_MODEL" "$VENDOR_DEVICE" | tr '[:upper:]' '[:lower:]')"
MODEL_LOWER="$(printf '%s' "$MODEL" | tr '[:upper:]' '[:lower:]')"
if ! printf '%s\n' "$VENDOR_IDENTITY_LOWER" | grep -Fq "$MODEL_LOWER"; then
    unsupported "the extracted vendor identifies '${VENDOR_MODEL:-?}/${VENDOR_DEVICE:-?}', not the target's own $MODEL; packaging a foreign vendor partition is refused."
fi

EXPECTED_UI_DIGITS="$(expected_ui_digits "$GEN")"
VENDOR_ONEUI="$(vprop ro.build.version.oneui)"
[ "$VENDOR_ONEUI" = "$EXPECTED_UI_DIGITS" ] || unsupported "the extracted vendor reports One UI ${VENDOR_ONEUI:-absent}, not $EXPECTED_UI_DIGITS (One UI $GEN); the vendor generation does not match the build."

VINTF_MANIFEST=""
for candidate in "$VENDOR_DIR/etc/vintf/manifest.xml" "$VENDOR_DIR/manifest.xml"; do
    if [ -s "$candidate" ]; then
        VINTF_MANIFEST="$candidate"
        break
    fi
done
[ -n "$VINTF_MANIFEST" ] || unsupported "the extracted vendor has no VINTF manifest; the vendor HAL declarations cannot be packaged."

SELINUX_POLICY=""
for candidate in "$VENDOR_DIR"/etc/selinux/*.cil; do
    if [ -s "$candidate" ]; then
        SELINUX_POLICY="$candidate"
        break
    fi
done
[ -n "$SELINUX_POLICY" ] || unsupported "the extracted vendor has no SELinux policy; a vendor partition without its policy is not packaged."

PRESENT=""
for partition in $VENDOR_PARTITIONS; do
    if [ -d "$FIRMWARE_DIR/$partition" ] || [ -f "$FIRMWARE_DIR/$partition.img" ]; then
        PRESENT="${PRESENT:+$PRESENT }$partition"
    fi
done
[ -n "$PRESENT" ] || unsupported "the extracted firmware has no vendor partition images to package."

INSTALLER_PARTITIONS="$(config_value INSTALLER_PARTITIONS "$CFG")"
if ! printf '%s\n' $INSTALLER_PARTITIONS | grep -Fxq vendor; then
    echo "WARNING: $CODENAME is packaged with vendor (${PRESENT}), but its installer contract declares 'INSTALLER_PARTITIONS=$INSTALLER_PARTITIONS'; the recovery installer does not flash vendor, so only an OTA/fastboot flow consumes it." >&2
fi

printf 'target=%s\n' "$CODENAME"
printf 'model=%s\n' "$MODEL"
printf 'oneui=%s\n' "$GEN"
printf 'state=%s\n' "$VENDOR_DECL"
printf 'vendor_state=%s\n' "$GEN_STATE"
printf 'partitions=%s\n' "$PRESENT"
printf 'vintf_manifest=%s\n' "$VINTF_MANIFEST"
printf 'selinux_policy=%s\n' "$SELINUX_POLICY"

echo "SUCCESS: $CODENAME packages its own vendor partition for One UI $GEN (${PRESENT}); the extracted vendor identifies $VENDOR_MODEL for One UI $VENDOR_ONEUI."
echo "Boot, recovery, flashing and working hardware are NOT verified by this declaration."
exit 0
