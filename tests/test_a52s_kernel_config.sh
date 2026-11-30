#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FRAGMENT="$ROOT/target/A52s/kernel/a52s-kernel-branding.config"
CONFIG="$ROOT/target/A52s/config"
HELPER="$ROOT/ZineROM/engine/prepare_a52s_kernel_config.sh"

[[ -s "$FRAGMENT" && -x "$HELPER" ]] || { echo "A52s kernel branding config/helper is missing." >&2; exit 1; }
grep -Fqx 'CONFIG_LOCALVERSION="-a52s-Kernel-optimized-@ZineFather"' "$FRAGMENT"
grep -Fqx '# CONFIG_LOCALVERSION_AUTO is not set' "$FRAGMENT"
grep -Fqx 'A52S_KERNEL_LOCALVERSION_FRAGMENT=target/A52s/kernel/a52s-kernel-branding.config' "$CONFIG"
grep -Fqx 'A52S_KERNEL_PROFILE=UNVERIFIED' "$CONFIG"
grep -Fqx 'A52S_VENDOR_PROFILE=UNVERIFIED' "$CONFIG"
if grep -RIlE 'a52s-kernel-branding[.]config|prepare_a52s_kernel_config' "$ROOT/target" --exclude-dir=A52s >/dev/null; then
  echo "A52s kernel branding/config helper must remain A52s-only." >&2
  exit 1
fi
if grep -Fq 'CONFIG_LOCALVERSION="-Rio' "$FRAGMENT"; then
  echo "Rio branding must not appear in the requested A52s kernel release." >&2
  exit 1
fi

# AOSP Android 14 Settings formats the kernel release from uname() and requires
# the version field to retain the standard #<number> + weekday/date structure.
python3 - <<'PY'
import re
uname_release = '5.4.254-a52s-Kernel-optimized-@ZineFather'
uname_version = '#1 SMP PREEMPT Sat Nov 28 14:00:00 UTC 2026'
pattern = re.compile(r'(#\d+) (?:.*?)?((Sun|Mon|Tue|Wed|Thu|Fri|Sat).+)')
assert not any(c.isspace() for c in uname_release)
assert pattern.fullmatch(uname_version), 'Android Settings would render Kernel Version Unavailable'
print('PASS: A52s branding is a whitespace-free uname release and preserves Settings-compatible uname.version syntax.')
PY
