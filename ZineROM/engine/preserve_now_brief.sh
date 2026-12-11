#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  echo "Usage: $0 <save|restore|verify> <firmware-root> <backup-dir> [generation] [target-model]" >&2
  exit 2
}
[[ $# -ge 3 && $# -le 5 ]] || usage
mode=$1
firmware_root=$2
backup_dir=$3
generation=${4:-}
target_model=${5:-Unknown}
[[ -d "$firmware_root" ]] || { echo "ERROR: firmware root does not exist: $firmware_root" >&2; exit 1; }

roots=(
  "$firmware_root/system/system/app"
  "$firmware_root/system/system/priv-app"
  "$firmware_root/system/product/app"
  "$firmware_root/system/product/priv-app"
  "$firmware_root/system/system_ext/app"
  "$firmware_root/system/system_ext/priv-app"
  "$firmware_root/system_ext/app"
  "$firmware_root/system_ext/priv-app"
  "$firmware_root/product/app"
  "$firmware_root/product/priv-app"
)
patterns='smartsuggestions|personaldataintelligence'
manifest="$backup_dir/now-brief-paths.tsv"
allow_missing=${NOW_BRIEF_ALLOW_MISSING:-false}

find_components() {
  local root path base lower
  for root in "${roots[@]}"; do
    [[ -d "$root" ]] || continue
    while IFS= read -r -d '' path; do
      base=${path##*/}
      if [[ "${base,,}" =~ ^($patterns)([-_.].*)?$ ]]; then
        printf '%s\n' "$path"
      fi
    done < <(find "$root" -mindepth 1 -maxdepth 1 -type d -print0)
    while IFS= read -r -d '' path; do
      lower=${path,,}
      [[ "$lower" == *smartsuggestions* || "$lower" == *personaldatainte* ]] || continue
      [[ "$lower" == *.apk ]] || continue
      printf '%s\n' "$path"
    done < <(find "$root" -mindepth 1 -maxdepth 1 -type f -iname '*.apk' -size +0c -print0)
  done
}

is_valid_apk() {
  local apk=$1
  [[ -s "$apk" ]] || return 1
  unzip -tqq "$apk" >/dev/null 2>&1 || return 1
  unzip -Z1 "$apk" 2>/dev/null | grep -qx 'AndroidManifest.xml'
}

is_valid_component_path() {
  local path=$1 apk
  if [[ -f "$path" ]]; then
    is_valid_apk "$path"
    return
  fi
  while IFS= read -r -d '' apk; do
    is_valid_apk "$apk" && return 0
  done < <(find "$path" -type f -iname '*.apk' -size +0c -print0)
  return 1
}

case "$mode" in
  save)
    rm -rf "$backup_dir"
    mkdir -p "$backup_dir/files"
    : > "$manifest"
    found=0
    while IFS= read -r path; do
      [[ -n "$path" ]] || continue
      is_valid_component_path "$path" || continue
      relative=${path#"$firmware_root"/}
      printf '%s\t%s\n' "$relative" "$path" >> "$manifest"
      mkdir -p "$backup_dir/files/$(dirname "$relative")"
      cp -a "$path" "$backup_dir/files/$relative"
      found=$((found + 1))
    done < <(find_components)
    if (( found == 0 )); then
      echo "WARNING: no Now Brief component directory or APK was found before debloat."
    else
      echo "Preserved $found Now Brief component path(s) before debloat."
    fi
    ;;
  restore)
    [[ -f "$manifest" ]] || { echo "WARNING: Now Brief preservation manifest is missing; nothing to restore."; exit 0; }
    restored=0
    while IFS=$'\t' read -r relative original; do
      [[ -n "$relative" ]] || continue
      source_path="$backup_dir/files/$relative"
      destination="$firmware_root/$relative"
      [[ -e "$source_path" ]] || continue
      mkdir -p "$(dirname "$destination")"
      rm -rf "$destination"
      cp -a "$source_path" "$destination"
      restored=$((restored + 1))
    done < "$manifest"
    echo "Restored $restored Now Brief component path(s) after debloat."
    ;;
  verify)
    found=0
    while IFS= read -r path; do
      [[ -n "$path" ]] || continue
      echo "PASS: Now Brief component present: ${path#"$firmware_root"/}"
      found=$((found + 1))
    done < <(find_components)
    if [[ -n "$generation" ]]; then
      major=$(printf '%s' "$generation" | grep -Eo '^[0-9]+' | head -n1 || true)
      if [[ -n "$major" && "$major" -ge 7 ]]; then
        if (( found == 0 )); then
          echo "ERROR: Now Brief components are missing after preservation/debloat: expected SmartSuggestions or PersonalDataIntelligence." >&2
          if [[ "$allow_missing" == "true" ]]; then
            echo "WARNING: continuing without Now Brief because the selected donor supplied no verifiable component APK; runtime Now Brief is not claimed." >&2
            exit 0
          fi
          exit 1
        fi
        bash "$(dirname "$0")/verify_now_brief.sh" "$firmware_root" "$generation" "$target_model"
      else
        echo "WARNING: Now Brief requires One UI 7.0 or newer; preservation is non-blocking for $generation."
      fi
    elif (( found == 0 )); then
      echo "ERROR: Now Brief components are missing after preservation/debloat: expected SmartSuggestions or PersonalDataIntelligence." >&2
      if [[ "$allow_missing" == "true" ]]; then
        echo "WARNING: continuing without Now Brief because the selected donor supplied no verifiable component APK; runtime Now Brief is not claimed." >&2
        exit 0
      fi
      exit 1
    fi
    ;;
  *) usage ;;
esac
