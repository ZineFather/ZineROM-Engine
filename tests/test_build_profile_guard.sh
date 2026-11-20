#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$ROOT/ZineROM/engine/validate-build-profile.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Supported A52s stock generation must pass.
bash "$GUARD" A52s 6.1 recovery-images >/dev/null

# Newer A52s generations must not silently inherit 6.1 kernel/vendor.
if bash "$GUARD" A52s 8.5 full-installer true >"$tmp/out" 2>&1; then
  echo "FAIL: A52s 8.5 passed without explicit kernel/vendor profiles." >&2
  exit 1
fi
grep -q 'A52S_KERNEL_PROFILE' "$tmp/out"

# Missing generation and invalid output mode must fail closed.
if bash "$GUARD" A52s 9.0 dsu >/dev/null 2>&1; then exit 1; fi
if bash "$GUARD" A52s 6.1 random >/dev/null 2>&1; then exit 1; fi

echo "PASS: build profile guard blocks unsafe cross-generation assumptions."
