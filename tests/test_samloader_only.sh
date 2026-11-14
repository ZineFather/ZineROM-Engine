#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-samloader-test.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT

# Load only the acquisition function so tests do not alter permissions on bundled build tools.
sed -n '/^DOWNLOAD_FIRMWARE() {/,/^}/p' "$REPO_ROOT/scripts/QuantumRom.sh" > "$TEST_DIR/download-function.sh"
source "$TEST_DIR/download-function.sh"

samloader="$TEST_DIR/samloader"
export GITHUB_ENV="$TEST_DIR/github-env"
cat > "$samloader" <<'MOCK'
#!/usr/bin/env bash
set -Eeuo pipefail
if [[ "$1" == check-update ]]; then
  printf '%s\n' 'S711BXXSJGZI6/S711BOXMJGZI6/S711BXXSJGZI6/S711BXXSJGZI6'
  exit 0
fi
if [[ "$1" == download ]]; then
  output=''
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == --out-file ]]; then
      output="$2"
      shift 2
    else
      shift
    fi
  done
  [[ -n "$output" ]]
  printf '%s\n' 'fake Samloader archive' > "$output"
  exit 0
fi
exit 2
MOCK
chmod +x "$samloader"

if DOWNLOAD_FIRMWARE SM-S711B 'https://example.invalid/firmware.zip' "$TEST_DIR/url" > "$TEST_DIR/url.log" 2>&1; then
  echo 'URL firmware input unexpectedly succeeded.' >&2
  exit 1
fi
grep -q 'URL-based firmware downloads are disabled' "$TEST_DIR/url.log"

DOWNLOAD_FIRMWARE SM-S711B EUX "$TEST_DIR/valid" > "$TEST_DIR/valid.log"
expected="$TEST_DIR/valid/SM-S711B/S711BXXSJGZI6_S711BOXMJGZI6_S711BXXSJGZI6_S711BXXSJGZI6.zip"
test -s "$expected"
grep -q 'MODEL: SM-S711B | CSC: EUX' "$TEST_DIR/valid.log"

if grep -Eq 'GoFileDownloader|WGET_DOWNLOAD|Treating CSC as download URL' "$REPO_ROOT/scripts/QuantumRom.sh"; then
  echo 'A non-Samloader firmware acquisition path remains in QuantumRom.sh.' >&2
  exit 1
fi

echo 'PASS: URLs are rejected and valid model/CSC firmware acquisition uses Samloader only.'
