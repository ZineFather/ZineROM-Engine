#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$ROOT/ZineROM/engine/vendor-inclusion.sh"
PROFILE="$ROOT/ZineROM/engine/device-profile.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

status_of() {
  local status=0
  "$@" >/dev/null 2>&1 || status=$?
  printf '%s' "$status"
}

expect_status() {
  local want="$1" got
  shift
  got="$(status_of "$@")"
  [ "$got" = "$want" ] || {
    echo "FAIL: expected exit $want, got $got: $*" >&2
    exit 1
  }
}

# ------------------------------------------------- shipped declarations
bash "$GATE" --validate >/dev/null
[ "$(bash "$PROFILE" --field vendor A52s)" = "include" ]
[ "$(bash "$PROFILE" --field vendor S23)" = "none" ]
[ "$(bash "$PROFILE" --field vendor A15)" = "none" ]

# The A52s declares VENDOR=include, but without the extracted firmware the
# vendor identity cannot be verified: UNSUPPORTED, never an assumption.
err="$(bash "$GATE" A52s 2>&1 || true)"
grep -q 'vendor inclusion cannot be verified without the extracted firmware' <<< "$err"
expect_status 3 bash "$GATE" --require A52s

# A generation with no native vendor source in the registry is refused and
# names the recorded reason instead of packaging a donor vendor stack.
err="$(bash "$GATE" --oneui 7.0 --firmware "$tmp/absent-firmware" A52s 2>&1 || true)"
grep -q 'UNSUPPORTED: A52s / One UI 7.0' <<< "$err"
grep -q 'no native vendor source' <<< "$err"
expect_status 3 bash "$GATE" --oneui 7.0 --firmware "$tmp/absent-firmware" A52s

# ------------------------------------------------------------- fixtures
mkdir -p "$tmp/devices/A52s" "$tmp/devices/S23"
cat > "$tmp/registry.conf" <<'EOF'
A52s|A52s5G|SM-A528B|Qualcomm
S23|SM-S911B|SM-S911B|Qualcomm
EOF
cat > "$tmp/devices/A52s/config" <<'EOF'
TARGET_MODEL=SM-A528B
TARGET_STOCK_ONEUI=6.1
TARGET_FS_VERIFIED=ext4
INSTALLER_PARTITIONS=system product
EOF
printf 'OTA=full incremental\nCAMERA=integrated\nVENDOR=include\n' > "$tmp/devices/A52s/profile.conf"
cat > "$tmp/devices/S23/config" <<'EOF'
TARGET_MODEL=SM-S911B
TARGET_STOCK_ONEUI=6.1
TARGET_FS_VERIFIED=ext4
INSTALLER_PARTITIONS=system product vendor
EOF
printf 'OTA=none\nCAMERA=unsupported\nVENDOR=none\n' > "$tmp/devices/S23/profile.conf"
cat > "$tmp/generations.conf" <<'EOF'
A52s|6.1|vendor|native|A52s stock vendor for One UI 6.1.
A52s|7.0|vendor|native|A52s One UI 7.0 vendor, fixture only.
EOF

run_gate() {
  DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
    ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" bash "$GATE" "$@"
}

run_gate --validate >/dev/null

make_firmware() {
  local dir="$1" model="$2" oneui="$3" device="${4:-a52sxq}"

  rm -rf "$dir"
  mkdir -p "$dir/vendor/etc/vintf" "$dir/vendor/etc/selinux" "$dir/odm" "$dir/vendor_dlkm"
  printf 'ro.product.vendor.model=%s\nro.product.vendor.device=%s\nro.build.version.oneui=%s\n' \
    "$model" "$device" "$oneui" > "$dir/vendor/build.prop"
  printf '<manifest version="1.0" type="device"/>\n' > "$dir/vendor/etc/vintf/manifest.xml"
  printf '(vendor_sepolicy)\n' > "$dir/vendor/etc/selinux/vendor_sepolicy.cil"
}

expect_vendor_failure() {
  local message="$1"
  shift
  local out

  out="$("$@" 2>&1 || true)"
  grep -q "$message" <<< "$out" || {
    echo "FAIL: expected '$message' from: $*" >&2
    printf '%s\n' "$out" >&2
    exit 1
  }
  expect_status 3 "$@"
}

# ---------------------------------------------------- verified inclusion
make_firmware "$tmp/fw" SM-A528B 70000
out="$(run_gate --oneui 7.0 --firmware "$tmp/fw" A52s)"
grep -qx 'target=A52s' <<< "$out"
grep -qx 'state=include' <<< "$out"
grep -qx 'vendor_state=native' <<< "$out"
grep -qx 'oneui=7.0' <<< "$out"
grep -q '^partitions=.*vendor' <<< "$out"
grep -q 'vendor_dlkm' <<< "$out"
grep -q 'Boot, recovery, flashing and working hardware are NOT verified' <<< "$out"
expect_status 0 run_gate --oneui 7.0 --firmware "$tmp/fw" --require A52s

# The engine keep-list is only printed when inclusion is declared.
[ "$(run_gate --partitions A52s)" = "vendor odm vendor_dlkm odm_dlkm system_dlkm optics" ]
[ -z "$(DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" STOCK_DEVICE=S23 \
  bash "$GATE" --partitions A52s)" ]
[ -z "$(run_gate --partitions S23)" ]

# ------------------------------------------------------- refused vendors
make_firmware "$tmp/fw" SM-S911B 70000 dm3q
expect_vendor_failure 'foreign vendor partition' \
  env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" \
  bash "$GATE" --oneui 7.0 --firmware "$tmp/fw" A52s

make_firmware "$tmp/fw" SM-A528B 60100
expect_vendor_failure 'not 70000' \
  env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" \
  bash "$GATE" --oneui 7.0 --firmware "$tmp/fw" A52s

make_firmware "$tmp/fw" SM-A528B 70000
rm -f "$tmp/fw/vendor/build.prop"
expect_vendor_failure 'no build.prop' \
  env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" \
  bash "$GATE" --oneui 7.0 --firmware "$tmp/fw" A52s

make_firmware "$tmp/fw" SM-A528B 70000
rm -f "$tmp/fw/vendor/etc/vintf/manifest.xml"
expect_vendor_failure 'no VINTF manifest' \
  env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" \
  bash "$GATE" --oneui 7.0 --firmware "$tmp/fw" A52s

make_firmware "$tmp/fw" SM-A528B 70000
rm -f "$tmp/fw/vendor/etc/selinux/vendor_sepolicy.cil"
expect_vendor_failure 'no SELinux policy' \
  env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" \
  bash "$GATE" --oneui 7.0 --firmware "$tmp/fw" A52s

make_firmware "$tmp/fw" SM-A528B 70000
rm -rf "$tmp/fw/vendor"
expect_vendor_failure 'has no vendor partition' \
  env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations.conf" \
  bash "$GATE" --oneui 7.0 --firmware "$tmp/fw" A52s

# An unregistered target declares nothing, so the default output is unchanged.
out="$(run_gate NotADevice)"
grep -qx 'state=undeclared' <<< "$out"
[ -z "$(run_gate --partitions NotADevice)" ]

# ------------------------------------------------------- VENDOR=none path
out="$(run_gate S23)"
grep -qx 'state=none' <<< "$out"
grep -qx 'partitions=' <<< "$out"
expect_status 0 run_gate --require S23
expect_status 0 run_gate --report-only --oneui 7.0 S23

# An acknowledged experimental port may report an unverified inclusion
# instead of blocking, and it is still UNSUPPORTED.
report="$(run_gate --report-only --oneui 7.0 A52s 2>&1 || true)"
grep -q 'vendor inclusion cannot be verified without the extracted firmware' <<< "$report"
expect_status 0 run_gate --report-only --oneui 7.0 A52s

# ------------------------------------------------ broken declarations
write_profile() {
  printf '%s\n' "$@" > "$tmp/devices/A52s/profile.conf"
}

write_profile 'VENDOR=maybe'
expect_status 1 run_gate --validate
write_profile 'OTA=full incremental'
expect_status 1 run_gate --validate
write_profile 'VENDOR=include'

# include without a native vendor row for the target's stock generation
grep -v '^A52s|6.1|vendor|' "$tmp/generations.conf" > "$tmp/generations-missing.conf"
expect_status 1 env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations-missing.conf" bash "$GATE" --validate

sed 's/^A52s|6.1|vendor|native|/A52s|6.1|vendor|declared|/' "$tmp/generations.conf" > "$tmp/generations-declared.conf"
expect_status 1 env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations-declared.conf" bash "$GATE" --validate

# An unknown vendor state in the generation registry fails closed.
sed 's/^A52s|7.0|vendor|native|/A52s|7.0|vendor|probably|/' "$tmp/generations.conf" > "$tmp/generations-bad.conf"
expect_status 1 env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
  ZINEROM_GENERATION_PROFILES="$tmp/generations-bad.conf" bash "$GATE" --validate

# An include declaration without a declared stock generation fails closed.
grep -v '^TARGET_STOCK_ONEUI=' "$tmp/devices/A52s/config" > "$tmp/A52s-config"
mv "$tmp/A52s-config" "$tmp/devices/A52s/config"
expect_status 1 run_gate --validate

# --------------------------------------------------------- workflow wiring
grep -q 'test_vendor_inclusion.sh' "$ROOT/.github/workflows/zinerom-validate.yml"
grep -q 'test_vendor_inclusion.sh' "$ROOT/.github/workflows/engine-tests.yml"
grep -qF 'vendor-inclusion.sh "$VENDOR_ARGS"' "$ROOT/.github/workflows/zinerom-build.yml"
grep -qF 'VENDOR_ARGS="--report-only"' "$ROOT/.github/workflows/zinerom-build.yml"
grep -qF -- '--partitions "$TARGET_DEVICE"' "$ROOT/ZineROM/engine/ZineROM.sh"
grep -qF 'vendor-inclusion.sh' "$ROOT/build/run.sh"

echo "PASS: vendor partition inclusion is declared per device, verified against the extracted firmware, and refused for foreign stacks."
