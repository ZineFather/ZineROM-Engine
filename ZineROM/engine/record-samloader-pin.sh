#!/usr/bin/env bash
# Record one exact Samsung firmware tuple in the Samloader pin catalog.
#
# This tool never downloads anything and never selects "latest". It only writes
# an already-known PDA/CSC/CP[/AP] tuple, so the catalog stays a list of explicit
# requests rather than a guess. Recording a pin is not download or boot evidence.
set -Eeuo pipefail

usage() {
    cat >&2 <<'EOF'
Usage: record-samloader-pin.sh --model SM-A528B --csc INS --oneui 6.1 \
         --version PDA/CSC/CP[/AP] --source-url https://... [--pins FILE] [--replace]

  --model MODEL       exact Samsung model, e.g. SM-A528B
  --csc CSC           three-character sales code, e.g. INS
  --oneui GENERATION  6.1 | 6.1.1 | 7.0 | 8.0 | 8.5 | 9.0
  --version TUPLE     exact PDA/CSC/CP or PDA/CSC/CP/AP, all components for MODEL
  --source-url URL    https reference for the tuple (for example a samfw page)
  --pins FILE         catalog to edit (default: ZineROM/configs/samloader-version-pins.conf)
  --replace           replace a different existing tuple for the same model/CSC/generation

Exit status: 0 recorded or already present, 1 refused, 2 usage.
EOF
    exit 2
}

model=""
csc=""
generation=""
version=""
source_url=""
pins=""
replace="false"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --model) [[ $# -ge 2 ]] || usage; model="$2"; shift 2 ;;
        --csc) [[ $# -ge 2 ]] || usage; csc="$2"; shift 2 ;;
        --oneui) [[ $# -ge 2 ]] || usage; generation="$2"; shift 2 ;;
        --version) [[ $# -ge 2 ]] || usage; version="$2"; shift 2 ;;
        --source-url) [[ $# -ge 2 ]] || usage; source_url="$2"; shift 2 ;;
        --pins) [[ $# -ge 2 ]] || usage; pins="$2"; shift 2 ;;
        --replace) replace="true"; shift ;;
        -h|--help) usage ;;
        *) echo "ERROR: unknown argument '$1'." >&2; usage ;;
    esac
done

[[ -n "$model" && -n "$csc" && -n "$generation" && -n "$version" && -n "$source_url" ]] || usage

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
[[ -n "$pins" ]] || pins="$root/ZineROM/configs/samloader-version-pins.conf"

csc="${csc^^}"
[[ "$model" =~ ^SM-[A-Z0-9]{5,8}$ ]] || { echo "ERROR: invalid Samsung model '$model'." >&2; exit 1; }
[[ "$csc" =~ ^[A-Z0-9]{3}$ ]] || { echo "ERROR: CSC must be exactly three alphanumeric characters." >&2; exit 1; }
if ! bash "$root/ZineROM/engine/oneui-generation.sh" known "$generation" >/dev/null 2>&1; then
    echo "ERROR: unsupported One UI generation '$generation' (known: $(bash "$root/ZineROM/engine/oneui-generation.sh" list | tr '\n' ' '))." >&2
    exit 1
fi

firmware_prefix="${model#SM-}"
component="${firmware_prefix}[A-Z0-9]*"
[[ "$version" =~ ^$component/$component/$component(/$component)?$ ]] \
    || { echo "ERROR: version must be PDA/CSC/CP or PDA/CSC/CP/AP, with every component belonging to $model." >&2; exit 1; }
[[ "$source_url" =~ ^https://[^[:space:]]+$ ]] \
    || { echo "ERROR: --source-url must be an https URL without spaces." >&2; exit 1; }
[[ -f "$pins" ]] || { echo "ERROR: pin catalog not found: $pins" >&2; exit 1; }

# Refuse to write into a catalog this tool cannot read unambiguously.
if bad_line="$(awk -F'|' '
    /^[[:space:]]*(#|$)/ { next }
    NF != 5 { print NR; exit }
' "$pins")"; then
    :
fi
if [[ -n "${bad_line:-}" ]]; then
    echo "ERROR: $pins line $bad_line is malformed; expected MODEL|CSC|GENERATION|VERSION|SOURCE_URL." >&2
    exit 1
fi

existing="$(awk -F'|' -v m="$model" -v c="$csc" -v g="$generation" '
    /^[[:space:]]*(#|$)/ { next }
    $1 == m && $2 == c && $3 == g { print $4 }
' "$pins" | tr -d '\r')"
existing_count="$(printf '%s' "$existing" | awk 'NF { n++ } END { print n+0 }')"
[[ "$existing_count" -le 1 ]] || {
    echo "ERROR: $pins already has $existing_count different rows for $model/$csc/One UI $generation; fix the duplicate manually." >&2
    exit 1
}

if [[ "$existing_count" -eq 1 && "$existing" == "$version" ]]; then
    echo "Already recorded: $model|$csc|$generation|$version"
    exit 0
fi
if [[ "$existing_count" -eq 1 && "$replace" != "true" ]]; then
    echo "ERROR: $model/$csc/One UI $generation is already pinned to '$existing'. Re-run with --replace to change it." >&2
    exit 1
fi

row="$model|$csc|$generation|$version|$source_url"
tmp="$(mktemp "${TMPDIR:-/tmp}/zinerom-pin.XXXXXX")"
trap 'rm -f -- "$tmp"' EXIT

if [[ "$existing_count" -eq 1 ]]; then
    awk -F'|' -v m="$model" -v c="$csc" -v g="$generation" -v row="$row" '
        /^[[:space:]]*(#|$)/ { sub(/\r$/, ""); print; next }
        $1 == m && $2 == c && $3 == g { print row; next }
        { sub(/\r$/, ""); print }
    ' "$pins" > "$tmp"
    mv -- "$tmp" "$pins"
    echo "Replaced: $row"
else
    awk '{ sub(/\r$/, ""); print }' "$pins" > "$tmp"
    printf '%s\n' "$row" >> "$tmp"
    mv -- "$tmp" "$pins"
    echo "Recorded: $row"
fi
echo "This records an explicit request only; it is not download, package, or boot evidence." >&2
