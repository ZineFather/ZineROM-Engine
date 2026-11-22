#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$ROOT/ZineROM/engine/validate-build-profile.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Supported A52s stock generation must pass.
bash "$GUARD" A52s 6.1 full-installer >/dev/null

# A52s only has two configured installer partitions, so three-image mode must fail early.
if bash "$GUARD" A52s 6.1 recovery-images >"$tmp/out" 2>&1; then
  echo "FAIL: A52s passed the three-image mode without three configured partitions." >&2
  exit 1
fi
grep -q 'requires exactly three configured partitions' "$tmp/out"

# A15, A16 and A24 have the configured system/product/system_ext layout.
# Their donor-generation compatibility remains explicitly unverified.
for target in A15 A16 A24; do
  bash "$GUARD" "$target" 6.1 recovery-images >/dev/null
done

# Newer A52s generations must not silently inherit 6.1 kernel/vendor.
if bash "$GUARD" A52s 8.5 full-installer true >"$tmp/out" 2>&1; then
  echo "FAIL: A52s 8.5 passed without explicit kernel/vendor profiles." >&2
  exit 1
fi
grep -q 'A52S_KERNEL_PROFILE' "$tmp/out"

# One UI 9 is a recognized selection but blocked until a real A52s port profile exists.
if bash "$GUARD" A52s 9.0 dsu >"$tmp/out" 2>&1; then
  echo "FAIL: A52s One UI 9 passed without an integration profile." >&2
  exit 1
fi
grep -q 'No verified One UI 9 donor-to-A52s integration' "$tmp/out"

# Missing generation and invalid output mode must fail closed.
if bash "$GUARD" A52s 10.0 dsu >/dev/null 2>&1; then exit 1; fi
if bash "$GUARD" A52s 6.1 random >/dev/null 2>&1; then exit 1; fi

echo "PASS: build profile guard blocks unsafe cross-generation assumptions."
