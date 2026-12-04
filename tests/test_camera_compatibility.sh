#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CAMERA="$ROOT/ZineROM/engine/camera-compatibility.sh"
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

# ------------------------------------------------------- shipped matrix
bash "$CAMERA" --validate >/dev/null

out="$(bash "$CAMERA" A52s)"
grep -qx 'target=A52s' <<< "$out"
grep -qx 'state=integrated' <<< "$out"
grep -qx 'dependencies=none' <<< "$out"
expect_status 0 bash "$CAMERA" --require A52s

# The device registry and the camera matrix must agree for every declared
# target, so one file cannot claim a different camera state than the other.
for target in A52s S22 S23 A73-5G A53-5G A34 A15 A16 A24; do
  declared="$(bash "$PROFILE" --field camera "$target")"
  [ "$declared" != "unverified" ] || {
    echo "FAIL: $target has no declared camera state in its profile." >&2
    exit 1
  }
done
[ "$(bash "$PROFILE" --field camera A52s)" = "integrated" ]
[ "$(bash "$PROFILE" --field camera S23)" = "unsupported" ]

# A cross-SoC configuration path is declared, but still a warning: the HAL and
# ISP are not converted, so this never becomes a hardware compatibility claim.
warn="$(bash "$CAMERA" --oneui 6.1 --require A15 2>&1)"
grep -q 'WARNING: A15' <<< "$warn"
grep -q 'HAL and ISP are NOT converted' <<< "$warn"
grep -qx 'state=config-only' <<< "$warn"

# An undeclared camera path blocks the build (exit 3) and names what is missing.
err="$(bash "$CAMERA" --oneui 6.1 --require S23 2>&1 || true)"
grep -q 'UNSUPPORTED: S23 / One UI 6.1' <<< "$err"
grep -q 'camera-hal,camera-provider' <<< "$err"
expect_status 3 bash "$CAMERA" --oneui 6.1 S23
expect_status 3 bash "$CAMERA" --oneui 6.1 --require S23
expect_status 3 bash "$CAMERA" --oneui 7.0 A52s
expect_status 3 bash "$CAMERA" NotADevice

# An acknowledged experimental port may report instead of blocking, but it is
# still an UNSUPPORTED declaration, never a supported camera path.
report="$(bash "$CAMERA" --report-only --oneui 6.1 S23 2>&1)"
grep -q 'UNSUPPORTED: S23 / One UI 6.1' <<< "$report"
grep -qx 'state=unsupported' <<< "$report"
expect_status 0 bash "$CAMERA" --report-only --oneui 6.1 S23
expect_status 1 bash "$CAMERA" --require --report-only --oneui 6.1 S23
expect_status 3 bash "$CAMERA" --donor SM-A528B --oneui 6.1 A15

# ------------------------------------------------------- broken matrices
registry_a52s="$tmp/registry.conf"
printf 'A52s|A52s5G|SM-A528B|Qualcomm\n' > "$registry_a52s"

write_matrix() {
  printf '%s\n' "$@" > "$tmp/matrix.conf"
}

run_matrix() {
  ZINEROM_CAMERA_MATRIX="$tmp/matrix.conf" bash "$CAMERA" --validate
}

write_matrix 'A52s|6.1|SM-A528B|integrated|none|own stock stack'
run_matrix >/dev/null

write_matrix 'A52s|6.1|SM-A528B|integrated|none'
expect_status 1 run_matrix
write_matrix 'A52s|6.1|SM-A528B|worked|none|own stock stack'
expect_status 1 run_matrix
write_matrix 'A52s|6.2|SM-A528B|integrated|none|own stock stack'
expect_status 1 run_matrix
write_matrix 'A52s|6.1|SM-S911B|integrated|none|own stock stack'
expect_status 1 run_matrix
write_matrix 'A52s|6.1|SM-A528B|unsupported|none|missing stack'
expect_status 1 run_matrix
write_matrix 'A52s|6.1|SM-A528B|config-only|camera-blobs|guessed blob copy'
expect_status 1 run_matrix
write_matrix 'A52s|6.1|SM-S911B|config-only|camera-provider|foreign SoC config port' >/dev/null
ZINEROM_CAMERA_MATRIX="$tmp/matrix.conf" bash "$CAMERA" --validate >/dev/null
write_matrix 'A52s|6.1|SM-A528B|integrated|none|own stock stack' 'A52s|6.1|SM-A528B|integrated|none|own stock stack'
expect_status 1 run_matrix
write_matrix 'NotADevice|6.1|SM-A528B|integrated|none|own stock stack'
expect_status 1 run_matrix
write_matrix 'A52s|6.1|SM-A000B|integrated|none|own stock stack'
expect_status 1 run_matrix

# ------------------------------------- profile.conf must not disagree
mkdir -p "$tmp/devices/A52s"
cat > "$tmp/devices/A52s/config" <<'EOF'
TARGET_MODEL=SM-A528B
TARGET_STOCK_ONEUI=6.1
TARGET_FS_VERIFIED=ext4
INSTALLER_PARTITIONS=system product
EOF
printf 'OTA=full incremental\nCAMERA=unsupported\n' > "$tmp/devices/A52s/profile.conf"
write_matrix 'A52s|6.1|SM-A528B|integrated|none|own stock stack'
expect_status 1 env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$registry_a52s" \
  ZINEROM_CAMERA_MATRIX="$tmp/matrix.conf" bash "$CAMERA" A52s

printf 'OTA=full incremental\nCAMERA=integrated\n' > "$tmp/devices/A52s/profile.conf"
expect_status 0 env DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$registry_a52s" \
  ZINEROM_CAMERA_MATRIX="$tmp/matrix.conf" bash "$CAMERA" --require A52s

# ------------------------------------------------------- workflow wiring
grep -q 'test_camera_compatibility.sh' "$ROOT/.github/workflows/zinerom-validate.yml"
grep -q 'test_camera_compatibility.sh' "$ROOT/.github/workflows/engine-tests.yml"
grep -qF 'camera-compatibility.sh "$CAMERA_ARGS"' "$ROOT/.github/workflows/zinerom-build.yml"
grep -qF 'CAMERA_ARGS="--report-only"' "$ROOT/.github/workflows/zinerom-build.yml"

echo "PASS: camera compatibility is declared per device/generation and blocks undeclared paths."
