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

# A One UI generation check is a necessary prerequisite only; it does not
# establish device eligibility or feature support.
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
# and may also place product/system_ext apps at partition-root paths. Require
# a non-empty APK and its manifest entry, not just a matching directory name.
command -v unzip >/dev/null 2>&1 || {
  echo "ERROR: unzip is required to validate Now Brief APK evidence." >&2
  exit 1
}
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
    if [[ "$lower" != *smartsuggestions* && "$lower" != *personaldatainte* ]]; then
      continue
    fi
    unzip -tqq "$path" >/dev/null 2>&1 || {
      echo "ERROR: Now Brief-related APK is not a valid ZIP/APK archive: ${path#"$firmware_root"/}" >&2
      exit 1
    }
    if ! unzip -Z1 "$path" 2>/dev/null | grep -Fxq 'AndroidManifest.xml'; then
      echo "ERROR: Now Brief-related APK has no AndroidManifest.xml: ${path#"$firmware_root"/}" >&2
      exit 1
    fi
    matches+=("${path#"$firmware_root"/}")
  done < <(find "${app_roots[@]}" -type f -iname '*.apk' -size +0c -print0 2>/dev/null)
fi

if ((${#matches[@]} == 0)); then
  echo "ERROR: no non-empty SmartSuggestions or PersonalDataIntelligence APK with AndroidManifest.xml was found under system/product/system_ext app or priv-app." >&2
  exit 1
fi

notes=(
  "PASS: Now Brief-related APK evidence found and archive/manifest entries validated: ${matches[*]}"
  "NOTE: This check does not enable Now Brief or verify package identity, privileged permissions, framework integration, Settings visibility, Samsung device eligibility, or runtime behavior."
)
if [[ "$target_model" == "SM-A528B" || "$target_model" == "A52s" || "$target_model" == "SM-A528B/A52s" ]]; then
  notes+=("WARNING: Now Brief support for $target_model is unproven and is not established by Samsung's selected-device eligibility guidance.")
fi

# Always print to stdout so callers, logs and tests can inspect the verdict, and
# additionally append a Markdown block to the job summary when running in CI.
# Writing only to GITHUB_STEP_SUMMARY hid the PASS line from stdout and broke the
# regression test on GitHub-hosted runners.
printf '%s\n' "${notes[@]}"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo '### Optional Now Brief APK evidence check'
    for note in "${notes[@]}"; do echo "- $note"; done
  } >> "$GITHUB_STEP_SUMMARY"
fi
