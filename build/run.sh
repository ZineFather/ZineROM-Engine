#!/bin/bash

if [ "$#" -lt 5 ]; then
    echo "Usage: $0 <ROM_NAME> <STOCK_DEVICE> <TARGET_DEVICE> <USE_UI_8_TETHERING_APEX> <OUTPUT_FILESYSTEM|target-default> [ROM_VERSION]"
    echo "Example: $0 ZineROM A52s SM-S911B true target-default 3.2.2"
    echo "         target-default resolves from target/<device>/config (TARGET_FS_DEFAULT)."
    exit 1
fi

# ROM Config
# ROM_NAME is a branding label; the engine/source pipeline is still this repository's.
export ROM_NAME="$1"
case "$ROM_NAME" in
    ZineROM|HiroROM|KryptonROM|UN1CA|Fred0X1|"Fred's Ports") ;;
    *) echo "Unsupported ROM_NAME: $ROM_NAME" >&2; exit 1 ;;
esac
if [ "$#" -ge 6 ]; then
    export ROM_VERSION="$6"
else
    export ROM_VERSION="${ROM_VERSION:-3.2.2}"
fi

# Device info
export STOCK_DEVICE="$2"
export TARGET_DEVICE="$3"
export USE_UI_8_TETHERING_APEX="$4"
export OUTPUT_FILESYSTEM="$5"

# Directories
export FIRM_DIR="$(pwd)/FW"
export OUT_DIR="$(pwd)/OUT"
export WORK_DIR="$(pwd)/WORK"
export APKTOOL="$(pwd)/ZineROM/tools/java/apktool.jar"
export DEVICES_DIR="$(pwd)/target"
export VNDKS_COLLECTION="$(pwd)/ZineROM/vndks"

# Source
source "$(pwd)/ZineROM/engine/debloat.sh"
source "$(pwd)/ZineROM/engine/git_utils.sh"
source "$(pwd)/ZineROM/engine/ZineROM.sh"

# Resolve the short target folder or profile id against target/ and the registry.
RESOLVED_TARGET_DIR=""
if [ "$STOCK_DEVICE" != "None" ]; then
    if ! RESOLVED_TARGET_DIR="$(RESOLVE_TARGET_DIR "$STOCK_DEVICE")"; then
        echo "❌ Unsupported: '$STOCK_DEVICE' is not a folder in $DEVICES_DIR nor a registered profile in ZineROM/configs/targets.conf"
        exit 1
    fi
    echo "✅ Device supported: $STOCK_DEVICE -> $RESOLVED_TARGET_DIR"
else
    echo "ℹ️ STOCK_DEVICE is set to None."
fi

# The target owns the filesystem contract: `target-default` resolves to
# TARGET_FS_DEFAULT and a filesystem that is not verified for the target is
# refused here, before a single firmware file is touched.
if [ -n "$RESOLVED_TARGET_DIR" ]; then
    OUTPUT_FILESYSTEM="$(bash "$(pwd)/ZineROM/engine/resolve-filesystem.sh" "$RESOLVED_TARGET_DIR" "$OUTPUT_FILESYSTEM")" || exit 1
else
    case "$OUTPUT_FILESYSTEM" in target-default|auto|default|'') OUTPUT_FILESYSTEM=ext4 ;; esac
fi
export OUTPUT_FILESYSTEM
echo "✅ Filesystem: $OUTPUT_FILESYSTEM"

EXTRACT_FIRMWARE "$FIRM_DIR/$TARGET_DEVICE"
EXTRACT_SUPER_IMG "$FIRM_DIR/$TARGET_DEVICE"
EXTRACT_FIRMWARE_IMG "$FIRM_DIR/$TARGET_DEVICE" "all"

DECODE_OMC "$FIRM_DIR/$TARGET_DEVICE" "$WORK_DIR"
DEBLOAT "$FIRM_DIR/$TARGET_DEVICE"

APPLY_STOCK_CONFIG "$STOCK_DEVICE" "$FIRM_DIR/$TARGET_DEVICE"
PATCH_SELINUX "$FIRM_DIR/$TARGET_DEVICE"
DISABLE_SECURITY "$FIRM_DIR/$TARGET_DEVICE"
ADD_CHINA_SMART_MANAGER "$FIRM_DIR/$TARGET_DEVICE"
ADD_SAMSUNG_FLAGSHIP_APPS "$FIRM_DIR/$TARGET_DEVICE"
APPLY_CUSTOM_FEATURES "$FIRM_DIR/$TARGET_DEVICE"
INSTALL_FRAMEWORK "$APKTOOL" "$FIRM_DIR/$TARGET_DEVICE/system/system/framework/framework-res.apk"

DECOMPILE "$APKTOOL" "$FIRM_DIR/$TARGET_DEVICE/system/system/framework" "$FIRM_DIR/$TARGET_DEVICE/system/system/framework/ssrm.jar" "$WORK_DIR"
DECOMPILE "$APKTOOL" "$FIRM_DIR/$TARGET_DEVICE/system/system/framework" "$FIRM_DIR/$TARGET_DEVICE/system/system/framework/services.jar" "$WORK_DIR"

PATCH_SSRM "$WORK_DIR/ssrm"
PATCH_FLAG_SECURE "$FIRM_DIR/$TARGET_DEVICE" "$WORK_DIR/services"
PATCH_SECURE_FOLDER "$FIRM_DIR/$TARGET_DEVICE" "$WORK_DIR/services"

RECOMPILE "$APKTOOL" "$FIRM_DIR/$TARGET_DEVICE/system/system/framework" "$WORK_DIR/ssrm" "$WORK_DIR"
RECOMPILE "$APKTOOL" "$FIRM_DIR/$TARGET_DEVICE/system/system/framework" "$WORK_DIR/services" "$WORK_DIR"
mv -f "$WORK_DIR"/*.jar "$FIRM_DIR/$TARGET_DEVICE/system/system/framework/"

PATCH_BT_LIB "$FIRM_DIR/$TARGET_DEVICE" "$WORK_DIR"

# Legacy camera compatibility overrides: these set reported properties only;
# they do not change the bootloader lock or the device's actual Knox state.
BUILD_PROP "$FIRM_DIR/$TARGET_DEVICE" "system" "ro.boot.flash.locked" "1"
BUILD_PROP "$FIRM_DIR/$TARGET_DEVICE" "system" "ro.boot.verifiedbootstate" "green"

PORTED_DEVICE_MODEL="${PORTED_DEVICE_MODEL:-$(GET_PORTED_DEVICE_MODEL "$STOCK_DEVICE")}"
export PORTED_DEVICE_MODEL
# The workflow defaults to an append-only branded display ID. Keep the local
# runner consistent; SHOW_CUSTOM_BUILD_NUMBER=false in the environment preserves
# the firmware value exactly.
export SHOW_CUSTOM_BUILD_NUMBER="${SHOW_CUSTOM_BUILD_NUMBER:-true}"
if [ -n "${RESOLVED_TARGET_DIR:-}" ]; then
    PORTED_DEVICE_LABEL="$(sed -n 's/^TARGET_BUILD_LABEL=//p' "$RESOLVED_TARGET_DIR/config" | head -n 1 | tr -d '\r')"
    if [ -n "$PORTED_DEVICE_LABEL" ]; then
        export PORTED_DEVICE_LABEL
    fi
fi
SET_ROM_BUILD_ID "$FIRM_DIR/$TARGET_DEVICE"

BUILD_IMG "$FIRM_DIR/$TARGET_DEVICE" "all" "$OUTPUT_FILESYSTEM" "$OUT_DIR"
