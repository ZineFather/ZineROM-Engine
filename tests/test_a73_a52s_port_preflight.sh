#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="$ROOT/target/A52s/ports/a73-oneui8-port.conf"
PREFLIGHT="$ROOT/ZineROM/engine/validate-dual-firmware-port.sh"
WORKFLOW="$ROOT/.github/workflows/a73-a52s-port-preflight.yml"

for file in "$PROFILE" "$PREFLIGHT" "$WORKFLOW"; do
  [[ -s "$file" ]] || { echo "Missing required port file: $file" >&2; exit 1; }
done

grep -q '^DONOR_MODEL=SM-A736B$' "$PROFILE"
grep -q '^TARGET_MODEL=SM-A528B$' "$PROFILE"
grep -q '^OUTPUT_FLASHABLE=false$' "$PROFILE"
grep -q '^A52S_KERNEL_PROFILE=UNVERIFIED$' "$PROFILE"
grep -q '^A52S_VENDOR_PROFILE=UNVERIFIED$' "$PROFILE"
grep -q 'No flashable image or ZIP is produced' "$WORKFLOW"
grep -q 'STOCK_DEVICE=None' "$WORKFLOW"

bash -n "$PREFLIGHT"
echo "PASS: A73 -> A52s port metadata, safety gates, and preflight shell syntax."
