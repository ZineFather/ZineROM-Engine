#!/usr/bin/env bash
# ZineROM Engine - ordered patch-module runner.
#
#   patches/run.sh <extracted-firmware-dir> [target-dir]
#
# Modules are plain shell files that define:
#
#   zinerom_patch()            { ... ; }   # required
#   zinerom_patch_applicable() { ... ; }   # optional gate, non-zero = skip
#
# Execution order (each group sorted by file name):
#
#   common -> mtk|qualcomm|exynos -> framework -> oneui -> performance
#          -> stability -> target/<Short>/patches
#
# A module runs in its own subshell: exports and shell options cannot leak into
# the next module, and a failure stops the build with the module path and its
# log tail, never silently.
set -Eeuo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: $0 <extracted-firmware-dir> [target-dir]" >&2
    exit 2
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FIRMWARE_DIR="$1"
TARGET_DIR="${2:-}"

PATCH_ROOT="$REPO_ROOT/ZineROM/patches"
LOG_DIR="${ZINEROM_PATCH_LOG_DIR:-$REPO_ROOT/WORK/patch-logs}"
mkdir -p "$LOG_DIR"

[[ -d "$FIRMWARE_DIR" ]] || { echo "ERROR: firmware directory not found: $FIRMWARE_DIR" >&2; exit 1; }

CHIPSET=""
TARGET_NAME=""
if [[ -n "$TARGET_DIR" ]]; then
    [[ -d "$TARGET_DIR" ]] || { echo "ERROR: target directory not found: $TARGET_DIR" >&2; exit 1; }
    TARGET_NAME="$(basename "$TARGET_DIR")"
    CHIPSET="$(sed -n 's/^STOCK_DEVICE_CHIPSET=//p' "$TARGET_DIR/config" 2>/dev/null | head -n 1 | tr -d '\r')"
fi
case "${CHIPSET,,}" in
    mtk|mediatek)          CHIPSET_GROUP="mtk" ;;
    qualcomm|snapdragon)   CHIPSET_GROUP="qualcomm" ;;
    exynos)                CHIPSET_GROUP="exynos" ;;
    *)                     CHIPSET_GROUP="" ;;
esac

export ZINEROM_FIRM_DIR="$FIRMWARE_DIR"
export ZINEROM_TARGET_DIR="$TARGET_DIR"
export ZINEROM_TARGET_NAME="$TARGET_NAME"
export ZINEROM_CHIPSET="$CHIPSET"
export ZINEROM_ANDROID_VERSION="${ANDROID_VERSION:-}"
export ZINEROM_ONEUI_VERSION="${ONE_UI_VERSION:-}"

GROUPS=(common)
if [[ -n "$CHIPSET_GROUP" ]]; then
    GROUPS+=("$CHIPSET_GROUP")
fi
GROUPS+=(framework oneui performance stability)

TOTAL=0
FAILED=0

run_module() {
    local module="$1" group="$2"
    local log
    log="$LOG_DIR/$(printf '%s' "$group/${module#$PATCH_ROOT/}" | tr '/' '_').log"
    TOTAL=$((TOTAL + 1))

    if ! grep -qE '^[[:space:]]*zinerom_patch[[:space:]]*\(\)' "$module"; then
        echo "ERROR: $module does not define zinerom_patch()." >&2
        FAILED=1
        return 1
    fi

    echo "  -> ${module#$PATCH_ROOT/}"
    if ! (
        set -Eeuo pipefail
        source "$module"
        if declare -F zinerom_patch_applicable >/dev/null; then
            if ! zinerom_patch_applicable; then
                echo "     skipped: applicability gate returned non-zero"
                exit 0
            fi
        fi
        zinerom_patch "$FIRMWARE_DIR"
    ) >"$log" 2>&1; then
        echo "ERROR: patch module failed: $module" >&2
        echo "----- last 20 log lines ($log) -----" >&2
        tail -n 20 "$log" >&2
        echo "------------------------------------" >&2
        FAILED=1
        return 1
    fi
    return 0
}

echo "==========================================="
echo "       ZineROM Engine patch modules"
echo "==========================================="
echo "Firmware : $FIRMWARE_DIR"
echo "Target   : ${TARGET_NAME:-<none>}"
echo "Chipset  : ${CHIPSET:-<unknown>}"
echo "Logs     : $LOG_DIR"
echo

for group in "${GROUPS[@]}"; do
    group_dir="$PATCH_ROOT/$group"
    [[ -d "$group_dir" ]] || continue

    modules=()
    while IFS= read -r module; do
        modules+=("$module")
    done < <(find "$group_dir" -maxdepth 1 -type f -name '*.sh' | LC_ALL=C sort)

    if [[ ${#modules[@]} -eq 0 ]]; then
        echo "[$group] 0 modules"
        continue
    fi
    echo "[$group] ${#modules[@]} module(s)"
    for module in "${modules[@]}"; do
        run_module "$module" "$group" || true
    done
done

if [[ -n "$TARGET_DIR" && -d "$TARGET_DIR/patches" ]]; then
    modules=()
    while IFS= read -r module; do
        modules+=("$module")
    done < <(find "$TARGET_DIR/patches" -maxdepth 1 -type f -name '*.sh' | LC_ALL=C sort)
    if [[ ${#modules[@]} -gt 0 ]]; then
        echo "[target/$TARGET_NAME] ${#modules[@]} module(s)"
        for module in "${modules[@]}"; do
            run_module "$module" "target-$TARGET_NAME" || true
        done
    else
        echo "[target/$TARGET_NAME] 0 modules"
    fi
fi

if [[ "$FAILED" -ne 0 ]]; then
    echo "ERROR: $TOTAL module(s) executed, at least one failed. See $LOG_DIR." >&2
    exit 1
fi

echo "All patch modules completed ($TOTAL executed)."
