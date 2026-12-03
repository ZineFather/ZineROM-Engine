#!/usr/bin/env bash
# Validate build selections before firmware processing or image generation.
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REGISTRY="$ROOT/ZineROM/configs/targets.conf"
COMPAT="${ZINEROM_COMPAT_REGISTRY:-$ROOT/ZineROM/configs/compatibility.conf}"
EVIDENCE="${ZINEROM_BOOT_EVIDENCE:-$ROOT/ZineROM/configs/boot-evidence.conf}"

usage() {
  echo "Usage: $0 <target> <oneui: 6.1|6.1.1|7.0|8.0|8.5|9.0> <output: dsu|recovery-images|full-installer> [allow-experimental]" >&2
  exit 2
}
[[ $# -ge 3 && $# -le 4 ]] || usage
target="$1"; oneui="$2"; output="$3"; acknowledge="${4:-false}"
[[ -f "$REGISTRY" && -f "$COMPAT" ]] || { echo "ERROR: build registries are missing." >&2; exit 1; }
ONEUI_HELPER="$ROOT/ZineROM/engine/oneui-generation.sh"
if ! bash "$ONEUI_HELPER" known "$oneui" >/dev/null 2>&1; then
  echo "ERROR: unsupported One UI generation '$oneui' (known: $(bash "$ONEUI_HELPER" list | tr '\n' ' '))." >&2; exit 1
fi
GEN_REGEX="$(bash "$ONEUI_HELPER" regex)"
case "$output" in dsu|recovery-images|full-installer) ;; *) echo "ERROR: unknown output mode '$output'." >&2; exit 1;; esac
folder="$(awk -F'|' -v k="$target" '$1==k || $2==k || $3==k {print $1; exit}' "$REGISTRY")"
[[ -n "$folder" && -d "$ROOT/target/$folder" ]] || { echo "ERROR: unknown or unavailable target '$target'." >&2; exit 1; }
line="$(awk -F'|' -v t="$folder" -v v="$oneui" '$1==t && ($2==v || $2=="*") {print; exit}' "$COMPAT")"
status="$(printf '%s' "$line" | awk -F'|' '{print $3}')"
notes="$(printf '%s' "$line" | awk -F'|' '{print $4}')"
if [[ -z "$line" ]]; then
  echo "ERROR: no compatibility declaration for $folder / One UI $oneui." >&2; exit 1
fi
case "$status" in
  supported) ;;
  experimental)
    if [[ "$acknowledge" != "true" ]]; then
      echo "ERROR: $folder / One UI $oneui is EXPERIMENTAL. Set ALLOW_EXPERIMENTAL_PORT=true to acknowledge an unverified cross-generation build." >&2
      exit 1
    fi
    echo "WARNING: experimental port acknowledged; this does not establish boot or hardware compatibility."
    ;;
  unverified)
    echo "WARNING: no validated generation matrix exists for $folder. Verify source firmware and device configuration manually."
    ;;
  blocked) echo "ERROR: build blocked: $notes" >&2; exit 1 ;;
  *) echo "ERROR: invalid compatibility status '$status'." >&2; exit 1;;
esac
if [[ "$output" == "recovery-images" ]]; then
  partitions="$(sed -n 's/^INSTALLER_PARTITIONS=//p' "$ROOT/target/$folder/config" | head -n1 | tr -d '\r')"
  read -r -a partition_list <<< "$partitions"
  if [[ ${#partition_list[@]} -ne 3 ]]; then
    echo "ERROR: Three-Image Recovery ZIP requires exactly three configured partitions; target '$folder' has ${#partition_list[@]}." >&2
    exit 1
  fi
fi
# ------------------------------------------------ boot evidence, never claims
# A cross-generation profile may only be declared `supported` after a real
# device boot report. Anything else stays experimental; a build or a packaged
# ZIP is not evidence.
STOCK_ONEUI="$(sed -n 's/^TARGET_STOCK_ONEUI=//p' "$ROOT/target/$folder/config" | head -n 1 | tr -d '\r')"
boot_evidence="none"
if [[ -f "$EVIDENCE" ]]; then
  malformed="$(awk -F'|' -v gen_re="$GEN_REGEX" '
    /^[[:space:]]*(#|$)/ { next }
    {
      if (NF != 4) { bad = 1; next }
      if ($1 !~ /^[A-Za-z0-9_]+$/) { bad = 1; next }
      if ($2 !~ gen_re) { bad = 1; next }
      if ($3 != "boot-verified" && $3 != "none") { bad = 1; next }
      if ($3 == "boot-verified" && $4 == "") { bad = 1; next }
    }
    END { print (bad ? 1 : 0) }
  ' "$EVIDENCE")"
  if [[ "$malformed" = "1" ]]; then
    echo "ERROR: $EVIDENCE has a malformed row; expected target|oneui|status|evidence with a known generation and status boot-verified|none (boot-verified needs an evidence reference)." >&2
    exit 1
  fi
  evidence_row="$(awk -F'|' -v t="$folder" -v v="$oneui" '
    /^[[:space:]]*(#|$)/ { next }
    $1 == t && $2 == v && $3 == "boot-verified" && $4 != "" { print; exit }
  ' "$EVIDENCE")"
  if [[ -n "$evidence_row" ]]; then
    boot_evidence="$(printf '%s' "$evidence_row" | awk -F'|' '{ print $4 }')"
  fi
fi
if [[ "$status" == "supported" && -n "$STOCK_ONEUI" && "$oneui" != "$STOCK_ONEUI" && "$boot_evidence" == "none" ]]; then
  echo "ERROR: $folder / One UI $oneui is marked supported but is not the stock generation ($STOCK_ONEUI) and no boot evidence is recorded in $EVIDENCE." >&2
  echo "       Record a real device boot report first, or keep the profile experimental." >&2
  exit 1
fi

if [[ "$folder" == "A52s" && "$oneui" != "6.1" && "$oneui" != "6.1.1" ]]; then
  config="$ROOT/target/A52s/config"
  for key in A52S_KERNEL_PROFILE A52S_VENDOR_PROFILE; do
    value="$(sed -n "s/^$key=//p" "$config" | head -n1 | tr -d '\r')"
    if [[ -z "$value" || "$value" == "UNVERIFIED" ]]; then
      echo "ERROR: A52s One UI $oneui requires explicit $key evidence in target/A52s/config. Refusing to guess kernel/vendor compatibility." >&2
      exit 1
    fi
  done
fi
# One UI 6.1.1 is a different framework generation (60110) on the same Android
# 14 base as the A52s' stock 6.1, so the stock 6.1 kernel/vendor remains the
# declared base. It is still an experimental port: compatibility.conf requires
# explicit acknowledgement and no boot evidence exists.
case "$output" in
  dsu) echo "Selected output: DSU system image. DSU compatibility must be validated against the target's DSU requirements." ;;
  recovery-images) echo "Selected output: recovery image ZIP. Only configured partitions will be packaged." ;;
  full-installer) echo "Selected output: integrated device-gated installer ZIP." ;;
esac
echo "PASS: $folder / One UI $oneui / $output ($status). $notes"
echo "Boot evidence: $boot_evidence (a build or package is never a boot claim)."
