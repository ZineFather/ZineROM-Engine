#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/ZineROM/engine/validate_compatibility.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
TARGET="$TMP/target"
FW="$TMP/fw"
mkdir -p "$TARGET" "$FW/system/system/framework" "$FW/system/system/apex" "$FW/vendor/etc/vintf" "$FW/vendor/etc/selinux" "$TMP/out"
cat > "$TARGET/config" <<'EOF'
TARGET_NAME=A52s
TARGET_MODEL=SM-A528B
STOCK_DEVICE_CHIPSET=Qualcomm
STOCK_VNDK_VERSION=30
STOCK_HAS_SEPARATE_SYSTEM_EXT=FALSE
INSTALLER_PARTITIONS=system product
EOF
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=80500
ro.system.build.version.release=16
ro.vndk.version=34
EOF
: > "$FW/system/system/framework/services.jar"
: > "$FW/system/system/apex/com.android.bt.apex"
: > "$FW/vendor/etc/vintf/manifest.xml"
: > "$FW/vendor/etc/selinux/vendor_sepolicy.cil"
export ZINEROM_REPO_ROOT="$ROOT"
export ZINEROM_PATCH_CATALOG="$ROOT/ZineROM/configs/patches.conf"
PATCH_FLAG_SECURE=true PATCH_SECURE_FOLDER=true PATCH_BLUETOOTH_LIBRARY=true ADD_CUSTOM_FEATURES=true \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/report.md" >/dev/null
grep -q 'Requested / detected One UI: 8.5 / 80500' "$TMP/out/report.md"
grep -q 'Hardware boot / functions | NOT TESTED' "$TMP/out/report.md"
grep -q 'Kernel/config | UNVERIFIED' "$TMP/out/report.md"
grep -q 'Patch compatibility | DECLARED' "$TMP/out/report.md"

# Disabled opt-in patches must not be reported as selected by default.
env -u PATCH_FLAG_SECURE -u PATCH_SECURE_FOLDER -u PATCH_BLUETOOTH_LIBRARY \
  -u ADD_CUSTOM_FEATURES -u PATCH_SELINUX_COMPAT -u DISABLE_SECURITY_FEATURES \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/default-patches.md" >/dev/null
grep -q 'Selected patches: none;' "$TMP/out/default-patches.md"

# SELinux compatibility edits are opt-in and must appear only when explicitly enabled.
PATCH_SELINUX_COMPAT=true \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/selinux-opt-in.md" >/dev/null
grep -q 'Selected patches: PATCH_SELINUX;' "$TMP/out/selinux-opt-in.md"
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=60100
ro.system.build.version.release=14
ro.vndk.version=30
EOF
PATCH_FLAG_SECURE=true PATCH_SECURE_FOLDER=true PATCH_BLUETOOTH_LIBRARY=true ADD_CUSTOM_FEATURES=true \
  bash "$SCRIPT" "$TARGET" "$FW" 6.1 full-installer ext4 "$TMP/out/oneui-61.md" >/dev/null
grep -q 'Requested / detected One UI: 6.1 / 60100' "$TMP/out/oneui-61.md"
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=80500
ro.system.build.version.release=16
ro.vndk.version=34
EOF
if PATCH_FLAG_SECURE=true PATCH_SECURE_FOLDER=true PATCH_BLUETOOTH_LIBRARY=true ADD_CUSTOM_FEATURES=true \
  bash "$SCRIPT" "$TARGET" "$FW" 7.0 full-installer ext4 "$TMP/out/mismatch.md" >/dev/null 2>&1; then
  echo "ERROR: generation mismatch was accepted." >&2; exit 1
fi
if bash "$SCRIPT" "$TARGET" "$FW" 8.5 dsu erofs "$TMP/out/erofs.md" >/dev/null 2>&1; then
  echo "ERROR: DSU EROFS output was accepted." >&2; exit 1
fi
# One UI 9 is a recognised selection for the preflight; the build-profile guard
# is what blocks it until a real integration profile exists.
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=90000
ro.system.build.version.release=17
ro.vndk.version=34
EOF
bash "$SCRIPT" "$TARGET" "$FW" 9.0 full-installer ext4 "$TMP/out/oneui-9.md" >/dev/null
grep -q 'Requested / detected One UI: 9.0 / 90000' "$TMP/out/oneui-9.md"
grep -q '| One UI 9 |' "$TMP/out/oneui-9.md"
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=80500
ro.system.build.version.release=16
ro.vndk.version=34
EOF
sed -i 's/INSTALLER_PARTITIONS=system product/INSTALLER_PARTITIONS=system product system_ext/' "$TARGET/config"
if bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/layout.md" >/dev/null 2>&1; then
  echo "ERROR: missing system_ext source layout was accepted." >&2; exit 1
fi
# A selected patch must not run when its declared dependency is disabled.
awk -F'|' 'BEGIN { OFS="|" } $1=="PATCH_SECURE_FOLDER" { $4="PATCH_FLAG_SECURE" } { print }' \
  "$ROOT/ZineROM/configs/patches.conf" > "$TMP/dependency.conf"
if ZINEROM_PATCH_CATALOG="$TMP/dependency.conf" PATCH_FLAG_SECURE=false PATCH_SECURE_FOLDER=true \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/dependency.md" >/dev/null 2>&1; then
  echo "ERROR: patch dependency failure was accepted." >&2; exit 1
fi
# Unknown dependency references in the catalog itself must fail closed.
awk -F'|' 'BEGIN { OFS="|" } $1=="PATCH_SECURE_FOLDER" { $4="MISSING_PATCH" } { print }' \
  "$ROOT/ZineROM/configs/patches.conf" > "$TMP/invalid-catalog.conf"
if ZINEROM_PATCH_CATALOG="$TMP/invalid-catalog.conf" \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/catalog.md" >/dev/null 2>&1; then
  echo "ERROR: unknown patch dependency was accepted." >&2; exit 1
fi
echo "PASS: compatibility preflight, patch ordering, dependencies, generation and partition guards."
