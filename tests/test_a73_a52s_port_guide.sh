#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUIDE="$ROOT/docs/ports/A73-OneUI8-to-A52s.md"
PROFILE="$ROOT/target/A52s/ports/a73-oneui8-port.conf"
[[ -s "$GUIDE" && -s "$PROFILE" ]] || { echo "Missing A73 -> A52s port guide/profile." >&2; exit 1; }

for required in   "SM-A736B" "a73xq" "SM-A528B" "a52sxq"   "build.prop" "floating_feature.xml" "SELinux"   "VINTF" "VNDK" "bootloop" "OUTPUT_FLASHABLE=false"; do
  grep -Fq "$required" "$GUIDE" || { echo "Guide is missing required topic: $required" >&2; exit 1; }
done

grep -q '^DONOR_BOOT_SOURCE=FORBIDDEN$' "$PROFILE"
grep -q '^DONOR_VENDOR_SOURCE=FORBIDDEN$' "$PROFILE"
grep -q '^A52S_KERNEL_PROFILE=UNVERIFIED$' "$PROFILE"
grep -q '^A52S_VENDOR_PROFILE=UNVERIFIED$' "$PROFILE"
grep -q '^OUTPUT_FLASHABLE=false$' "$PROFILE"

echo "PASS: A73 -> A52s guide covers framework, properties, floating features, SELinux, bootloop triage, and safe port gates."
