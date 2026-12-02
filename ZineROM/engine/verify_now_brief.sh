#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 <firmware-root> <generation> <target-model>" >&2
  exit 2
}

[[ $# -eq 3 ]] || usage
firmware_root=$1
generation=$2
target_model=$3

if [[ ! -d "$firmware_root" ]]; then
  echo "ERROR: firmware root does not exist or is not a directory: $firmware_root" >&2
  exit 1
fi

# Accept generation labels such as 7, 7.0, UI 7.0, or One UI 7.0; fail closed
# when a comparable numeric version cannot be extracted.
version=$(printf '%s' "$generation" | grep -Eo '[0-9]+([.][0-9]+)*' | head -n1 || true)
if [[ -z "$version" ]]; then
  echo "ERROR: cannot determine One UI generation from '$generation'" >&2
  exit 1
fi
major=${version%%.*}
if (( major < 7 )); then
  echo "ERROR: Now Brief check requires One UI generation 7.0 or newer; got '$generation'" >&2
  exit 1
fi

# Extracted images are rooted at <firmware>/system/system for system apps,
# and may also place product/system_ext apps at partition-root paths. Match
# paths case-insensitively because Samsung payload directory casing varies.
app_roots=()
for root in \
  "$firmware_root/system/system/app" "$firmware_root/system/system/priv-app" \
  "$firmware_root/system/product/app" "$firmware_root/system/product/priv-app" \
  "$firmware_root/system/system_ext/app" "$firmware_root/system/system_ext/priv-app" \
  "$firmware_root/system_ext/app" "$firmware_root/system_ext/priv-app" \
  "$firmware_root/product/app" "$firmware_root/product/priv-app"; do
  [[ -d "$root" ]] && app_roots+=("$root")
done

matches=()
if ((${#app_roots[@]})); then
  while IFS= read -r -d '' path; do
    lower=${path,,}
    if [[ "$lower" == *smartsuggestions* || "$lower" == *personaldatainte* ]]; then
      matches+=("${path#"$firmware_root"/}")
    fi
  done < <(find "${app_roots[@]}" \( -type d -o -type f \) -print0 2>/dev/null)
fi

has_pdi=false
for path in "${matches[@]}"; do
  [[ "${path,,}" == *personaldatainte* || "${path,,}" == *smartsuggestions* ]] && has_pdi=true
done
if [[ "$has_pdi" != true ]]; then
  echo "ERROR: no APK/directory path containing SmartSuggestions or PersonalDataIntelligence was found under system/product/system_ext app or priv-app." >&2
  exit 1
fi

notes=(
  "PASS: Now Brief-related firmware path evidence found: ${matches[*]}"
  "NOTE: AlwaysOnDisplay presence is informational only; it is not a required gate. A lockscreen bar may need it."
  "NOTE: Component presence is not a guarantee that Now Brief appears in Settings or that the device is entitled to use it."
)
if [[ "$target_model" == "SM-A528B" || "$target_model" == "A52s" || "$target_model" == "SM-A528B/A52s" ]]; then
  notes+=("WARNING: Now Brief support for $target_model is unproven/not established in the official supported-device list; no support is being asserted.")
fi

# Always print to stdout so callers, logs and tests can inspect the verdict, and
# additionally append a Markdown block to the job summary when running in CI.
# Writing only to GITHUB_STEP_SUMMARY hid the PASS line from stdout and broke the
# regression test on GitHub-hosted runners.
printf '%s\n' "${notes[@]}"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo '### Optional Now Brief firmware check'
    for note in "${notes[@]}"; do echo "- $note"; done
  } >> "$GITHUB_STEP_SUMMARY"
fi
