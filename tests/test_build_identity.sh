#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENGINE="$ROOT/ZineROM/engine/ZineROM.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

make_tree() {
  rm -rf "$tmp/firm"
  mkdir -p "$tmp/firm/system/system" "$tmp/firm/product/etc"
  cat > "$tmp/firm/system/system/build.prop" <<'EOF'
ro.build.id=BP2A.250605.031.A3
ro.build.display.id=S711BXXU7EXDC
ro.build.version.incremental=A528BXXSBGYI3
ro.build.fingerprint=samsung/a52sxqxx/a52sxq:14/UP1A.231005.007/A528BXXSBGYI3:user/release-keys
ro.build.version.security_patch=2025-09-01
EOF
  cat > "$tmp/firm/product/etc/build.prop" <<'EOF'
ro.build.display.id=S711BXXU7EXDC
EOF
}

run_identity() {
  local show="$1"
  env -u GITHUB_ENV \
    ROM_NAME=ZineROM ROM_VERSION=4.0 PORTED_DEVICE_MODEL=SM-A528B \
    TARGET_NAME=S23FE SHOW_CUSTOM_BUILD_NUMBER="$show" \
    bash -c 'source "$0"; SET_ROM_BUILD_ID "$1"' "$ENGINE" "$tmp/firm"
}

prop() {
  sed -n "s/^$1=//p" "$2" | head -n 1
}

# ------------------------------------------- branding shown (default)
make_tree
run_identity true >/dev/null

EXPECTED="S711BXXU7EXDC | ZineROM V4.0 | S23FE"
for file in "$tmp/firm/system/system/build.prop" "$tmp/firm/product/etc/build.prop"; do
  [ "$(prop ro.build.display.id "$file")" = "$EXPECTED" ] || {
    echo "FAIL: unexpected display id in $file: $(prop ro.build.display.id "$file")" >&2
    exit 1
  }
done

# Firmware provenance must survive byte for byte.
[ "$(prop ro.build.id "$tmp/firm/system/system/build.prop")" = "BP2A.250605.031.A3" ]
[ "$(prop ro.build.version.incremental "$tmp/firm/system/system/build.prop")" = "A528BXXSBGYI3" ]
[ "$(prop ro.build.version.security_patch "$tmp/firm/system/system/build.prop")" = "2025-09-01" ]
grep -q '^ro.build.fingerprint=samsung/a52sxqxx/a52sxq:14/UP1A.231005.007/A528BXXSBGYI3:user/release-keys$' \
  "$tmp/firm/system/system/build.prop"

# The original identifier and the independent custom version are recorded.
[ "$(prop ro.zinerom.firmware.display.id "$tmp/firm/system/system/build.prop")" = "S711BXXU7EXDC" ]
[ "$(prop ro.zinerom.version "$tmp/firm/system/system/build.prop")" = "ZineROM V4.0" ]

# Re-running must not append the branding twice.
run_identity true >/dev/null
[ "$(prop ro.build.display.id "$tmp/firm/system/system/build.prop")" = "$EXPECTED" ] || {
  echo "FAIL: re-running the build duplicated the branding." >&2
  exit 1
}

# ------------------------------------------- branding hidden
make_tree
run_identity false >/dev/null
for file in "$tmp/firm/system/system/build.prop" "$tmp/firm/product/etc/build.prop"; do
  [ "$(prop ro.build.display.id "$file")" = "S711BXXU7EXDC" ] || {
    echo "FAIL: SHOW_CUSTOM_BUILD_NUMBER=false changed the display id in $file." >&2
    exit 1
  }
done
[ "$(prop ro.zinerom.version "$tmp/firm/system/system/build.prop")" = "ZineROM V4.0" ]
[ "$(prop ro.zinerom.firmware.display.id "$tmp/firm/system/system/build.prop")" = "S711BXXU7EXDC" ]

# ------------------------------------------- invalid inputs fail closed
make_tree
if env -u GITHUB_ENV ROM_NAME=ZineROM ROM_VERSION=4.0 PORTED_DEVICE_MODEL=SM-A528B \
    SHOW_CUSTOM_BUILD_NUMBER=yes bash -c 'source "$0"; SET_ROM_BUILD_ID "$1"' "$ENGINE" "$tmp/firm" >/dev/null 2>&1; then
  echo "FAIL: an invalid SHOW_CUSTOM_BUILD_NUMBER value was accepted." >&2
  exit 1
fi

if env -u GITHUB_ENV ROM_NAME=ZineROM ROM_VERSION='bad version' PORTED_DEVICE_MODEL=SM-A528B \
    SHOW_CUSTOM_BUILD_NUMBER=true bash -c 'source "$0"; SET_ROM_BUILD_ID "$1"' "$ENGINE" "$tmp/firm" >/dev/null 2>&1; then
  echo "FAIL: an invalid ROM_VERSION was accepted." >&2
  exit 1
fi

# ------------------------------------------- workflow wiring
grep -q 'SHOW_CUSTOM_BUILD_NUMBER' "$ROOT/.github/workflows/zinerom-build.yml"
grep -q 'SHOW_CUSTOM_BUILD_NUMBER' "$ROOT/build/release.sh"
grep -q 'ro.zinerom.version' "$ENGINE"

echo "PASS: build identity branding is configurable and provenance is preserved."
