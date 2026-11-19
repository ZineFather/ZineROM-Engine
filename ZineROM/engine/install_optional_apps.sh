#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: $0 <extracted-target-root> <add-zinerom-info:true|false> <add-zindex:true|false>" >&2
  exit 2
fi

TARGET_ROOT="$1"
ADD_INFO="${2,,}"
ADD_ZINDEX="${3,,}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SYSTEM_ROOT="$TARGET_ROOT/system/system"

for value in "$ADD_INFO" "$ADD_ZINDEX"; do
  case "$value" in
    true|false) ;;
    *) echo "App options must be true or false (received '$value')." >&2; exit 2 ;;
  esac
done

if [[ ! -d "$SYSTEM_ROOT" ]]; then
  echo "Extracted system filesystem is not present: $SYSTEM_ROOT" >&2
  echo "Run this helper after EXTRACT_FIRMWARE_IMG has unpacked super.img." >&2
  exit 1
fi

if [[ "$ADD_INFO" == true ]]; then
  source_apk="$REPO_ROOT/ZineROM/patches/mods/Apps/ZineROM-Info/system/system/app/ZineROM-Info/ZineROM-Info-3.3.apk"
  destination="$SYSTEM_ROOT/app/ZineROM-Info/ZineROM-Info.apk"
  [[ -s "$source_apk" ]] || { echo "ZineROM Info source APK is missing: $source_apk" >&2; exit 1; }
  mkdir -p "$(dirname "$destination")"
  install -m 0644 "$source_apk" "$destination"
  echo "Installed ZineROM Info (com.zinerom.info). SHA-256: $(sha256sum "$source_apk" | awk '{print $1}')"
else
  echo "ZineROM Info app omitted."
fi

if [[ "$ADD_ZINDEX" == true ]]; then
  source_apk="$REPO_ROOT/ZineROM/patches/mods/Apps/ZinDeX/ZinDeX.apk"
  source_permissions="$REPO_ROOT/ZineROM/patches/mods/Apps/ZinDeX/privapp-permissions-zindex.xml"
  destination="$SYSTEM_ROOT/priv-app/ZinDeX/ZinDeX.apk"
  permission_destination="$SYSTEM_ROOT/etc/permissions/privapp-permissions-zindex.xml"
  [[ -s "$source_apk" ]] || { echo "ZinDeX source APK is missing: $source_apk" >&2; exit 1; }
  [[ -s "$source_permissions" ]] || { echo "ZinDeX permission allowlist is missing: $source_permissions" >&2; exit 1; }
  mkdir -p "$(dirname "$destination")" "$(dirname "$permission_destination")"
  install -m 0644 "$source_apk" "$destination"
  install -m 0644 "$source_permissions" "$permission_destination"
  echo "Installed optional ZinDeX privileged app with its declared WRITE_SECURE_SETTINGS allowlist. SHA-256: $(sha256sum "$source_apk" | awk '{print $1}')"
else
  echo "ZinDeX omitted; no privileged permission allowlist was added."
fi
