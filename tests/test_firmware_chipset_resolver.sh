#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
resolver="$ROOT/ZineROM/engine/resolve-firmware-chipset.sh"
[[ "$(bash "$resolver" SM-S911B)" == Qualcomm ]]
[[ "$(bash "$resolver" SM-G990E)" == Exynos ]]
[[ "$(bash "$resolver" SM-A346E)" == MediaTek ]]
[[ "$(bash "$resolver" SM-S711B)" == Exynos ]]
[[ "$(bash "$resolver" SM-S711U)" == Unverified ]]
[[ "$(bash "$resolver" SM-S711U Qualcomm)" == Qualcomm ]]
props="$(mktemp)"
trap 'rm -f "$props"' EXIT
printf 'ro.soc.manufacturer=MediaTek Inc.\nro.board.platform=mt6877\n' > "$props"
[[ "$(bash "$resolver" SM-S711U Auto "$props")" == MediaTek ]]
printf 'ro.board.platform=kalama\n' > "$props"
[[ "$(bash "$resolver" SM-S711U Auto "$props")" == Unverified ]]
[[ "$(FIRMWARE_CHIPSET_CATALOG="$ROOT/does-not-exist" bash "$resolver" SM-S911B)" == Unverified ]]
echo 'PASS: firmware chipset resolution is exact-model, evidence-based, and fail-closed.'
