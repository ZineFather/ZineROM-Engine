#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/ZineROM/engine/a52s-dual-firmware-preflight.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
TARGET="$TMP/a52s"
DONOR="$TMP/a73"
mkdir -p "$TARGET/vendor/etc/vintf" "$TARGET/vendor/etc/selinux" "$DONOR/system/system/etc/vintf" "$DONOR/system/system/etc/selinux" "$DONOR/product" "$DONOR/system_ext"
cat > "$TARGET/vendor/etc/vintf/manifest.xml" <<'EOF'
<manifest version="1.0" type="device">
  <hal format="hidl">
    <name>android.hardware.camera</name>
    <version>3.5</version>
    <interface><name>ICameraProvider</name><instance>legacy/0</instance></interface>
  </hal>
</manifest>
EOF
cat > "$TARGET/vendor/build.prop" <<'EOF'
ro.product.model=SM-A528B
ro.vndk.version=30
ro.vendor.build.version.release=14
ro.vendor.build.version.sdk=34
EOF
: > "$TARGET/vendor/etc/selinux/vendor_sepolicy.cil"
dd if=/dev/zero of="$TARGET/boot.img" bs=4096 count=2 status=none
cat > "$DONOR/system/system/build.prop" <<'EOF'
ro.product.model=SM-A736B
ro.build.version.oneui=80000
ro.system.build.version.release=16
ro.build.version.sdk=36
ro.vndk.version=34
EOF
cat > "$DONOR/system/system/etc/vintf/compatibility_matrix.xml" <<'EOF'
<compatibility-matrix version="1.0" type="framework"/>
EOF
: > "$DONOR/system/system/etc/selinux/plat_sepolicy.cil"

bash "$SCRIPT" "$TARGET" "$DONOR" 8.0 "$TMP/report.md" >/dev/null
grep -q 'EVIDENCE COLLECTION PASSED' "$TMP/report.md"
grep -q 'One UI 8.0 / 80000 (Android 16)' "$TMP/report.md"
grep -q '1 HAL declarations' "$TMP/report.md"
grep -q 'Android SDK | 34 | 36' "$TMP/report.md"
grep -q 'Android API level | BLOCKED_MISMATCH_OR_UNKNOWN' "$TMP/report.md"
grep -q 'VINTF compatibility | UNVERIFIED' "$TMP/report.md"
grep -q 'Kernel compatibility | UNVERIFIED' "$TMP/report.md"
grep -q 'Device boot / hardware functions | NOT TESTED' "$TMP/report.md"
grep -q 'SM-A736B (extracted identity verified)' "$TMP/report.md"
grep -q 'SM-A528B (extracted identity verified)' "$TMP/report.md"
sed -i 's/ro.product.model=SM-A736B/ro.product.model=SM-A556B/' "$DONOR/system/system/build.prop"
if bash "$SCRIPT" "$TARGET" "$DONOR" 8.0 "$TMP/wrong-donor-model.md" >/dev/null 2>&1; then
  echo "ERROR: firmware with a non-A73 donor model was accepted." >&2
  exit 1
fi
sed -i 's/ro.product.model=SM-A556B/ro.product.model=SM-A736B/' "$DONOR/system/system/build.prop"
if bash "$SCRIPT" "$TARGET" "$DONOR" 7.0 "$TMP/wrong-generation.md" >/dev/null 2>&1; then
  echo "ERROR: donor generation mismatch was accepted." >&2
  exit 1
fi
rm -f "$TARGET/vendor/etc/vintf/manifest.xml"
if bash "$SCRIPT" "$TARGET" "$DONOR" 8.0 "$TMP/no-vintf.md" >/dev/null 2>&1; then
  echo "ERROR: missing target vendor VINTF manifest was accepted." >&2
  exit 1
fi
echo "PASS: A52s dual-firmware evidence collection, donor generation and required VINTF guards."
