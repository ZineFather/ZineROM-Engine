#!/usr/bin/env bash

set -Eeuo pipefail

: "${ZIP_PATH:?ZIP_PATH is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
: "${ROM_NAME:?ROM_NAME is required}"
: "${ROM_VERSION:?ROM_VERSION is required}"
: "${STOCK_DEVICE:?STOCK_DEVICE is required}"
: "${PORTED_DEVICE_MODEL:?PORTED_DEVICE_MODEL is required}"
: "${TARGET_DEVICE:?TARGET_DEVICE is required}"

TOKEN="${GIT_TOKEN:-${GITHUB_TOKEN:-}}"
if [ -z "$TOKEN" ]; then
  echo "No GitHub token available; cannot create release." >&2
  exit 1
fi
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ ! -s "$ZIP_PATH" ]; then
  echo "Selected output is missing or empty: $ZIP_PATH" >&2
  exit 1
fi

BUILD_TIME="${BUILD_TIME:-Unknown}"
CUSTOM_BUILD_ID="${CUSTOM_BUILD_ID:-${ROM_NAME} V${ROM_VERSION} [${PORTED_DEVICE_MODEL}]}"
BASE_FIRMWARE_VERSION="${VERSION:-Unknown}"
ANDROID_VERSION="${ANDROID_VERSION:-Unknown}"
ONE_UI_VERSION="${ONE_UI_VERSION:-Unknown}"
OUTPUT_MODE="${OUTPUT_MODE:-Unknown}"
COMPAT_REPORT_STATUS="not generated"
if [ -n "${COMPAT_REPORT_PATH:-}" ] && [ -s "$COMPAT_REPORT_PATH" ]; then
  COMPAT_REPORT_STATUS="attached as a release asset"
fi
FIRMWARE_PROVENANCE_STATUS="not generated"
if [ -n "${FIRMWARE_METADATA_PATH:-}" ] && [ -s "$FIRMWARE_METADATA_PATH" ]; then
  FIRMWARE_PROVENANCE_STATUS="attached as a release asset"
fi
CPU_ABILIST="${CPU_ABILIST:-Unknown}"
FILE_SIZE="$(du -h "$ZIP_PATH" | cut -f1)"
MD5_SUM="$(md5sum "$ZIP_PATH" | awk '{print $1}')"
SHA256_SUM="$(sha256sum "$ZIP_PATH" | awk '{print $1}')"

UPLOAD_LOG="$(mktemp)"
trap 'rm -f "$UPLOAD_LOG"' EXIT

# GoFile is a convenience mirror. A third-party outage must not turn a good
# build into a failed run: the GitHub release below is authoritative.
GOFILE_LINK=""
GOFILE_WARNING=""
if bash "$SCRIPT_DIR/upload.sh" "$ZIP_PATH" >"$UPLOAD_LOG" 2>&1; then
  GOFILE_LINK="$(grep -oE 'https://gofile\.io/d/[A-Za-z0-9]+' "$UPLOAD_LOG" | tail -n 1 || true)"
fi
if [ -n "$GOFILE_LINK" ]; then
  echo "File uploaded here: $GOFILE_LINK"
else
  cat "$UPLOAD_LOG" >&2 || true
  GOFILE_WARNING="GoFile mirror unavailable for this run; use the GitHub release assets."
  echo "WARNING: $GOFILE_WARNING" >&2
fi

INSTALLER_GOFILE_LINK=""
INSTALLER_SHA256=""
INSTALLER_FILE_SIZE=""
if [ -n "${INSTALLER_ZIP_PATH:-}" ]; then
  if [ ! -s "$INSTALLER_ZIP_PATH" ]; then
    echo "ZineROM recovery installer is missing or empty: $INSTALLER_ZIP_PATH" >&2
    exit 1
  fi
  INSTALLER_UPLOAD_LOG="$(mktemp)"
  if bash "$SCRIPT_DIR/upload.sh" "$INSTALLER_ZIP_PATH" >"$INSTALLER_UPLOAD_LOG" 2>&1; then
    INSTALLER_GOFILE_LINK="$(grep -oE 'https://gofile\.io/d/[A-Za-z0-9]+' "$INSTALLER_UPLOAD_LOG" | tail -n 1 || true)"
  fi
  rm -f "$INSTALLER_UPLOAD_LOG"
  if [ -z "$INSTALLER_GOFILE_LINK" ]; then
    echo "WARNING: the recovery installer could not be mirrored on GoFile; it is attached to the release when its size allows." >&2
  fi
  INSTALLER_SHA256="$(sha256sum "$INSTALLER_ZIP_PATH" | awk '{print $1}')"
  INSTALLER_FILE_SIZE="$(du -h "$INSTALLER_ZIP_PATH" | cut -f1)"
  if [ -n "$INSTALLER_GOFILE_LINK" ]; then
    echo "ZineROM recovery installer uploaded here: $INSTALLER_GOFILE_LINK"
  else
    echo "ZineROM recovery installer will be attached to the release."
  fi
fi

RELEASE_BODY="$(cat <<EOF
#### Download
${GOFILE_LINK:-The selected output is attached to this release when its size allows (GitHub rejects single assets above 2 GiB).}

#### ROM build
- Engine: ZineROM Engine
- ROM name: $ROM_NAME
- ROM version: $ROM_VERSION
- ROM version (independent property): ${ZINEROM_ROM_VERSION:-$ROM_VERSION}
- On-device build ID: $CUSTOM_BUILD_ID
- Original firmware display ID: ${ORIGINAL_FIRMWARE_DISPLAY_ID:-Unknown}
- Ported device model: $PORTED_DEVICE_MODEL
- Target profile: $STOCK_DEVICE
- Base device: $TARGET_DEVICE
- Base firmware version: $BASE_FIRMWARE_VERSION
- Android version: $ANDROID_VERSION
- One UI version: $ONE_UI_VERSION
- Output mode: $OUTPUT_MODE
- CPU ABI list: $CPU_ABILIST

#### Build details
- Filesystem: ${OUTPUT_FILESYSTEM:-Unknown}
- Compatibility report: $COMPAT_REPORT_STATUS
- Firmware provenance: $FIRMWARE_PROVENANCE_STATUS
- Compressed images: ${COMPRESS_IMG_TO_XZ:-Unknown}
- UI 8 tethering APEX: ${USE_UI_8_TETHERING_APEX:-Unknown}
- ZineROM Info app: ${ADD_ZINEROM_INFO_APP:-Unknown}
- ZinDeX app: ${ADD_ZINDEX_APP:-Unknown}
- Build time: $BUILD_TIME
- Build status: SUCCESSFUL (selected output exists and passed packaging validation)
- Source revision: ${GITHUB_SHA:-unknown}
- Actual device boot: NOT TESTED
- Hardware functionality: NOT TESTED
- Build logs: ${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID:-unknown}
- Output size: $FILE_SIZE
- MD5: $MD5_SUM
- SHA-256: $SHA256_SUM
EOF
)"
case "$OUTPUT_MODE" in
  "Three-Image Recovery ZIP")
    RELEASE_BODY="${RELEASE_BODY}

> This is a flashable recovery ZIP for system, product and system_ext. It uses the device-gated recovery installer with pre-write validation, partition-capacity checks, checksums, readback verification and logs. CI packaged it but did not flash a device."
    ;;
  "DSU System Image")
    RELEASE_BODY="${RELEASE_BODY}

> This is a DSU system-image candidate. Target kernel DSU configuration, metadata partition, userdata filesystem, free space and loader support remain unverified."
    ;;
  "Full Integrated Installer ZIP")
    RELEASE_BODY="${RELEASE_BODY}

> This is the device-gated recovery installer. CI packaged and validated it but did not flash a device."
    ;;
esac

if [ -n "$GOFILE_WARNING" ]; then
  RELEASE_BODY="${RELEASE_BODY}

> ${GOFILE_WARNING}"
fi

if [ -n "${INSTALLER_ZIP_PATH:-}" ]; then
  RELEASE_BODY="${RELEASE_BODY}

#### ZineROM recovery installer
- Download: ${INSTALLER_GOFILE_LINK:-attached to this release}
- File: $(basename "$INSTALLER_ZIP_PATH")
- Size: ${INSTALLER_FILE_SIZE}
- SHA-256: ${INSTALLER_SHA256}
- Contents: raw system.img and product.img. The installer validates the model, the active slot, image magic, and partition capacity before writing, then reads every partition back and compares SHA-256."
fi

TAG_PREFIX="$(printf '%s' "${ROM_NAME}-${PORTED_DEVICE_MODEL}-V${ROM_VERSION}" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9._-]+/-/g; s/^-+|-+$//g')"
TAG_SUFFIX="${GITHUB_RUN_ID:-$(date -u +%Y%m%d%H%M%S)}"
TAG_NAME="${TAG_PREFIX}-${TAG_SUFFIX}"
RELEASE_NAME="${ROM_NAME} V${ROM_VERSION} [${PORTED_DEVICE_MODEL}]"
JSON_BODY="$(printf '%s' "$RELEASE_BODY" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')"
JSON_NAME="$(printf '%s' "$RELEASE_NAME" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    printf '# %s\n\n' "$RELEASE_NAME"
    printf '%s\n\n' "$RELEASE_BODY"
  } >> "$GITHUB_STEP_SUMMARY"
fi

RELEASE_JSON="$(curl --silent --show-error --fail-with-body \
  --request POST "https://api.github.com/repos/${GITHUB_REPOSITORY}/releases" \
  --header "Authorization: Bearer ${TOKEN}" \
  --header "Accept: application/vnd.github+json" \
  --header "X-GitHub-Api-Version: 2022-11-28" \
  --header "Content-Type: application/json" \
  --data "{\"tag_name\":\"${TAG_NAME}\",\"name\":${JSON_NAME},\"body\":${JSON_BODY},\"draft\":false,\"prerelease\":false}")"
RELEASE_URL="$(printf '%s' "$RELEASE_JSON" | jq -er '.html_url')"
RELEASE_ID="$(printf '%s' "$RELEASE_JSON" | jq -er '.id')"
echo "GitHub release created: $RELEASE_URL"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf '\n[Open GitHub release](%s)\n' "$RELEASE_URL" >> "$GITHUB_STEP_SUMMARY"
fi

# ---------------------------------------------------------------- release assets
# GitHub rejects single assets above 2 GiB; that is not fatal, because the GoFile
# mirror or the workflow artifact still carries the complete ZIP.
ASSET_LINES=""
ASSET_WARNINGS=""
OUTPUT_ASSET_UPLOADED=false

# GitHub's hard limit is 2 GiB per release asset (2147483648 bytes). Refuse
# larger files up front instead of streaming gigabytes and failing at the end.
GITHUB_ASSET_LIMIT=2147483648

upload_asset() {
  local file="$1"
  [ -s "$file" ] || return 0

  local name encoded response url size
  name="$(basename "$file")"
  encoded="$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$name")"
  size="$(wc -c < "$file" | tr -d '[:space:]')"

  if [ "$size" -ge "$GITHUB_ASSET_LIMIT" ]; then
    echo "WARNING: ${name} ($(du -h "$file" | cut -f1)) exceeds GitHub's 2 GiB per-asset limit; not attaching it to the release." >&2
    ASSET_WARNINGS="${ASSET_WARNINGS}
- \`${name}\`: $(du -h "$file" | cut -f1), above GitHub's 2 GiB asset limit; download it from the mirror above."
    return 0
  fi

  # --upload-file streams from disk; --data-binary would load the whole file
  # into curl's memory and die on multi-gigabyte images.
  if response="$(curl --silent --show-error --fail-with-body \
      --request POST \
      --header "Authorization: Bearer ${TOKEN}" \
      --header "Content-Type: application/octet-stream" \
      --header "Accept: application/vnd.github+json" \
      --header "X-GitHub-Api-Version: 2022-11-28" \
      --upload-file "$file" \
      "https://uploads.github.com/repos/${GITHUB_REPOSITORY}/releases/${RELEASE_ID}/assets?name=${encoded}")"; then
    url="$(printf '%s' "$response" | jq -er '.browser_download_url' 2>/dev/null || true)"
    echo "Attached release asset: ${name} -> ${url:-unknown}"
    if [ "$file" = "$ZIP_PATH" ]; then OUTPUT_ASSET_UPLOADED=true; fi
    ASSET_LINES="${ASSET_LINES}
- \`${name}\`: ${url:-attached}"
  else
    echo "WARNING: GitHub refused the release asset ${name}; the GoFile mirror stays authoritative." >&2
    printf '%s\n' "$response" >&2 || true
    ASSET_WARNINGS="${ASSET_WARNINGS}
- \`${name}\`: not attached to the release; use the mirror above."
  fi
}

upload_asset "$ZIP_PATH"
upload_asset "${ZIP_PATH}.sha256"
if [ -n "${COMPAT_REPORT_PATH:-}" ] && [ -s "$COMPAT_REPORT_PATH" ]; then
  upload_asset "$COMPAT_REPORT_PATH"
fi
# The provenance record names the exact firmware archive (SHA-256) and package
# mode behind this ZIP. It must survive alongside the ZIP, not only in a
# short-lived Actions artifact.
if [ -n "${FIRMWARE_METADATA_PATH:-}" ] && [ -s "$FIRMWARE_METADATA_PATH" ]; then
  upload_asset "$FIRMWARE_METADATA_PATH"
fi
if [ -n "${INSTALLER_ZIP_PATH:-}" ]; then
  upload_asset "$INSTALLER_ZIP_PATH"
  upload_asset "${INSTALLER_ZIP_PATH}.sha256"
fi

if [ -n "$ASSET_LINES$ASSET_WARNINGS" ] && [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    printf '\n#### Release assets\n'
    [ -z "$ASSET_LINES" ] || printf '%s\n' "$ASSET_LINES"
    [ -z "$ASSET_WARNINGS" ] || printf '%s\n' "$ASSET_WARNINGS"
  } >> "$GITHUB_STEP_SUMMARY"
fi

if [ -n "$GOFILE_LINK" ] || [ "$OUTPUT_ASSET_UPLOADED" = "true" ] || [ "${OUTPUT_ARTIFACT_AVAILABLE:-false}" = "true" ]; then
  echo "Selected output is downloadable from a release, mirror, or Actions artifact."
else
  echo "::error title=No downloadable output::GoFile, GitHub release assets, and the Actions artifact all failed."
  exit 1
fi
