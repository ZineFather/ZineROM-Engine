#!/usr/bin/env bash
set -euo pipefail
repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
checker="$repo_root/ZineROM/engine/verify_now_brief.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# Older generation must be rejected even with matching app evidence.
mkdir -p "$tmp/old/system/system/priv-app/PersonalDataIntelligence"
if "$checker" "$tmp/old" 6.1 SM-A528B >"$tmp/old.out" 2>&1; then fail "generation 6.1 was accepted"; fi
grep -qi 'requires One UI generation 7.0' "$tmp/old.out" || fail "wrong rejection for generation 6.1"

# One UI 7 without either known PDI package path must fail closed.
mkdir -p "$tmp/no-pdi/product/app/SomeUnrelatedApp"
if "$checker" "$tmp/no-pdi" 7.0 SM-A528B >"$tmp/no-pdi.out" 2>&1; then fail "firmware without PDI evidence was accepted"; fi
grep -qi 'no APK/directory path' "$tmp/no-pdi.out" || fail "wrong rejection for missing PDI"

# SmartSuggestions itself is sufficient evidence; AOD is informational only.
mkdir -p "$tmp/with-smart-suggestions/system/system/priv-app/SmartSuggestions"
"$checker" "$tmp/with-smart-suggestions" 'One UI 7.0' SM-A536B >"$tmp/pass.out"
grep -qi 'PASS: Now Brief-related firmware path evidence found' "$tmp/pass.out" || fail "successful check not reported"
grep -qi 'AlwaysOnDisplay presence is informational only' "$tmp/pass.out" || fail "AOD note missing"
grep -qi 'not a guarantee' "$tmp/pass.out" || fail "presence limitation missing"

# A52s must produce a caution rather than an unsupported compatibility claim.
"$checker" "$tmp/with-smart-suggestions" 7.0 SM-A528B >"$tmp/a52s.out"
grep -qi 'WARNING: Now Brief support for SM-A528B is unproven' "$tmp/a52s.out" || fail "A52s warning missing"
grep -qi 'official supported-device list' "$tmp/a52s.out" || fail "official-list caveat missing"

# PersonalDataIntelligence is also accepted when it is the extracted folder name.
mkdir -p "$tmp/with-pdi/system_ext/priv-app/PersonalDataIntelligence"
"$checker" "$tmp/with-pdi" 8.0 SM-A536B >"$tmp/pdi.out"
grep -qi 'PASS: Now Brief-related firmware path evidence found' "$tmp/pdi.out" || fail "PersonalDataIntelligence path not accepted"

# When GitHub Actions provides a job-summary file the verdict must still reach
# stdout (this exact case failed only in CI, where GITHUB_STEP_SUMMARY is set).
GITHUB_STEP_SUMMARY="$tmp/summary.md" "$checker" "$tmp/with-smart-suggestions" 7.0 SM-A536B >"$tmp/summary-run.out"
grep -qi 'PASS: Now Brief-related firmware path evidence found' "$tmp/summary-run.out" || fail "stdout verdict missing when GITHUB_STEP_SUMMARY is set"
grep -qi 'Optional Now Brief firmware check' "$tmp/summary.md" || fail "job summary block missing when GITHUB_STEP_SUMMARY is set"

echo "PASS: Now Brief gate tests"
