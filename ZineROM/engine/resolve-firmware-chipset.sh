#!/usr/bin/env bash
set -euo pipefail
[[ $# -ge 1 && $# -le 3 ]] || { echo "Usage: $0 <firmware-model> [Auto|Qualcomm|Exynos|MediaTek|Unverified] [build.prop]" >&2; exit 2; }
model=$1
selection=${2:-Auto}
props=${3:-}
catalog=${FIRMWARE_CHIPSET_CATALOG:-"$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/configs/firmware-chipsets.conf"}
case "$selection" in
  Qualcomm|Exynos|MediaTek|Unverified) printf '%s\n' "$selection"; exit 0 ;;
  Auto) ;;
  *) echo "ERROR: invalid chipset selection '$selection'." >&2; exit 2 ;;
esac

if [[ -r "$catalog" ]]; then
  value=$(awk -F'|' -v model="$model" '$1 == model {gsub(/[[:space:]\r]/, "", $2); print $2; exit}' "$catalog")
  case "$value" in Qualcomm|MediaTek|Exynos) printf '%s\n' "$value"; exit 0 ;; esac
fi

# Secondary evidence from extracted properties is useful for regional variants;
# classify only strong vendor/platform tokens, otherwise fail closed.
if [[ -n "$props" && -r "$props" ]]; then
  evidence=$(grep -E '^(ro\.soc\.manufacturer|ro\.soc\.model|ro\.board\.platform|ro\.hardware|ro\.boot\.hardware|ro\.mediatek\.platform)=' "$props" | cut -d= -f2- | tr '[:upper:]' '[:lower:]' | tr '\n' ' ')
  if [[ "$evidence" =~ (mediatek|mtk|mt[0-9]{3,5}) ]]; then printf '%s\n' MediaTek; exit 0; fi
  if [[ "$evidence" =~ (qualcomm|qti|snapdragon|qcom|sm[0-9]{4,5}) ]]; then printf '%s\n' Qualcomm; exit 0; fi
  if [[ "$evidence" =~ (exynos|s5e[0-9]{4,5}) ]]; then printf '%s\n' Exynos; exit 0; fi
fi
printf '%s\n' Unverified
