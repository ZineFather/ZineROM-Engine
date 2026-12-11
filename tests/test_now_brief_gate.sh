#!/usr/bin/env bash
set -euo pipefail
repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
checker="$repo_root/ZineROM/engine/verify_now_brief.sh"
preserver="$repo_root/ZineROM/engine/preserve_now_brief.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
make_apk() {
  local dest="$1" work
  work="$(mktemp -d "$tmp/apk.XXXXXX")"
  mkdir -p "$(dirname "$dest")"
  printf '<manifest package="test.nowbrief" />\n' > "$work/AndroidManifest.xml"
  (cd "$work" && zip -q "$dest" AndroidManifest.xml)
  rm -rf "$work"
}

# Older generation must be rejected even with matching app evidence.
make_apk "$tmp/old/system/system/priv-app/PersonalDataIntelligence/PersonalDataIntelligence.apk"
if "$checker" "$tmp/old" 6.1 SM-A528B >"$tmp/old.out" 2>&1; then fail "generation 6.1 was accepted"; fi
grep -qi 'requires One UI generation 7.0' "$tmp/old.out" || fail "wrong rejection for generation 6.1"

# One UI 7 without either known PDI package path must fail closed.
mkdir -p "$tmp/no-pdi/product/app/SomeUnrelatedApp"
if "$checker" "$tmp/no-pdi" 7.0 SM-A528B >"$tmp/no-pdi.out" 2>&1; then fail "firmware without PDI evidence was accepted"; fi
grep -qi 'no non-empty .* APK with AndroidManifest.xml' "$tmp/no-pdi.out" || fail "wrong rejection for missing PDI"

# A directory alone is not evidence; require a real APK with an archive manifest.
mkdir -p "$tmp/directory-only/system/system/priv-app/SmartSuggestions"
if "$checker" "$tmp/directory-only" 7.0 SM-A536B >"$tmp/directory-only.out" 2>&1; then fail "empty SmartSuggestions directory was accepted"; fi
grep -qi 'no non-empty .* APK with AndroidManifest.xml' "$tmp/directory-only.out" || fail "empty directory did not fail on missing APK"

# SmartSuggestions APK evidence is necessary but explicitly not feature proof.
make_apk "$tmp/with-smart-suggestions/system/system/priv-app/SmartSuggestions/SmartSuggestions.apk"
"$checker" "$tmp/with-smart-suggestions" 'One UI 7.0' SM-A536B >"$tmp/pass.out"
grep -qi 'PASS: Now Brief-related APK evidence found' "$tmp/pass.out" || fail "successful check not reported"
grep -qi 'does not enable Now Brief' "$tmp/pass.out" || fail "non-enablement caveat missing"

# A52s must produce a caution rather than an unsupported compatibility claim.
"$checker" "$tmp/with-smart-suggestions" 7.0 SM-A528B >"$tmp/a52s.out"
grep -qi 'WARNING: Now Brief support for SM-A528B is unproven' "$tmp/a52s.out" || fail "A52s warning missing"
grep -qi 'selected-device eligibility guidance' "$tmp/a52s.out" || fail "official eligibility caveat missing"

# PersonalDataIntelligence APKs are also accepted.
make_apk "$tmp/with-pdi/system_ext/priv-app/PersonalDataIntelligence/PersonalDataIntelligence.apk"
"$checker" "$tmp/with-pdi" 8.0 SM-A536B >"$tmp/pdi.out"
grep -qi 'PASS: Now Brief-related APK evidence found' "$tmp/pdi.out" || fail "PersonalDataIntelligence APK not accepted"

# When GitHub Actions provides a job-summary file the verdict must still reach
# stdout (this exact case failed only in CI, where GITHUB_STEP_SUMMARY is set).
GITHUB_STEP_SUMMARY="$tmp/summary.md" "$checker" "$tmp/with-smart-suggestions" 7.0 SM-A536B >"$tmp/summary-run.out"
grep -qi 'PASS: Now Brief-related APK evidence found' "$tmp/summary-run.out" || fail "stdout verdict missing when GITHUB_STEP_SUMMARY is set"
grep -qi 'Optional Now Brief APK evidence check' "$tmp/summary.md" || fail "job summary block missing when GITHUB_STEP_SUMMARY is set"

# Preservation must keep a complete app directory and restore it after debloat.
mkdir -p "$tmp/preserve-app/system/system/priv-app/SmartSuggestions/ignored"
make_apk "$tmp/preserve-app/system/system/priv-app/SmartSuggestions/SmartSuggestions.apk"
"$preserver" save "$tmp/preserve-app" "$tmp/preserve-app-backup" >"$tmp/preserve-app-save.out"
grep -q 'Preserved 1 Now Brief component path' "$tmp/preserve-app-save.out" || fail "app directory was not preserved as one path"
rm -rf "$tmp/preserve-app/system/system/priv-app/SmartSuggestions"
"$preserver" restore "$tmp/preserve-app" "$tmp/preserve-app-backup" >"$tmp/preserve-app-restore.out"
"$preserver" verify "$tmp/preserve-app" "$tmp/preserve-app-backup" 8.5 SM-A165F >"$tmp/preserve-app-verify.out"
grep -q 'Restored 1 Now Brief component path' "$tmp/preserve-app-restore.out" || fail "app directory was not restored"
grep -q 'PASS: Now Brief-related APK evidence found' "$tmp/preserve-app-verify.out" || fail "restored app directory did not verify"

# Extracted super images may place the same app family under system/system_ext.
mkdir -p "$tmp/preserve-nested/system/system_ext/priv-app/PersonalDataIntelligence"
make_apk "$tmp/preserve-nested/system/system_ext/priv-app/PersonalDataIntelligence/PersonalDataIntelligence.apk"
"$preserver" save "$tmp/preserve-nested" "$tmp/preserve-nested-backup" >"$tmp/preserve-nested-save.out"
rm -rf "$tmp/preserve-nested/system/system_ext/priv-app/PersonalDataIntelligence"
"$preserver" restore "$tmp/preserve-nested" "$tmp/preserve-nested-backup" >"$tmp/preserve-nested-restore.out"
"$preserver" verify "$tmp/preserve-nested" "$tmp/preserve-nested-backup" 8.5 SM-A165F >"$tmp/preserve-nested-verify.out"
grep -q 'Restored 1 Now Brief component path' "$tmp/preserve-nested-restore.out" || fail "nested system_ext app was not restored"
grep -q 'PASS: Now Brief-related APK evidence found' "$tmp/preserve-nested-verify.out" || fail "restored nested system_ext app did not verify"

# A donor that ships the APK directly under an app root must also survive.
mkdir -p "$tmp/preserve-direct/system/system/priv-app"
make_apk "$tmp/preserve-direct/system/system/priv-app/PersonalDataIntelligence.apk"
"$preserver" save "$tmp/preserve-direct" "$tmp/preserve-direct-backup" >"$tmp/preserve-direct-save.out"
rm -f "$tmp/preserve-direct/system/system/priv-app/PersonalDataIntelligence.apk"
"$preserver" restore "$tmp/preserve-direct" "$tmp/preserve-direct-backup" >"$tmp/preserve-direct-restore.out"
"$preserver" verify "$tmp/preserve-direct" "$tmp/preserve-direct-backup" 8.5 SM-A165F >"$tmp/preserve-direct-verify.out"
grep -q 'Restored 1 Now Brief component path' "$tmp/preserve-direct-restore.out" || fail "direct APK was not restored"
grep -q 'PASS: Now Brief-related APK evidence found' "$tmp/preserve-direct-verify.out" || fail "restored direct APK did not verify"

# Invalid or empty APK evidence must not be copied and must fail closed.
mkdir -p "$tmp/preserve-invalid/system/system/priv-app"
: > "$tmp/preserve-invalid/system/system/priv-app/SmartSuggestions.apk"
"$preserver" save "$tmp/preserve-invalid" "$tmp/preserve-invalid-backup" >"$tmp/preserve-invalid-save.out"
grep -q 'no Now Brief component directory or APK' "$tmp/preserve-invalid-save.out" || fail "invalid donor APK was preserved"
if "$preserver" verify "$tmp/preserve-invalid" "$tmp/preserve-invalid-backup" 8.5 SM-A165F >"$tmp/preserve-invalid-verify.out" 2>&1; then
  fail "invalid donor APK passed preservation verification"
fi
NOW_BRIEF_ALLOW_MISSING=true "$preserver" verify "$tmp/preserve-invalid" "$tmp/preserve-invalid-backup" 8.5 SM-A165F >"$tmp/preserve-invalid-nonblocking.out" 2>&1
grep -q 'runtime Now Brief is not claimed' "$tmp/preserve-invalid-nonblocking.out" || fail "explicit non-blocking absence warning missing"

echo "PASS: Now Brief gate tests"
