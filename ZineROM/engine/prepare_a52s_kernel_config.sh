#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
EXPECTED_SOURCE_COMMIT='176ef0d6a6e865bc40e9ae656828c8e557b8d141'
EXPECTED_LOCALVERSION='-a52s-Kernel-optimized-@ZineFather'

usage() {
  echo "Usage: $0 <pinned-kernel-source-dir> <output-dir>" >&2
  exit 2
}
[[ $# -eq 2 ]] || usage

KERNEL_SRC="$(realpath -e "$1")"
mkdir -p "$2"
OUT_DIR="$(realpath -e "$2")"

[[ -f "$KERNEL_SRC/Makefile" && -x "$KERNEL_SRC/scripts/kconfig/merge_config.sh" ]] || {
  echo "ERROR: kernel source is incomplete or lacks scripts/kconfig/merge_config.sh." >&2
  exit 1
}
[[ -f "$KERNEL_SRC/arch/arm64/configs/rio_defconfig" ]] || {
  echo "ERROR: pinned source lacks the expected rio_defconfig." >&2
  exit 1
}
[[ -f "$KERNEL_SRC/arch/arm64/configs/a52sxq.config" ]] || {
  echo "ERROR: pinned source lacks the A52s SM7325 config fragment." >&2
  exit 1
}
BRANDING_FRAGMENT="$ROOT/target/A52s/kernel/a52s-kernel-branding.config"
[[ -f "$BRANDING_FRAGMENT" ]] || {
  echo "ERROR: A52s kernel branding fragment is missing: $BRANDING_FRAGMENT" >&2
  exit 1
}

ACTUAL_SOURCE_COMMIT="$(git -C "$KERNEL_SRC" rev-parse HEAD)"
[[ "$ACTUAL_SOURCE_COMMIT" == "$EXPECTED_SOURCE_COMMIT" ]] || {
  echo "ERROR: expected pinned A52s kernel source commit $EXPECTED_SOURCE_COMMIT; found $ACTUAL_SOURCE_COMMIT." >&2
  exit 1
}
case "$OUT_DIR/" in
  "$KERNEL_SRC/"*) echo "ERROR: use an output directory outside the kernel source tree." >&2; exit 1 ;;
esac

for tool in make gcc perl flex bison; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "ERROR: missing host Kconfig tool '$tool'. Install make, gcc, perl, flex and bison." >&2
    exit 1
  }
done

make -C "$KERNEL_SRC" O="$OUT_DIR" ARCH=arm64 rio_defconfig
"$KERNEL_SRC/scripts/kconfig/merge_config.sh" -m -O "$OUT_DIR" \
  "$OUT_DIR/.config" \
  "$KERNEL_SRC/arch/arm64/configs/a52sxq.config" \
  "$BRANDING_FRAGMENT"
make -C "$KERNEL_SRC" O="$OUT_DIR" ARCH=arm64 olddefconfig

grep -Fqx "CONFIG_LOCALVERSION=\"$EXPECTED_LOCALVERSION\"" "$OUT_DIR/.config" || {
  echo "ERROR: Kconfig did not retain the requested A52s LOCALVERSION." >&2
  exit 1
}
grep -Fqx '# CONFIG_LOCALVERSION_AUTO is not set' "$OUT_DIR/.config" || {
  echo "ERROR: automatic Git version suffix must remain disabled." >&2
  exit 1
}
BASE_KERNEL_VERSION="$(make -s -C "$KERNEL_SRC" ARCH=arm64 kernelversion)"
[[ "$BASE_KERNEL_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "ERROR: could not determine a numeric base kernel version: $BASE_KERNEL_VERSION" >&2
  exit 1
}
EXPECTED_RELEASE="${BASE_KERNEL_VERSION}${EXPECTED_LOCALVERSION}"
[[ "$EXPECTED_RELEASE" != *' '* ]] || {
  echo "ERROR: expected kernel release contains spaces: $EXPECTED_RELEASE" >&2
  exit 1
}

echo "Prepared A52s kernel config; expected uname -r after a successful build: $EXPECTED_RELEASE"
echo "The later kernel build must pass LOCALVERSION= so an untagged-source '+' suffix is not appended."
echo "NOTE: config only; this script does not compile Image/boot.img or verify device boot/vendor compatibility."
