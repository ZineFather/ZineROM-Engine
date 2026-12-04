#!/usr/bin/env bash
# Resolve an exact Samsung PDA/CSC/CP[/AP] tuple. Never fall back to latest.
set -Eeuo pipefail
usage() {
  echo "Usage: $0 <model> <CSC> <One-UI-generation> [exact-PDA/CSC/CP[/AP]]" >&2
  exit 2
}
[[ $# -ge 3 && $# -le 4 ]] || usage
model="$1"
csc="${2^^}"
generation="$3"
requested="${4:-}"
[[ "$model" =~ ^SM-[A-Z0-9]{5,8}$ ]] || { echo "ERROR: invalid Samsung model '$model'." >&2; exit 2; }
[[ "$csc" =~ ^[A-Z0-9]{3}$ ]] || { echo "ERROR: CSC must be exactly three alphanumeric characters." >&2; exit 2; }
case "$generation" in 6.1|6.1.1|7.0|8.0|8.5|9.0) ;; *) echo "ERROR: unsupported One UI generation '$generation'." >&2; exit 2 ;; esac
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if ! bash "$root/ZineROM/engine/oneui-generation.sh" known "$generation" >/dev/null 2>&1; then
  echo "ERROR: unsupported One UI generation '$generation' (known: $(bash "$root/ZineROM/engine/oneui-generation.sh" list | tr '\n' ' '))." >&2
  exit 2
fi
pins="${ZINEROM_SAMLOADER_PINS:-$root/ZineROM/configs/samloader-version-pins.conf}"
if [[ -z "$requested" ]]; then
  [[ -f "$pins" ]] || { echo "ERROR: Samloader pin catalog not found: $pins" >&2; exit 1; }
  requested="$(awk -F'|' -v m="$model" -v c="$csc" -v g="$generation" '$1==m && $2==c && $3==g {print $4; n++} END {if (n>1) exit 3}' "$pins")" || {
    echo "ERROR: duplicate firmware pin for $model/$csc/One UI $generation." >&2; exit 1;
  }
  if [[ -z "$requested" ]]; then
    echo "ERROR: no verified Samloader pin for $model / $csc / One UI $generation. Supply an exact PDA/CSC/CP[/AP] tuple explicitly; latest is never selected implicitly." >&2
    exit 1
  fi
fi
# samloader-rs returns PDA/CSC/CP[/AP]: the fourth (AP) component is the PDA
# repeated and is part of the FUS BINARY_SW_VERSION that `download --version`
# expects, so accept 3 or 4 components. Every component must belong to the
# requested exact model.
firmware_prefix="${model#SM-}"
component="${firmware_prefix}[A-Z0-9]*"
if [[ ! "$requested" =~ ^$component/$component/$component(/$component)?$ ]]; then
  echo "ERROR: firmware version must be PDA/CSC/CP or PDA/CSC/CP/AP, with every component belonging to $model." >&2
  exit 2
fi
printf '%s\n' "$requested"
