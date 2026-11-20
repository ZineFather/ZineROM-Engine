#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/ZineROM/engine/validate_compatibility.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/fw/system/system" "$TMP/fw/vendor/etc/vintf" "$TMP/fw/vendor/etc/selinux" "$TMP/out"
cat > "$TMP/fw/system/system/build.prop" <<'EOF'
ro.build.version.oneui=80500
ro.system.build.version.release=16
ro.vndk.version=34
EOF
: > "$TMP/fw/vendor/etc/vintf/manifest.xml"
: > "$TMP/fw/vendor/etc/selinux/vendor_sepolicy.cil"
bash "$SCRIPT" "$ROOT/target/A52s" "$TMP/fw" 8.5 full-installer ext4 "$TMP/out/report.md" >/dev/null
grep -q 'Requested / detected One UI: 8.5 / 80500' "$TMP/out/report.md"
grep -q 'Hardware boot / functions | NOT TESTED' "$TMP/out/report.md"
grep -q 'Kernel/config | UNVERIFIED' "$TMP/out/report.md"
if bash "$SCRIPT" "$ROOT/target/A52s" "$TMP/fw" 7.0 full-installer ext4 "$TMP/out/mismatch.md" >/dev/null 2>&1; then
 echo "ERROR: generation mismatch was accepted." >&2; exit 1
fi
if bash "$SCRIPT" "$ROOT/target/A52s" "$TMP/fw" 8.5 dsu erofs "$TMP/out/erofs.md" >/dev/null 2>&1; then
 echo "ERROR: DSU EROFS output was accepted." >&2; exit 1
fi
sed -i 's/INSTALLER_PARTITIONS=system product system_ext/INSTALLER_PARTITIONS=system product/' "$ROOT/target/A15/config"
if bash "$SCRIPT" "$ROOT/target/A15" "$TMP/fw" 8.5 full-installer ext4 "$TMP/out/layout.md" >/dev/null 2>&1; then
 echo "ERROR: missing system_ext destination was accepted." >&2; exit 1
fi
echo "Compatibility preflight tests passed."
