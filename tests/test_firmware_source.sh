#!/usr/bin/env bash
set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zinerom-firmware-source-test.XXXXXX")"
trap 'rm -rf -- "$TEST_DIR"' EXIT

# Load only the acquisition function so tests do not alter permissions on bundled build tools.
sed -n '/^DOWNLOAD_FIRMWARE() {/,/^}/p' "$REPO_ROOT/ZineROM/engine/ZineROM.sh" > "$TEST_DIR/download-function.sh"
# shellcheck disable=SC1090
source "$TEST_DIR/download-function.sh"

mkdir -p "$TEST_DIR/bin"
export PATH="$TEST_DIR/bin:$PATH"
export GITHUB_ENV="$TEST_DIR/github-env"
printf 'fixture direct firmware archive\n' > "$TEST_DIR/source.zip"

cat > "$TEST_DIR/bin/curl" <<'MOCK_CURL'
#!/usr/bin/env bash
set -Eeuo pipefail
printf '%s\n' called >> "$MOCK_CURL_CALLS"
output=''
url=''
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output) output="$2"; shift 2 ;;
    --fail|--location|--silent|--show-error) shift ;;
    --retry|--connect-timeout) shift 2 ;;
    *) url="$1"; shift ;;
  esac
done
[[ "$url" == https://samfw.example.invalid/firmware.zip\?token=* ]]
[[ -n "$output" ]]
cp "$MOCK_DOWNLOAD_FIXTURE" "$output"
MOCK_CURL
chmod +x "$TEST_DIR/bin/curl"
export MOCK_DOWNLOAD_FIXTURE="$TEST_DIR/source.zip"
export MOCK_CURL_CALLS="$TEST_DIR/curl-calls.log"
export ZINEROM_FIRMWARE_CACHE_DIR="$TEST_DIR/cache"

samloader="$TEST_DIR/bin/samloader"
export SAMLOADER_CALL_LOG="$TEST_DIR/samloader.log"
cat > "$samloader" <<'MOCK_SAMLOADER'
#!/usr/bin/env bash
set -Eeuo pipefail
printf '%s\n' "$*" >> "$SAMLOADER_CALL_LOG"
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
MOCK_SAMLOADER
chmod +x "$samloader"

if DOWNLOAD_FIRMWARE SM-S711B '' "$TEST_DIR/invalid" '' 'SamFW Direct Link' 'ftp://example.invalid/firmware.zip' > "$TEST_DIR/invalid.log" 2>&1; then
  echo 'Non-HTTPS firmware input unexpectedly succeeded.' >&2
  exit 1
fi
grep -q 'direct HTTPS firmware-file URL' "$TEST_DIR/invalid.log"

url='https://samfw.example.invalid/firmware.zip?token=private-signed-token'
DOWNLOAD_FIRMWARE SM-S911B '' "$TEST_DIR/direct" '' 'SamFW Direct Link' "$url" > "$TEST_DIR/direct.log"
direct_file="$TEST_DIR/direct/SM-S911B/firmware.zip"
test -s "$direct_file"
cmp -s "$TEST_DIR/source.zip" "$direct_file"
! grep -q 'private-signed-token' "$TEST_DIR/direct.log"
test -s "$ZINEROM_FIRMWARE_CACHE_DIR/SM-S911B/$(printf '%s' "SM-S911B||direct|https://samfw.example.invalid/firmware.zip" | sha256sum | awk '{print $1}')/firmware.zip"
before_direct_calls="$(wc -l < "$MOCK_CURL_CALLS")"
DOWNLOAD_FIRMWARE SM-S911B '' "$TEST_DIR/direct-cache-hit" '' 'SamFW Direct Link' "$url" > "$TEST_DIR/direct-cache-hit.log"
after_direct_calls="$(wc -l < "$MOCK_CURL_CALLS")"
[[ "$before_direct_calls" == "$after_direct_calls" ]]
cmp -s "$TEST_DIR/source.zip" "$TEST_DIR/direct-cache-hit/SM-S911B/firmware.zip"
! grep -q '^download ' "$SAMLOADER_CALL_LOG" 2>/dev/null || { echo 'Samloader unexpectedly handled the direct URL.' >&2; exit 1; }

DOWNLOAD_FIRMWARE SM-S711B EUX "$TEST_DIR/samloader" '' 'Samloader' '' > "$TEST_DIR/samloader.log.out"
samloader_file="$TEST_DIR/samloader/SM-S711B/S711BXXSJGZI6_S711BOXMJGZI6_S711BXXSJGZI6_S711BXXSJGZI6.zip"
test -s "$samloader_file"
grep -q 'MODEL: SM-S711B | CSC: EUX' "$TEST_DIR/samloader.log.out"
grep -q '^download ' "$SAMLOADER_CALL_LOG"
DOWNLOAD_FIRMWARE SM-S711B EUX "$TEST_DIR/samloader-cache-hit" 'S711BXXSJGZI6/S711BOXMJGZI6/S711BXXSJGZI6/S711BXXSJGZI6' 'Samloader' '' > "$TEST_DIR/samloader-cache-hit.log"
test -s "$TEST_DIR/samloader-cache-hit/SM-S711B/S711BXXSJGZI6_S711BOXMJGZI6_S711BXXSJGZI6_S711BXXSJGZI6.zip"
[[ "$(grep -c '^download ' "$SAMLOADER_CALL_LOG")" -eq 1 ]]
grep -q 'Firmware cache hit' "$TEST_DIR/samloader-cache-hit.log"

printf 'PASS: direct and Samloader firmware archives are reused from a URL/version/CSC-keyed cache without logging signed tokens.\n'
