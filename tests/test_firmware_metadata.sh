#!/usr/bin/env bash
# Tests for the firmware metadata report.
#
# The report is the provenance record attached to a published ZIP, so the test
# checks the contract: identity comes from the extracted build.prop, archive
# hashes are measured, the document is structurally valid, and a firmware tree
# that was never extracted is refused instead of producing an empty record.
#
# This machine has no real sha256sum, so the test installs a deterministic stub
# on PATH. That stub proves the plumbing (call, capture, JSON field) and NOT the
# real digest function; the real digest is exercised in Actions.
set -Eeuo pipefail
trap 'status=$?; case "$-" in *e*) echo "FAIL: exit $status at ${BASH_SOURCE[0]}:${LINENO}: ${BASH_COMMAND}" >&2; exit "$status" ;; esac' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/ZineROM/engine/firmware-metadata.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/fw/system/system" "$TMP/archive" "$TMP/out"

# Deterministic stand-in for sha256sum: a 64-digit number derived from the file
# size, so the test can assert that the *archive* was hashed and not some other
# path.
cat > "$TMP/bin/sha256sum" <<'EOF'
#!/bin/sh
for file in "$@"; do
  [ -f "$file" ] || { echo "sha256sum: $file: No such file" >&2; exit 1; }
  printf '%064d  %s\n' "$(wc -c < "$file" | tr -d ' ')" "$file"
done
EOF
chmod 0755 "$TMP/bin/sha256sum" 2>/dev/null || true

printf 'ro.product.system.model=SM-A528B\n' > "$TMP/fw/system/system/build.prop"
cat >> "$TMP/fw/system/system/build.prop" <<'EOF'
ro.product.system.device=a52sxq
ro.build.version.oneui=60100
ro.system.build.version.release=14
ro.build.PDA=A528BXXS9GXF1
ro.build.id=UP1A.231005.007
ro.build.version.incremental=A528BXXS9GXF1
ro.build.version.security_patch=2025-06-01
ro.system.build.fingerprint=samsung/a52sxqxx/a52sxq:14/UP1A.231005.007/A528BXXS9GXF1:user/release-keys
ro.csc.sales_code=INS
EOF
# A quote in a property value must not break the JSON document.
printf 'ro.build.description=ZineROM "quoted" build\\path\n' >> "$TMP/fw/system/system/build.prop"

# 1000 bytes, so the stub digest is easy to predict.
head -c 1000 /dev/zero > "$TMP/archive/SM-A528B_INS.zip"
archive_bytes="$(wc -c < "$TMP/archive/SM-A528B_INS.zip" | tr -d ' ')"
expected_digest="$(printf '%064d' "$archive_bytes")"

PATH="$TMP/bin:$PATH" bash "$SCRIPT" \
    --firmware-dir "$TMP/fw" \
    --output "$TMP/out/firmware-metadata.json" \
    --model SM-A528B --csc INS --oneui 6.1 \
    --source Samloader --requested-version A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1 \
    --target-profile A52s --output-mode "Full Integrated Installer ZIP" \
    --archive-dir "$TMP/archive" \
    --run-url https://example.invalid/actions/runs/1 > "$TMP/out/run.log" 2>&1

REPORT="$TMP/out/firmware-metadata.json"
[[ -s "$REPORT" ]] || { echo "FAIL: no report was written." >&2; exit 1; }
grep -q 'Firmware metadata written to' "$TMP/out/run.log"

# Identity from the firmware, request from the caller.
grep -q '"declared_model": "SM-A528B"' "$REPORT"
grep -q '"declared_csc": "INS"' "$REPORT"
grep -q '"one_ui_generation": "6.1"' "$REPORT"
grep -q '"source": "Samloader"' "$REPORT"
grep -q '"target_profile": "A52s"' "$REPORT"
grep -q '"output_mode": "Full Integrated Installer ZIP"' "$REPORT"
grep -q '"model": "SM-A528B"' "$REPORT"
grep -q '"codename": "a52sxq"' "$REPORT"
grep -q '"one_ui": "60100"' "$REPORT"
grep -q '"android": "14"' "$REPORT"
grep -q '"pda": "A528BXXS9GXF1"' "$REPORT"
grep -q '"csc": "INS"' "$REPORT"
grep -q '"security_patch": "2025-06-01"' "$REPORT"

# Archive identity.
grep -q '"file": "SM-A528B_INS.zip"' "$REPORT"
grep -q "\"bytes\": $archive_bytes" "$REPORT"
grep -q "\"sha256\": \"$expected_digest\"" "$REPORT"

# ------------------------------------------- pre-extraction archive manifest
# Extraction deletes the archive, so the build hands over a TSV manifest. It must
# produce the same entry even when the directory is empty, and de-duplicate a
# filename that appears in both sources (the measured directory wins).
mkdir -p "$TMP/empty-archive"
printf '%s\t%s\t%s\n' "$expected_digest" "$archive_bytes" "SM-A528B_INS.zip" > "$TMP/manifest.tsv"
printf '%s\t%s\t%s\n' "$(printf '%064d' 7)" "7" "SM-A528B_INS.tar.md5" >> "$TMP/manifest.tsv"
PATH="$TMP/bin:$PATH" bash "$SCRIPT" \
    --firmware-dir "$TMP/fw" --output "$TMP/out/manifest.json" \
    --archive-dir "$TMP/empty-archive" --archive-manifest "$TMP/manifest.tsv" \
    > "$TMP/out/manifest.log" 2>&1
grep -q '"file": "SM-A528B_INS.zip"' "$TMP/out/manifest.json"
grep -q "\"sha256\": \"$expected_digest\"" "$TMP/out/manifest.json"
grep -q '"file": "SM-A528B_INS.tar.md5"' "$TMP/out/manifest.json"
[[ "$(grep -c '"file":' "$TMP/out/manifest.json")" -eq 2 ]] \
    || { echo "FAIL: duplicate filenames were not de-duplicated across directory and manifest." >&2; exit 1; }

# A manifest is machine input: a malformed row must fail, not become a wrong hash.
printf '%s\t%s\t%s\n' "not-a-digest" "10" "bad.zip" > "$TMP/bad-sha.tsv"
printf '%s\t%s\t%s\n' "$expected_digest" "ten" "bad.zip" > "$TMP/bad-bytes.tsv"
set +e
PATH="$TMP/bin:$PATH" bash "$SCRIPT" --firmware-dir "$TMP/fw" \
    --output "$TMP/out/bad-sha.json" --archive-manifest "$TMP/bad-sha.tsv" \
    > "$TMP/out/bad-sha.log" 2>&1
bad_sha_status=$?
PATH="$TMP/bin:$PATH" bash "$SCRIPT" --firmware-dir "$TMP/fw" \
    --output "$TMP/out/bad-bytes.json" --archive-manifest "$TMP/bad-bytes.tsv" \
    > "$TMP/out/bad-bytes.log" 2>&1
bad_bytes_status=$?
PATH="$TMP/bin:$PATH" bash "$SCRIPT" --firmware-dir "$TMP/fw" \
    --output "$TMP/out/missing-manifest.json" --archive-manifest "$TMP/nope.tsv" \
    > "$TMP/out/missing-manifest.log" 2>&1
missing_status=$?
set -e
[[ "$bad_sha_status" -ne 0 ]] || { echo "FAIL: an invalid manifest SHA-256 was accepted." >&2; exit 1; }
grep -q 'invalid SHA-256' "$TMP/out/bad-sha.log"
[[ "$bad_bytes_status" -ne 0 ]] || { echo "FAIL: an invalid manifest byte count was accepted." >&2; exit 1; }
grep -q 'invalid byte count' "$TMP/out/bad-bytes.log"
[[ "$missing_status" -ne 0 ]] || { echo "FAIL: a missing manifest path was accepted." >&2; exit 1; }
grep -q 'archive manifest not found' "$TMP/out/missing-manifest.log"

# No boot claim, and the document is structurally intact.
grep -q '"boot_verified": false' "$REPORT"
grep -q '"hardware_functionality_verified": false' "$REPORT"
opens="$(tr -cd '{' < "$REPORT" | wc -c | tr -d ' ')"
closes="$(tr -cd '}' < "$REPORT" | wc -c | tr -d ' ')"
[[ "$opens" -eq "$closes" ]] || { echo "FAIL: report braces are unbalanced." >&2; exit 1; }

# A quoted/escaped property value must not produce a stray unescaped quote.
if grep -q 'description' "$REPORT"; then
    echo "FAIL: the report should not echo unrelated properties." >&2
    exit 1
fi

# ------------------------------------------------ mismatch is reported, not hidden
PATH="$TMP/bin:$PATH" bash "$SCRIPT" \
    --firmware-dir "$TMP/fw" --output "$TMP/out/mismatch.json" \
    --model SM-S911B --oneui 8.5 --archive-dir "$TMP/archive" \
    > "$TMP/out/mismatch.log" 2>&1
grep -q 'WARNING: requested One UI 8.5 but the extracted firmware reports One UI 6.1 (ro.build.version.oneui=60100)' "$TMP/out/mismatch.log"
grep -q '"one_ui_decoded": "6.1"' "$TMP/out/mismatch.json"
grep -q 'WARNING: declared model SM-S911B but the extracted firmware reports SM-A528B' "$TMP/out/mismatch.log"
grep -q '"declared_model": "SM-S911B"' "$TMP/out/mismatch.json"

# ------------------------------------------ One UI 6.1 / 6.1.1 normalization
# The label "6.1" must be compared as its numeric code (60100), not as a
# string, and 6.1.1 (60101) must be its own generation. A correct request is
# silent; a mismatched request names the generation the firmware actually is.
PATH="$TMP/bin:$PATH" bash "$SCRIPT" \
    --firmware-dir "$TMP/fw" --output "$TMP/out/same-61.json" \
    --oneui 6.1 --archive-dir "$TMP/empty-archive" \
    > "$TMP/out/same-61.log" 2>&1
if grep -q 'WARNING: requested One UI' "$TMP/out/same-61.log"; then
    echo "FAIL: a correct One UI 6.1 request produced a false warning." >&2; exit 1
fi
mkdir -p "$TMP/fw611/system/system"
cp "$TMP/fw/system/system/build.prop" "$TMP/fw611/system/system/build.prop"
sed -i 's/^ro.build.version.oneui=60100/ro.build.version.oneui=60101/' "$TMP/fw611/system/system/build.prop"
PATH="$TMP/bin:$PATH" bash "$SCRIPT" \
    --firmware-dir "$TMP/fw611" --output "$TMP/out/same-611.json" \
    --oneui 6.1.1 --archive-dir "$TMP/empty-archive" \
    > "$TMP/out/same-611.log" 2>&1
if grep -q 'WARNING: requested One UI' "$TMP/out/same-611.log"; then
    echo "FAIL: a correct One UI 6.1.1 request produced a false warning." >&2; exit 1
fi
PATH="$TMP/bin:$PATH" bash "$SCRIPT" \
    --firmware-dir "$TMP/fw611" --output "$TMP/out/mismatch-611.json" \
    --oneui 6.1 --archive-dir "$TMP/empty-archive" \
    > "$TMP/out/mismatch-611.log" 2>&1
grep -q 'WARNING: requested One UI 6.1 but the extracted firmware reports 60101' "$TMP/out/mismatch-611.log"
grep -q 'The firmware reports One UI 6.1.1' "$TMP/out/mismatch-611.log"

# ------------------------------------------------------- fail-closed behaviour
mkdir -p "$TMP/empty-fw"
set +e
PATH="$TMP/bin:$PATH" bash "$SCRIPT" --firmware-dir "$TMP/empty-fw" \
    --output "$TMP/out/empty.json" > "$TMP/out/empty.log" 2>&1
empty_status=$?
PATH="$TMP/bin:$PATH" bash "$SCRIPT" --firmware-dir "$TMP/fw" > "$TMP/out/noargs.log" 2>&1
noargs_status=$?
set -e
[[ "$empty_status" -ne 0 ]] || { echo "FAIL: a firmware tree with no build.prop was accepted." >&2; exit 1; }
grep -q 'the firmware was not extracted, so there is nothing to report' "$TMP/out/empty.log"
[[ "$noargs_status" -eq 2 ]] || { echo "FAIL: a missing --output should exit 2, got $noargs_status." >&2; exit 1; }
[[ ! -e "$TMP/out/empty.json" ]] || { echo "FAIL: a failed run still wrote a report." >&2; exit 1; }

# An archive directory with no firmware files must warn, not invent an entry.
mkdir -p "$TMP/empty-archive"
PATH="$TMP/bin:$PATH" bash "$SCRIPT" --firmware-dir "$TMP/fw" \
    --output "$TMP/out/noarchive.json" --archive-dir "$TMP/empty-archive" \
    > "$TMP/out/noarchive.log" 2>&1
grep -q 'no firmware archive was measured' "$TMP/out/noarchive.log"
grep -q '"archives": \[\]' "$TMP/out/noarchive.json"

# ------------------------------------------------ build-workflow wiring (static)
# The manifest only helps if the workflow captures it after download and before
# extraction deletes the archive, into a directory that already exists.
WORKFLOW="$ROOT/.github/workflows/zinerom-build.yml"
[[ -s "$WORKFLOW" ]] || { echo "FAIL: build workflow is missing." >&2; exit 1; }
hash_line="$(grep -n 'name: Record firmware archive hashes' "$WORKFLOW" | cut -d: -f1)"
extract_line="$(grep -n 'name: Extract firmware$' "$WORKFLOW" | cut -d: -f1)"
[[ -n "$hash_line" && -n "$extract_line" && "$hash_line" -lt "$extract_line" ]] \
    || { echo "FAIL: archive hashes are not captured before extraction." >&2; exit 1; }
awk '/name: Record firmware archive hashes/ { block = 1 }
     block && /name: Extract firmware$/ { exit }
     block' "$WORKFLOW" | grep -Fq 'mkdir -p "$WORK_DIR"' \
    || { echo "FAIL: the archive-hash step does not create WORK_DIR before writing." >&2; exit 1; }
grep -Fq 'FIRMWARE_ARCHIVE_MANIFEST=$ARCHIVE_MANIFEST' "$WORKFLOW"
grep -Fq -- '--archive-manifest "${FIRMWARE_ARCHIVE_MANIFEST:-}"' "$WORKFLOW"
grep -Fq -- '--target-profile "$STOCK_DEVICE"' "$WORKFLOW"
grep -Fq -- '--output-mode "$OUTPUT_MODE"' "$WORKFLOW"
grep -Fq '${{ env.FIRMWARE_METADATA_PATH }}' "$WORKFLOW"

# The release is the durable download; a provenance file that only lives in a
# 14-day Actions artifact is not provenance for whoever downloads the ZIP later.
RELEASE="$ROOT/build/release.sh"
[[ -s "$RELEASE" ]] || { echo "FAIL: release script is missing." >&2; exit 1; }
grep -Fq 'upload_asset "$FIRMWARE_METADATA_PATH"' "$RELEASE" \
    || { echo "FAIL: the release does not attach the firmware provenance report." >&2; exit 1; }
grep -Fq 'Firmware provenance:' "$RELEASE" \
    || { echo "FAIL: the release body does not mention firmware provenance." >&2; exit 1; }

echo "PASS: firmware metadata report reads identity from build.prop, hashes archives from the directory or the pre-extraction manifest, refuses an unextracted firmware tree and malformed manifests, and warns on request/firmware disagreement (digest via local stub)."
