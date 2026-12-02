#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OTA="$ROOT/ZineROM/engine/ota-package.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/devices/Fixt"
cat > "$tmp/devices/Fixt/config" <<'EOF'
TARGET_MODEL=SM-A528B
TARGET_STOCK_ONEUI=6.1
SOURCE=A528BXXSBGYI3
INSTALLER_MODELS=SM-A528B
INSTALLER_PARTITIONS=system product
TARGET_FS_VERIFIED=ext4
EOF
printf 'OTA=full incremental\n' > "$tmp/devices/Fixt/profile.conf"
printf 'Fixt|FixtP|SM-A528B|Qualcomm\n' > "$tmp/registry.conf"

run_ota() {
  DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" bash "$OTA" "$@"
}

printf 'ZineROM test package payload\n' > "$tmp/package.zip"

# --------------------------------------------- full OTA for the A52s
# The A52s derives its build from the exact firmware pin recorded in
# ZineROM/configs/samloader-version-pins.conf; nothing is guessed.
bash "$OTA" manifest --target A52s --package "$tmp/package.zip" \
  --mode full --out "$tmp/a52s.json" >/dev/null
for expected in '"device": "A52s"' '"model": "SM-A528B"' \
  '"build": "A528BXXSBGYI3"' '"oneui": "6.1"' '"filesystem": "ext4"'; do
  grep -q "$expected" "$tmp/a52s.json" || { echo "FAIL: A52s manifest misses $expected" >&2; exit 1; }
done
bash "$OTA" verify --target A52s --package "$tmp/package.zip" --manifest "$tmp/a52s.json" >/dev/null

# The A52s declares incremental packaging too; its own recorded full manifest
# is the predecessor and the recorded pin is the source build.
bash "$OTA" manifest --target A52s --package "$tmp/package.zip" \
  --mode incremental --predecessor "$tmp/a52s.json" \
  --source-build A528BXXSBGYI3 --out "$tmp/a52s-inc.json" >/dev/null
grep -q '"mode": "incremental"' "$tmp/a52s-inc.json"
grep -q '"source_build": "A528BXXSBGYI3"' "$tmp/a52s-inc.json"
grep -q '"predecessor_sha256": "' "$tmp/a52s-inc.json"
bash "$OTA" verify --target A52s --package "$tmp/package.zip" --manifest "$tmp/a52s-inc.json" >/dev/null

# ------------------------------------------------------- full manifest
run_ota manifest --target Fixt --package "$tmp/package.zip" \
  --mode full --out "$tmp/full.json" >/dev/null
[ -s "$tmp/full.json" ]
grep -q '"device": "Fixt"' "$tmp/full.json"
grep -q '"model": "SM-A528B"' "$tmp/full.json"
grep -q '"mode": "full"' "$tmp/full.json"
grep -q '"oneui": "6.1"' "$tmp/full.json"
grep -q '"boot_verified": false' "$tmp/full.json"
grep -q '"hardware_functionality_verified": false' "$tmp/full.json"
grep -q "\"sha256\": \"$(sha256sum "$tmp/package.zip" | awk '{print $1}')\"" "$tmp/full.json"

run_ota verify --target Fixt --package "$tmp/package.zip" --manifest "$tmp/full.json" >/dev/null

# ------------------------------------------------------- tampering
# Same byte length, different content: the size check passes and the SHA-256
# check must be the gate that rejects it.
cp "$tmp/package.zip" "$tmp/tampered.zip"
sed -i 's/ZineROM/ZineRoX/' "$tmp/tampered.zip"
[ "$(wc -c < "$tmp/tampered.zip")" -eq "$(wc -c < "$tmp/package.zip")" ]
if run_ota verify --target Fixt --package "$tmp/tampered.zip" --manifest "$tmp/full.json" >"$tmp/out" 2>&1; then
  echo "FAIL: a tampered package passed verification." >&2
  exit 1
fi
grep -q 'checksum mismatch' "$tmp/out"

# A manifest for another device must be refused.
mkdir -p "$tmp/devices/Other"
printf 'Other|OtherP|SM-S911B|Qualcomm\n' > "$tmp/registry-two.conf"
if DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry.conf" \
    bash "$OTA" verify --target Other --package "$tmp/package.zip" --manifest "$tmp/full.json" >/dev/null 2>&1; then
  echo "FAIL: a foreign manifest was accepted." >&2
  exit 1
fi

# ------------------------------------------------------- incremental
if run_ota manifest --target Fixt --package "$tmp/package.zip" --mode incremental \
    --source-build A528BXXSBGYI3 --out "$tmp/inc.json" >"$tmp/out" 2>&1; then
  echo "FAIL: an incremental package without a predecessor was accepted." >&2
  exit 1
fi
grep -q 'requires --predecessor' "$tmp/out"

run_ota manifest --target Fixt --package "$tmp/package.zip" --mode incremental \
  --predecessor "$tmp/full.json" --source-build A528BXXSBGYI3 \
  --out "$tmp/inc.json" >/dev/null
grep -q '"mode": "incremental"' "$tmp/inc.json"

if run_ota manifest --target Fixt --package "$tmp/package.zip" --mode incremental \
    --predecessor "$tmp/full.json" --source-build WRONGBUILD \
    --out "$tmp/inc-bad.json" >/dev/null 2>&1; then
  echo "FAIL: a mismatched source build was accepted for an incremental OTA." >&2
  exit 1
fi

# ------------------------------------------------------- generation gate
mkdir -p "$tmp/devices/Future"
cat > "$tmp/devices/Future/config" <<'EOF'
TARGET_MODEL=SM-A528B
TARGET_STOCK_ONEUI=10.0
SOURCE=A528BXXSBGYI3
INSTALLER_MODELS=SM-A528B
INSTALLER_PARTITIONS=system product
TARGET_FS_VERIFIED=ext4
EOF
printf 'OTA=full incremental\n' > "$tmp/devices/Future/profile.conf"
printf 'Future|FutureP|SM-A528B|Qualcomm\n' > "$tmp/registry-three.conf"
set +e
DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry-three.conf" \
  bash "$OTA" manifest --target Future --package "$tmp/package.zip" \
  --mode full --out "$tmp/future.json" >/dev/null 2>&1
status=$?
set -e
[ "$status" -eq 3 ] || { echo "FAIL: an unsupported One UI generation did not exit 3 (got $status)." >&2; exit 1; }

# ------------------------------------------ device-declared OTA capability
# A complete config without an explicit declaration in target/<Short>/profile.conf
# is unsupported, not silently packaged.
mkdir -p "$tmp/devices/NoDecl"
cat > "$tmp/devices/NoDecl/config" <<'EOF'
TARGET_MODEL=SM-A528B
TARGET_STOCK_ONEUI=6.1
SOURCE=A528BXXSBGYI3
INSTALLER_MODELS=SM-A528B
INSTALLER_PARTITIONS=system product
TARGET_FS_VERIFIED=ext4
EOF
printf 'NoDecl|NoDeclP|SM-A528B|Qualcomm\n' > "$tmp/registry-nodecl.conf"
run_ota_nodecl() {
  DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry-nodecl.conf" bash "$OTA" "$@"
}
set +e
run_ota_nodecl manifest --target NoDecl --package "$tmp/package.zip" --mode full \
  --out "$tmp/nodecl.json" >"$tmp/out" 2>&1
status=$?
set -e
[ "$status" -eq 3 ] || { echo "FAIL: an undeclared OTA capability did not exit 3 (got $status)." >&2; exit 1; }
grep -q 'declares no OTA capability' "$tmp/out"
[ ! -e "$tmp/nodecl.json" ] || { echo "FAIL: an undeclared device still got a manifest." >&2; exit 1; }

# A full-only declaration accepts full and refuses incremental.
mkdir -p "$tmp/devices/FullOnly"
cp "$tmp/devices/NoDecl/config" "$tmp/devices/FullOnly/config"
printf 'OTA=full\n' > "$tmp/devices/FullOnly/profile.conf"
printf 'FullOnly|FullOnlyP|SM-A528B|Qualcomm\n' > "$tmp/registry-fullonly.conf"
run_ota_fullonly() {
  DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry-fullonly.conf" bash "$OTA" "$@"
}
run_ota_fullonly manifest --target FullOnly --package "$tmp/package.zip" --mode full \
  --out "$tmp/fullonly.json" >/dev/null
run_ota_fullonly verify --target FullOnly --package "$tmp/package.zip" \
  --manifest "$tmp/fullonly.json" >/dev/null
set +e
run_ota_fullonly manifest --target FullOnly --package "$tmp/package.zip" --mode incremental \
  --predecessor "$tmp/fullonly.json" --source-build A528BXXSBGYI3 \
  --out "$tmp/fullonly-inc.json" >"$tmp/out" 2>&1
status=$?
set -e
[ "$status" -eq 3 ] || { echo "FAIL: an undeclared incremental mode did not exit 3 (got $status)." >&2; exit 1; }
grep -q "does not declare the 'incremental' OTA mode" "$tmp/out"
[ ! -e "$tmp/fullonly-inc.json" ] || { echo "FAIL: an unsupported mode still wrote a manifest." >&2; exit 1; }

# Verification is gated by the same declaration.
sed 's/"mode": "full"/"mode": "incremental"/' "$tmp/fullonly.json" > "$tmp/fullonly-fake-inc.json"
set +e
run_ota_fullonly verify --target FullOnly --package "$tmp/package.zip" \
  --manifest "$tmp/fullonly-fake-inc.json" >/dev/null 2>&1
status=$?
set -e
[ "$status" -eq 3 ] || { echo "FAIL: verifying an undeclared mode did not exit 3 (got $status)." >&2; exit 1; }

# OTA=none refuses both modes.
mkdir -p "$tmp/devices/NoOta"
cp "$tmp/devices/NoDecl/config" "$tmp/devices/NoOta/config"
printf 'OTA=none\n' > "$tmp/devices/NoOta/profile.conf"
printf 'NoOta|NoOtaP|SM-A528B|Qualcomm\n' > "$tmp/registry-noota.conf"
run_ota_noota() {
  DEVICES_DIR="$tmp/devices" ZINEROM_TARGET_REGISTRY="$tmp/registry-noota.conf" bash "$OTA" "$@"
}
for mode in full incremental; do
  set +e
  run_ota_noota manifest --target NoOta --package "$tmp/package.zip" --mode "$mode" \
    --predecessor "$tmp/fullonly.json" --source-build A528BXXSBGYI3 \
    --out "$tmp/noota.json" >/dev/null 2>&1
  status=$?
  set -e
  [ "$status" -eq 3 ] || { echo "FAIL: OTA=none accepted the $mode mode (got $status)." >&2; exit 1; }
done

# An unknown or contradictory declaration fails closed.
printf 'OTA=full nightly\n' > "$tmp/devices/FullOnly/profile.conf"
if run_ota_fullonly manifest --target FullOnly --package "$tmp/package.zip" --mode full \
    --out "$tmp/bad.json" >/dev/null 2>&1; then
  echo "FAIL: an unknown OTA mode declaration was accepted." >&2
  exit 1
fi
printf 'OTA=none full\n' > "$tmp/devices/FullOnly/profile.conf"
if run_ota_fullonly manifest --target FullOnly --package "$tmp/package.zip" --mode full \
    --out "$tmp/bad.json" >/dev/null 2>&1; then
  echo "FAIL: a contradictory OTA declaration was accepted." >&2
  exit 1
fi
printf 'OTA=full\n' > "$tmp/devices/FullOnly/profile.conf"

# ------------------------------------------------------- signatures
if command -v openssl >/dev/null 2>&1; then
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$tmp/key.pem" >/dev/null 2>&1
  openssl pkey -in "$tmp/key.pem" -pubout -out "$tmp/key.pub" >/dev/null 2>&1
  openssl dgst -sha256 -sign "$tmp/key.pem" -out "$tmp/package.sig" "$tmp/package.zip"

  run_ota manifest --target Fixt --package "$tmp/package.zip" --mode full \
    --signer ci-key --out "$tmp/signed.json" >/dev/null
  grep -q '"signer": "ci-key"' "$tmp/signed.json"

  run_ota verify --target Fixt --package "$tmp/package.zip" --manifest "$tmp/signed.json" \
    --public-key "$tmp/key.pub" --signature "$tmp/package.sig" >/dev/null

  # A signed manifest without its key material is unsupported, not a pass.
  set +e
  run_ota verify --target Fixt --package "$tmp/package.zip" --manifest "$tmp/signed.json" \
    >/dev/null 2>&1
  status=$?
  set -e
  [ "$status" -eq 3 ] || { echo "FAIL: a signed manifest without a key did not exit 3 (got $status)." >&2; exit 1; }

  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$tmp/wrong.pem" >/dev/null 2>&1
  openssl pkey -in "$tmp/wrong.pem" -pubout -out "$tmp/wrong.pub" >/dev/null 2>&1
  if run_ota verify --target Fixt --package "$tmp/package.zip" --manifest "$tmp/signed.json" \
      --public-key "$tmp/wrong.pub" --signature "$tmp/package.sig" >/dev/null 2>&1; then
    echo "FAIL: a signature from the wrong key was accepted." >&2
    exit 1
  fi
fi

echo "PASS: OTA manifests are device-gated, hashed and signature-checked when key material exists."
