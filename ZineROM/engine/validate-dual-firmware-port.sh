#!/usr/bin/env bash
# Read-only preflight for the experimental A73 One UI 8 -> A52s port.
# This script does not modify images and never marks a profile VERIFIED.
set -Eeuo pipefail

usage() {
  echo "Usage: $0 <extracted-A73-donor-dir> <extracted-A52s-stock-dir>"
}

if [[ $# -ne 2 ]]; then usage >&2; exit 2; fi
DONOR="$(realpath "$1")"
TARGET="$(realpath "$2")"
fail=0
warn=0

note() { printf '[INFO] %s\n' "$*"; }
bad() { printf '[BLOCK] %s\n' "$*" >&2; fail=$((fail+1)); }
warning() { printf '[WARN] %s\n' "$*" >&2; warn=$((warn+1)); }

prop() {
  local root="$1" rel="$2" key="$3" file="$root/$rel"
  [[ -f "$file" ]] || return 0
  sed -n "s/^$key=//p" "$file" | head -n1
}

note "Donor: $DONOR"
note "Target: $TARGET"

# Check expected extracted partition roots. Paths match the engine's extracted
# firmware layout; some optional partitions vary by firmware package.
for p in system product; do
  [[ -d "$DONOR/$p" ]] || bad "A73 donor partition missing: $p"
done
for p in vendor; do
  [[ -d "$TARGET/$p" ]] || bad "A52s target partition missing: $p"
done
for p in odm vendor_dlkm; do
  [[ -d "$TARGET/$p" ]] || warning "A52s optional partition not found: $p"
done

SDK=""\nDONOR_BUILD_PROP="$DONOR/system/system/build.prop"
TARGET_VENDOR_PROP="$TARGET/vendor/build.prop"
[[ -f "$DONOR_BUILD_PROP" ]] || bad "Donor system build.prop missing"
[[ -f "$TARGET_VENDOR_PROP" ]] || bad "A52s vendor build.prop missing"

if [[ -f "$DONOR_BUILD_PROP" ]]; then
  SDK="$(sed -n 's/^ro.build.version.sdk=//p' "$DONOR_BUILD_PROP" | head -n1)"
  REL="$(sed -n 's/^ro.build.version.release=//p' "$DONOR_BUILD_PROP" | head -n1)"
  UI="$(sed -n 's/^ro.build.version.oneui=//p' "$DONOR_BUILD_PROP" | head -n1)"
  note "Donor Android release=${REL:-unknown}, SDK=${SDK:-unknown}, One UI=${UI:-unknown}"
  [[ "$SDK" == "36" ]] || bad "Expected Android 16 / SDK 36 donor; got ${SDK:-missing}"
  [[ "$UI" == 8* ]] || bad "Expected One UI 8.x donor; got ${UI:-missing}"
fi

if [[ -f "$TARGET_VENDOR_PROP" ]]; then
  VSDK="$(sed -n 's/^ro.vendor.build.version.sdk=//p' "$TARGET_VENDOR_PROP" | head -n1)"
  VREL="$(sed -n 's/^ro.vendor.build.version.release=//p' "$TARGET_VENDOR_PROP" | head -n1)"
  note "A52s vendor Android release=${VREL:-unknown}, SDK=${VSDK:-unknown}"
  [[ -n "$VSDK" ]] || warning "Vendor SDK property not found in vendor/build.prop"
  if [[ -n "$SDK" && -n "$VSDK" && "$SDK" != "$VSDK" ]]; then
    bad "Framework SDK ($SDK) and vendor SDK ($VSDK) differ; compatibility work is required."
  fi
fi

# Require VINTF manifests/matrices to exist for inspection; this script does
# not claim semantic compatibility merely because the files are present.
for root in "$DONOR" "$TARGET"; do
  found=0
  for f in "$root/vendor/etc/vintf/manifest.xml" "$root/odm/etc/vintf/manifest.xml" "$root/system/etc/vintf/manifest.xml"; do
    if [[ -s "$f" ]]; then found=1; break; fi
  done
  [[ $found -eq 1 ]] || warning "No VINTF manifest found under $root"
done

note "This is a static preflight only: no HAL, SELinux, init, kernel, boot, camera, or fingerprint test was performed."
note "Do not assemble or flash images based on this report alone."
printf 'Preflight result: %s blocking issue(s), %s warning(s).\n' "$fail" "$warn"
[[ $fail -eq 0 ]] || exit 1
