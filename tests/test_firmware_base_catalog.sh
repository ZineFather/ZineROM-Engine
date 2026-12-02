#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CATALOG="$ROOT/ZineROM/configs/firmware-bases.conf"
WARM="$ROOT/.github/workflows/warm-firmware-cache.yml"
BUILD="$ROOT/.github/workflows/zinerom-build.yml"
PREFLIGHT="$ROOT/.github/workflows/a52s-dual-firmware-preflight.yml"

for file in "$CATALOG" "$WARM" "$BUILD" "$PREFLIGHT"; do
  [[ -s "$file" ]] || { echo "FAIL: missing firmware cache component: $file" >&2; exit 1; }
done

declare -A seen=()
count=0
while IFS='|' read -r model display family notes; do
  [[ -z "${model:-}" || "$model" == \#* ]] && continue
  [[ "$model" =~ ^SM-[A-Za-z0-9]+$ ]] || { echo "FAIL: invalid catalog model: $model" >&2; exit 1; }
  [[ -n "${display:-}" && -n "${family:-}" ]] || { echo "FAIL: incomplete catalog entry: $model" >&2; exit 1; }
  [[ -z "${seen[$model]:-}" ]] || { echo "FAIL: duplicate catalog model: $model" >&2; exit 1; }
  seen[$model]=1
  grep -Fq -- "- $model" "$WARM" || { echo "FAIL: $model is missing from the cache workflow picker." >&2; exit 1; }
  count=$((count + 1))
done < "$CATALOG"

[[ "$count" -ge 10 ]] || { echo "FAIL: expected the current 10-model firmware catalog; found $count." >&2; exit 1; }
grep -Fq -- "- Custom model" "$WARM"
grep -Fq -- "- SamFW Direct Link" "$WARM"
grep -Fq 'actions/cache/restore@v4' "$WARM"
grep -Fq 'actions/cache/save@v4' "$WARM"
grep -Fq 'slimhub_actions' "$WARM" || { echo "FAIL: cache workflow does not free runner disk before the large firmware download." >&2; exit 1; }
grep -Fq 'firmware-identity.txt' "$WARM" || { echo "FAIL: cache workflow does not record the resolved firmware identity." >&2; exit 1; }
grep -Fq 'zinerom-fw-v1-' "$BUILD"
grep -Fq 'actions/cache/restore@v4' "$PREFLIGHT"
grep -Fq 'actions/cache/save@v4' "$PREFLIGHT"
grep -Fq 'SM-A736B' "$PREFLIGHT"
grep -Fq 'SM-A528B' "$PREFLIGHT"

echo "PASS: firmware base catalog, custom model/direct-link cache manager, build cache and dual-firmware cache integration."
