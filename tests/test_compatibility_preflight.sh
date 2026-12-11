#!/usr/bin/env bash
set -Eeuo pipefail
# The CI build exports the patch switches into the job environment. Every case
# below sets the switches it needs explicitly, so clear any inherited values
# first. Otherwise an exported ADD_CUSTOM_FEATURES/PATCH_* silently changes
# which patches a case selects (the validator reads them via printenv).
unset PATCH_FLAG_SECURE PATCH_SECURE_FOLDER PATCH_BLUETOOTH_LIBRARY \
      ADD_CUSTOM_FEATURES PATCH_SELINUX_COMPAT DISABLE_SECURITY_FEATURES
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
grep -q '## Patch plan' "$TMP/out/report.md"
grep -q '| 5 | APPLY_CUSTOM_FEATURES | none | none | system |' "$TMP/out/report.md"
grep -q '| 11 | PATCH_SECURE_FOLDER | none | none | system/system/framework/services.jar |' "$TMP/out/report.md"
grep -q 'does not prove a patch applies cleanly' "$TMP/out/report.md"

# The generic custom-feature function is also declared for A34; this must not
# silently broaden the unsupported security/framework patch allowlists.
sed 's/TARGET_NAME=A52s/TARGET_NAME=A34/; s/TARGET_MODEL=SM-A528B/TARGET_MODEL=SM-A346E/; s/STOCK_DEVICE_CHIPSET=Qualcomm/STOCK_DEVICE_CHIPSET=MediaTek/' \
  "$TARGET/config" > "$TMP/a34-target-config.tmp"
mkdir -p "$TMP/a34-target-config"
mv "$TMP/a34-target-config.tmp" "$TMP/a34-target-config/config"
if ! PATCH_FLAG_SECURE=false PATCH_SECURE_FOLDER=true PATCH_BLUETOOTH_LIBRARY=true ADD_CUSTOM_FEATURES=true \
  bash "$SCRIPT" "$TMP/a34-target-config" "$FW" 8.5 full-installer ext4 "$TMP/out/a34-custom.md" >/dev/null; then
  echo "ERROR: A34 custom features were rejected despite the generic target declaration." >&2; exit 1
fi
grep -q '| 5 | APPLY_CUSTOM_FEATURES | none | none | system |' "$TMP/out/a34-custom.md"
grep -q '| 11 | PATCH_SECURE_FOLDER | none | none | system/system/framework/services.jar |' "$TMP/out/a34-custom.md"
grep -q '| 20 | PATCH_BLUETOOTH_LIBRARY | none | none | system/system/apex |' "$TMP/out/a34-custom.md"

# Disabled opt-in patches must not be reported as selected by default.
env -u PATCH_FLAG_SECURE -u PATCH_SECURE_FOLDER -u PATCH_BLUETOOTH_LIBRARY \
  -u ADD_CUSTOM_FEATURES -u PATCH_SELINUX_COMPAT -u DISABLE_SECURITY_FEATURES \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/default-patches.md" >/dev/null
grep -q 'Selected patches: none;' "$TMP/out/default-patches.md"
grep -q 'No optional patch is selected' "$TMP/out/default-patches.md"
if grep -q '| 10 | PATCH_FLAG_SECURE |' "$TMP/out/default-patches.md"; then
  echo "ERROR: an unselected patch appeared in the patch plan." >&2; exit 1
fi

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
# Restore the real target layout before the patch-plan runs, which are expected
# to succeed and therefore must not fail on the injected system_ext mismatch.
sed -i 's/INSTALLER_PARTITIONS=system product system_ext/INSTALLER_PARTITIONS=system product/' "$TARGET/config"
# A selected patch must not run when its declared dependency is disabled.
awk -F'|' 'BEGIN { OFS="|" } $1=="PATCH_SECURE_FOLDER" { $4="PATCH_FLAG_SECURE" } { print }' \
  "$ROOT/ZineROM/configs/patches.conf" > "$TMP/dependency.conf"
if ZINEROM_PATCH_CATALOG="$TMP/dependency.conf" PATCH_FLAG_SECURE=false PATCH_SECURE_FOLDER=true \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/dependency.md" >/dev/null 2>&1; then
  echo "ERROR: patch dependency failure was accepted." >&2; exit 1
fi
# When the dependency is selected too, the resolved plan must show it.
ZINEROM_PATCH_CATALOG="$TMP/dependency.conf" PATCH_FLAG_SECURE=true PATCH_SECURE_FOLDER=true \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/dependency-ok.md" >/dev/null
grep -q '| 11 | PATCH_SECURE_FOLDER | PATCH_FLAG_SECURE | none | system/system/framework/services.jar |' \
  "$TMP/out/dependency-ok.md"
# Unknown dependency references in the catalog itself must fail closed.
awk -F'|' 'BEGIN { OFS="|" } $1=="PATCH_SECURE_FOLDER" { $4="MISSING_PATCH" } { print }' \
  "$ROOT/ZineROM/configs/patches.conf" > "$TMP/invalid-catalog.conf"
if ZINEROM_PATCH_CATALOG="$TMP/invalid-catalog.conf" \
  bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/catalog.md" >/dev/null 2>&1; then
  echo "ERROR: unknown patch dependency was accepted." >&2; exit 1
fi

# ------------------------------- stock-stack identity and generation profiles
# One UI 6.1 is the A52s' own generation. When the extracted vendor really
# identifies the target, the report may say so; the matrix may say the stock
# stack is declared, and the newer generations must still name their gaps.
cat > "$FW/vendor/build.prop" <<'EOF'
ro.product.vendor.model=SM-A528B
ro.product.vendor.device=a52sxq
ro.build.version.oneui=60100
EOF
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=60100
ro.system.build.version.release=14
ro.vndk.version=30
EOF
bash "$SCRIPT" "$TARGET" "$FW" 6.1 full-installer ext4 "$TMP/out/stock-61.md" >/dev/null
grep -q 'identity: vendor identifies SM-A528B for One UI 60100' "$TMP/out/stock-61.md"
grep -q '| Vendor interface | NATIVE (stock, boot not tested) |' "$TMP/out/stock-61.md"
grep -q '| HAL | NATIVE (stock, boot not tested) |' "$TMP/out/stock-61.md"
grep -q '| SELinux | NATIVE (stock, boot not tested) |' "$TMP/out/stock-61.md"
grep -q '| Firmware | NATIVE (stock package, boot not tested) |' "$TMP/out/stock-61.md"
grep -q 'stock stack declared' "$TMP/out/stock-61.md"
grep -q 'missing: framework, vendor, kernel, hal, selinux' "$TMP/out/stock-61.md"
grep -q 'Every profiled component for this generation is declared.' "$TMP/out/stock-61.md"
# The kernel is never written by the installer, so it is never promoted.
grep -q '| Kernel/config | UNVERIFIED |' "$TMP/out/stock-61.md"

# A vendor package that identifies another device must never be reported as the
# target's own stack, even when the profile says the generation is native.
cat > "$FW/vendor/build.prop" <<'EOF'
ro.product.vendor.model=SM-S911B
ro.product.vendor.device=dm3q
ro.build.version.oneui=80500
EOF
bash "$SCRIPT" "$TARGET" "$FW" 6.1 full-installer ext4 "$TMP/out/foreign-vendor.md" >/dev/null
grep -q '| Vendor interface | UNVERIFIED |' "$TMP/out/foreign-vendor.md"
grep -q 'not SM-A528B' "$TMP/out/foreign-vendor.md"
grep -q 'reports One UI 80500, not 60100' "$TMP/out/foreign-vendor.md"
grep -q '| Firmware | UNVERIFIED |' "$TMP/out/foreign-vendor.md"

# One UI 8.5 on the A52s: the shipped profile declares a donor-based port, and
# the report must still refuse to call it bootable.
cat > "$FW/system/system/build.prop" <<'EOF'
ro.build.version.oneui=80500
ro.system.build.version.release=16
ro.vndk.version=34
EOF
bash "$SCRIPT" "$TARGET" "$FW" 8.5 full-installer ext4 "$TMP/out/profile-85.md" >/dev/null
grep -q 'Every profiled component for this generation is declared' "$TMP/out/profile-85.md"
grep -q '| kernel | declared |' "$TMP/out/profile-85.md"
grep -q 'cannot be reported as bootable' "$TMP/out/profile-85.md"

echo "PASS: compatibility preflight, patch ordering, dependencies, generation and partition guards."
