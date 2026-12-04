#!/usr/bin/env bash
#
# Device-gated OTA packaging and verification (ZineROM Engine X).
#
# Full and incremental modes are gated by the device itself: the target must
# declare its capability in target/<Short>/profile.conf (OTA=full,
# OTA=full incremental, or OTA=none). A missing declaration is UNSUPPORTED
# (exit 3), a mode that the device does not declare is UNSUPPORTED, and an
# unknown or contradictory declaration is a failure. Nothing is guessed.
#
# A package is only described as an OTA candidate for the exact registered
# target. Every manifest is bound to the device model, the filesystem contract
# and the One UI generation declared by the target config, and carries a real
# SHA-256 of the package bytes.
#
# Signatures are verified with `openssl dgst` when a public key and a detached
# signature are supplied. Without them the manifest stays `unsigned`; a signed
# manifest cannot be verified without both, which is reported as UNSUPPORTED
# (exit 3), never as success.
#
# Boot and hardware functionality are never verified by this tool.
#
# Exit codes: 0 success, 1 failure, 3 unsupported.

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REGISTRY="${ZINEROM_TARGET_REGISTRY:-$ROOT/ZineROM/configs/targets.conf}"
BASE="${DEVICES_DIR:-$ROOT/target}"
SUPPORTED_ONEUI="6.1 6.1.1 7.0 8.0 8.5 9.0"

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
Usage:
  ota-package.sh manifest --target <folder|model> --package <zip> --out <json>
                           --mode full|incremental
                           [--build <firmware-build>] [--oneui <generation>]
                           [--source-build <build>] [--predecessor <manifest>]
                           [--signer <name>]

  ota-package.sh verify --target <folder|model> --package <zip> --manifest <json>
                         [--public-key <pem> --signature <sig>]

Modes are device-gated: target/<Short>/profile.conf must declare
OTA=full and/or OTA=incremental. OTA=none refuses both, and a target with
no declaration is unsupported rather than packaged.

Exit codes: 0 success, 1 failure, 3 unsupported.
EOF
}

[ "$#" -ge 1 ] || { usage >&2; exit 1; }
ACTION="$1"
shift
case "$ACTION" in
    manifest|verify) ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown action: $ACTION" >&2; usage >&2; exit 1 ;;
esac

TARGET_KEY=""
PACKAGE=""
MANIFEST=""
OUT=""
MODE="full"
BUILD_ID=""
ONEUI=""
SOURCE_BUILD=""
PREDECESSOR=""
SIGNER="unsigned"
PUBLIC_KEY=""
SIGNATURE=""

need_value() {
    [ "$#" -ge 2 ] || { echo "Missing value for $1" >&2; usage >&2; exit 1; }
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --target) need_value "$@"; TARGET_KEY="$2"; shift 2 ;;
        --package) need_value "$@"; PACKAGE="$2"; shift 2 ;;
        --manifest) need_value "$@"; MANIFEST="$2"; shift 2 ;;
        --out) need_value "$@"; OUT="$2"; shift 2 ;;
        --mode) need_value "$@"; MODE="$2"; shift 2 ;;
        --build) need_value "$@"; BUILD_ID="$2"; shift 2 ;;
        --oneui) need_value "$@"; ONEUI="$2"; shift 2 ;;
        --source-build) need_value "$@"; SOURCE_BUILD="$2"; shift 2 ;;
        --predecessor) need_value "$@"; PREDECESSOR="$2"; shift 2 ;;
        --signer) need_value "$@"; SIGNER="$2"; shift 2 ;;
        --public-key) need_value "$@"; PUBLIC_KEY="$2"; shift 2 ;;
        --signature) need_value "$@"; SIGNATURE="$2"; shift 2 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
done

[ -n "$TARGET_KEY" ] || fail "--target is required."
[ -n "$PACKAGE" ] || fail "--package is required."
[ -f "$PACKAGE" ] || fail "package not found: $PACKAGE"
[ -s "$PACKAGE" ] || fail "package is empty: $PACKAGE"
[ -f "$REGISTRY" ] || fail "target registry not found: $REGISTRY"

ROW="$(awk -F'|' -v k="$TARGET_KEY" '
    /^[[:space:]]*#/ { next }
    NF >= 4 && ($1 == k || $2 == k || $3 == k) { print $1 "|" $2 "|" $3 "|" $4; exit }
' "$REGISTRY")"
[ -n "$ROW" ] || unsupported "target is not registered: $TARGET_KEY"
IFS='|' read -r CODENAME PROFILE_ID REGISTRY_MODEL CHIPSET <<< "$ROW"

CFG="$BASE/$CODENAME/config"
[ -f "$CFG" ] || fail "target profile is incomplete; $CFG is missing."

config_value() {
    local key="$1"
    local file="${2:-$CFG}"

    [ -f "$file" ] || return 0
    sed -n "s/^${key}=//p" "$file" | head -n 1 | tr -d '\r'
}

MODEL="$(config_value TARGET_MODEL)"
[ -n "$MODEL" ] || MODEL="$REGISTRY_MODEL"
[[ "$MODEL" =~ ^SM-[A-Z0-9]+$ ]] || fail "no valid Samsung model for $CODENAME (got '$MODEL')."
INSTALLER_MODELS="$(config_value INSTALLER_MODELS)"
if ! printf '%s\n' "$INSTALLER_MODELS" | tr ' ' '\n' | grep -Fxq "$MODEL"; then
    fail "device gate failed: $MODEL is not an accepted installer id for $CODENAME."
fi
FILESYSTEM="$(config_value TARGET_FS_VERIFIED)"
[ -n "$FILESYSTEM" ] || FILESYSTEM="unverified"
if [ "$FILESYSTEM" = "unverified" ]; then
    fail "device gate failed: $CODENAME has no verified filesystem contract."
fi
PARTITIONS="$(config_value INSTALLER_PARTITIONS)"
[ -n "$PARTITIONS" ] || PARTITIONS="unverified"

# The OTA mode set is an explicit per-device declaration, never derived from
# the chipset, the Android release or another device.
PROFILE_CONF="$BASE/$CODENAME/profile.conf"
OTA_DECL="$(config_value OTA "$PROFILE_CONF")"
OTA_MODES="$(printf '%s' "$OTA_DECL" | tr ',' ' ' | tr -s '[:space:]' '\n' | grep -v '^$' || true)"
OTA_MODES="$(printf '%s\n' "$OTA_MODES" | sed '/^$/d' | sort -u | tr '\n' ' ' | sed 's/ $//')"
OTA_MODES_LIST="$(printf '%s\n' $OTA_MODES)"
[ -n "$OTA_MODES" ] || unsupported "$CODENAME declares no OTA capability; add 'OTA=full' and/or 'OTA=incremental' to target/$CODENAME/profile.conf (or 'OTA=none')."
for declared_mode in $OTA_MODES; do
    case "$declared_mode" in
        full|incremental|none) ;;
        *) fail "target/$CODENAME/profile.conf declares an unsupported OTA mode '$declared_mode' (allowed: full, incremental, none)." ;;
    esac
done
if [ "$OTA_MODES" != "none" ] && grep -qx none <<< "$OTA_MODES_LIST"; then
    fail "target/$CODENAME/profile.conf declares 'none' together with a usable OTA mode."
fi

if [ -z "$ONEUI" ]; then
    ONEUI="$(config_value TARGET_STOCK_ONEUI)"
fi
if [ -z "$ONEUI" ]; then
    unsupported "no One UI generation is declared for $CODENAME; refusing to guess."
fi
case " $SUPPORTED_ONEUI " in
    *" $ONEUI "*) ;;
    *) unsupported "One UI $ONEUI is outside the selectable OTA matrix." ;;
esac

if [ -z "$BUILD_ID" ]; then
    BUILD_ID="$(config_value SOURCE)"
fi
if [ -z "$BUILD_ID" ]; then
    # Fall back to the exact firmware pin recorded for this model/generation.
    # The pin is a recorded tuple, not a "latest" guess; zero or several
    # matching rows fail closed.
    PINS="${ZINEROM_VERSION_PINS:-$ROOT/ZineROM/configs/samloader-version-pins.conf}"
    if [ -f "$PINS" ]; then
        PIN_ROWS="$(awk -F'|' -v m="$MODEL" -v g="$ONEUI" \
            '!/^[[:space:]]*#/ && $1 == m && $3 == g { print $4 }' "$PINS")"
        PIN_COUNT="$(printf '%s' "$PIN_ROWS" | grep -c . || true)"
        if [ "$PIN_COUNT" -eq 1 ]; then
            BUILD_ID="${PIN_ROWS%%/*}"
        elif [ "$PIN_COUNT" -gt 1 ]; then
            fail "$MODEL / One UI $ONEUI has $PIN_COUNT pinned firmware tuples; the OTA build is ambiguous."
        fi
    fi
fi
[ -n "$BUILD_ID" ] || fail "$CODENAME has no firmware build identity (SOURCE or pin); pass --build with an exact firmware build."

case "$SIGNER" in
    *[!A-Za-z0-9._-]*|'') fail "the signer label is invalid: $SIGNER" ;;
esac

if ! command -v sha256sum >/dev/null 2>&1; then
    unsupported "sha256sum is not available; the package cannot be hashed."
fi

PACKAGE_SHA="$(sha256sum "$PACKAGE" | awk '{print $1}')"
PACKAGE_SIZE="$(wc -c < "$PACKAGE" | tr -d '[:space:]')"
PACKAGE_NAME="$(basename -- "$PACKAGE")"
case "$PACKAGE_NAME" in
    *[!A-Za-z0-9._-]*) fail "the package filename has unsupported characters: $PACKAGE_NAME" ;;
esac

json_str() {
    local key="$1" file="$2"
    grep -m1 "\"$key\": \"" "$file" 2>/dev/null | sed -E 's/.*: "([^"]*)".*/\1/'
}

json_num() {
    local key="$1" file="$2"
    grep -m1 "\"$key\": " "$file" 2>/dev/null | sed -E 's/.*: ([0-9]+).*/\1/'
}

if [ "$ACTION" = "manifest" ]; then
    case " full incremental " in
        *" $MODE "*) ;;
        *) fail "unsupported OTA mode: $MODE" ;;
    esac
    if ! grep -qx "$MODE" <<< "$OTA_MODES_LIST"; then
        unsupported "$CODENAME does not declare the '$MODE' OTA mode (declared: $OTA_MODES)."
    fi

    case "$MODE" in
        full) ;;
        incremental)
            [ -n "$PREDECESSOR" ] || fail "an incremental package requires --predecessor <manifest>."
            [ -f "$PREDECESSOR" ] || fail "predecessor manifest not found: $PREDECESSOR"
            PRED_DEVICE="$(json_str device "$PREDECESSOR")"
            PRED_MODE="$(json_str mode "$PREDECESSOR")"
            PRED_BUILD="$(json_str build "$PREDECESSOR")"
            [ "$PRED_DEVICE" = "$CODENAME" ] || fail "predecessor belongs to '$PRED_DEVICE', not '$CODENAME'."
            [ "$PRED_MODE" = "full" ] || fail "the predecessor must be a full OTA manifest."
            [ -n "$SOURCE_BUILD" ] || fail "an incremental package requires --source-build <build>."
            [ "$SOURCE_BUILD" = "$PRED_BUILD" ] || fail "the source build '$SOURCE_BUILD' does not match the predecessor build '$PRED_BUILD'."
            ;;
        *) fail "unsupported OTA mode: $MODE" ;;
    esac

    [ -n "$OUT" ] || fail "--out is required."
    mkdir -p "$(dirname "$OUT")"

    OTA_MODES_JSON="$(printf '%s\n' $OTA_MODES | sed 's/^/"/; s/$/"/' | tr '\n' ',' | sed 's/,$//')"
    SOURCE_BUILD_JSON="null"
    PREDECESSOR_SHA_JSON="null"
    if [ "$MODE" = "incremental" ]; then
        SOURCE_BUILD_JSON="\"$SOURCE_BUILD\""
        PREDECESSOR_SHA="$(sha256sum "$PREDECESSOR" | awk '{print $1}')"
        PREDECESSOR_SHA_JSON="\"$PREDECESSOR_SHA\""
    fi

    cat > "$OUT" <<EOF
{
  "version": 1,
  "device": "$CODENAME",
  "model": "$MODEL",
  "mode": "$MODE",
  "oneui": "$ONEUI",
  "build": "$BUILD_ID",
  "filesystem": "$FILESYSTEM",
  "partitions": "$PARTITIONS",
  "ota_modes": [$OTA_MODES_JSON],
  "source_build": $SOURCE_BUILD_JSON,
  "predecessor_sha256": $PREDECESSOR_SHA_JSON,
  "package": "$PACKAGE_NAME",
  "size": $PACKAGE_SIZE,
  "sha256": "$PACKAGE_SHA",
  "signer": "$SIGNER",
  "boot_verified": false,
  "hardware_functionality_verified": false
}
EOF

    echo "SUCCESS: wrote $OUT for $MODEL ($MODE, One UI $ONEUI)."
    echo "Boot and hardware functionality are NOT verified by this manifest."
    exit 0
fi

# ------------------------------------------------------------------- verify
[ -n "$MANIFEST" ] || fail "--manifest is required for verify."
[ -f "$MANIFEST" ] || fail "manifest not found: $MANIFEST"

M_DEVICE="$(json_str device "$MANIFEST")"
M_MODEL="$(json_str model "$MANIFEST")"
M_SHA="$(json_str sha256 "$MANIFEST")"
M_SIGNER="$(json_str signer "$MANIFEST")"
M_SIZE="$(json_num size "$MANIFEST")"
M_MODE="$(json_str mode "$MANIFEST")"

[ -n "$M_DEVICE" ] || fail "the manifest has no device field."
[ -n "$M_SHA" ] || fail "the manifest has no sha256 field."
[ -n "$M_SIZE" ] || fail "the manifest has no size field."
[ -n "$M_MODE" ] || fail "the manifest has no mode field."
case " full incremental " in
    *" $M_MODE "*) ;;
    *) fail "the manifest declares an unknown OTA mode: $M_MODE" ;;
esac
if ! grep -qx "$M_MODE" <<< "$OTA_MODES_LIST"; then
    unsupported "$CODENAME does not declare the '$M_MODE' OTA mode (declared: $OTA_MODES)."
fi
if [ "$M_MODE" = "incremental" ]; then
    [ -n "$(json_str source_build "$MANIFEST")" ] || fail "the incremental manifest has no source_build field."
    [ -n "$(json_str predecessor_sha256 "$MANIFEST")" ] || fail "the incremental manifest has no predecessor_sha256 field."
fi
[ "$M_DEVICE" = "$CODENAME" ] || fail "device mismatch: manifest is for '$M_DEVICE', target is '$CODENAME'."
[ "$M_MODEL" = "$MODEL" ] || fail "model mismatch: manifest is for '$M_MODEL', target is '$MODEL'."
[ "$M_SIZE" = "$PACKAGE_SIZE" ] || fail "size mismatch: manifest declares $M_SIZE bytes, package has $PACKAGE_SIZE."
[ "$M_SHA" = "$PACKAGE_SHA" ] || fail "checksum mismatch: the package does not match the manifest SHA-256."

if [ -n "$M_SIGNER" ] && [ "$M_SIGNER" != "unsigned" ]; then
    if [ -z "$PUBLIC_KEY" ] || [ -z "$SIGNATURE" ]; then
        unsupported "the manifest is signed by '$M_SIGNER'; --public-key and --signature are required to verify it."
    fi
    [ -f "$PUBLIC_KEY" ] || fail "public key not found: $PUBLIC_KEY"
    [ -f "$SIGNATURE" ] || fail "signature not found: $SIGNATURE"
    if ! command -v openssl >/dev/null 2>&1; then
        unsupported "openssl is not available; the package signature cannot be verified."
    fi
    if ! openssl dgst -sha256 -verify "$PUBLIC_KEY" -signature "$SIGNATURE" "$PACKAGE" >/dev/null 2>&1; then
        fail "signature verification failed for '$PACKAGE_NAME'."
    fi
fi

echo "SUCCESS: $PACKAGE_NAME matches the $CODENAME/$MODEL manifest (SHA-256, size, signer ${M_SIGNER:-unknown})."
echo "Boot and hardware functionality are NOT verified by this check."
exit 0
