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
  echo "ZIP is missing or empty: $ZIP_PATH" >&2
  exit 1
fi

BUILD_TIME="${BUILD_TIME:-Unknown}"
CUSTOM_BUILD_ID="${CUSTOM_BUILD_ID:-${ROM_NAME} V${ROM_VERSION} [${PORTED_DEVICE_MODEL}]}"
BASE_FIRMWARE_VERSION="${VERSION:-Unknown}"
ANDROID_VERSION="${ANDROID_VERSION:-Unknown}"
ONE_UI_VERSION="${ONE_UI_VERSION:-Unknown}"
CPU_ABILIST="${CPU_ABILIST:-Unknown}"
FILE_SIZE="$(du -h "$ZIP_PATH" | cut -f1)"
MD5_SUM="$(md5sum "$ZIP_PATH" | awk '{print $1}')"
SHA256_SUM="$(sha256sum "$ZIP_PATH" | awk '{print $1}')"

UPLOAD_LOG="$(mktemp)"
trap 'rm -f "$UPLOAD_LOG"' EXIT
if ! bash "$SCRIPT_DIR/upload.sh" "$ZIP_PATH" >"$UPLOAD_LOG" 2>&1; then
  cat "$UPLOAD_LOG" >&2
  echo "GoFile upload failed." >&2
  exit 1
fi
GOFILE_LINK="$(grep -oE 'https://gofile\.io/d/[A-Za-z0-9]+' "$UPLOAD_LOG" | tail -n 1 || true)"
if [ -z "$GOFILE_LINK" ]; then
  cat "$UPLOAD_LOG" >&2
  echo "GoFile upload completed without a recognized download link." >&2
  exit 1
fi

echo "File uploaded here: $GOFILE_LINK"

INSTALLER_GOFILE_LINK=""
INSTALLER_SHA256=""
INSTALLER_FILE_SIZE=""
if [ -n "${INSTALLER_ZIP_PATH:-}" ]; then
  if [ ! -s "$INSTALLER_ZIP_PATH" ]; then
    echo "ZineROM recovery installer is missing or empty: $INSTALLER_ZIP_PATH" >&2
    exit 1
  fi
  INSTALLER_UPLOAD_LOG="$(mktemp)"
  if ! bash "$SCRIPT_DIR/upload.sh" "$INSTALLER_ZIP_PATH" >"$INSTALLER_UPLOAD_LOG" 2>&1; then
    cat "$INSTALLER_UPLOAD_LOG" >&2
    rm -f "$INSTALLER_UPLOAD_LOG"
    echo "ZineROM recovery installer GoFile upload failed." >&2
    exit 1
  fi
  INSTALLER_GOFILE_LINK="$(grep -oE 'https://gofile\.io/d/[A-Za-z0-9]+' "$INSTALLER_UPLOAD_LOG" | tail -n 1 || true)"
  rm -f "$INSTALLER_UPLOAD_LOG"
  if [ -z "$INSTALLER_GOFILE_LINK" ]; then
    echo "Installer upload completed without a recognized GoFile link." >&2
    exit 1
  fi
  INSTALLER_SHA256="$(sha256sum "$INSTALLER_ZIP_PATH" | awk '{print $1}')"
  INSTALLER_FILE_SIZE="$(du -h "$INSTALLER_ZIP_PATH" | cut -f1)"
  echo "ZineROM recovery installer uploaded here: $INSTALLER_GOFILE_LINK"
fi

RELEASE_BODY="$(cat <<EOF
#### Download
$GOFILE_LINK

#### ROM build
- ROM name: $ROM_NAME
- ROM version: $ROM_VERSION
- On-device build ID: $CUSTOM_BUILD_ID
- Ported device model: $PORTED_DEVICE_MODEL
- Target device profile: $STOCK_DEVICE
- Base device: $TARGET_DEVICE
- Base firmware version: $BASE_FIRMWARE_VERSION
- Android version: $ANDROID_VERSION
- One UI version: $ONE_UI_VERSION
- CPU ABI list: $CPU_ABILIST

#### Build details
- Filesystem: ${OUTPUT_FILESYSTEM:-Unknown}
- Compressed images: ${COMPRESS_IMG_TO_XZ:-Unknown}
- UI 8 tethering APEX: ${USE_UI_8_TETHERING_APEX:-Unknown}
- ZineROM Info app: ${ADD_ZINEROM_INFO_APP:-Unknown}
- ZinDeX app: ${ADD_ZINDEX_APP:-Unknown}
- Build time: $BUILD_TIME
- ZIP size: $FILE_SIZE
- MD5: $MD5_SUM
- SHA-256: $SHA256_SUM
EOF
)"

if [ -n "$INSTALLER_GOFILE_LINK" ]; then
  RELEASE_BODY="${RELEASE_BODY}

#### ZineROM recovery installer
- Download: ${INSTALLER_GOFILE_LINK}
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
# GitHub rejects single assets above 2 GiB; that is not fatal because the GoFile
# mirror above always carries the complete ZIP.
ASSET_LINES=""
ASSET_WARNINGS=""
upload_asset() {
  local file="$1"
  [ -s "$file" ] || return 0

  local name encoded response url
  name="$(basename "$file")"
  encoded="$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$name")"

  if response="$(curl --silent --show-error --fail-with-body \
      --request POST \
      --header "Authorization: Bearer ${TOKEN}" \
      --header "Content-Type: application/octet-stream" \
      --header "Accept: application/vnd.github+json" \
      --header "X-GitHub-Api-Version: 2022-11-28" \
      --data-binary "@${file}" \
      "https://uploads.github.com/repos/${GITHUB_REPOSITORY}/releases/${RELEASE_ID}/assets?name=${encoded}")"; then
    url="$(printf '%s' "$response" | jq -er '.browser_download_url' 2>/dev/null || true)"
    echo "Attached release asset: ${name} -> ${url:-unknown}"
    ASSET_LINES="${ASSET_LINES}
- \`${name}\`: ${url:-attached}"
  else
    echo "WARNING: GitHub refused the release asset ${name}; the GoFile mirror stays authoritative." >&2
    printf '%s\n' "$response" >&2 || true
    ASSET_WARNINGS="${ASSET_WARNINGS}
- \`${name}\`: not attached to the release (size limit); use the GoFile mirror."
  fi
}

upload_asset "$ZIP_PATH"
upload_asset "${ZIP_PATH}.sha256"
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
