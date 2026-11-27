#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/ZineROM/engine/security-patch-policy.sh"

unset PATCH_FLAG_SECURE PATCH_SECURE_FOLDER PATCH_PRIVATE_SHARE PATCH_SHARED_USER_ID_BYPASS LOWER_APK_SIGNATURE_SCHEME PATCH_KNOX_GUARD PATCH_SELINUX_COMPAT DISABLE_SECURITY_FEATURES ACKNOWLEDGE_SECURITY_RISKS
validate_security_patch_policy >/dev/null
[[ "$PATCH_SECURE_FOLDER" == true ]]

# The requested Secure Folder compatibility patch is enabled by default and
# must not require the global acknowledgment used by unrelated risky patches.
PATCH_SECURE_FOLDER=true ACKNOWLEDGE_SECURITY_RISKS=false validate_security_patch_policy >/dev/null
if PATCH_SECURE_FOLDER=invalid ACKNOWLEDGE_SECURITY_RISKS=false validate_security_patch_policy >/dev/null 2>&1; then
  echo "FAIL: invalid Secure Folder boolean was accepted." >&2
  exit 1
fi

if PATCH_PRIVATE_SHARE=true ACKNOWLEDGE_SECURITY_RISKS=false validate_security_patch_policy >/dev/null 2>&1; then
  echo "FAIL: risky patch passed without explicit acknowledgment." >&2
  exit 1
fi

PATCH_PRIVATE_SHARE=true ACKNOWLEDGE_SECURITY_RISKS=true validate_security_patch_policy >/dev/null
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-security-policy.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT
GITHUB_STEP_SUMMARY="$TEST_DIR/summary.md" PATCH_PRIVATE_SHARE=true ACKNOWLEDGE_SECURITY_RISKS=true \
  validate_security_patch_policy >"$TEST_DIR/output.log" 2>&1
grep -Fq -- '- `PATCH_PRIVATE_SHARE`' "$TEST_DIR/summary.md"
if grep -q 'command not found' "$TEST_DIR/output.log"; then
  echo "FAIL: patch summary attempted command substitution." >&2
  exit 1
fi

if PATCH_SHARED_USER_ID_BYPASS=true ACKNOWLEDGE_SECURITY_RISKS=false validate_security_patch_policy >/dev/null 2>&1; then
  echo "FAIL: shared-user signature bypass passed without acknowledgment." >&2
  exit 1
fi

if PATCH_FLAG_SECURE=maybe ACKNOWLEDGE_SECURITY_RISKS=true validate_security_patch_policy >/dev/null 2>&1; then
  echo "FAIL: invalid boolean value was accepted." >&2
  exit 1
fi

echo "PASS: safe defaults, explicit risk acknowledgment, and strict boolean validation."
