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

# One UI 8.5 has a declared donor port profile, so it builds only when the
# experimental port is acknowledged, and the log names that profile.
if bash "$GUARD" A52s 8.5 full-installer >"$tmp/out" 2>&1; then
  echo "FAIL: A52s 8.5 passed without acknowledging the experimental port." >&2
  exit 1
fi
bash "$GUARD" A52s 8.5 full-installer true >"$tmp/out" 2>&1
grep -q 'uses the declared port profile s711b-oneui85-a52s' "$tmp/out"

# A newer A52s generation whose only port profile still declares
# UNVERIFIED kernel/vendor evidence must not inherit 6.1.
if bash "$GUARD" A52s 8.0 full-installer true >"$tmp/out" 2>&1; then
  echo "FAIL: A52s 8.0 passed without kernel/vendor evidence." >&2
  exit 1
fi
grep -q 'declares A52S_KERNEL_PROFILE without evidence' "$tmp/out"
grep -q 'a73-oneui8-port.conf' "$tmp/out"

# One UI 9 is a recognized selection but blocked until a real A52s port profile exists.
if bash "$GUARD" A52s 9.0 dsu >"$tmp/out" 2>&1; then
  echo "FAIL: A52s One UI 9 passed without an integration profile." >&2
  exit 1
fi
grep -q 'No verified One UI 9 donor-to-A52s integration' "$tmp/out"

# Missing generation and invalid output mode must fail closed.
if bash "$GUARD" A52s 10.0 dsu >/dev/null 2>&1; then exit 1; fi
if bash "$GUARD" A52s 6.1 random >/dev/null 2>&1; then exit 1; fi

# ---------------------------------------------------------- boot evidence
# The stock generation reports the evidence state instead of implying a boot.
bash "$GUARD" A52s 6.1 full-installer > "$tmp/evidence-report"
grep -q 'Boot evidence: none' "$tmp/evidence-report"

# A cross-generation profile must not be promoted to `supported` without a real
# device boot report, even when compatibility.conf claims support.
cat > "$tmp/compat-promoted.conf" <<'EOF'
A52s|6.1|supported|stock generation
A52s|7.0|supported|cross-generation, promoted in the registry
EOF
if ZINEROM_COMPAT_REGISTRY="$tmp/compat-promoted.conf" ZINEROM_BOOT_EVIDENCE="$tmp/missing-evidence.conf" \
    bash "$GUARD" A52s 7.0 full-installer true > "$tmp/out" 2>&1; then
  echo "FAIL: a promoted cross-generation profile passed without boot evidence." >&2
  exit 1
fi
grep -q 'no boot evidence is recorded' "$tmp/out"

# With a recorded boot report the evidence gate passes and the next real gate
# (kernel/vendor profile evidence) is the one that refuses.
cat > "$tmp/boot-evidence.conf" <<'EOF'
# target|oneui|status|evidence
A52s|7.0|boot-verified|SM-A528B boot report 2026-11-20 with captured logcat
EOF
if ZINEROM_COMPAT_REGISTRY="$tmp/compat-promoted.conf" ZINEROM_BOOT_EVIDENCE="$tmp/boot-evidence.conf" \
    bash "$GUARD" A52s 7.0 full-installer true > "$tmp/out" 2>&1; then
  echo "FAIL: A52s 7.0 passed without kernel/vendor evidence." >&2
  exit 1
fi
grep -q 'no device port profile' "$tmp/out"
if grep -q 'no boot evidence is recorded' "$tmp/out"; then
  echo "FAIL: recorded boot evidence was ignored." >&2
  exit 1
fi

# A malformed evidence row must fail closed instead of being skipped.
printf 'A52s|7.0|boot-verified\n' > "$tmp/malformed-evidence.conf"
if ZINEROM_BOOT_EVIDENCE="$tmp/malformed-evidence.conf" \
    bash "$GUARD" A52s 6.1 full-installer > "$tmp/out" 2>&1; then
  echo "FAIL: a malformed boot-evidence row was accepted." >&2
  exit 1
fi
grep -q 'malformed row' "$tmp/out"

# A typo in status or generation must not be silently ignored: an intended
# `boot-verified` row with a bad spelling would otherwise read as no evidence.
for bad_row in \
    'A52s|7.0|booted|SM-A528B report' \
    'A52s|7|boot-verified|SM-A528B report' \
    'A52s|7.0|boot-verified|'; do
  printf '%s\n' "$bad_row" > "$tmp/bad-evidence.conf"
  if ZINEROM_BOOT_EVIDENCE="$tmp/bad-evidence.conf" \
      bash "$GUARD" A52s 6.1 full-installer > "$tmp/out" 2>&1; then
    echo "FAIL: an invalid boot-evidence row was accepted: $bad_row" >&2
    exit 1
  fi
  grep -q 'malformed row' "$tmp/out"
done

echo "PASS: build profile guard blocks unsafe cross-generation assumptions."
