#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOLVER="$ROOT/ZineROM/engine/resolve-samloader-version.sh"
expected='S911BXXS6CXHA/S911BOXM6CXH7/S911BXXU6CXH7'
actual="$(bash "$RESOLVER" SM-S911B EGY 6.1)"
[[ "$actual" == "$expected" ]]
if bash "$RESOLVER" SM-S911B EGY 8.0 > /dev/null 2>"${TMPDIR:-/tmp}/resolver-unmapped.$$.log"; then
  echo 'Unmapped tuple unexpectedly resolved.' >&2; exit 1
fi
grep -q 'no verified Samloader pin' "${TMPDIR:-/tmp}/resolver-unmapped.$$.log"
rm -f "${TMPDIR:-/tmp}/resolver-unmapped.$$.log"
[[ "$(bash "$RESOLVER" SM-S911B EGY 7.0 'S911BXXU7/S911BOXM7/S911BXXU7')" == 'S911BXXU7/S911BOXM7/S911BXXU7' ]]
# samloader-rs emits PDA/CSC/CP/AP; the fourth component must be accepted and
# must still belong to the requested model.
[[ "$(bash "$RESOLVER" SM-S911B EGY 7.0 'S911BXXU7/S911BOXM7/S911BXXU7/S911BXXU7')" == 'S911BXXU7/S911BOXM7/S911BXXU7/S911BXXU7' ]]
for bad in 'latest' 'S911BXXU7/S911BOXM7' 'S911BXXU7/S911BOXM7/S911BXXU7/extra' 'S911BXXU7/S911BOXM7/S911BXXU7/S916BXXU7' 'S911BXXU7/S911BOXM7/S916BXXU7'; do
  if bash "$RESOLVER" SM-S911B EGY 7.0 "$bad" >/dev/null 2>&1; then
    echo "Invalid explicit tuple accepted: $bad" >&2; exit 1
  fi
done
if bash "$RESOLVER" invalid EGY 6.1 >/dev/null 2>&1; then
  echo 'Invalid model unexpectedly accepted.' >&2; exit 1
fi
echo 'PASS: exact model/CSC/One UI pin, explicit 3- or 4-part tuple validation, and fail-closed unmapped behavior.'
