#!/usr/bin/env bash
# Structural checks for the target registry, per-target configs and media slots.
#
#   target/<Short>/config           must describe itself (TARGET_NAME/PROFILE/MODEL)
#   target/<Short>/media/bootanimation/   must exist with placeholders
#   ZineROM/configs/targets.conf    must cover every target exactly once
#   ZineROM/engine/target-dir.sh    must resolve folders and profile ids
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGETS_DIR="$REPO_ROOT/target"
REGISTRY="$REPO_ROOT/ZineROM/configs/targets.conf"
RESOLVER="$REPO_ROOT/ZineROM/engine/target-dir.sh"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

get_config() {
    sed -n "s/^$2=//p" "$1" | head -n 1 | tr -d '\r'
}

[ -d "$TARGETS_DIR" ] || fail "target/ directory is missing"
[ -f "$REGISTRY" ] || fail "ZineROM/configs/targets.conf is missing"
[ -x "$RESOLVER" ] || [ -f "$RESOLVER" ] || fail "ZineROM/engine/target-dir.sh is missing"

errors=0
note() {
    echo "  - $*" >&2
    errors=$((errors + 1))
}

# ---------------------------------------------------------------- registry
declare -A REGISTRY_FOLDERS=()
declare -A REGISTRY_PROFILES=()

while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in
        ''|'#'*) continue ;;
    esac

    if [[ "$(awk -F'|' '{print NF}' <<< "$line")" -ne 4 ]]; then
        note "targets.conf: expected 4 '|'-separated fields: $line"
        continue
    fi

    IFS='|' read -r folder profile model chipset <<< "$line"
    for field in folder profile model chipset; do
        value="${!field}"
        if [[ -z "$value" ]]; then
            note "targets.conf: empty $field in: $line"
        fi
    done
    case "$folder" in
        *[!A-Za-z0-9._-]*) note "targets.conf: unusable folder name '$folder'" ;;
    esac
    case "$model" in
        SM-*) ;;
        *) note "targets.conf: '$model' is not an SM- model id (folder $folder)" ;;
    esac
    case "${chipset,,}" in
        mtk|mediatek|qualcomm|snapdragon|exynos|unknown) ;;
        *) note "targets.conf: unknown chipset '$chipset' (folder $folder)" ;;
    esac

    if [[ -n "${REGISTRY_FOLDERS[$folder]:-}" ]]; then
        note "targets.conf: folder '$folder' is registered twice"
    fi
    if [[ -n "${REGISTRY_PROFILES[$profile]:-}" ]]; then
        note "targets.conf: profile '$profile' is registered twice (folders ${REGISTRY_PROFILES[$profile]} and $folder)"
    fi
    REGISTRY_FOLDERS[$folder]=1
    REGISTRY_PROFILES[$profile]=$folder

    [ -d "$TARGETS_DIR/$folder" ] || note "targets.conf: '$folder' has no target/$folder directory"
done < "$REGISTRY"

# ----------------------------------------------------------- target folders
folder_count=0
for dir in "$TARGETS_DIR"/*/; do
    [ -d "$dir" ] || continue
    folder="$(basename "$dir")"
    folder_count=$((folder_count + 1))
    config="$dir/config"

    if [ ! -f "$config" ]; then
        note "target/$folder: config is missing"
        continue
    fi

    name="$(get_config "$config" TARGET_NAME)"
    profile="$(get_config "$config" TARGET_PROFILE)"
    model="$(get_config "$config" TARGET_MODEL)"
    ported="$(get_config "$config" PORTED_DEVICE_MODEL)"

    [ "$name" = "$folder" ] \
        || note "target/$folder: TARGET_NAME is '${name:-<empty>}' but the folder is '$folder'"
    [ -n "$profile" ] || note "target/$folder: TARGET_PROFILE is missing"
    [ -n "$model" ] || note "target/$folder: TARGET_MODEL is missing"
    case "$model" in
        SM-*) ;;
        *) note "target/$folder: TARGET_MODEL '${model:-<empty>}' is not an SM- model id" ;;
    esac
    if [ -n "$ported" ] && [ -n "$model" ] && [ "$ported" != "$model" ]; then
        note "target/$folder: TARGET_MODEL '$model' disagrees with PORTED_DEVICE_MODEL '$ported'"
    fi
    if [ -n "$profile" ]; then
        [ "${REGISTRY_PROFILES[$profile]:-}" = "$folder" ] \
            || note "target/$folder: profile '$profile' is not registered to this folder in targets.conf"
    fi

    media="$dir/media/bootanimation"
    if [ ! -d "$media" ]; then
        note "target/$folder: media/bootanimation/ is missing"
    else
        [ -f "$media/.gitkeep" ] || note "target/$folder: media/bootanimation/.gitkeep is missing"
        [ -f "$media/README.md" ] || note "target/$folder: media/bootanimation/README.md is missing"
    fi

    # The engine must be able to resolve the folder and the profile id.
    resolved="$(bash "$RESOLVER" "$folder" 2>/dev/null || true)"
    [ "$resolved" = "$(cd "$dir" && pwd)" ] \
        || note "target-dir.sh '$folder' resolved to '${resolved:-<nothing>}'"
    if [ -n "$profile" ]; then
        resolved="$(bash "$RESOLVER" "$profile" 2>/dev/null || true)"
        [ "$resolved" = "$(cd "$dir" && pwd)" ] \
            || note "target-dir.sh '$profile' resolved to '${resolved:-<nothing>}'"
    fi
done

[ "$folder_count" -gt 0 ] || note "target/ contains no device folders"
[ "${#REGISTRY_FOLDERS[@]}" -gt 0 ] || note "targets.conf registers no targets"

# ------------------------------------------------ registry/resolver mismatch
for folder in "${!REGISTRY_FOLDERS[@]}"; do
    [ -d "$TARGETS_DIR/$folder" ] || continue
    model="$(get_config "$TARGETS_DIR/$folder/config" TARGET_MODEL)"
    profile="$(get_config "$TARGETS_DIR/$folder/config" TARGET_PROFILE)"
    registered="$(awk -F'|' -v f="$folder" '$1 == f { print $3; exit }' "$REGISTRY")"
    if [ -n "$model" ] && [ "$registered" != "$model" ]; then
        note "targets.conf: model for '$folder' is '$registered' but config says '$model'"
    fi
    profile_registered="$(awk -F'|' -v f="$folder" '$1 == f { print $2; exit }' "$REGISTRY")"
    if [ -n "$profile" ] && [ "$profile_registered" != "$profile" ]; then
        note "targets.conf: profile for '$folder' is '$profile_registered' but config says '$profile'"
    fi
done

# An unknown key must not resolve silently.
if bash "$RESOLVER" ZINEROM-DOES-NOT-EXIST >/dev/null 2>&1; then
    note "target-dir.sh accepted an unknown target"
fi
if bash "$RESOLVER" None >/dev/null 2>&1; then
    note "target-dir.sh accepted 'None'"
fi

if [ "$errors" -ne 0 ]; then
    echo "FAIL: $errors target/registry problem(s)." >&2
    exit 1
fi

echo "PASS: $folder_count target(s) and ${#REGISTRY_FOLDERS[@]} registry entr(y/ies) are consistent."
