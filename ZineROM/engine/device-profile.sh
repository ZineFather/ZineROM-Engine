#!/usr/bin/env bash
#
# Central device compatibility registry (ZineROM Engine X).
#
# The registry never invents hardware facts. A field that neither the target
# config nor an explicit target/<Short>/profile.conf declares is reported as
# `unverified`, and `--validate` refuses to treat such a profile as a
# compatibility claim. Sharing an Android release or a One UI generation is not
# hardware compatibility.
#
# Sources:
#   ZineROM/configs/targets.conf          folder|profile|model|chipset
#   target/<Short>/config                 target identity (existing contract)
#   target/<Short>/profile.conf           optional declared hardware facts:
#                                         GPU, KERNEL_ABI, VENDOR_VERSION,
#                                         HAL, CAMERA, FIRMWARE_ACQUISITION,
#                                         OTA (full, incremental, none)
#
# Exit codes: 0 success, 1 failure, 3 unsupported target.

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REGISTRY="${ZINEROM_TARGET_REGISTRY:-$ROOT/ZineROM/configs/targets.conf}"
BASE="${DEVICES_DIR:-$ROOT/target}"

FIELDS="codename model soc chipset cpu_abi gpu kernel_abi vendor vendor_version hal camera partitions filesystem recovery firmware_acquisition oneui ota"
DECLARATION_KEYS="GPU KERNEL_ABI VENDOR VENDOR_VERSION HAL CAMERA FIRMWARE_ACQUISITION OTA"

usage() {
    cat <<'EOF'
Usage: device-profile.sh [--field NAME] [--declared] [--validate] <target-folder-or-model>

Prints the compatibility profile of one registered target. Fields that no
config declares are reported as `unverified` and are never treated as a
compatibility or boot claim.

  --field NAME   print one field (model, camera, ota, ...)
  --declared     print only fields that are actually declared
  --validate     fail closed on an incomplete or inconsistent profile

Exit codes: 0 success, 1 failure, 3 unsupported target.
EOF
}

FIELD=""
VALIDATE=false
DECLARED_ONLY=false
TARGET_KEY=""

while [ "$#" -gt 0 ]; do
    case "$1" in
        --field)
            FIELD="${2:-}"
            [ -n "$FIELD" ] || { usage >&2; exit 1; }
            shift 2
            ;;
        --validate) VALIDATE=true; shift ;;
        --declared) DECLARED_ONLY=true; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
        *)
            if [ -n "$TARGET_KEY" ]; then
                echo "Only one target may be selected." >&2
                exit 1
            fi
            TARGET_KEY="$1"
            shift
            ;;
    esac
done

[ -n "$TARGET_KEY" ] || { usage >&2; exit 1; }
[ -f "$REGISTRY" ] || { echo "Target registry not found: $REGISTRY" >&2; exit 1; }

ROW="$(awk -F'|' -v k="$TARGET_KEY" '
    /^[[:space:]]*#/ { next }
    NF >= 4 && ($1 == k || $2 == k || $3 == k) { print $1 "|" $2 "|" $3 "|" $4; exit }
' "$REGISTRY")"

if [ -z "$ROW" ]; then
    echo "Unsupported target (not registered in targets.conf): $TARGET_KEY" >&2
    exit 3
fi

IFS='|' read -r CODENAME PROFILE_ID REGISTRY_MODEL CHIPSET <<< "$ROW"
CFG="$BASE/$CODENAME/config"
PROFILE_CONF="$BASE/$CODENAME/profile.conf"

if [ ! -f "$CFG" ]; then
    echo "FAILURE: target profile is incomplete; $CFG is missing." >&2
    exit 1
fi

config_value() {
    local key="$1"
    local file="${2:-$CFG}"
    local value=""

    [ -f "$file" ] || return 0
    value="$(sed -n "s/^${key}=//p" "$file" | head -n 1 | tr -d '\r')"
    printf '%s' "$value"
}

declare -A P=()

P[codename]="$CODENAME"
P[model]="$(config_value TARGET_MODEL)"
if [ -z "${P[model]}" ]; then
    P[model]="$REGISTRY_MODEL"
fi
if [ -n "${P[model]}" ] && [ "${P[model]}" != "$REGISTRY_MODEL" ]; then
    echo "FAILURE: $CODENAME declares TARGET_MODEL=${P[model]} but targets.conf registers $REGISTRY_MODEL." >&2
    exit 1
fi
P[soc]="$(config_value TARGET_SOC)"
[ -n "${P[soc]}" ] || P[soc]="unverified"
P[chipset]="$(config_value STOCK_DEVICE_CHIPSET)"
[ -n "${P[chipset]}" ] || P[chipset]="$CHIPSET"
P[cpu_abi]="$(config_value STOCK_DEVICE_CPU_ABILIST)"
[ -n "${P[cpu_abi]}" ] || P[cpu_abi]="unverified"
P[partitions]="$(config_value INSTALLER_PARTITIONS)"
[ -n "${P[partitions]}" ] || P[partitions]="unverified"
if [ -n "$(config_value TARGET_FS_VERIFIED)" ]; then
    P[filesystem]="$(config_value TARGET_FS_VERIFIED)"
elif [ -n "$(config_value TARGET_FS_DEFAULT)" ]; then
    P[filesystem]="$(config_value TARGET_FS_DEFAULT) (default only)"
else
    P[filesystem]="unverified"
fi
if [ -n "$(config_value INSTALLER_MODELS)" ]; then
    P[recovery]="declared (${P[model]})"
else
    P[recovery]="unverified"
fi
if [ -n "$(config_value TARGET_STOCK_ONEUI)" ]; then
    P[oneui]="ceiling $(config_value TARGET_STOCK_ONEUI)"
else
    P[oneui]="unverified"
fi

# Hardware facts are accepted only from an explicit declaration. They are never
# derived from the model, the chipset family or the One UI generation.
declare -A DECLARED=(
    [GPU]=gpu
    [KERNEL_ABI]=kernel_abi
    [VENDOR_VERSION]=vendor_version
    [VENDOR]=vendor
    [HAL]=hal
    [CAMERA]=camera
    [FIRMWARE_ACQUISITION]=firmware_acquisition
    [OTA]=ota
)
for key in "${!DECLARED[@]}"; do
    field="${DECLARED[$key]}"
    value="$(config_value "$key" "$PROFILE_CONF")"
    if [ -n "$value" ]; then
        P[$field]="$value"
    else
        P[$field]="unverified"
    fi
done

if [ "$VALIDATE" = true ]; then
    if [ -f "$PROFILE_CONF" ]; then
        while IFS= read -r line; do
            line="${line%$'\r'}"
            case "$line" in
                ''|\#*) continue ;;
            esac
            if ! printf '%s' "$line" | grep -qE "^(${DECLARATION_KEYS// /|})="; then
                echo "FAILURE: $CODENAME/profile.conf declares an unknown key: $line" >&2
                exit 1
            fi
        done < "$PROFILE_CONF"
    fi
    if [[ ! "${P[model]}" =~ ^SM-[A-Z0-9]+$ ]]; then
        echo "FAILURE: $CODENAME has no valid Samsung model (got '${P[model]}')." >&2
        exit 1
    fi
    # OTA capability is an explicit declaration; an unknown mode would be
    # silently ignored by the packager, so it fails closed here instead.
    if [ -n "${P[ota]}" ] && [ "${P[ota]}" != "unverified" ]; then
        for declared_mode in ${P[ota]//,/ }; do
            case "$declared_mode" in
                full|incremental|none) ;;
                *)
                    echo "FAILURE: $CODENAME/profile.conf declares an unsupported OTA mode '$declared_mode' (allowed: full, incremental, none)." >&2
                    exit 1
                    ;;
            esac
        done
    fi
fi

if [ -n "$FIELD" ]; then
    case " $FIELDS " in
        *" $FIELD "*) ;;
        *) echo "Unknown field: $FIELD" >&2; exit 1 ;;
    esac
    printf '%s\n' "${P[$FIELD]}"
    exit 0
fi

for field in $FIELDS; do
    value="${P[$field]:-}"
    if [ -z "$value" ]; then
        if [ "$VALIDATE" = true ]; then
            echo "FAILURE: $CODENAME has no value for '$field'." >&2
            exit 1
        fi
        value="unverified"
    fi
    if [ "$DECLARED_ONLY" = true ] && [ "$value" = "unverified" ]; then
        continue
    fi
    printf '%s=%s\n' "$field" "$value"
done
