#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

GET_PROP() {
  case "${3:-}" in
    ro.product.system.brand) printf 'samsung\n' ;;
    ro.system.build.version.release) printf '17\n' ;;
    *) return 0 ;;
  esac
}

sed -n '/^ADD_SAMSUNG_FLAGSHIP_APPS() {/,/^}/p' "$REPO_ROOT/ZineROM/engine/ZineROM.sh" > "$TEST_ROOT/add_flagship_apps.sh"
# shellcheck disable=SC1090
source "$TEST_ROOT/add_flagship_apps.sh"

ZINEROM_DIR="$TEST_ROOT/rom-data"
EXTRACTED="$TEST_ROOT/extracted"
mkdir -p "$EXTRACTED/system/system/etc" "$EXTRACTED/system/system/priv-app/PhotoEditor_AIFull"
printf '<features/>\n' > "$EXTRACTED/system/system/etc/floating_feature.xml"

ADD_SAMSUNG_FLAGSHIP_APPS "$EXTRACTED"

[[ -d "$EXTRACTED/system/system/priv-app/PhotoEditor_AIFull" ]]
[[ ! -e "$EXTRACTED/system/system/app/OCRDataProvider" ]]
[[ ! -f "$ZINEROM_DIR/patches/mods/Apps/Samsung_OCRDataProvider_Android_17.zip" ]]
[[ ! -f "$ZINEROM_DIR/patches/mods/Apps/Samsung_Important_Apps_Android_17.zip" ]]

echo 'PASS: Android 17 flagship-app path permits PhotoEditor and skips unverified OCR/Important Apps archives.'
