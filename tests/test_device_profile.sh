#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="$ROOT/ZineROM/engine/device-profile.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# ------------------------------------------------- real registry entries
for target in A52s A52s5G SM-A528B; do
  out="$(bash "$PROFILE" "$target")"
  [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" -eq 17 ] || {
    echo "FAIL: $target did not produce 17 profile fields." >&2
    exit 1
  }
  grep -qx 'model=SM-A528B' <<< "$out"
  grep -qx 'codename=A52s' <<< "$out"
  grep -qx 'soc=SM7325' <<< "$out"
  grep -qx 'chipset=Qualcomm' <<< "$out"
  grep -qx 'filesystem=ext4' <<< "$out"
  grep -qx 'partitions=system product' <<< "$out"
  grep -qx 'camera=integrated' <<< "$out"
  grep -qx 'vendor=include' <<< "$out"
  grep -qx 'ota=full incremental' <<< "$out"
done

# --field, --declared and --validate
[ "$(bash "$PROFILE" --field model A52s)" = "SM-A528B" ]
[ "$(bash "$PROFILE" --field camera A52s)" = "integrated" ]
declared_a52s="$(bash "$PROFILE" --declared A52s)"
grep -qx 'model=SM-A528B' <<< "$declared_a52s"
grep -qx 'camera=integrated' <<< "$declared_a52s"
if grep -q 'kernel_abi=' <<< "$declared_a52s"; then
  echo "FAIL: --declared printed an undeclared hardware field." >&2
  exit 1
fi
bash "$PROFILE" --validate A52s >/dev/null

# ------------------------------------------------- unsupported and broken
set +e
bash "$PROFILE" NotADevice >/dev/null 2>&1
status=$?
set -e
[ "$status" -eq 3 ] || { echo "FAIL: an unregistered target did not exit 3 (got $status)." >&2; exit 1; }
set +e
bash "$PROFILE" --field camera NotADevice >/dev/null 2>&1
status=$?
set -e
[ "$status" -eq 3 ] || { echo "FAIL: --field accepted an unregistered target (got $status)." >&2; exit 1; }
if bash "$PROFILE" --field nonsense A52s >/dev/null 2>&1; then
  echo "FAIL: an unknown field was accepted." >&2
  exit 1
fi

# ------------------------------------------------- a target without config
mkdir -p "$tmp/devices/Broken"
printf 'Broken|BrokenP|SM-A000B|Exynos\n' > "$tmp/registry.conf"
if DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
    bash "$PROFILE" Broken >/dev/null 2>&1; then
  echo "FAIL: a target without a config was accepted." >&2
  exit 1
fi

# A config that disagrees with the registry must fail closed.
mkdir -p "$tmp/devices/Mismatch"
printf 'TARGET_MODEL=SM-B111B\n' > "$tmp/devices/Mismatch/config"
printf 'Mismatch|MismatchP|SM-A111B|Qualcomm\n' > "$tmp/registry.conf"
if DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
    bash "$PROFILE" Mismatch >/dev/null 2>&1; then
  echo "FAIL: a model/registry mismatch was accepted." >&2
  exit 1
fi

# ------------------------------------------------- a declared profile
mkdir -p "$tmp/devices/Declared"
cat > "$tmp/devices/Declared/config" <<'EOF'
TARGET_MODEL=SM-A528B
TARGET_SOC=SM7325
STOCK_DEVICE_CHIPSET=Qualcomm
INSTALLER_MODELS=SM-A528B
INSTALLER_PARTITIONS=system product
TARGET_FS_VERIFIED=ext4
EOF
cat > "$tmp/devices/Declared/profile.conf" <<'EOF'
CAMERA=unverified
GPU=Adreno 642L
OTA=full incremental
EOF
printf 'Declared|DeclaredP|SM-A528B|Qualcomm\n' > "$tmp/registry.conf"
run_declared() {
  DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" bash "$PROFILE" "$@"
}
[ "$(run_declared --field gpu Declared)" = "Adreno 642L" ]
[ "$(run_declared --field kernel_abi Declared)" = "unverified" ]
[ "$(run_declared --field oneui Declared)" = "unverified" ]
[ "$(run_declared --field ota Declared)" = "full incremental" ]
run_declared --validate Declared >/dev/null

# An unknown declaration key must fail closed instead of being ignored.
printf 'GPU=Adreno 642L\nBOGUS=yes\n' > "$tmp/devices/Declared/profile.conf"
if run_declared --validate Declared >/dev/null 2>&1; then
  echo "FAIL: an unknown profile.conf key was accepted." >&2
  exit 1
fi

# An unknown OTA mode is a declaration error, not something to ignore.
printf 'OTA=nightly\n' > "$tmp/devices/Declared/profile.conf"
if run_declared --validate Declared >/dev/null 2>&1; then
  echo "FAIL: an unsupported OTA mode declaration was accepted." >&2
  exit 1
fi
# A comma-separated declaration is accepted.
printf 'OTA=full, incremental\n' > "$tmp/devices/Declared/profile.conf"
run_declared --validate Declared >/dev/null

# ------------------------- explicit declarations for the requested matrix
# Every target in the compatibility matrix that exists in the repository must
# carry its own declaration; the registry never infers OTA capability.
for target in A52s S22 S23 A73-5G A53-5G A34 A15 A16 A24; do
  [ -f "$ROOT/target/$target/profile.conf" ] || {
    echo "FAIL: $target has no explicit target/<Short>/profile.conf declaration." >&2
    exit 1
  }
  target_declared="$(bash "$PROFILE" --declared "$target")"
  grep -q '^ota=' <<< "$target_declared" || {
    echo "FAIL: $target does not declare its OTA capability." >&2
    exit 1
  }
done
[ "$(bash "$PROFILE" --field ota A52s)" = "full incremental" ]
[ "$(bash "$PROFILE" --field ota S22)" = "none" ]
[ "$(bash "$PROFILE" --field ota A15)" = "none" ]
bash "$PROFILE" --validate A52s >/dev/null
bash "$PROFILE" --validate A73-5G >/dev/null

# Matrix models that have no target folder stay unsupported instead of being
# invented (S22+, S23 FE, S23 Ultra).
for model in SM-S906B SM-S711B SM-S918B; do
  set +e
  bash "$PROFILE" "$model" >/dev/null 2>&1
  status=$?
  set -e
  [ "$status" -eq 3 ] || {
    echo "FAIL: $model is not registered but did not exit 3 (got $status)." >&2
    exit 1
  }
done

echo "PASS: device profiles fail closed and never invent hardware facts."
