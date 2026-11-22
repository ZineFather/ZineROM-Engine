#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXTRACT="$ROOT/ZineROM/engine/extract_img.sh"
BUILD="$ROOT/.github/workflows/zinerom-build.yml"
WARM="$ROOT/.github/workflows/warm-firmware-cache.yml"
PREFLIGHT="$ROOT/.github/workflows/a52s-dual-firmware-preflight.yml"

for file in "$EXTRACT" "$BUILD" "$WARM" "$PREFLIGHT"; do
  [[ -s "$file" ]] || { echo "FAIL: missing required loop/base workflow file: $file" >&2; exit 1; }
done

bash -n "$EXTRACT"
grep -Fq 'sudo -n "$@"' "$EXTRACT"
grep -Fq 'losetup --find --show --read-only "$IMG_NAME"' "$EXTRACT"
grep -Fq 'mount -t f2fs -o ro "$LOOP_DEVICE" "$SRC_MOUNT"' "$EXTRACT"
grep -Fq 'trap cleanup_mount EXIT' "$EXTRACT"
grep -Fq 'mknod -m 0660 /dev/loop-control c 10 237' "$BUILD"
grep -Fq 'losetup --find --show "$LOOP_TEST"' "$BUILD"

for version in \
  'A736BXXU7EXDC/A736BOJM7EXDC/A736BXXU7EXDC' \
  'A736BXXSCGZH1/A736BOJMCGZH1/A736BXXSCGZH1'; do
  grep -Fq "$version" "$BUILD" || { echo "FAIL: build does not pin $version" >&2; exit 1; }
  grep -Fq "$version" "$WARM" || { echo "FAIL: cache manager does not pin $version" >&2; exit 1; }
  grep -Fq "$version" "$PREFLIGHT" || { echo "FAIL: preflight does not pin $version" >&2; exit 1; }
done

grep -Eq 'options:.*"6\.1".*"8\.0"' "$PREFLIGHT" || {
  grep -Fq -- '- "6.1"' "$PREFLIGHT" && grep -Fq -- '- "8.0"' "$PREFLIGHT"
} || { echo "FAIL: preflight does not offer both One UI 6.1 and 8.0 choices" >&2; exit 1; }
echo "PASS: F2FS loop mounting uses privileged loop allocation with cleanup; A73 One UI 6.1/8.0 firmware pins match across build, cache and preflight."
