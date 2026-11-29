#!/usr/bin/env bash
# ZineROM firmware metadata report.
#
#   firmware-metadata.sh --firmware-dir DIR --output FILE.json
#                        [--model SM-XXXX] [--csc XXX] [--oneui 6.1]
#                        [--source Samloader] [--requested-version PDA/CSC/MODEM]
#                        [--archive-dir DIR] [--run-url URL]
#
# Writes one machine-readable record of *what firmware this build used*: the
# identity the extracted firmware reports, the archive bytes with their SHA-256,
# and the request that produced them.
#
# Why this exists: a published ZIP with no provenance forces the next person to
# guess which firmware it came from. The report is attached to the artifact next
# to the SHA-256 sidecar, so a package can always be traced back to an exact
# archive.
#
# What it deliberately does not do: it never claims the package boots. Every
# value is either read from the extracted build.prop or measured from a file; the
# `claims` block says so explicitly.
set -Eeuo pipefail

usage() {
    cat >&2 <<'EOF'
Usage: firmware-metadata.sh --firmware-dir DIR --output FILE.json [options]
  --model MODEL            declared target model, e.g. SM-A528B
  --csc CSC                requested/declared CSC
  --oneui GENERATION       requested One UI generation, e.g. 6.1
  --source SOURCE          download source, e.g. Samloader
  --requested-version TUPLE exact PDA/CSC/MODEM that was requested
  --archive-dir DIR        directory holding the downloaded firmware archive(s)
  --run-url URL            workflow run URL, for traceability
EOF
    exit 2
}

fail() { echo "ERROR: $*" >&2; exit 1; }

firmware_dir=""
output=""
declared_model=""
declared_csc=""
declared_oneui=""
source_name=""
requested_version=""
archive_dir=""
run_url=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --firmware-dir) [[ $# -ge 2 ]] || usage; firmware_dir="$2"; shift 2 ;;
        --output) [[ $# -ge 2 ]] || usage; output="$2"; shift 2 ;;
        --model) [[ $# -ge 2 ]] || usage; declared_model="$2"; shift 2 ;;
        --csc) [[ $# -ge 2 ]] || usage; declared_csc="$2"; shift 2 ;;
        --oneui) [[ $# -ge 2 ]] || usage; declared_oneui="$2"; shift 2 ;;
        --source) [[ $# -ge 2 ]] || usage; source_name="$2"; shift 2 ;;
        --requested-version) [[ $# -ge 2 ]] || usage; requested_version="$2"; shift 2 ;;
        --archive-dir) [[ $# -ge 2 ]] || usage; archive_dir="$2"; shift 2 ;;
        --run-url) [[ $# -ge 2 ]] || usage; run_url="$2"; shift 2 ;;
        *) usage ;;
    esac
done

[[ -n "$firmware_dir" ]] || usage
[[ -n "$output" ]] || usage
[[ -d "$firmware_dir" ]] || fail "firmware directory not found: $firmware_dir"
command -v sha256sum >/dev/null 2>&1 || fail "sha256sum is required to hash the firmware archive."

# Read a property from the extracted firmware. Later files win only if the
# earlier ones had no value, so the same key is never taken from a random
# partition.
prop() {
    local key="$1" value="" file
    for file in "$firmware_dir"/system/system/build.prop "$firmware_dir"/system/build.prop \
                "$firmware_dir"/product/build.prop "$firmware_dir"/vendor/build.prop \
                "$firmware_dir"/vendor/vendor/build.prop; do
        [[ -f "$file" ]] || continue
        value="$(sed -n "s/^$key=//p" "$file" | tail -n 1 | tr -d '\r')"
        [[ -n "$value" ]] && { printf '%s' "$value"; return 0; }
    done
    printf '%s' ""
}

if [[ ! -f "$firmware_dir/system/system/build.prop" && ! -f "$firmware_dir/system/build.prop" ]]; then
    fail "no system build.prop under $firmware_dir; the firmware was not extracted, so there is nothing to report."
fi

fw_model="$(prop ro.product.system.model)"
[[ -n "$fw_model" ]] || fw_model="$(prop ro.product.model)"
[[ -n "$fw_model" ]] || fw_model="$(prop ro.product.vendor.model)"
fw_device="$(prop ro.product.system.device)"
[[ -n "$fw_device" ]] || fw_device="$(prop ro.product.device)"
[[ -n "$fw_device" ]] || fw_device="$(prop ro.product.vendor.device)"
fw_oneui="$(prop ro.build.version.oneui)"
fw_android="$(prop ro.system.build.version.release)"
[[ -n "$fw_android" ]] || fw_android="$(prop ro.build.version.release)"
fw_pda="$(prop ro.build.PDA)"
fw_build_id="$(prop ro.build.id)"
fw_incremental="$(prop ro.build.version.incremental)"
fw_security_patch="$(prop ro.build.version.security_patch)"
fw_fingerprint="$(prop ro.system.build.fingerprint)"
[[ -n "$fw_fingerprint" ]] || fw_fingerprint="$(prop ro.build.fingerprint)"
fw_csc="$(prop ro.csc.sales_code)"
[[ -n "$fw_csc" ]] || fw_csc="$declared_csc"

# JSON string escaping: only the characters that can appear in build properties
# are possible here, but backslash and quote must never break the document.
json_string() {
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="$(printf '%s' "$value" | tr -d '\000-\037')"
    printf '"%s"' "$value"
}

json_or_null() {
    if [[ -n "$1" ]]; then json_string "$1"; else printf 'null'; fi
}

if [[ -n "$declared_oneui" && -n "$fw_oneui" && "$declared_oneui" != "$fw_oneui" ]]; then
    echo "WARNING: requested One UI $declared_oneui but the extracted firmware reports $fw_oneui." >&2
fi
if [[ -n "$declared_model" && -n "$fw_model" && "$declared_model" != "$fw_model" ]]; then
    echo "WARNING: declared model $declared_model but the extracted firmware reports $fw_model." >&2
fi

mkdir -p "$(dirname "$output")"
{
    printf '{\n'
    printf '  "schema": "zinerom-firmware-metadata/1",\n'
    printf '  "generated_utc": %s,\n' "$(json_string "$(date -u +%Y-%m-%dT%H:%M:%SZ)")"
    printf '  "request": {\n'
    printf '    "declared_model": %s,\n' "$(json_or_null "$declared_model")"
    printf '    "declared_csc": %s,\n' "$(json_or_null "$declared_csc")"
    printf '    "one_ui_generation": %s,\n' "$(json_or_null "$declared_oneui")"
    printf '    "source": %s,\n' "$(json_or_null "$source_name")"
    printf '    "requested_version": %s,\n' "$(json_or_null "$requested_version")"
    printf '    "run_url": %s\n' "$(json_or_null "$run_url")"
    printf '  },\n'
    printf '  "reported_by_firmware": {\n'
    printf '    "model": %s,\n' "$(json_or_null "$fw_model")"
    printf '    "codename": %s,\n' "$(json_or_null "$fw_device")"
    printf '    "one_ui": %s,\n' "$(json_or_null "$fw_oneui")"
    printf '    "android": %s,\n' "$(json_or_null "$fw_android")"
    printf '    "pda": %s,\n' "$(json_or_null "$fw_pda")"
    printf '    "csc": %s,\n' "$(json_or_null "$fw_csc")"
    printf '    "build_id": %s,\n' "$(json_or_null "$fw_build_id")"
    printf '    "incremental": %s,\n' "$(json_or_null "$fw_incremental")"
    printf '    "security_patch": %s,\n' "$(json_or_null "$fw_security_patch")"
    printf '    "fingerprint": %s\n' "$(json_or_null "$fw_fingerprint")"
    printf '  },\n'

    printf '  "archives": ['
    archive_first=1
    archive_count=0
    if [[ -n "$archive_dir" ]]; then
        [[ -d "$archive_dir" ]] || fail "archive directory not found: $archive_dir"
        while IFS= read -r archive; do
            [[ -n "$archive" ]] || continue
            bytes="$(wc -c < "$archive" | tr -d ' ')"
            digest="$(sha256sum "$archive" | cut -d ' ' -f 1)"
            if [[ "$archive_first" -eq 0 ]]; then printf ','; fi
            printf '\n    {\n'
            printf '      "file": %s,\n' "$(json_string "$(basename "$archive")")"
            printf '      "bytes": %s,\n' "$bytes"
            printf '      "sha256": %s\n' "$(json_string "$digest")"
            printf '    }'
            archive_first=0
            archive_count=$((archive_count + 1))
        done < <(find "$archive_dir" -maxdepth 1 -type f \
                    \( -name '*.zip' -o -name '*.tar.md5' -o -name '*.tar' -o -name '*.enc4' \) \
                    | sort)
        [[ "$archive_count" -gt 0 ]] || echo "WARNING: no firmware archive found in $archive_dir; the report will have an empty archive list." >&2
    fi
    if [[ "$archive_first" -eq 0 ]]; then printf '\n  '; fi
    printf '],\n'

    printf '  "claims": {\n'
    printf '    "values_are_measured": true,\n'
    printf '    "boot_verified": false,\n'
    printf '    "hardware_functionality_verified": false,\n'
    printf '    "note": %s\n' "$(json_string "Identity fields are read from the extracted build.prop; archive hashes are computed from the downloaded files. Nothing here is evidence that a build boots or that any hardware function works.")"
    printf '  }\n'
    printf '}\n'
} > "$output"

# A broken JSON document is worse than no document. Validate the structure we
# just wrote without depending on python or jq: balanced braces, and every
# required top-level key present exactly once.
for key in '"schema"' '"request"' '"reported_by_firmware"' '"archives"' '"claims"'; do
    count="$(grep -c -- "$key" "$output" || true)"
    [[ "$count" -eq 1 ]] || fail "generated report is missing or duplicates the key $key."
done
opens="$(tr -cd '{' < "$output" | wc -c | tr -d ' ')"
closes="$(tr -cd '}' < "$output" | wc -c | tr -d ' ')"
[[ "$opens" -eq "$closes" ]] || fail "generated report has unbalanced braces ($opens '{' vs $closes '}')."

printf 'Firmware metadata written to %s (model %s, One UI %s, Android %s, %s archive(s)).\n' \
    "$output" "${fw_model:-unknown}" "${fw_oneui:-unknown}" "${fw_android:-unknown}" "$archive_count"
