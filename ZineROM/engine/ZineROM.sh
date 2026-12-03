#!/bin/bash

###################################################################################################

# QT DIR
QT_DIR="$(pwd)"
export ZINEROM_DIR="${ZINEROM_DIR:-$QT_DIR/ZineROM}"

# Binary
export lpmake="$QT_DIR/ZineROM/tools/lp/lpmake"
export lpunpack="$QT_DIR/ZineROM/tools/lp/lpunpack"
export make_ext4fs="$QT_DIR/ZineROM/tools/ext4/make_ext4fs"
export samloader="$QT_DIR/ZineROM/tools/samloader/samloader"
export make_f2fs="$QT_DIR/ZineROM/tools/f2fs-tools/mkfs.f2fs"
export sload_f2fs="$QT_DIR/ZineROM/tools/f2fs-tools/sload.f2fs"
export omc_decoder="$QT_DIR/ZineROM/tools/java/omc-decoder.jar"
export mkfs_erofs="$QT_DIR/ZineROM/tools/erofs-utils/mkfs.erofs"
export extract_erofs="$QT_DIR/ZineROM/tools/erofs-utils/extract.erofs"
export imgextractor_py="$QT_DIR/ZineROM/tools/py_scripts/imgextractor.py"

chmod +x "$lpmake"
chmod +x "$lpunpack"
chmod +x "$samloader"
chmod +x "$make_f2fs"
chmod +x "$sload_f2fs"
chmod +x "$mkfs_erofs"
chmod +x "$make_ext4fs"
chmod +x "$extract_erofs"

# Resolve the target folder for a profile id (e.g. SM-A155F) or a short target
# name (e.g. A15). Prints the directory and returns non-zero when unknown.
RESOLVE_TARGET_DIR() {
    local KEY="$1"
    local BASE="${DEVICES_DIR:-$(pwd)/target}"
    local REGISTRY="${ZINEROM_DIR:-$(pwd)/ZineROM}/configs/targets.conf"

    if [ -z "$KEY" ] || [ "$KEY" = "None" ]; then
        return 1
    fi

    if [ -d "$BASE/$KEY" ]; then
        printf '%s\n' "$BASE/$KEY"
        return 0
    fi

    if [ -f "$REGISTRY" ]; then
        local FOLDER
        FOLDER="$(awk -F'|' -v k="$KEY" '$1 == k || $2 == k { print $1; exit }' "$REGISTRY")"
        if [ -n "$FOLDER" ] && [ -d "$BASE/$FOLDER" ]; then
            printf '%s\n' "$BASE/$FOLDER"
            return 0
        fi
    fi

    return 1
}

# Copy the maintainer-supplied boot/shutdown animations of a target into the
# image. A missing file is never an error: the stock animation from the base
# firmware is kept and nothing is generated or downloaded in its place.
APPLY_BOOT_ANIMATIONS() {
    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <TARGET_DIR> <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local TARGET_DIR="$1"
    local EXTRACTED_FIRM_DIR="$2"
    local SRC="$TARGET_DIR/media/bootanimation"
    local DEST="$EXTRACTED_FIRM_DIR/system/system/media"
    local FILE=""
    local INSTALLED=0

    echo " "
    echo "- Boot animations for $(basename "$TARGET_DIR"):"

    if [ ! -d "$SRC" ]; then
        echo "  - No media/bootanimation folder; stock animations kept."
        return 0
    fi

    for FILE in bootanimation.zip shutdownanimation.zip; do
        if [ ! -f "$SRC/$FILE" ]; then
            echo "  - $FILE not supplied; stock animation kept."
            continue
        fi
        if [ ! -s "$SRC/$FILE" ]; then
            echo "  - Error: $SRC/$FILE is empty." >&2
            return 1
        fi
        if command -v unzip >/dev/null 2>&1 && ! unzip -tqq "$SRC/$FILE" >/dev/null 2>&1; then
            echo "  - Error: $SRC/$FILE is not a valid ZIP archive." >&2
            return 1
        fi
        mkdir -p "$DEST"
        cp -f "$SRC/$FILE" "$DEST/$FILE"
        echo "  - Installed custom $FILE -> /system/media/$FILE"
        INSTALLED=$((INSTALLED + 1))
    done

    if [ "$INSTALLED" -eq 0 ]; then
        echo "  - No custom animations present; stock animations kept."
    fi

    return 0
}

source "$(pwd)/ZineROM/engine/debloat.sh"
source "$(pwd)/ZineROM/engine/git_utils.sh"


DOWNLOAD_FIRMWARE() {
    echo " "

    if [ "$#" -lt 3 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <MODEL> <CSC> <DOWNLOAD_DIRECTORY> [VERSION] [SOURCE_MODE] [DIRECT_URL]"
        return 1
    fi

    local MODEL="$1"
    local CSC="$2"
    local DOWN_DIR="${3}/$MODEL"
    local VERSION="${4:-}"
    local SOURCE_MODE="${5:-auto}"
    local DIRECT_URL="${6:-}"
    local CACHE_ROOT="${ZINEROM_FIRMWARE_CACHE_DIR:-}"
    local CACHE_KEY="" CACHE_DIR="" CACHE_FILE=""

    case "${SOURCE_MODE,,}" in
        auto)
            if [[ ! "$CSC" =~ ^[A-Za-z0-9]{3}$ ]]; then
                DIRECT_URL="${DIRECT_URL:-$CSC}"
            fi
            ;;
        samloader)
            ;;
        samfw|"samfw direct link"|direct|direct-url)
            DIRECT_URL="${DIRECT_URL:-$CSC}"
            if [[ -z "$DIRECT_URL" ]]; then
                echo "Error: provide a direct HTTPS firmware-file URL for SamFW mode." >&2
                return 1
            fi
            ;;
        *)
            echo "Error: firmware source must be Samloader or SamFW Direct Link." >&2
            return 1
            ;;
    esac

    rm -rf "$DOWN_DIR"
    mkdir -p "$DOWN_DIR"

    if [[ -n "$DIRECT_URL" ]]; then
        if [[ "${SOURCE_MODE,,}" == "samloader" ]]; then
            echo "Error: Direct URL provided while firmware source is Samloader; choose SamFW Direct Link instead." >&2
            return 1
        fi
        if [[ "$DIRECT_URL" != https://* ]] || [[ "$DIRECT_URL" == *$'\n'* ]] || [[ "$DIRECT_URL" == *$'\r'* ]]; then
            echo "Error: SamFW Direct Link mode requires a direct HTTPS firmware-file URL." >&2
            return 1
        fi

        local URL_PATH="${DIRECT_URL%%\?*}"
        URL_PATH="${URL_PATH%%\#*}"
        local FILE_NAME="$(basename -- "$URL_PATH")"
        if [[ -z "$FILE_NAME" || "$FILE_NAME" == "." || "$FILE_NAME" == "/" ]]; then
            FILE_NAME="${MODEL}_firmware.zip"
        fi
        local CACHE_URL_ID="${DIRECT_URL%%\?*}"
        CACHE_URL_ID="${CACHE_URL_ID%%\#*}"
        CACHE_KEY="$(printf '%s' "$MODEL|$VERSION|direct|$CACHE_URL_ID" | sha256sum | awk '{print $1}')"
        CACHE_DIR="$CACHE_ROOT/$MODEL/$CACHE_KEY"
        CACHE_FILE="$CACHE_DIR/$FILE_NAME"
        local DOWNLOAD_PATH="$DOWN_DIR/$FILE_NAME"
        local DOWNLOAD_TEMP="$DOWNLOAD_PATH.part"

        if [[ -n "$CACHE_ROOT" && -s "$CACHE_FILE" ]]; then
            cp -f -- "$CACHE_FILE" "$DOWNLOAD_PATH"
            echo "Firmware cache hit: $MODEL / ${VERSION:-URL-pinned}."
        else
            if ! command -v curl >/dev/null 2>&1; then
                echo "Error: curl is required to download a direct HTTPS firmware link." >&2
                return 1
            fi
            echo "Downloading direct HTTPS firmware file for $MODEL (URL hidden)."
            if ! curl --fail --location --silent --show-error --retry 3 \
                --connect-timeout 30 --output "$DOWNLOAD_TEMP" "$DIRECT_URL"; then
                rm -f -- "$DOWNLOAD_TEMP"
                echo "Error: direct firmware download failed." >&2
                return 1
            fi
            if [[ ! -s "$DOWNLOAD_TEMP" ]]; then
                rm -f -- "$DOWNLOAD_TEMP"
                echo "Error: direct firmware URL returned an empty file." >&2
                return 1
            fi
            mv -- "$DOWNLOAD_TEMP" "$DOWNLOAD_PATH"
            if [[ -n "$CACHE_ROOT" ]]; then
                mkdir -p "$CACHE_DIR"
                cp -f -- "$DOWNLOAD_PATH" "$CACHE_FILE"
            fi
        fi
        if [ -n "${GITHUB_ENV:-}" ]; then
            printf 'VERSION=%s\n' "${VERSION:-$FILE_NAME}" >> "$GITHUB_ENV"
        fi
        echo "Direct firmware ready: $(basename -- "$DOWNLOAD_PATH") ($(du -m "$DOWNLOAD_PATH" | awk '{print $1}') MB)."
        return 0
    fi

    if [[ ! "$CSC" =~ ^[A-Za-z0-9]{3}$ ]]; then
        echo "Error: Samloader mode requires a three-character Samsung CSC/region code." >&2
        return 1
    fi

    echo -e "======================================"
    echo -e "  Samsung FW Downloader   "
    echo -e "======================================"
    echo -e "MODEL: $MODEL | CSC: $CSC"

    if [ -z "$VERSION" ]; then
        VERSION=$("$samloader" check-update --model "$MODEL" --region "$CSC")
        if [ $? -ne 0 ] || [ -z "$VERSION" ]; then
            echo "⛔️ MODEL/CSC not valid or no update found." >&2
            echo "   - Check the model and CSC, or provide a pinned firmware version." >&2
            return 1
        fi
    fi

    if [ -n "${GITHUB_ENV:-}" ]; then
        echo "VERSION=$VERSION" >> "$GITHUB_ENV"
    fi

    local VERSION_FILE="${VERSION//\//_}"
    local SAMLOADER_OUT="$DOWN_DIR/${VERSION_FILE}.zip"
    CACHE_KEY="$(printf '%s' "$MODEL|$CSC|$VERSION|samloader" | sha256sum | awk '{print $1}')"
    CACHE_DIR="$CACHE_ROOT/$MODEL/$CACHE_KEY"
    CACHE_FILE="$CACHE_DIR/${VERSION_FILE}.zip"

    if [[ -n "$CACHE_ROOT" && -s "$CACHE_FILE" ]]; then
        cp -f -- "$CACHE_FILE" "$SAMLOADER_OUT"
        echo "Firmware cache hit: $MODEL / $VERSION / $CSC."
    else
        if ! "$samloader" download --model "$MODEL" --region "$CSC" --version "$VERSION" --out-file "$SAMLOADER_OUT"; then
            echo "⛔️ Download failed. Check MODEL/CSC or use a direct firmware link." >&2
            return 1
        fi
        if [ ! -s "$SAMLOADER_OUT" ]; then
            echo "Samloader reported success but produced no firmware archive: $SAMLOADER_OUT" >&2
            return 1
        fi
        if [[ -n "$CACHE_ROOT" ]]; then
            mkdir -p "$CACHE_DIR"
            cp -f -- "$SAMLOADER_OUT" "$CACHE_FILE"
        fi
    fi

    find "$DOWN_DIR" -type f -name "*.zip.enc*" -delete
    local file_size
    file_size=$(du -m "$SAMLOADER_OUT" 2>/dev/null | awk '{print $1}')
    echo "Firmware Size: ${file_size:-unknown} MB"
}

CHECK_FILE() {
    if [ ! -f "$1" ]; then
        echo -e "[!] File not found: $1"
        echo -e "- Skipping..."
        return 1
    fi
    return 0
}


REMOVE_LINE() {
    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <TARGET_LINE> <TARGET_FILE>"
        return 1
    fi

    local LINE="$1"
    local FILE="$2"

    echo -e "- Deleting $LINE from $FILE"
    grep -vxF "$LINE" "$FILE" > "$FILE.tmp" && mv "$FILE.tmp" "$FILE"
}


GET_PROP() {
    if [ "$#" -ne 3 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> <PARTITION> <PROP>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local PARTITION="$2"
    local PROP="$3"

    case "$PARTITION" in
        system)
            FILE="${EXTRACTED_FIRM_DIR}/system/system/build.prop"
            ;;
        vendor)
            FILE="${EXTRACTED_FIRM_DIR}/vendor/build.prop"
            ;;
        product)
            FILE="${EXTRACTED_FIRM_DIR}/product/etc/build.prop"
            ;;
        system_ext)
            FILE="${EXTRACTED_FIRM_DIR}/system_ext/etc/build.prop"
            ;;
        odm)
            FILE="${EXTRACTED_FIRM_DIR}/odm/etc/build.prop"
            ;;
        *)
            echo -e "Unknown partition: $PARTITION"
            return 0
            ;;
    esac

    if [ ! -f "$FILE" ]; then
        echo -e "- File not found: $FILE"
        return 0
    fi

    local VALUE=$(grep -m1 "^${PROP}=" "$FILE" | cut -d'=' -f2-)

    if [ -z "$VALUE" ]; then
        return 0
    fi

    echo -e "$VALUE"
}


GET_FF_VALUE() {
    local KEY="$1"
    local FILE="$2"

    awk -F'[<>]' -v key="$KEY" '
        $2 == key { print $3; exit }
    ' "$FILE"
}


DETECT_FILESYSTEM() {
    local imgfile="$1"

    [ ! -f "$imgfile" ] && {
        echo "unknown"
        return 1
    }

    local fstype=$(blkid -o value -s TYPE "$imgfile" 2>/dev/null)
    [ -z "$fstype" ] && fstype=$(file -b "$imgfile" 2>/dev/null)

    case "$fstype" in
        *"Android sparse image"*)
            echo "sparse"
            ;;
        *"ext2"*)
            echo "ext2"
            ;;
        *"ext3"*)
            echo "ext3"
            ;;
        *"ext4"*)
            echo "ext4"
            ;;
        *"f2fs"*|*"F2FS"*)
            echo "f2fs"
            ;;
        *"erofs"*|*"EROFS"*)
            echo "erofs"
            ;;
        *"squashfs"*|*"Squashfs"*)
            echo "squashfs"
            ;;
        *"LZ4 compressed"*)
            echo "lz4"
            ;;
        *)
            echo "unknown"
            ;;
    esac
}


EXTRACT_FIRMWARE() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <FIRMWARE_DIRECTORY>"
        return 1
    fi

    local FIRM_DIR="$1"

    echo -e "Extracting downloaded firmware."

	if [ ! -d "$FIRM_DIR" ]; then
        echo -e "- Directory not found: $FIRM_DIR"
        exit
    fi

# For extension less file
for file in "$FIRM_DIR"/*; do
    [ -f "$file" ] || continue

    case "$(basename "$file")" in
        *.*) continue ;;
    esac

    7z x -y -bd -bsp1 -o"$FIRM_DIR" "$file"
done

    # ---- ZIP ----
    for file in "$FIRM_DIR"/*.zip; do
        [ -e "$file" ] || continue

        echo -e "Extracting zip: $(basename "$file")"
        7z x -y -bd -bsp1 -o"$FIRM_DIR" "$file"

        rm -f "$file"
    done

    # remove unwanted archives before extraction
    rm -f "$FIRM_DIR"/BL_*.tar.md5
    rm -f "$FIRM_DIR"/CP_*.tar.md5
    rm -f "$FIRM_DIR"/HOME_CSC_*.tar.md5
	rm -f "$FIRM_DIR"/USERDATA_*.tar.md5

    # ---- XZ ----
    for file in "$FIRM_DIR"/*.xz; do
        [ -e "$file" ] || continue

        echo -e "Extracting xz: $(basename "$file")"
        7z x -y -bd -bsp1 -o"$FIRM_DIR" "$file"

        rm -f "$file"
    done

    # ---- RENAME .MD5 -> .TAR ----
    for file in "$FIRM_DIR"/*.md5; do
        [ -e "$file" ] || continue

        mv -- "$file" "${file%.md5}"
    done

    # ---- TAR ----
    for file in "$FIRM_DIR"/*.tar; do
        [ -e "$file" ] || continue

        echo -e "Extracting tar: $(basename "$file")"

        tar -xf "$file" -C "$FIRM_DIR"

        # remove only samsung firmware tar archives
        case "$(basename "$file")" in
            AP_*|BL_*|CP_*|CSC_*|HOME_CSC_*)
                rm -f "$file"
                ;;
        esac
    done

    # ---- REMOVE UNWANTED LZ4 FILES ----
    rm -rf \
        "$FIRM_DIR/meta-data" \
        "$FIRM_DIR"/*.txt \
        "$FIRM_DIR"/*.pit \
        "$FIRM_DIR"/*.bin \
        "$FIRM_DIR"/cache.img.lz4 \
        "$FIRM_DIR"/dtbo.img.lz4 \
        "$FIRM_DIR"/efuse.img.lz4 \
        "$FIRM_DIR"/gz-verified.img.lz4 \
        "$FIRM_DIR"/lk-verified.img.lz4 \
        "$FIRM_DIR"/md1img.img.lz4 \
        "$FIRM_DIR"/md_udc.img.lz4 \
        "$FIRM_DIR"/misc.bin.lz4 \
        "$FIRM_DIR"/omr.img.lz4 \
        "$FIRM_DIR"/param.bin.lz4 \
        "$FIRM_DIR"/preloader.img.lz4 \
        "$FIRM_DIR"/recovery.img.lz4 \
        "$FIRM_DIR"/scp-verified.img.lz4 \
        "$FIRM_DIR"/spmfw-verified.img.lz4 \
        "$FIRM_DIR"/sspm-verified.img.lz4 \
        "$FIRM_DIR"/tee-verified.img.lz4 \
        "$FIRM_DIR"/tzar.img.lz4 \
        "$FIRM_DIR"/up_param.bin.lz4 \
        "$FIRM_DIR"/userdata.img.lz4 \
        "$FIRM_DIR"/vbmeta.img.lz4 \
        "$FIRM_DIR"/vbmeta_system.img.lz4 \
        "$FIRM_DIR"/audio_dsp-verified.img.lz4 \
        "$FIRM_DIR"/cam_vpu1-verified.img.lz4 \
        "$FIRM_DIR"/cam_vpu2-verified.img.lz4 \
        "$FIRM_DIR"/cam_vpu3-verified.img.lz4 \
        "$FIRM_DIR"/dpm-verified.img.lz4 \
        "$FIRM_DIR"/init_boot.img.lz4 \
        "$FIRM_DIR"/mcupm-verified.img.lz4 \
        "$FIRM_DIR"/pi_img-verified.img.lz4 \
        "$FIRM_DIR"/uh.bin.lz4 \
        "$FIRM_DIR"/vendor_boot.img.lz4 \
        "$FIRM_DIR"/ssu.img.lz4

    # ---- LZ4 ----
    for file in "$FIRM_DIR"/*.lz4; do
        [ -e "$file" ] || continue

        echo -e "Extracting lz4: $(basename "$file")"

        lz4 -d "$file" "${file%.lz4}"

        rm -f "$file"
    done

    echo -e "Firmware Extraction complete."
}


EXTRACT_SUPER_IMG() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <FIRMWARE_DIRECTORY>"
        return 1
    fi

    local FIRM_DIR="$1"

    if [ -f "$FIRM_DIR/super.img" ]; then
        echo -e "Extracting super.img"
        if [ "$(DETECT_FILESYSTEM "$FIRM_DIR/super.img")" = "sparse" ]; then
		    echo -e "Converting to raw super.img"
            simg2img "$FIRM_DIR/super.img" "$FIRM_DIR/super_raw.img"
            rm -f "$FIRM_DIR/super.img"
            mv -f "$FIRM_DIR/super_raw.img" "$FIRM_DIR/super.img"
        fi

        echo "- Extracting partitions from super.img"
        "$lpunpack" "$FIRM_DIR/super.img" "$FIRM_DIR" || return 1
        rm -f "$FIRM_DIR/super.img"

        echo -e "- super.img extraction complete"

    else
        echo -e "No super.img found."
    fi
}


PREPARE_PARTITIONS() {
    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

    echo -e "Preparing partitions. $STOCK_DEVICE"
    local STOCK_DEVICE_DIR
    STOCK_DEVICE_DIR="$(RESOLVE_TARGET_DIR "$STOCK_DEVICE")" || true
	
	if [ ! -d "$EXTRACTED_FIRM_DIR" ]; then
        echo -e "- Directory not found: $EXTRACTED_FIRM_DIR"
        return 1
    fi

    if [ -z "$STOCK_DEVICE" ] || [ "$STOCK_DEVICE" = "None" ]; then
        local BUILD_PARTITIONS="odm,odm_dlkm,product,system,system_ext,system_dlkm,vendor,vendor_dlkm,optics"
	else
	    local BUILD_PARTITIONS="product,system_ext,system"
    fi

    # Vendor partition inclusion is an explicit per-device declaration
    # (VENDOR=include in target/<Short>/profile.conf). Only the declared
    # images are kept here; vendor-inclusion.sh verifies the extracted
    # firmware identity after extraction and blocks the build otherwise.
    local VENDOR_KEEP=""
    if [ -n "${TARGET_DEVICE:-}" ]; then
        VENDOR_KEEP="$(bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/vendor-inclusion.sh" --partitions "$TARGET_DEVICE" 2>/dev/null || true)"
    fi
    for declared_partition in $VENDOR_KEEP; do
        BUILD_PARTITIONS+=",${declared_partition}"
    done

    if [ -n "$STOCK_DEVICE" ] && [ -f "${STOCK_DEVICE_DIR}/config" ]; then
        local STOCK_HAS_AB_SLOT="$(grep -m1 '^STOCK_HAS_AB_SLOT=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
    fi

	# Delete empty b slot images
    find "$EXTRACTED_FIRM_DIR" -type f -name '*_b.img' -size 0c -exec rm -rf {} +

    for img in "$EXTRACTED_FIRM_DIR"/*_a.img; do
        [ -f "$img" ] || continue

        new="${img%_a.img}.img"
        mv -f "$img" "$new"
    done

    IFS=',' read -r -a KEEP <<< "$BUILD_PARTITIONS"

    for i in "${!KEEP[@]}"; do
        KEEP[$i]=$(echo -e "${KEEP[$i]}" | xargs)
    done

    shopt -s nullglob dotglob

    for item in "$EXTRACTED_FIRM_DIR"/*; do
        base=$(basename "$item")

        [[ "$base" == *.img ]] && base="${base%.img}"

        keep_this=0
        for k in "${KEEP[@]}"; do
            [[ "$k" == "$base" ]] && keep_this=1 && break
        done

        if [[ $keep_this -eq 0 ]]; then
            rm -rf -- "$item"
        fi
    done

    shopt -u nullglob dotglob
}


EXTRACT_FIRMWARE_IMG() {
    echo " "

    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> all|img_name"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local MODE="$2"

    if ! ls "$EXTRACTED_FIRM_DIR"/*.img >/dev/null 2>&1; then
        echo -e "No .img files found in: $EXTRACTED_FIRM_DIR"
        return 0
    fi

    echo -e "Extracting images from: $EXTRACTED_FIRM_DIR"

    extract_img() {
        local imgfile="$1"

        [ -e "$imgfile" ] || return

        local img_name="$(basename "$imgfile")"

        if [[ "$img_name" == "boot.img" || "$img_name" == "recovery.img" ]]; then
            echo -e "- Skipping $img_name"
            return
        fi

        local partition="$(basename "${imgfile%.img}")"
        local ORG_IMG_SIZE=$(stat -c%s -- "$imgfile")

        local fstype=$(DETECT_FILESYSTEM "$imgfile")
        if [ "$fstype" = "sparse" ]; then
            echo -e "$partition.img is SPARSE. Converting to raw img."

            local tmp_raw="${imgfile}.raw"

            if ! simg2img "$imgfile" "$tmp_raw" >/dev/null 2>&1; then
                echo -e "Failed to convert sparse image: $img_name"
                return
            fi

            if [ ! -f "$tmp_raw" ]; then
                echo -e "- Sparse conversion output missing: $tmp_raw"
                return
            fi

            rm -f "$imgfile"
            mv "$tmp_raw" "$imgfile"
        fi

        local fstype=$(DETECT_FILESYSTEM "$imgfile")

        case "$fstype" in
            ext4)
                echo " "
                echo -e "$partition.img Detected ext4. Size: $ORG_IMG_SIZE bytes. Extracting..."
				rm -rf "${EXTRACTED_FIRM_DIR}/$partition"
                python3 "$imgextractor_py" "$imgfile" "$EXTRACTED_FIRM_DIR"
                ;;

            erofs)
                echo " "
                echo -e "$partition.img Detected erofs. Size: $ORG_IMG_SIZE bytes. Extracting..."
				rm -rf "${EXTRACTED_FIRM_DIR}/$partition"
                "$extract_erofs" -i "$imgfile" -x -f -o "$EXTRACTED_FIRM_DIR" >/dev/null 2>&1
                ;;

            f2fs)
                echo " "
                echo -e "$partition.img Detected f2fs. Size: $ORG_IMG_SIZE bytes. Extracting..."
                bash "$QT_DIR/ZineROM/engine/extract_img.sh" "$imgfile" "$EXTRACTED_FIRM_DIR"
                ;;

            *)
                echo -e "- $img_name unsupported filesystem type: ($fstype), skipping"
                ;;
        esac
    }

    if [ "$MODE" = "all" ]; then
	    PREPARE_PARTITIONS "$EXTRACTED_FIRM_DIR"
        for imgfile in "$EXTRACTED_FIRM_DIR"/*.img; do
            [ -e "$imgfile" ] || continue
            extract_img "$imgfile"
        done

	    if [ "${GITHUB_ACTIONS}" = "true" ]; then
            rm -f "$EXTRACTED_FIRM_DIR"/*.img
        fi

    else
        local TARGET_IMG="${EXTRACTED_FIRM_DIR}/$MODE"

        if [ ! -f "$TARGET_IMG" ]; then
            echo -e "- Image not found: $TARGET_IMG"
            return 0
        fi

        extract_img "$TARGET_IMG"
    fi

    chmod -R u+rwX "$EXTRACTED_FIRM_DIR"
}


DISABLE_FBE() {
    local EXTRACTED_FIRM_DIR="$1"

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIRECTORY>"
        return 1
    fi

    if [ ! -d "${EXTRACTED_FIRM_DIR}/vendor/etc" ]; then
        return 0
    fi

    local fstab_files=$(grep -lr 'fileencryption' "${EXTRACTED_FIRM_DIR}/vendor/etc" 2>/dev/null)

    for i in $fstab_files; do
        if [ -f "$i" ]; then
            echo -e "- Disabling file-based encryption (FBE) for /data."
            echo -e "- Found $i."
            sed -i -e 's/^\([^#].*\)fileencryption=[^,]*\(.*\)$/# &\n\1encryptable\2/g' "$i"
        fi
    done
}


DISABLE_FDE() {
    local EXTRACTED_FIRM_DIR="$1"

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIRECTORY>"
        return 1
    fi

    if [ ! -d "${EXTRACTED_FIRM_DIR}/vendor/etc" ]; then
        return 0
    fi

    local fstab_files=$(grep -lr 'forceencrypt' "${EXTRACTED_FIRM_DIR}/vendor/etc" 2>/dev/null)

    for i in $fstab_files; do
        if [ -f "$i" ]; then
            echo -e "- Disabling full-disk encryption (FDE) for /data..."
            echo -e "- Found $i."
            md5=$(md5 "$i")
            sed -i -e 's/^\([^#].*\)forceencrypt=[^,]*\(.*\)$/# &\n\1encryptable\2/g' "$i"
            file_changed "$i" "$md5"
        fi
    done
}


INSTALL_FRAMEWORK() {
    echo " "

    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <APKTOOL_JAR_DIR> <framework-res.apk>"
        return 1
    fi

	local APKTOOL="$1"
    local framework_apk="$2"

	echo -e "Installing: $framework_apk"

	if [ ! -f "$framework_apk" ]; then
        echo -e "- File not found: $framework_apk"
        return 0
    fi

    java -jar "$APKTOOL" install-framework "$framework_apk"
}


DECOMPILE() {
    echo " "

    if [ "$#" -ne 4 ]; then
        echo -e "Usage: DECOMPILE <APKTOOL_JAR_DIR> <FRAMEWORK_DIR> <FILE> <DECOMPILE_DIR>"
        return 1
    fi

	local APKTOOL="$1"
	local FRAMEWORK_DIR="$2"
    local FILE="$3"
    local DECOMPILE_DIR="$4"
    local BASENAME="$(basename "${FILE%.*}")"
    local OUT="$DECOMPILE_DIR/$BASENAME"

    echo -e "Decompiling: $FILE"

	if [ ! -f "$FILE" ]; then
        echo -e "- File not found: $FILE"
        return 1
    fi

	rm -rf "$OUT"
    java -jar "$APKTOOL" d --force --frame-path "$FRAMEWORK_DIR" --match-original "$FILE" -o "$OUT"
}


RECOMPILE() {
    echo " "

	if [ "$#" -ne 4 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <APKTOOL_JAR_DIR> <FRAMEWORK_DIR> <DECOMPILED_DIR> <RECOMPILE_DIR>"
        return 1
    fi

	local APKTOOL="$1"
	local FRAMEWORK_DIR="$2"
	local DECOMPILED_DIR="$3"
    local RECOMPILE_DIR="$4"
	
	echo -e "Recompiling: $DECOMPILED_DIR"

	if [ ! -d "$DECOMPILED_DIR" ]; then
        echo "- Directory not found: $DECOMPILED_DIR"
        return 0
    fi

    local org_file_name=$(awk '/^apkFileName:/ {print $2}' "$DECOMPILED_DIR/apktool.yml")
    local name="${org_file_name%.*}"
    local ext="${org_file_name##*.}"
    local built_file="$RECOMPILE_DIR/${name}.$ext"

    java -jar "$APKTOOL" b "$DECOMPILED_DIR" --copy-original --frame-path "$FRAMEWORK_DIR" -o "$built_file"
    rm -rf "$DECOMPILED_DIR"
}


REPLACE_SMALI_METHOD() {
    local FILE="$1"
    local METHOD_NAME="$2"
    local NEW_BODY=$(echo -e "$3" | tail -n +2)

    echo -e "Patching: $FILE"
    echo -e "- Method: $METHOD_NAME"

    if ! grep -Fq "$METHOD_NAME" "$FILE"; then
        echo -e "- Warning- Method: $METHOD_NAME not found in: $FILE"
        return 0
    fi

    local METHOD_KEY=$(echo "$METHOD_NAME" | sed -E 's/.* ([^ ]+\().*/\1/')

    sed -i "
/^[[:space:]]*\.method.*$METHOD_KEY/,/^[[:space:]]*\.end method/{
    /^[[:space:]]*\.method/{
        p
        r /dev/stdin
        d
    }
    /^[[:space:]]*\.end method/p
    d
}" "$FILE" <<< "$NEW_BODY"
}


HEX_PATCH() {
    echo " "

	if [ "$#" -ne 3 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <FILE> <TARGET_VALUE> <REPLACE_VALUE>"
        return 1
    fi

    local FILE="$1"
    local FROM="$(echo -e "$2" | tr '[:upper:]' '[:lower:]')"
    local TO="$(echo -e "$3" | tr '[:upper:]' '[:lower:]')"

    [ ! -f "$FILE" ] && { echo -e "- File not found: $FILE"; return 0; }

    xxd -p -c 0 "$FILE" | grep -q "$FROM" || {
        echo -e "- Pattern not found: $FROM"
        return 0
    }

    echo -e "- Patching: $FILE"
    echo -e "- From $FROM to $TO"
    [ -f "$FILE.bak" ] || cp "$FILE" "$FILE.bak"

    xxd -p -c 0 "$FILE" | sed "s/$FROM/$TO/" | xxd -r -p > "$FILE.tmp" &&
    mv "$FILE.tmp" "$FILE"

    xxd -p -c 0 "$FILE" | grep -q "$TO" && {
        echo -e "- Patch success"
        rm -rf "$FILE.bak"        
        return 0
    }

    echo -e "- Patch failed, restoring backup"
    mv "$FILE.bak" "$FILE"
    return 0
}


PATCH_FLAG_SECURE() {
	echo " "

	if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRMWARE_DIRECTORY> <EXTRACTED_SERVICES_DIRECTORY>"
        return 1
    fi

    local FILE_1 FILE_2 FILE_3 FILE_4

    local REPLACE_BODY_1='
    .locals 1

    const/4 v0, 0x0

    return v0
    '

    local REPLACE_BODY_2='
    .locals 1

    invoke-static {}, Ljava/util/Collections;->emptyList()Ljava/util/List;
    move-result-object v0
    return-object v0
    '

    local REPLACE_BODY_3='
    .locals 4

    const/4 p2, 0x0

    invoke-virtual {p1}, Landroid/util/ArraySet;->clear()V

    iget-object v0, p0, Lcom/android/server/wm/ScreenRecordingCallbackController;->mLastInvokedStateByUid:Landroid/util/ArrayMap;

    invoke-virtual {v0}, Landroid/util/ArrayMap;->clear()V

    return-void
    '

	echo -e "Patching flag secure."

    local EXTRACTED_FIRM_DIR="$1"
	local WORK_DIR="$2"

	if [ ! -d "$WORK_DIR" ]; then
        echo "- Directory not found: $WORK_DIR"
        return 1
    fi

	local ANDROID_VERSION=$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.build.version.release")

	echo "Android version: $ANDROID_VERSION"

	case "$ANDROID_VERSION" in
	    10)
            FILE_3="${WORK_DIR}/smali/com/android/server/devicepolicy/DevicePolicyManagerService.smali"
	        METHOD_NAME_1=".method public getScreenCaptureDisabled(Landroid/content/ComponentName;I)Z"
            ;;
        11)
            FILE_1="${WORK_DIR}/smali_classes2/com/android/server/wm/WindowState.smali"
            METHOD_NAME_1=".method isSecureLocked()Z"
            ;;
        12)
            FILE_1="${WORK_DIR2}/smali_classes3/com/android/server/wm/WindowState.smali"
            METHOD_NAME_1=".method isSecureLocked()Z"
            ;;
        13)
            FILE_1="${WORK_DIR}/smali_classes3/com/android/server/wm/WindowState.smali"
            METHOD_NAME_1=".method public isSecureLocked()Z"
            ;;
        14)
            FILE_1="${WORK_DIR}/smali_classes3/com/android/server/wm/WindowState.smali"
            METHOD_NAME_1=".method public isSecureLocked()Z"
			FILE_2="${WORK_DIR}/smali_classes3/com/android/server/wm/WindowManagerService.smali"
            METHOD_NAME_2=".method public notifyScreenshotListeners(I)Ljava/util/List;"
            ;;
        15|16|17)
            FILE_1="${WORK_DIR}/smali_classes2/com/android/server/wm/WindowState.smali"
            METHOD_NAME_1=".method public final isSecureLocked()Z"
			FILE_2="${WORK_DIR}/smali_classes2/com/android/server/wm/WindowManagerService.smali"
            METHOD_NAME_2=".method public final notifyScreenshotListeners(I)Ljava/util/List;"
			FILE_3="${WORK_DIR}/smali/com/android/server/devicepolicy/DevicePolicyManagerService.smali"
			METHOD_NAME_3=".method public final getScreenCaptureDisabled(Landroid/content/ComponentName;IZ)Z"

            if [[ "$ANDROID_VERSION" == "17" ]]; then
                FILE_4="${WORK_DIR}/smali_classes2/com/android/server/wm/ScreenRecordingCallbackController.smali"
                METHOD_NAME_4=".method public final dispatchCallbacks(Landroid/util/ArraySet;Z)V"
            fi
            ;;
        *)
            echo "- Unsupported Android version: $ANDROID_VERSION"
            return 1
            ;;
    esac

    if [[ -v FILE_1 ]]; then
        REPLACE_SMALI_METHOD "$FILE_1" "$METHOD_NAME_1" "$REPLACE_BODY_1"
    fi

    if [[ -v FILE_2 ]]; then
        REPLACE_SMALI_METHOD "$FILE_2" "$METHOD_NAME_2" "$REPLACE_BODY_2"
    fi

	if [[ -v FILE_3 ]]; then
        REPLACE_SMALI_METHOD "$FILE_3" "$METHOD_NAME_3" "$REPLACE_BODY_1"
    fi

    if [[ -v FILE_4 ]]; then
        REPLACE_SMALI_METHOD "$FILE_4" "$METHOD_NAME_4" "$REPLACE_BODY_3"
    fi
}


PATCH_SECURE_FOLDER() {
    echo " "

	if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRMWARE_DIRECTORY> <EXTRACTED_SERVICES_DIRECTORY>"
        return 1
    fi

	local REPLACE_BODY_1='
    .locals 1
 
    const/4 v0, 0x0
 
    return v0
    '

    echo -e "Patching secure folder."

	local EXTRACTED_FIRM_DIR="$1"
	local WORK_DIR="$2"
	local ANDROID_VERSION=$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.build.version.release")

	echo "Android version: $ANDROID_VERSION"

	case "$ANDROID_VERSION" in
        12|13|14)
            FILE_1="${WORK_DIR}/smali_classes2/com/android/server/knox/dar/DarManagerService.smali"
			METHOD_NAME_1=".method public isDeviceRootKeyInstalled()Z"
	        METHOD_NAME_2=".method public isKnoxKeyInstallable()Z"
			REPLACE_SMALI_METHOD "$FILE_1" "$METHOD_NAME_1" "$REPLACE_BODY_1"
            REPLACE_SMALI_METHOD "$FILE_1" "$METHOD_NAME_2" "$REPLACE_BODY_1"
            ;;
        15|16|17)
            FILE_1="${WORK_DIR}/smali/com/android/server/knox/dar/DarManagerService.smali"
			METHOD_NAME_1=".method public final isDeviceRootKeyInstalled()Z"
	        METHOD_NAME_2=".method public final isKnoxKeyInstallable()Z"
			REPLACE_SMALI_METHOD "$FILE_1" "$METHOD_NAME_1" "$REPLACE_BODY_1"
            REPLACE_SMALI_METHOD "$FILE_1" "$METHOD_NAME_2" "$REPLACE_BODY_1"
            ;;
        *)
            echo "- Unsupported Android version: $ANDROID_VERSION"
            return 1
            ;;
    esac
}


PATCH_PRIVATE_SHARE() {
    echo " "

	if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_SERVICES_DIRECTORY>"
        return 1
    fi

    echo -e "Patching private share."
	
    local FILE="${1}/smali/com/samsung/android/security/keystore/AttestParameterSpec.smali"
    local METHOD_NAME=".method public isVerifiableIntegrity()Z"
    local REPLACE_BODY='
    .locals 1
 
    const/4 v0, 0x1
 
    return v0
    '
	REPLACE_SMALI_METHOD "$FILE" "$METHOD_NAME" "$REPLACE_BODY"
}


DISABLE_SIGNATURE_VERIFICATION() {
    echo " "

	if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_SERVICES_DIRECTORY>"
        return 1
    fi

    echo -e "Disabling signature verification."

    local FILE="${1}/smali_classes4/android/util/apk/ApkSignatureVerifier.smali"
    local METHOD_NAME=".method public static blacklist getMinimumSignatureSchemeVersionForTargetSdk(I)I"
    local REPLACE_BODY='
    .locals 1

    const/4 v0, 0x1
 
    return v0
    '
	REPLACE_SMALI_METHOD "$FILE" "$METHOD_NAME" "$REPLACE_BODY"
}


# Imported from QuantumROM as an explicit opt-in only. This bypasses the
# shared-user signing compatibility check on Android 15/17 and weakens the
# package-signature trust boundary; never enable it by default.
PATCH_APK_SHARED_USER_ID_VERIFICATION() {
    if [ "$#" -ne 2 ]; then
        echo "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRMWARE_DIRECTORY> <EXTRACTED_SERVICES_DIRECTORY>" >&2
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local SERVICES_DIR="$2"
    local ANDROID_VERSION
    ANDROID_VERSION="$(GET_PROP "$EXTRACTED_FIRM_DIR" system ro.system.build.version.release)"

    case "$ANDROID_VERSION" in
        15|17)
            local FILE="$SERVICES_DIR/smali_classes2/com/android/server/pm/PackageManagerServiceUtils.smali"
            local METHOD_NAME=".method public static canJoinSharedUserId(Ljava/lang/String;Landroid/content/pm/SigningDetails;Lcom/android/server/pm/SharedUserSetting;I)Z"
            local REPLACE_BODY='
    .locals 1
    const/4 v0, 0x1
    return v0
            '
            echo "WARNING: bypassing shared-user signing compatibility checks (Android $ANDROID_VERSION)."
            REPLACE_SMALI_METHOD "$FILE" "$METHOD_NAME" "$REPLACE_BODY"
            ;;
        *)
            echo "Shared-user signature bypass is unsupported on Android $ANDROID_VERSION; no change made."
            ;;
    esac
}


PATCH_KNOX_GUARD() {
    echo " "

	if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_SERVICES_DIRECTORY>"
        return 1
    fi

    echo -e "Patching knox guard."
    local FILE="${1}/smali_classes2/com/samsung/android/knoxguard/service/KnoxGuardSeService.smali"
    local METHOD_NAME_1=".method public constructor <init>(Landroid/content/Context;)V"
    local REPLACE_BODY_1='
    .locals 0
 
	invoke-direct {p0}, Lcom/samsung/android/knoxguard/IKnoxGuardManager$Stub;-><init>()V
 
    const/4 p1, 0x0
 
    iput-object p1, p0, Lcom/samsung/android/knoxguard/service/KnoxGuardSeService;->mConnectivityManagerService:Landroid/net/ConnectivityManager;
 
    new-instance p0, Ljava/lang/UnsupportedOperationException;
 
    const-string p1, "KnoxGuard is disabled"
 

    invoke-direct {p0, p1}, Ljava/lang/UnsupportedOperationException;-><init>(Ljava/lang/String;)V

    throw p0
    '
    REPLACE_SMALI_METHOD "$FILE" "$METHOD_NAME_1" "$REPLACE_BODY_1"
	rm -rf "$FIRM_DIR/$TARGET_DEVICE/system/system/priv-app/KnoxGuard"
}


UPDATE_SDHMS() {
    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIRECTORY>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

    echo "- Adding alternative SDHMS app."
	local SDK="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.version.sdk_full")"
    local ANDROID_VERSION="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.build.version.release")"
	
	if [ -d "$(pwd)/ZineROM/patches/mods/Apps/SDHMS/${ANDROID_VERSION}/priv-app/SamsungDeviceHealthManagerService" ]; then
	    rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app/SamsungDeviceHealthManagerService"
        cp -a "$(pwd)/ZineROM/patches/mods/Apps/SDHMS/${ANDROID_VERSION}/." "${EXTRACTED_FIRM_DIR}/system/system/"
    else
        echo "- Alternative SDHMS app for $ANDROID_VERSION not found."
    fi
}


PATCH_SSRM() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_SSRM_DIRECTORY>"
        return 1
    fi

    local SSRM_DIR="$1"
    local FILE="$SSRM_DIR/smali/com/android/server/ssrm/Feature.smali"

    echo -e "Patching SSRM."
    echo -e "- Patching: $FILE"

	if [ ! -f "$FILE" ]; then
	    echo "- File name not found: $FILE"
		return
	fi

    if FOUND=$(grep -E 'const-string [vp][0-9]+, "dvfs_policy_.*_xx"' "$FILE"); then
        echo "- Found DVFS policy: $FOUND"

        if [ -n "$STOCK_DVFS_FILENAME" ]; then
            sed -i -E \
            's|(const-string [vp][0-9]+, ")dvfs_policy_[^"]*_[^"]*(")|\1'"$STOCK_DVFS_FILENAME"'\2|' \
            "$FILE"

            echo "- DVFS policy file name replaced to: ${STOCK_DVFS_FILENAME}"
        else
            echo "- STOCK_DVFS_FILENAME is empty. Skipping replacement."
        fi
    else
        echo "- DVFS policy file name not found."
    fi

    if FOUND=$(grep -E 'const-string [vp][0-9]+, "siop_[^"]*_[^"]*"' "$FILE"); then
        echo "- Found SIOP policy: $FOUND"

        if [ -n "$STOCK_SIOP_POLICY_FILENAME" ]; then
            sed -i -E \
            's|(const-string [vp][0-9]+, ")siop_[^"]*_[^"]*(")|\1'"$STOCK_SIOP_POLICY_FILENAME"'\2|' \
            "$FILE"

            echo "- SIOP policy file name replaced to: ${STOCK_SIOP_POLICY_FILENAME}"
        else
            echo "- STOCK_SIOP_POLICY_FILENAME is empty. Skipping replacement."
        fi
    else
        echo "- SIOP policy file name not found."
    fi
}


PATCH_BT_LIB() {
    echo " "

	if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIRECTORY> <WORK_DIR>"
        return 1
    fi

	local EXTRACTED_FIRM_DIR="$1"
	local WORK_DIR="$2"
	local BT_LIB_FILE="$WORK_DIR/libbluetooth_jni.so"

    echo -e "Patching Bluetooth library."

    if ! ls "$EXTRACTED_FIRM_DIR"/system/system/apex/com.android.bt*.apex >/dev/null 2>&1; then
        echo -e "- No bluetooth apex file found."
        return 0
    fi

    7z e "${EXTRACTED_FIRM_DIR}/system/system/apex/com.android.bt"*.apex \
        "apex_payload.img" -o"$WORK_DIR" -y >/dev/null

	debugfs -R "dump /lib64/libbluetooth_jni.so $WORK_DIR/libbluetooth_jni.so" \
        "$WORK_DIR/apex_payload.img" >/dev/null

	rm -rf "$WORK_DIR/apex_payload.img"

    declare -A hex=(
        [136]=00122a0140395f01086b00020054 [1136]=00122a0140395f01086bde030014
        [135]=480500352800805228 [1135]=530100142800805228
        [134]=6804003528008052 [1134]=2b00001428008052
        [133]=6804003528008052 [1133]=2a00001428008052
        [132]=........f9031f2af3031f2a41 [1132]=1f2003d5f9031f2af3031f2a48
        [131]=........f9031f2af3031f2a41 [1131]=1f2003d5f9031f2af3031f2a48
        [130]=........f3031f2af4031f2a3e [1130]=1f2003d5f3031f2af4031f2a3e
        [129]=........f4031f2af3031f2ae8030032 [1129]=1f2003d5f4031f2af3031f2ae8031f2a
        [128]=88000034e8030032 [1128]=1f2003d5e8031f2a
        [127]=88000034e8030032 [1127]=1f2003d5e8031f2a
        [126]=88000034e8030032 [1126]=1f2003d5e8031f2a
        [234]=4e7e4448bb [1234]=4e7e4437e0
        [233]=4e7e4440bb [1233]=4e7e4432e0
        [231]=20b14ff000084ff000095ae0 [1231]=00bf4ff000084ff0000964e0
        [230]=18b14ff0000b00254a [1230]=00204ff0000b002554
        [229]=..b100250120 [1229]=00bf00250020
        [228]=..b101200028 [1228]=00bf00200028
        [227]=09b1012032e0 [1227]=00bf002032e0
        [226]=08b1012031e0 [1226]=00bf002031e0
        [225]=087850bbb548 [1225]=08785ae1b548
        [224]=007840bb6a48 [1224]=0078c4e06a48
        [330]=88000054691180522925c81a69000037 [1330]=1f2003d5691180522925c81a1f2003d5
        [329]=88000054691180522925c81a69000037 [1329]=1f2003d5691180522925c81a1f2003d5
        [328]=7f1d0071e91700f9e83c0054 [1328]=7f1d0071e91700f9e7010014
        [429]=....0034f3031f2af4031f2a....0014 [1429]=1f2003d5f3031f2af4031f2a47000014
        [531]=10b1002500244ce0 [1531]=00bf0025002456e0
        [530]=18b100244ff0000b4d [1530]=002000244ff0000b57
        [529]=44387810b1002400254a [1529]=44387800200024002556
        [629]=90387810b1002400254a [1629]=90387800200024002558
    )

    local PATCHED=0

    for idx in "${!hex[@]}"; do
        (( idx >= 1000 )) && continue

        local from="${hex[$idx]}"
        local to="${hex[$((idx + 1000))]}"

        [ -z "$to" ] && continue

        local from_regex="$(echo "$from" | sed -E 's/\.\./[0-9a-f]{2}/g')"
        if perl -e '
            $/ = undef;
            open(F, shift) or exit 1;
            $_ = <F>;
            my $hex = unpack("H*", $_);
            exit ($hex =~ /'"$from_regex"'/i ? 0 : 1);
        ' "$BT_LIB_FILE"; then

            echo -e "- Found Bluetooth patch pattern [$idx]"

            HEX_PATCH "$BT_LIB_FILE" "$from" "$to" || return 1

            PATCHED=1
            mv -f "$BT_LIB_FILE" "${EXTRACTED_FIRM_DIR}/system/system/lib64/"
            break
        fi
    done

    if [ "$PATCHED" -eq 0 ]; then
        echo -e "- No known Bluetooth patch pattern matched."
        rm -rf "$BT_LIB_FILE"
        return 0
    fi

    return 0
}


FIX_VNDK() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIRECTORY>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local TARGET_ROM_SYSTEM_EXT_DIR="$(GET_SYSTEM_EXT_DIR "$EXTRACTED_FIRM_DIR")"

    echo "Checking $STOCK_DEVICE and $TARGET_DEVICE VNDK version."

    local SDK="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.version.sdk_full")"
    local ANDROID_VERSION="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.build.version.release")"

    if [[ -z "$SDK" ]]; then
        SDK="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.version.sdk")"
    fi

    echo "- Target rom Android version: $ANDROID_VERSION - SDK version: $SDK"

    if [ -f "${TARGET_ROM_SYSTEM_EXT_DIR}/apex/com.android.vndk.v${STOCK_VNDK_VERSION}.apex" ]; then
        echo "- VNDK matched: ${TARGET_ROM_SYSTEM_EXT_DIR}/apex/com.android.vndk.v${STOCK_VNDK_VERSION}.apex"
        return 0
    fi

    echo "- VNDK mismatch. Adding SDK $SDK com.android.vndk.v${STOCK_VNDK_VERSION}.apex"

    rm -rf "${TARGET_ROM_SYSTEM_EXT_DIR}/apex/"com.android.vndk.v*.apex

    local VNDK_ZIP="Android-${ANDROID_VERSION}_SDK-${SDK}.zip"
    local VNDK_URL="https://github.com/SN-Abdullah-Al-Noman/QuantumROM/releases/download/VNDKS/${VNDK_ZIP}"
    local VNDK_DIR="$(pwd)/ZineROM/vndks"
    local VNDK_ZIP_PATH="${VNDK_DIR}/${VNDK_ZIP}"
    local VNDK_EXTRACT_DIR="${VNDK_DIR}/Android-${ANDROID_VERSION}_SDK-${SDK}"

    mkdir -p "$VNDK_DIR"

    if curl -fsSL \
        "https://api.github.com/repos/SN-Abdullah-Al-Noman/QuantumROM/releases/tags/VNDKS" |
        jq -e --arg dev "$VNDK_ZIP" '.assets[].name == $dev' |
        grep -q true; then
        echo "- $VNDK_ZIP found"
    else
        echo "- $VNDK_ZIP not found"
        exit 1
    fi

    if curl -fsSL --connect-timeout 5 https://www.google.com >/dev/null; then
        echo "- Downloading $VNDK_ZIP"
        if wget -q --no-check-certificate -O "$VNDK_ZIP_PATH" "$VNDK_URL"; then
            if 7z x -aoa -y -bd -bso0 -bse0 -bsp1 "$VNDK_ZIP_PATH" -o"$VNDK_EXTRACT_DIR"; then
                if [ -d "${VNDK_EXTRACT_DIR}/${STOCK_VNDK_VERSION}" ]; then
                    cp -a "${VNDK_EXTRACT_DIR}/${STOCK_VNDK_VERSION}/." \
                        "$TARGET_ROM_SYSTEM_EXT_DIR/"
                    echo "- VNDK $STOCK_VNDK_VERSION copied successfully"
                else
                    echo "- ERROR: Extracted VNDK directory not found:"
                    echo "  ${VNDK_EXTRACT_DIR}/${STOCK_VNDK_VERSION}"
                    return 1
                fi
            else
                echo "- ERROR: Failed to extract $VNDK_ZIP"
                exit 1
            fi
        else
            echo "- ERROR: Failed to download $VNDK_ZIP"
            exit 1
        fi
    else
        echo "- ERROR: Internet connection unavailable"
        exit 1
    fi
}


ADD_SYSTEM_EXT_IN_SYSTEM_ROOT() {
    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

    echo -e "- Copying system_ext content into system root"
    rm -rf "${EXTRACTED_FIRM_DIR}/system/system_ext"
    mv "${EXTRACTED_FIRM_DIR}/system_ext" "${EXTRACTED_FIRM_DIR}/system"

    SYSTEM_EXT_CONFIG_FILE="${EXTRACTED_FIRM_DIR}/config/system_ext_fs_config"
    SYSTEM_EXT_CONTEXTS_FILE="${EXTRACTED_FIRM_DIR}/config/system_ext_file_contexts"

    SYSTEM_CONFIG_FILE="${EXTRACTED_FIRM_DIR}/config/system_fs_config"
    SYSTEM_CONTEXTS_FILE="${EXTRACTED_FIRM_DIR}/config/system_file_contexts"

    SYSTEM_EXT_TEMP_CONFIG="${SYSTEM_EXT_CONFIG_FILE}.tmp"
    SYSTEM_EXT_TEMP_CONTEXTS="${SYSTEM_EXT_CONTEXTS_FILE}.tmp"

    grep -v '^/ u:object_r:system_file:s0$' "$SYSTEM_EXT_CONTEXTS_FILE" \
    | grep -v '^/system_ext u:object_r:system_file:s0$' \
    | grep -v '^/system_ext(.*)? u:object_r:system_file:s0$' \
    | grep -v '^/system_ext/ u:object_r:system_file:s0$' \
    > "$SYSTEM_EXT_TEMP_CONTEXTS" && mv "$SYSTEM_EXT_TEMP_CONTEXTS" "$SYSTEM_EXT_CONTEXTS_FILE"

    grep -v '^/ 0 0 0755$' "$SYSTEM_EXT_CONFIG_FILE" \
    | grep -v '^system_ext/ 0 0 0755$' \
    > "$SYSTEM_EXT_TEMP_CONFIG" && mv "$SYSTEM_EXT_TEMP_CONFIG" "$SYSTEM_EXT_CONFIG_FILE"

    awk '{print "system/" $0}' "$SYSTEM_EXT_CONFIG_FILE" \
    > "$SYSTEM_EXT_TEMP_CONFIG" && mv "$SYSTEM_EXT_TEMP_CONFIG" "$SYSTEM_EXT_CONFIG_FILE"

    awk '{print "/system" $0}' "$SYSTEM_EXT_CONTEXTS_FILE" \
    > "$SYSTEM_EXT_TEMP_CONTEXTS" && mv "$SYSTEM_EXT_TEMP_CONTEXTS" "$SYSTEM_EXT_CONTEXTS_FILE"

    cat "$SYSTEM_EXT_CONFIG_FILE" >> "$SYSTEM_CONFIG_FILE"
    cat "$SYSTEM_EXT_CONTEXTS_FILE" >> "$SYSTEM_CONTEXTS_FILE"

    rm -rf "$EXTRACTED_FIRM_DIR"/config/system_ext*
    local TARGET_ROM_SYSTEM_EXT_DIR="${EXTRACTED_FIRM_DIR}/system/system_ext"
}


SEPARATE_SYSTEM_EXT() {
    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

	echo "- Separating system_ext"
    mv "${EXTRACTED_FIRM_DIR}/system/system/system_ext" "${EXTRACTED_FIRM_DIR}/"
	ln -s /system_ext ${EXTRACTED_FIRM_DIR}/system/system/system_ext
	rm -rf "${EXTRACTED_FIRM_DIR}/system/system_ext"
	mkdir "${EXTRACTED_FIRM_DIR}/system/system_ext"

    SYSTEM_FS_CONFIG="${EXTRACTED_FIRM_DIR}/config/system_fs_config"
	SYSTEM_FILE_CONTEXTS="${EXTRACTED_FIRM_DIR}/config/system_file_contexts"
    
	SYSTEM_EXT_FS_CONFIG="${EXTRACTED_FIRM_DIR}/config/system_ext_fs_config"
	SYSTEM_EXT_FILE_CONTEXTS="${EXTRACTED_FIRM_DIR}/config/system_ext_file_contexts"

    if grep -q '^/system/system/system_ext' "$SYSTEM_FILE_CONTEXTS"; then
        grep '^/system/system/system_ext' "$SYSTEM_FILE_CONTEXTS" > "$SYSTEM_EXT_FILE_CONTEXTS"
        sed -i '\|^/system/system/system_ext|d' "$SYSTEM_FILE_CONTEXTS"
        awk '{sub(/^\/system\/system\/system_ext/, "/system_ext"); print}' "$SYSTEM_EXT_FILE_CONTEXTS" > "$SYSTEM_EXT_FILE_CONTEXTS.tmp"  && \
        mv "$SYSTEM_EXT_FILE_CONTEXTS.tmp" "$SYSTEM_EXT_FILE_CONTEXTS"

		grep -qxF '/system/system_ext u:object_r:system_file:s0' "$SYSTEM_FILE_CONTEXTS" || echo '/system/system_ext u:object_r:system_file:s0' >> "$SYSTEM_FILE_CONTEXTS"
		grep -qxF '/system/system/system_ext u:object_r:system_file:s0' "$SYSTEM_EXT_FILE_CONTEXTS" || echo '/system/system/system_ext u:object_r:system_file:s0' >> "$SYSTEM_EXT_FILE_CONTEXTS"

        grep -qxF '/ u:object_r:system_file:s0' "$SYSTEM_EXT_FILE_CONTEXTS" || echo '/ u:object_r:system_file:s0' >> "$SYSTEM_EXT_FILE_CONTEXTS"
		sort -u "$SYSTEM_EXT_FILE_CONTEXTS" -o "$SYSTEM_EXT_FILE_CONTEXTS"
    fi

    if grep -q '^system/system/system_ext' "$SYSTEM_FS_CONFIG"; then
        grep '^system/system/system_ext' "$SYSTEM_FS_CONFIG" > "$SYSTEM_EXT_FS_CONFIG"
        sed -i '\|^system/system/system_ext|d' "$SYSTEM_FS_CONFIG"
        awk '{sub(/^system\/system\/system_ext/, "system_ext"); print}' "$SYSTEM_EXT_FS_CONFIG" > "$SYSTEM_EXT_FS_CONFIG.tmp" &&  \
	    mv "$SYSTEM_EXT_FS_CONFIG.tmp" "$SYSTEM_EXT_FS_CONFIG"

        grep -qxF 'system/system_ext 0 0 0755' "$SYSTEM_FS_CONFIG" || echo 'system/system_ext 0 0 0755' >> "$SYSTEM_FS_CONFIG"
		grep -qxF 'system/system/system_ext 0 0 0644' "$SYSTEM_FS_CONFIG" || echo 'system/system/system_ext 0 0 0644' >> "$SYSTEM_FS_CONFIG"

        grep -qxF '/ 0 0 0755' "$SYSTEM_EXT_FS_CONFIG" || echo '/ 0 0 0755' >> "$SYSTEM_EXT_FS_CONFIG"
        grep -qxF 'system_ext/ 0 0 0755' "$SYSTEM_EXT_FS_CONFIG" || echo 'system_ext/ 0 0 0755' >> "$SYSTEM_EXT_FS_CONFIG"
		sort -u "$SYSTEM_EXT_FS_CONFIG" -o "$SYSTEM_EXT_FS_CONFIG"
    fi

    local TARGET_ROM_SYSTEM_EXT_DIR="${EXTRACTED_FIRM_DIR}/system_ext"
}


ADJUST_SYSTEM_EXT() {
    if [ "$#" -ne 1 ]; then
        echo "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

    if [ "$STOCK_HAS_SEPARATE_SYSTEM_EXT" = "FALSE" ]; then
        echo "- STOCK_HAS_SEPARATE_SYSTEM_EXT: $STOCK_HAS_SEPARATE_SYSTEM_EXT"

        if [ -d "${EXTRACTED_FIRM_DIR}/system/system/system_ext/etc" ]; then
            local TARGET_ROM_SYSTEM_EXT_DIR="${EXTRACTED_FIRM_DIR}/system/system/system_ext"

        elif [ -d "${EXTRACTED_FIRM_DIR}/system/system_ext/etc" ]; then
            local TARGET_ROM_SYSTEM_EXT_DIR="${EXTRACTED_FIRM_DIR}/system/system_ext"
			
		elif [ -d "${EXTRACTED_FIRM_DIR}/system_ext/etc" ]; then
		    ADD_SYSTEM_EXT_IN_SYSTEM_ROOT "$EXTRACTED_FIRM_DIR"
        fi

	elif [ "$STOCK_HAS_SEPARATE_SYSTEM_EXT" = "TRUE" ]; then
        echo "STOCK_HAS_SEPARATE_SYSTEM_EXT: $STOCK_HAS_SEPARATE_SYSTEM_EXT"

        if [ -d "${EXTRACTED_FIRM_DIR}/system/system/system_ext/etc" ]; then
            SEPARATE_SYSTEM_EXT "$EXTRACTED_FIRM_DIR"
        fi
    fi

    echo "- TARGET_ROM_SYSTEM_EXT_DIR set to: $TARGET_ROM_SYSTEM_EXT_DIR"
}


GET_SYSTEM_EXT_DIR() {
    if [ "$#" -ne 1 ]; then
        echo "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

    if [ ! -L "${EXTRACTED_FIRM_DIR}/system_ext" ] && [ -d "${EXTRACTED_FIRM_DIR}/system_ext/etc" ]; then
        local TARGET_ROM_SYSTEM_EXT_DIR="${EXTRACTED_FIRM_DIR}/system_ext"
    elif [ ! -L "${EXTRACTED_FIRM_DIR}/system/system_ext" ] && [ -d "${EXTRACTED_FIRM_DIR}/system/system_ext/etc" ]; then
        local TARGET_ROM_SYSTEM_EXT_DIR="${EXTRACTED_FIRM_DIR}/system/system_ext"
    elif [ ! -L "${EXTRACTED_FIRM_DIR}/system/system/system_ext" ] && [ -d "${EXTRACTED_FIRM_DIR}/system/system/system_ext/etc" ]; then
        local TARGET_ROM_SYSTEM_EXT_DIR="${EXTRACTED_FIRM_DIR}/system/system/system_ext"
    else
        return 1
    fi

    echo "$TARGET_ROM_SYSTEM_EXT_DIR"
}


PATCH_SELINUX() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

	local EXTRACTED_FIRM_DIR="$1"
	local TARGET_ROM_SYSTEM_EXT_DIR="$(GET_SYSTEM_EXT_DIR "$EXTRACTED_FIRM_DIR")"

    echo -e "Patching selinux."

	UNSUPPORTED_SELINUX=("audiomirroring" "fabriccrypto" "hal_dsms_default" "qb_id_prop" "hal_dsms_service" "proc_compaction_proactiveness" "sbauth" "ker_app" "kpp_app" "kpp_data" "attiqi_app" "kpoc_charger" "sec_diag" "mosey_app" "vendor_smcinvoke_device" "perf_prop" "uwb_regulation_skip_prop")

    if [ -d "${EXTRACTED_FIRM_DIR}/system" ]; then
	    echo "- Patching selinux for system"

	    REMOVE_LINE '(genfscon sysfs "/bus/usb/devices" (u object_r sysfs_usb ((s0) (s0))))' \
		    "${EXTRACTED_FIRM_DIR}/system/system/etc/selinux/plat_sepolicy.cil" >/dev/null 2>&1
		REMOVE_LINE '(genfscon proc "/sys/vm/compaction_proactiveness" (u object_r proc_compaction_proactiveness ((s0) (s0))))' \
		    "${EXTRACTED_FIRM_DIR}/system/system/etc/selinux/plat_sepolicy.cil" >/dev/null 2>&1
    else
        echo -e "- No system directory found."
    fi

    if [ -d "$TARGET_ROM_SYSTEM_EXT_DIR" ]; then
        echo -e "- Patching selinux for system_ext"

        find "${TARGET_ROM_SYSTEM_EXT_DIR}/etc/selinux/mapping/" -type f -name "*.0.cil" | while read -r SELINUX_FILE; do
            for keyword in "${UNSUPPORTED_SELINUX[@]}"; do
                if grep -qF "$keyword" "$SELINUX_FILE"; then
                    sed -i "/$keyword/d" "$SELINUX_FILE"
                fi
            done
        done

	    REMOVE_LINE '(genfscon proc "/sys/kernel/firmware_config" (u object_r proc_fmw ((s0) (s0))))' \
	        "${TARGET_ROM_SYSTEM_EXT_DIR}/etc/selinux/system_ext_sepolicy.cil" >/dev/null 2>&1
	    REMOVE_LINE '(genfscon proc "/sys/vm/compaction_proactiveness" (u object_r proc_compaction_proactiveness ((s0) (s0))))' \
	        "${TARGET_ROM_SYSTEM_EXT_DIR}/etc/selinux/system_ext_sepolicy.cil" >/dev/null 2>&1
        REMOVE_LINE 'init.svc.vendor.wvkprov_server_hal                           u:object_r:wvkprov_prop:s0' \
	        "${TARGET_ROM_SYSTEM_EXT_DIR}/etc/selinux/system_ext_property_contexts" >/dev/null 2>&1
	else
        echo -e "- No system_ext directory found."
    fi
}


UPDATE_FLOATING_FEATURE() {
    if [ "$#" -ne 3 ]; then
        echo "Usage: ${FUNCNAME[0]} <TARGET_ROM_FLOATING_FEATURE> <FLOATING_FEATURE_LINE> <VALUE>"
        return 1
    fi

    local TARGET_ROM_FLOATING_FEATURE="$1"
    local key="$2"
    local value="$3"

    value=$(printf '%s' "$value" | tr -d '\r' | xargs)

    [ -z "$value" ] && {
        return
    }

    local escaped_value
    escaped_value=$(printf '%s' "$value" | sed 's/[\/&]/\\&/g')

    if grep -Fq "<${key}>" "$TARGET_ROM_FLOATING_FEATURE"; then

        local current_value
        current_value=$(
            sed -n "s|.*<${key}>\\(.*\\)</${key}>.*|\\1|p" \
            "$TARGET_ROM_FLOATING_FEATURE" | head -n1 | xargs
        )

        if [ "$current_value" = "$value" ]; then
            return
        fi

        sed -i \
            "/<${key}>.*<\/${key}>/c\\    <${key}>${escaped_value}</${key}>" \
            "$TARGET_ROM_FLOATING_FEATURE"
    else
        sed -i \
            "3i\\    <${key}>${escaped_value}</${key}>" \
            "$TARGET_ROM_FLOATING_FEATURE"
    fi
}


APPLY_CUSTOM_FLOATING_FEATURE() {
    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

	local EXTRACTED_FIRM_DIR="$1"

	echo -e "- Applying Custom Floating Feature."

	if [ -f "${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml"
    elif [ -f "${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml"
    else
        echo "- Error: floating_feature.xml not found!"
        return 1
    fi

    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_COMMON_CONFIG_SEP_CATEGORY" "sep_basic"
    sed -i '/SEC_FLOATING_FEATURE_COMMON_DISABLE_NATIVE_AI/d' "$TARGET_ROM_FLOATING_FEATURE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_VISION_SUPPORT_AI_MY_FAVORITE_CONTENTS" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_COMMON_CONFIG_EDGE" "panel"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SYSTEMUI_SUPPORT_BRIEF_NOTIFICATION" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SYSTEMUI_CONFIG_EDGELIGHTING_FRAME_EFFECT" "frame_effect"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_FRAMEWORK_SUPPORT_SCREEN_RECORDER" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_SUPPORT_BT_RECORDING" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_BATTERY_SUPPORT_BSOH_GALAXYDIAGNOSTICS" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SETTINGS_SUPPORT_DEFAULT_DOUBLE_TAP_TO_WAKE" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SETTINGS_SUPPORT_FUNCTION_KEY_MENU" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SYSTEM_SUPPORT_ENHANCED_CPU_RESPONSIVENESS" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SYSTEM_SUPPORT_ENHANCED_PROCESSING" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LAUNCHER_SUPPORT_CLOCK_LIVE_ICON" "TRUE"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LAUNCHER_CONFIG_ANIMATION_TYPE" "HighEnd"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_SUPPORT_PRIVACY_TOGGLE" "TRUE"
}


APPLY_STOCK_ROM_FLOATING_FEATURE() {
    echo " "

    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <STOCK_ROM_FLOATING_FEATURE> <TARGET_ROM_FLOATING_FEATURE>"
        return 1
    fi

    local STOCK_ROM_FLOATING_FEATURE="$1"
	local TARGET_ROM_FLOATING_FEATURE="$2"

    echo "Applying Stock Floating Feature."

    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_CONFIG_VOLUMEMONITOR_STAGE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_AUDIO_CONFIG_VOLUMEMONITOR_STAGE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_SUPPORT_VOLUME_MONITOR" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_AUDIO_SUPPORT_VOLUME_MONITOR" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_CONFIG_REMOTE_MIC" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_AUDIO_CONFIG_REMOTE_MIC" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_CONFIG_SOUNDALIVE_VERSION" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_AUDIO_CONFIG_SOUNDALIVE_VERSION" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_CONFIG_VOLUMEMONITOR_GAIN" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_AUDIO_CONFIG_VOLUMEMONITOR_GAIN" "$STOCK_ROM_FLOATING_FEATURE")"
	UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_SUPPORT_DUAL_SPEAKER" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_AUDIO_SUPPORT_DUAL_SPEAKER" "$STOCK_ROM_FLOATING_FEATURE")"
	UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_AUDIO_NUMBER_OF_SPEAKER" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_AUDIO_NUMBER_OF_SPEAKER" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SETTINGS_CONFIG_ELECTRIC_RATED_VALUE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_SETTINGS_CONFIG_ELECTRIC_RATED_VALUE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SETTINGS_CONFIG_BRAND_NAME" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_SETTINGS_CONFIG_BRAND_NAME" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SETTINGS_CONFIG_DEFAULT_FONT_SIZE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_SETTINGS_CONFIG_DEFAULT_FONT_SIZE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_SUPPORTED_REFRESH_RATE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_MODE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_MODE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_DEFAULT_REFRESH_RATE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_SYSTEM_CONFIG_SIOP_POLICY_FILENAME" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_SYSTEM_CONFIG_SIOP_POLICY_FILENAME" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_COMMON_CONFIG_DEVICE_MANUFACTURING_TYPE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_COMMON_CONFIG_DEVICE_MANUFACTURING_TYPE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LAUNCHER_CONFIG_ANIMATION_TYPE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LAUNCHER_CONFIG_ANIMATION_TYPE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LCD_CONFIG_CONTROL_AUTO_BRIGHTNESS" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LCD_CONFIG_DEFAULT_SCREEN_MODE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LCD_CONFIG_DEFAULT_SCREEN_MODE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LCD_SUPPORT_NATURAL_SCREEN_MODE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LCD_SUPPORT_NATURAL_SCREEN_MODE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LCD_SUPPORT_SCREEN_MODE_TYPE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LCD_SUPPORT_SCREEN_MODE_TYPE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_CAMID_TELE_BINNING" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_CAMID_TELE_BINNING" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_MEMORY_USAGE_LEVEL" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_MEMORY_USAGE_LEVEL" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_QRCODE_INTERVAL" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_QRCODE_INTERVAL" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_UW_DISTORTION_CORRECTION" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_UW_DISTORTION_CORRECTION" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_AVATAR_MAX_FACE_NUM" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_AVATAR_MAX_FACE_NUM" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_CAMID_TELE_STANDARD_CROP" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_CAMID_TELE_STANDARD_CROP" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_HIGH_RESOLUTION_MAX_CAPTURE" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_HIGH_RESOLUTION_MAX_CAPTURE" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_NIGHT_FRONT_DISPLAY_FLASH_TRANSPARENT" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_CAMERA_CONFIG_NIGHT_FRONT_DISPLAY_FLASH_TRANSPARENT" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_BIOAUTH_CONFIG_FINGERPRINT_FEATURES" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_BIOAUTH_CONFIG_FINGERPRINT_FEATURES" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_LOCKSCREEN_CONFIG_PUNCHHOLE_VI" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_LOCKSCREEN_CONFIG_PUNCHHOLE_VI" "$STOCK_ROM_FLOATING_FEATURE")"
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_COMMON_CONFIG_MULTIMEDIA_EDITOR_PLUGIN_PACKAGES" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_COMMON_CONFIG_MULTIMEDIA_EDITOR_PLUGIN_PACKAGES" "$STOCK_ROM_FLOATING_FEATURE")"

    if grep -q "<SEC_FLOATING_FEATURE_SAIV_CONFIG_MIDAS>" "$STOCK_ROM_FLOATING_FEATURE"; then
        UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_COMMON_CONFIG_MULTIMEDIA_EDITOR_PLUGIN_PACKAGES" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_COMMON_CONFIG_MULTIMEDIA_EDITOR_PLUGIN_PACKAGES" "$STOCK_ROM_FLOATING_FEATURE")"
    else
        sed -i '/<SEC_FLOATING_FEATURE_SAIV_CONFIG_MIDAS>/d' "$TARGET_ROM_FLOATING_FEATURE"
    fi
	
    UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_COMMON_CONFIG_EMBEDDED_SIM_SLOTSWITCH" "$(GET_FF_VALUE "SEC_FLOATING_FEATURE_COMMON_CONFIG_EMBEDDED_SIM_SLOTSWITCH" "$STOCK_ROM_FLOATING_FEATURE")"
}


REMOVE_CAMERA_FILES() {
    if [ "$#" -ne 1 ]; then
        echo "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local LIB_DIRS=(
        "${EXTRACTED_FIRM_DIR}/system/system/lib"
        "${EXTRACTED_FIRM_DIR}/system/system/lib64"
    )

    local ARCSOFT_LIBS_LIST="${EXTRACTED_FIRM_DIR}/system/system/etc/public.libraries-arcsoft.txt"
    local CAMERA_LIBS_LIST="${EXTRACTED_FIRM_DIR}/system/system/etc/public.libraries-camera.samsung.txt"

    echo "- Removing camera files."

    local arcsoft_files=()
    local camera_files=()

    [ -f "$ARCSOFT_LIBS_LIST" ] && mapfile -t arcsoft_files < "$ARCSOFT_LIBS_LIST"
    [ -f "$CAMERA_LIBS_LIST" ] && mapfile -t camera_files < "$CAMERA_LIBS_LIST"

    local LIB_FILES=("${arcsoft_files[@]}" "${camera_files[@]}")

    for folder in "${LIB_DIRS[@]}"; do
        for file_name in "${LIB_FILES[@]}"; do
            local target="$folder/$file_name"

            if [ -f "$target" ]; then
                rm -f "$target"
            fi
        done
    done

    rm -f "$ARCSOFT_LIBS_LIST"
    rm -f "$CAMERA_LIBS_LIST"

    rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app/SamsungCamera"
    rm -rf "${EXTRACTED_FIRM_DIR}/system/system/cameradata"
}


REMOVE_ESIM_FILES() {
    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    echo "- Removing eSIM related files."
    
    # استخدام rm -rf لحذف المجلدات والملفات معاً دون أخطاء
    rm -rf "${EXTRACTED_FIRM_DIR}"/vendor/etc/vintf/manifest/*esim*.xml
    rm -rf "${EXTRACTED_FIRM_DIR}"/system/system/app/*Esim*
    rm -rf "${EXTRACTED_FIRM_DIR}"/system/system/app/*esim*
    rm -rf "${EXTRACTED_FIRM_DIR}"/system/system/priv-app/*Esim*
    rm -rf "${EXTRACTED_FIRM_DIR}"/system/system/priv-app/*esim*
}


FIX_BLUETOOTH() {
    if [ "$#" -ne 2 ]; then
        echo "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> <STOCK_DEVICE_CHIPSET>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local CHIPSET="${2,,}"
    local BUILD_BRAND="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "Build.BRAND")"
    local SDK="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.version.sdk_full")"

    if [[ ! "$CHIPSET" == *mediatek* && ! "$CHIPSET" == *mtk* ]]; then
        echo "- Bluetooth APEX override not needed for chipset '$2'."
        return 0
    fi

    if [[ -z "$SDK" ]]; then
        SDK="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.version.sdk")"
    fi
    if [[ ! "$SDK" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        echo "- Invalid or missing Android SDK '$SDK'; preserving stock Bluetooth APEX."
        return 0
    fi
    if [[ "${BUILD_BRAND,,}" == "mtk" ]]; then
        echo "- Firmware already uses MTK brand; no Bluetooth APEX override needed."
        return 0
    fi

    local APEX_SOURCE="$ZINEROM_DIR/patches/mtk/bt-apex/${SDK}/BT_APEX/system/apex/com.android.bt.apex"
    local APEX_DIR="$EXTRACTED_FIRM_DIR/system/system/apex"
    local APEX_DEST="$APEX_DIR/com.android.bt.apex"
    if [[ ! -s "$APEX_SOURCE" ]]; then
        echo "- No verified MediaTek Bluetooth APEX for SDK $SDK; preserving stock APEX."
        return 0
    fi
    if [[ ! -d "$APEX_DIR" ]]; then
        echo "- Android APEX directory is missing: $APEX_DIR" >&2
        return 1
    fi

    local APEX_TEMP="$APEX_DIR/.com.android.bt.apex.$$"
    if ! cp -p -- "$APEX_SOURCE" "$APEX_TEMP"; then
        rm -f -- "$APEX_TEMP"
        echo "- Could not stage the MediaTek Bluetooth APEX; preserving current files." >&2
        return 1
    fi
    if ! mv -f -- "$APEX_TEMP" "$APEX_DEST"; then
        rm -f -- "$APEX_TEMP"
        echo "- Could not install the MediaTek Bluetooth APEX; preserving other Bluetooth APEX files." >&2
        return 1
    fi
    for existing_apex in "$APEX_DIR"/com.android.bt*.apex; do
        [[ -f "$existing_apex" ]] || continue
        [[ "$existing_apex" == "$APEX_DEST" ]] || rm -f -- "$existing_apex"
    done

    echo "- Installed MediaTek Bluetooth APEX for Android SDK $SDK."
}


FIX_CAMERA() {
    if [ "$#" -ne 3 ]; then
        echo "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> <TARGET_CHIPSET> <DONOR_CHIPSET>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local TARGET_CHIPSET="$2"
    local DONOR_CHIPSET="$3"
    local ASSET_DIR="$ZINEROM_DIR/patches/mods/Apps"
    local ASSET_MANIFEST="$ZINEROM_DIR/configs/mtk-camera-assets.conf"

    if [ "$DONOR_CHIPSET" = "Auto" ]; then
        DONOR_CHIPSET="$(bash "$ZINEROM_DIR/engine/resolve-firmware-chipset.sh" \
            "${TARGET_DEVICE:-}" Auto "$EXTRACTED_FIRM_DIR/system/system/build.prop")"
    fi
    echo "- Camera donor chipset classification: ${DONOR_CHIPSET:-Unverified}; target: ${TARGET_CHIPSET:-Unknown}."

    if [ ! -f "$ZINEROM_DIR/engine/fix_camera_cross_soc.sh" ]; then
        echo "ERROR: guarded cross-SoC camera patch helper is missing; preserving firmware camera files." >&2
        return 1
    fi
    bash "$ZINEROM_DIR/engine/fix_camera_cross_soc.sh" \
        "$EXTRACTED_FIRM_DIR" "$TARGET_CHIPSET" "$DONOR_CHIPSET" "$ASSET_DIR" "$ASSET_MANIFEST"
}


APPLY_STOCK_CONFIG() {
    echo " "
    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <STOCK_DEVICE> <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local STOCK_DEVICE="$1"
    local EXTRACTED_FIRM_DIR="$2"

	echo -e "Applying $STOCK_DEVICE device config."
    local STOCK_DEVICE_DIR
    STOCK_DEVICE_DIR="$(RESOLVE_TARGET_DIR "$STOCK_DEVICE")" || true

	local SDK="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.version.sdk_full")"

	if [[ -z "$SDK" ]]; then
        local SDK="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" ro.build.version.sdk)"
    fi

	if [ -f "${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml"
    elif [ -f "${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml"
    else
        echo "- Error: floating_feature.xml not found!"
        return 1
    fi

    if GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.product.cpu.abilist" >/dev/null 2>&1; then
        local TARGET_ROM_CPU_ABILIST="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.product.cpu.abilist")"
    elif GET_PROP "$EXTRACTED_FIRM_DIR" "product" "ro.product.cpu.abilist" >/dev/null 2>&1; then
        local TARGET_ROM_CPU_ABILIST="$(GET_PROP "$EXTRACTED_FIRM_DIR" "product" "ro.product.cpu.abilist")"
    else
        echo "- CPU abilist property not found!"
        return 1
    fi

	if [ -z "$STOCK_DEVICE" ] || [ "$STOCK_DEVICE" = "None" ]; then
        echo -e "- No target device is set. Just modifying ROM without any device config."
        return 1
    fi

    if [ ! -f "${STOCK_DEVICE_DIR}/config" ]; then
        echo -e "- Config file for $STOCK_DEVICE not found in $DEVICES_DIR"
        return 1
	fi

    if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system" ]; then
        echo -e "- No usable extracted firmware found"
        return 1
	fi

    if [ -f "${STOCK_DEVICE_DIR}/config" ]; then
        echo -e "$STOCK_DEVICE config found."
        local STOCK_VNDK_VERSION="$(grep -m1 '^STOCK_VNDK_VERSION=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
        local STOCK_HAS_SEPARATE_SYSTEM_EXT="$(grep -m1 '^STOCK_HAS_SEPARATE_SYSTEM_EXT=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
		local STOCK_DEVICE_CPU_ABILIST="$(grep -m1 '^STOCK_DEVICE_CPU_ABILIST=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
		local STOCK_DEVICE_CHIPSET="$(grep -m1 '^STOCK_DEVICE_CHIPSET=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
		local USE_ALT_SDHMS_APP="$(grep -m1 '^USE_ALT_SDHMS_APP=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
		local STOCK_HAS_ESIM_SUPPORT="$(grep -m1 '^STOCK_HAS_ESIM_SUPPORT=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
	    local SDHMS_MAX_SUPPORTED_OS_SDK="$(grep -m1 '^SDHMS_MAX_SUPPORTED_OS_SDK=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
		local STOCK_DEVICE_TYPE="$(grep -m1 '^STOCK_DEVICE_TYPE=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
		export STOCK_DVFS_FILENAME="$(grep -m1 '^STOCK_DVFS_FILENAME=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
		export STOCK_SIOP_POLICY_FILENAME="$(grep -m1 '^STOCK_SIOP_POLICY_FILENAME=' "${STOCK_DEVICE_DIR}/config" | cut -d= -f2 | tr -d '\r')"
    fi

	echo "Stock device vndk version: $STOCK_VNDK_VERSION"
    export STOCK_ROM_FLOATING_FEATURE="${STOCK_DEVICE_DIR}/floating_feature.xml"

	if [ ! -f "$STOCK_ROM_FLOATING_FEATURE" ]; then
        echo "- File not found: STOCK_ROM_FLOATING_FEATURE"
        return 1
    fi

	if [ "$STOCK_DEVICE_CPU_ABILIST" != "$TARGET_ROM_CPU_ABILIST" ]; then
        echo "CPU ABI MISMATCH!"
        echo "STOCK DEVICE CPU ABI: $STOCK_DEVICE_CPU_ABILIST"
        echo "TARGET ROM CPU ABI: $TARGET_ROM_CPU_ABILIST"
        exit 1
    fi

    if [ "$STOCK_HAS_ESIM_SUPPORT" = "FALSE" ]; then
        REMOVE_ESIM_FILES "$EXTRACTED_FIRM_DIR"
    fi

    ADJUST_SYSTEM_EXT "$EXTRACTED_FIRM_DIR"
	FIX_VNDK "$EXTRACTED_FIRM_DIR"
	FIX_CAMERA "$EXTRACTED_FIRM_DIR" "$STOCK_DEVICE_CHIPSET" "${FIRMWARE_CHIPSET:-Unverified}"

    if [ "$USE_ALT_SDHMS_APP" = "TRUE" ]; then
        if [ -n "$SDHMS_MAX_SUPPORTED_OS_SDK" ] && [ "$(echo "$SDK > $SDHMS_MAX_SUPPORTED_OS_SDK" | bc -l)" -eq 1 ]; then
            UPDATE_SDHMS "$EXTRACTED_FIRM_DIR"
        fi
    fi

	APPLY_STOCK_ROM_FLOATING_FEATURE "$STOCK_ROM_FLOATING_FEATURE" "$TARGET_ROM_FLOATING_FEATURE"
	FIX_BLUETOOTH "$EXTRACTED_FIRM_DIR" "$STOCK_DEVICE_CHIPSET"

    case "${USE_UI_8_TETHERING_APEX:-}" in
        [Tt][Rr][Uu][Ee]|1|[Yy][Ee][Ss]|[Oo][Nn])
            cp -rfa "$(pwd)/ZineROM/patches/mods/Tethering_Apex/UI-8/." "${EXTRACTED_FIRM_DIR}/"
            ;;
    esac

    if [ "${STOCK_DEVICE_TYPE:-}" = "jdm" ]; then
	    APPLY_JDM_SPECIAL "$EXTRACTED_FIRM_DIR"
    else
	    rm -rf "${EXTRACTED_FIRM_DIR}/system/system/cameradata/portrait_data"
	fi

	rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/init"/rscmgr*.rc
	find "${EXTRACTED_FIRM_DIR}/system/system/media" -maxdepth 1 -type f \( -iname "*.spi" -o -iname "*.qmg" -o -iname "*.txt" \) -delete
	rm -rf "$EXTRACTED_FIRM_DIR"/product/overlay/framework-res*auto_generated_rro_product.apk
	rm -rf ${EXTRACTED_FIRM_DIR}/product/overlay/SystemUI*auto_generated_rro_product.apk
	rm -rf ${EXTRACTED_FIRM_DIR}/product/overlay/TeleService*auto_generated_rro_product.apk

	cp -a "${STOCK_DEVICE_DIR}/Stock/." "${EXTRACTED_FIRM_DIR}/"

    if [ -d "${STOCK_DEVICE_DIR}/extra" ]; then
        cp -af "${STOCK_DEVICE_DIR}/extra/." "$(pwd)/OUT"
    fi

    APPLY_BOOT_ANIMATIONS "$STOCK_DEVICE_DIR" "$EXTRACTED_FIRM_DIR"

    # Report the real hardware model, not the profile folder name: profiles such
    # as A52s5G or SM-A135F_8.5 carry the exact model in TARGET_MODEL.
    local STOCK_DEVICE_MODEL="$(sed -n 's/^TARGET_MODEL=//p' "${STOCK_DEVICE_DIR}/config" | head -n 1 | tr -d '\r')"
    if [ -z "$STOCK_DEVICE_MODEL" ]; then
        STOCK_DEVICE_MODEL="$STOCK_DEVICE"
    fi
	BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.product.system.model" "$STOCK_DEVICE_MODEL"
}


BUILD_PROP() {
    if [ "$#" -lt 3 ]; then
        echo -e "Usage: BUILD_PROP <EXTRACTED_FIRM_DIR> <PARTITION> <KEY> [VALUE]"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local PARTITION="$2"
    local KEY="$3"
    local VALUE="${4-}"

    local FILE=""

    case "$PARTITION" in
        system)
            local FILE="${EXTRACTED_FIRM_DIR}/system/system/build.prop"
            ;;
        vendor)
            local FILE="${EXTRACTED_FIRM_DIR}/vendor/build.prop"
            ;;
        product)
            local FILE="${EXTRACTED_FIRM_DIR}/product/etc/build.prop"
            ;;
        system_ext)
            local FILE="${EXTRACTED_FIRM_DIR}/system_ext/etc/build.prop"
            ;;
        odm)
            local FILE="${EXTRACTED_FIRM_DIR}/odm/etc/build.prop"
            ;;
        *)
            echo -e "Unknown partition: $PARTITION"
            return 0
            ;;
    esac

    if [ ! -f "$FILE" ]; then
        echo -e "- File not found: $FILE"
        return 1
    fi

    # The replacement text may contain sed's delimiter (`|`), a backslash or an
    # `&`, so escape it before building the substitution. Without this a value
    # such as `S711BXXU7 | ZineROM V4.0 | S23FE` produced a broken build.prop.
    local SED_VALUE=""
    SED_VALUE="$(printf '%s' "$VALUE" | sed -e 's/[\\|&]/\\&/g')"

    if grep -q "^${KEY}=" "$FILE"; then
        if [ -z "$VALUE" ]; then
            sed -i "s|^${KEY}=.*|${KEY}=|" "$FILE"
        else
            sed -i "s|^${KEY}=.*|${KEY}=${SED_VALUE}|" "$FILE"
        fi
    else
        if [ -z "$VALUE" ]; then
            echo -e "${KEY}=" >> "$FILE"
        else
            echo -e "${KEY}=${VALUE}" >> "$FILE"
        fi
    fi
    if [[ "$VALUE" == *$'\n'* || "$VALUE" == *$'\r'* ]]; then
        echo -e "Refusing to write a line break into $KEY"
        return 1
    fi

    local CR=""
    if grep -q $'\r' "$FILE"; then
        CR=$'\r'
    fi
    local TMP_FILE
    TMP_FILE="$(mktemp "${FILE}.XXXXXX")" || {
        echo -e "Cannot create a temporary file beside $FILE"
        return 1
    }
    if ! KEY="$KEY" VALUE="$VALUE" CR="$CR" awk '
        BEGIN { key = ENVIRON["KEY"]; value = ENVIRON["VALUE"]; cr = ENVIRON["CR"]; found = 0 }
        index($0, key "=") == 1 { print key "=" value cr; found = 1; next }
        { print }
        END { if (!found) print key "=" value cr }
    ' "$FILE" > "$TMP_FILE"; then
        rm -f "$TMP_FILE"
        echo -e "Failed to rewrite $FILE"
        return 1
    fi
    mv -f "$TMP_FILE" "$FILE"
}


GET_PORTED_DEVICE_MODEL() {
    if [ "$#" -ne 1 ] || [ -z "$1" ] || [ "$1" = "None" ]; then
        echo "Usage: GET_PORTED_DEVICE_MODEL <STOCK_DEVICE profile>" >&2
        return 1
    fi

    local PROFILE="$1"
    local PROFILE_DIR
    PROFILE_DIR="$(RESOLVE_TARGET_DIR "$PROFILE")"
    local PROFILE_CONFIG="${PROFILE_DIR}/config"
    local MODEL=""

    if [ -f "$PROFILE_CONFIG" ]; then
        MODEL="$(sed -n 's/^PORTED_DEVICE_MODEL=//p' "$PROFILE_CONFIG" | head -n 1 | tr -d '\r')"
    fi
    if [ -z "$MODEL" ] && [[ "$PROFILE" =~ ^SM-[A-Z0-9]+$ ]]; then
        MODEL="$PROFILE"
    fi
    if [[ ! "$MODEL" =~ ^SM-[A-Z0-9]+$ ]]; then
        echo "Device profile '$PROFILE' must define PORTED_DEVICE_MODEL=SM-... in its config." >&2
        return 1
    fi

    printf '%s\n' "$MODEL"
}

# Configurable on-device build identity.
#
# SHOW_CUSTOM_BUILD_NUMBER=true appends the ZineROM branding to the original
# firmware display identifier:
#   <original> | <ROM_NAME> V<ROM_VERSION> | <device>
# SHOW_CUSTOM_BUILD_NUMBER=false keeps the original firmware identifier.
#
# In both cases the firmware provenance (ro.build.id, incremental, fingerprint,
# security patch, PDA/CSC/PHONE metadata) is never rewritten, the original
# display identifier is recorded in ro.zinerom.firmware.display.id, and the
# custom version is stored independently in ro.zinerom.version.
SET_ROM_BUILD_ID() {
    if [ "$#" -ne 1 ]; then
        echo "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local ROM_NAME_VALUE="${ROM_NAME:-}"
    local ROM_VERSION_VALUE="${ROM_VERSION:-}"
    local PORTED_DEVICE_MODEL_VALUE="${PORTED_DEVICE_MODEL:-}"
    local SHOW_CUSTOM="${SHOW_CUSTOM_BUILD_NUMBER:-true}"

    if [[ ! "$ROM_NAME_VALUE" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$ ]]; then
        echo "Invalid or missing ROM_NAME: $ROM_NAME_VALUE" >&2
        return 1
    fi
    if [[ ! "$ROM_VERSION_VALUE" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,31}$ ]]; then
        echo "Invalid or missing ROM_VERSION: $ROM_VERSION_VALUE" >&2
        return 1
    fi
    if [[ ! "$PORTED_DEVICE_MODEL_VALUE" =~ ^SM-[A-Z0-9]+$ ]]; then
        echo "Invalid or missing PORTED_DEVICE_MODEL (expected a model such as SM-A528B): $PORTED_DEVICE_MODEL_VALUE" >&2
        return 1
    fi
    case "${SHOW_CUSTOM,,}" in
        true|false) ;;
        *)
            echo "Invalid SHOW_CUSTOM_BUILD_NUMBER (expected true or false): $SHOW_CUSTOM" >&2
            return 1
            ;;
    esac

    # Capture the original identifier exactly once. On a re-run the recorded
    # value is reused, so branding cannot be appended twice and the firmware
    # provenance survives a second build pass.
    local ORIGINAL_DISPLAY_ID=""
    ORIGINAL_DISPLAY_ID="$(GET_PROP "$EXTRACTED_FIRM_DIR" system ro.zinerom.firmware.display.id)"
    if [ -z "$ORIGINAL_DISPLAY_ID" ]; then
        ORIGINAL_DISPLAY_ID="$(GET_PROP "$EXTRACTED_FIRM_DIR" system ro.build.display.id)"
        if [ -n "$ORIGINAL_DISPLAY_ID" ]; then
            BUILD_PROP "$EXTRACTED_FIRM_DIR" system ro.zinerom.firmware.display.id "$ORIGINAL_DISPLAY_ID" || return 1
        fi
    fi

    # The custom ROM version is independent from the firmware version and is
    # always recorded, whether or not it is shown in the display identifier.
    CUSTOM_ROM_VERSION="${ROM_NAME_VALUE} V${ROM_VERSION_VALUE}"
    export CUSTOM_ROM_VERSION
    BUILD_PROP "$EXTRACTED_FIRM_DIR" system ro.zinerom.version "$CUSTOM_ROM_VERSION" || return 1

    local DEVICE_LABEL="${TARGET_NAME:-$PORTED_DEVICE_MODEL_VALUE}"
    if [[ ! "$DEVICE_LABEL" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$ ]]; then
        DEVICE_LABEL="$PORTED_DEVICE_MODEL_VALUE"
    fi

    if [ "${SHOW_CUSTOM,,}" = "true" ]; then
        if [ -n "$ORIGINAL_DISPLAY_ID" ]; then
            CUSTOM_BUILD_ID="${ORIGINAL_DISPLAY_ID} | ${CUSTOM_ROM_VERSION} | ${DEVICE_LABEL}"
        else
            CUSTOM_BUILD_ID="${CUSTOM_ROM_VERSION} | ${DEVICE_LABEL}"
        fi
        echo "- Setting ro.build.display.id to $CUSTOM_BUILD_ID"
    else
        CUSTOM_BUILD_ID="$ORIGINAL_DISPLAY_ID"
        echo "- SHOW_CUSTOM_BUILD_NUMBER=false; keeping the original ro.build.display.id."
    fi
    export CUSTOM_BUILD_ID

    if [ -n "$CUSTOM_BUILD_ID" ]; then
        BUILD_PROP "$EXTRACTED_FIRM_DIR" system ro.build.display.id "$CUSTOM_BUILD_ID" || return 1
        if [ -f "$EXTRACTED_FIRM_DIR/product/etc/build.prop" ]; then
            BUILD_PROP "$EXTRACTED_FIRM_DIR" product ro.build.display.id "$CUSTOM_BUILD_ID" || return 1
        fi
    else
        echo "- WARNING: no original ro.build.display.id found; display identifier left unchanged." >&2
    fi

    local SYSTEM_PROP="$EXTRACTED_FIRM_DIR/system/system/build.prop"
    if [ ! -f "$SYSTEM_PROP" ]; then
        echo "ERROR: extracted system build.prop not found: $SYSTEM_PROP" >&2
        return 1
    fi

    local ORIGINAL_DISPLAY_ID
    ORIGINAL_DISPLAY_ID="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.display.id")"
    if [ -z "$ORIGINAL_DISPLAY_ID" ]; then
        echo "ERROR: firmware has no ro.build.display.id; refusing to invent a firmware identifier." >&2
        return 1
    fi

    # Strip a suffix a previous run of this engine added, so a re-run replaces
    # the branding instead of stacking it.
    local BASE_DISPLAY_ID="$ORIGINAL_DISPLAY_ID"
    case "$BASE_DISPLAY_ID" in
        *" | $ROM_NAME_VALUE V"*) BASE_DISPLAY_ID="${BASE_DISPLAY_ID%% | $ROM_NAME_VALUE V*}" ;;
    esac

    local BRAND_SUFFIX=" | ${ROM_NAME_VALUE} V${ROM_VERSION_VALUE} | ${DEVICE_LABEL}"
    local NEW_DISPLAY_ID="$BASE_DISPLAY_ID"
    if [ "$SHOW_BRAND" -eq 1 ]; then
        NEW_DISPLAY_ID="${BASE_DISPLAY_ID}${BRAND_SUFFIX}"
    fi

    # Capture provenance before touching anything. These properties are
    # read-only for this function and are verified again after the write.
    local PROVENANCE_KEYS=(ro.build.id ro.build.version.incremental ro.build.fingerprint ro.build.version.security_patch ro.build.PDA ro.build.version.oneui)
    declare -A PROVENANCE_BEFORE=()
    local key
    for key in "${PROVENANCE_KEYS[@]}"; do
        PROVENANCE_BEFORE[$key]="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "$key")"
    done

    local PART FILE DISPLAY_WRITTEN=0
    for PART in system product system_ext; do
        case "$PART" in
            system) FILE="$EXTRACTED_FIRM_DIR/system/system/build.prop" ;;
            product) FILE="$EXTRACTED_FIRM_DIR/product/etc/build.prop" ;;
            system_ext) FILE="$EXTRACTED_FIRM_DIR/system_ext/etc/build.prop" ;;
        esac
        [ -f "$FILE" ] || continue
        if grep -q '^ro.build.display.id=' "$FILE"; then
            BUILD_PROP "$EXTRACTED_FIRM_DIR" "$PART" "ro.build.display.id" "$NEW_DISPLAY_ID" || return 1
            DISPLAY_WRITTEN=1
        fi
        # The ROM version is independent of the firmware identity. It is written
        # to every build.prop that exists so the value is available wherever a
        # caller looks, and it never replaces a firmware property.
        BUILD_PROP "$EXTRACTED_FIRM_DIR" "$PART" "ro.zinerom.version" "$ROM_VERSION_VALUE" || return 1
        BUILD_PROP "$EXTRACTED_FIRM_DIR" "$PART" "ro.zinerom.firmware.display.id" "$BASE_DISPLAY_ID" || return 1
    done

    if [ "$DISPLAY_WRITTEN" -eq 0 ]; then
        echo "ERROR: no ro.build.display.id was found in system, product or system_ext." >&2
        return 1
    fi

    local ACTUAL_DISPLAY
    ACTUAL_DISPLAY="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.build.display.id")"
    if [ "$ACTUAL_DISPLAY" != "$NEW_DISPLAY_ID" ]; then
        echo "ERROR: ro.build.display.id was not written as expected (got '$ACTUAL_DISPLAY')." >&2
        return 1
    fi
    local after
    for key in "${PROVENANCE_KEYS[@]}"; do
        after="$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "$key")"
        if [ "$after" != "${PROVENANCE_BEFORE[$key]}" ]; then
            echo "ERROR: firmware provenance property $key changed from '${PROVENANCE_BEFORE[$key]}' to '$after'." >&2
            return 1
        fi
    done

    CUSTOM_BUILD_ID="$NEW_DISPLAY_ID"
    ORIGINAL_FIRMWARE_DISPLAY_ID="$BASE_DISPLAY_ID"
    ON_DEVICE_BUILD_ID="$NEW_DISPLAY_ID"
    ZINEROM_ROM_VERSION="$ROM_VERSION_VALUE"
    export CUSTOM_BUILD_ID ORIGINAL_FIRMWARE_DISPLAY_ID ON_DEVICE_BUILD_ID ZINEROM_ROM_VERSION

    if [ "$SHOW_BRAND" -eq 1 ]; then
        echo "- Appended ROM branding to the original firmware display ID (SHOW_CUSTOM_BUILD_NUMBER=true):"
        echo "    $BASE_DISPLAY_ID -> $NEW_DISPLAY_ID"
    else
        echo "- Preserved the original firmware display ID (SHOW_CUSTOM_BUILD_NUMBER=false): $NEW_DISPLAY_ID"
    fi
    echo "- ROM version stored independently as ro.zinerom.version=$ROM_VERSION_VALUE"

    if [ -n "${GITHUB_ENV:-}" ]; then
        printf 'CUSTOM_BUILD_ID=%s\n' "$CUSTOM_BUILD_ID" >> "$GITHUB_ENV"
        printf 'CUSTOM_ROM_VERSION=%s\n' "$CUSTOM_ROM_VERSION" >> "$GITHUB_ENV"
        printf 'SHOW_CUSTOM_BUILD_NUMBER=%s\n' "${SHOW_CUSTOM,,}" >> "$GITHUB_ENV"
    fi
}


REMOVE_TLC_ICC() {
    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

    if [ -d "${EXTRACTED_FIRM_DIR}/vendor" ]; then
        rm -f \
        "${EXTRACTED_FIRM_DIR}/vendor/bin/hw/vendor.samsung.hardware.tlc.iccc@1.0-service" \
        "${EXTRACTED_FIRM_DIR}/vendor/etc/init/vendor.samsung.hardware.tlc.iccc@1.0-service.rc" \
        "${EXTRACTED_FIRM_DIR}/vendor/etc/vintf/manifest/vendor.samsung.hardware.tlc.iccc@1.0-manifest.xml" \
        "${EXTRACTED_FIRM_DIR}/vendor/lib64/vendor.samsung.hardware.tlc.iccc@1.0-impl.so" \
        "${EXTRACTED_FIRM_DIR}/vendor/lib64/vendor.samsung.hardware.tlc.iccc@1.0.so"
    fi
}


DISABLE_SECURITY() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

	local EXTRACTED_FIRM_DIR="$1"

    echo -e "Disabling security related things."

    if [ -f "${EXTRACTED_FIRM_DIR}/product/etc/build.prop" ]; then
        echo "- Disabling factory reset protection from product."
        BUILD_PROP "$EXTRACTED_FIRM_DIR" "product" "ro.frp.pst" ""
    fi

	if [ -f "${EXTRACTED_FIRM_DIR}/vendor/build.prop" ]; then
        echo "- Disabling factory reset protection from vendor."
		BUILD_PROP "$EXTRACTED_FIRM_DIR" "vendor" "ro.frp.pst" ""
    fi

    if [ -f "${EXTRACTED_FIRM_DIR}/vendor/recovery-from-boot.p" ]; then
        echo "- Disabling stock recovery restoration."
        rm -rf "${EXTRACTED_FIRM_DIR}/vendor/recovery-from-boot.p"
    fi

	DISABLE_FBE "$EXTRACTED_FIRM_DIR"
	DISABLE_FDE "$EXTRACTED_FIRM_DIR"
	REMOVE_TLC_ICC "$EXTRACTED_FIRM_DIR"
}


APPLY_JDM_SPECIAL() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

	echo -e "Applying jdm device feature."

	local EXTRACTED_FIRM_DIR="$1"
	local ANDROID_VERSION=$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.build.version.release")

	rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app/SamsungCamera"

	if [ ! -f "$(pwd)/ZineROM/patches/mods/Apps/JDM_Camera_Files_Android_${ANDROID_VERSION}.zip" ]; then
		if curl -fsSL --connect-timeout 5 https://www.google.com >/dev/null; then
            wget -q --no-check-certificate\
                "https://github.com/SN-Abdullah-Al-Noman/Samsung_Special/releases/download/Android_${ANDROID_VERSION}/JDM_Camera_Files_Android_${ANDROID_VERSION}.zip" \
                -O "$(pwd)/ZineROM/patches/mods/Apps/JDM_Camera_Files_Android_${ANDROID_VERSION}.zip"
        else
            echo "- No internet connection available. Unable to download: Samsung_OCRDataProvider_Android_${ANDROID_VERSION}.zip"
            return 1
        fi
    fi

    if [ -f "$(pwd)/ZineROM/patches/mods/Apps/JDM_Camera_Files_Android_${ANDROID_VERSION}.zip" ]; then
        rm -rf "$(pwd)/ZineROM/patches/mods/Apps/JDM_Camera_Files_Android_${ANDROID_VERSION}"
        unzip -o "$(pwd)/ZineROM/patches/mods/Apps/JDM_Camera_Files_Android_${ANDROID_VERSION}.zip" \
            -d "$(pwd)/ZineROM/patches/mods/Apps/JDM_Camera_Files_Android_${ANDROID_VERSION}" >/dev/null 2>&1

        cp -rfa "$(pwd)/ZineROM/patches/mods/Apps/JDM_Camera_Files_Android_${ANDROID_VERSION}/." "${EXTRACTED_FIRM_DIR}/"
    fi
}


ADD_CHINA_SMART_MANAGER() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

	echo "Adding China smart manager."

	if [ ! -d "${EXTRACTED_FIRM_DIR}/system" ]; then
        echo "No extracted firmware found."
        return 1
    fi

    local PRODUCT_BRAND=$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.product.system.brand")
    local ANDROID_VERSION=$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.build.version.release")
	
    if [ "$PRODUCT_BRAND" != "samsung" ]; then
	     echo "- Unsupported Android product: $PRODUCT_BRAND"
        return 0
    fi

    if [[ ! "$ANDROID_VERSION" =~ ^(14|15|16)$ ]]; then
        echo "- Unsupported Android version: $ANDROID_VERSION"
        return 0
    fi

	if [ -f "${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml"
    elif [ -f "${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml"
    else
        echo "- Error: floating_feature.xml not found!"
        return 1
    fi

	if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system/priv-app/SmartManagerCN" ] && \
        [ ! -f "$(pwd)/ZineROM/patches/mods/Apps/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}.zip" ]; then

        if curl -fsSL --connect-timeout 5 https://www.google.com >/dev/null; then
            wget -q --no-check-certificate\
                "https://github.com/SN-Abdullah-Al-Noman/Samsung_Special/releases/download/Android_${ANDROID_VERSION}/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}.zip" \
                -O "$(pwd)/ZineROM/patches/mods/Apps/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}.zip"
        else
            echo "- No internet connection available. Unable to download: Samsung_SmartManagerCN_Android_${ANDROID_VERSION}.zip"
            return 1
        fi
    fi

    if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system/priv-app/SmartManagerCN" ] && \
        [ -f "$(pwd)/ZineROM/patches/mods/Apps/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}.zip" ]; then

        rm -rf "$(pwd)/ZineROM/patches/mods/Apps/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}"
        unzip -o "$(pwd)/ZineROM/patches/mods/Apps/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}.zip" \
            -d "$(pwd)/ZineROM/patches/mods/Apps/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}" >/dev/null 2>&1

        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app/AppLock"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app/Firewall"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app/SmartManager_v5"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app/SmartManagerCN"

        cp -rfa "$(pwd)/ZineROM/patches/mods/Apps/Samsung_SmartManagerCN_Android_${ANDROID_VERSION}/." "${EXTRACTED_FIRM_DIR}/"

        UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" \
            "SEC_FLOATING_FEATURE_SMARTMANAGER_CONFIG_PACKAGE_NAME" \
            "com.samsung.android.sm_cn"
    fi

    chmod -R u+rwX "$EXTRACTED_FIRM_DIR"
}


ADD_SAMSUNG_FLAGSHIP_APPS() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"

	echo -e "Adding samsung full ONEUI apps."

	if [ ! -d "${EXTRACTED_FIRM_DIR}/system" ]; then
        echo "No extracted firmware found."
        return 1
    fi

	local PRODUCT_BRAND=$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.product.system.brand")
    local ANDROID_VERSION=$(GET_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.system.build.version.release")

	if [ "$PRODUCT_BRAND" != "samsung" ]; then
        return 1
    fi

	if [[ ! "$ANDROID_VERSION" =~ ^(14|15|16|17)$ ]]; then
        echo "- Unsupported Android version: $ANDROID_VERSION"
        return 1
    fi

	if [ -f "${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/system/system/etc/floating_feature.xml"
    elif [ -f "${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml" ]; then
        local TARGET_ROM_FLOATING_FEATURE="${EXTRACTED_FIRM_DIR}/vendor/etc/floating_feature.xml"
    else
        echo "- Error: floating_feature.xml not found!"
		return 1
    fi

    echo "- Adding Photo editor ai full."
	
	if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system/priv-app/PhotoEditor_AIFull" ] && \
        [ ! -f "$(pwd)/ZineROM/patches/mods/Apps/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}.zip" ]; then

        if curl -fsSL --connect-timeout 5 https://www.google.com >/dev/null; then
            wget -q --no-check-certificate\
                "https://github.com/SN-Abdullah-Al-Noman/Samsung_Special/releases/download/Android_${ANDROID_VERSION}/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}.zip" \
                -O "$(pwd)/ZineROM/patches/mods/Apps/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}.zip"
        else
            echo "- No internet connection available. Unable to download: Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}.zip"
            return 1
        fi
    fi

    if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system/priv-app/PhotoEditor_AIFull" ] && \
        [ -f "$(pwd)/ZineROM/patches/mods/Apps/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}.zip" ]; then

        rm -rf "$(pwd)/ZineROM/patches/mods/Apps/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}"

        unzip -o "$(pwd)/ZineROM/patches/mods/Apps/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}.zip" \
            -d "$(pwd)/ZineROM/patches/mods/Apps/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}" >/dev/null 2>&1

        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/ailasso"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/ailassomatting"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/inpainting"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/objectremoval"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/reflectionremoval"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/shadowremoval"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/etc/style_transfer"
        rm -rf "${EXTRACTED_FIRM_DIR}/system/system/priv-app"/PhotoEditor_*

		if [ -f "$TARGET_ROM_FLOATING_FEATURE" ]; then
            UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_GENAI_SUPPORT_IMAGE_CLIPPER" "TRUE"
            UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_GENAI_SUPPORT_OBJECT_ERASER" "TRUE"
            UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_GENAI_SUPPORT_REFLECTION_ERASER" "TRUE"
            UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_GENAI_SUPPORT_SHADOW_ERASER" "TRUE"
            UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_GENAI_SUPPORT_SMART_LASSO" "TRUE"
            UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_GENAI_SUPPORT_SPOT_FIXER" "TRUE"
            UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_GENAI_SUPPORT_STYLE_TRANSFER" "TRUE"
		fi

        cp -rfa "$(pwd)/ZineROM/patches/mods/Apps/Samsung_PhotoEditor_AIFull_Android_${ANDROID_VERSION}/." "${EXTRACTED_FIRM_DIR}/"
    fi

    if [ -f "${EXTRACTED_FIRM_DIR}/system/system/cameradata/portrait_data/single_bokeh_feature.json" ]; then
        sed -i '0,/"ModelType": "MODEL_TYPE_INSTANCE_CAPTURE"/s//"ModelType": "MODEL_TYPE_OBJ_INSTANCE_CAPTURE"/' \
        "${EXTRACTED_FIRM_DIR}/system/system/cameradata/portrait_data/single_bokeh_feature.json"
    fi

    if [[ "$ANDROID_VERSION" == "17" ]]; then
        echo "- Android 17 PhotoEditor is supported; skipping unverified OCR and Important Apps payloads."
    else
    echo "- Adding Samsung OCR Data Provider."

    if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system/app/OCRDataProvider" ] && \
        [ ! -f "$(pwd)/ZineROM/patches/mods/Apps/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}.zip" ]; then

		if curl -fsSL --connect-timeout 5 https://www.google.com >/dev/null; then
            wget -q --no-check-certificate\
                "https://github.com/SN-Abdullah-Al-Noman/Samsung_Special/releases/download/Android_${ANDROID_VERSION}/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}.zip" \
                -O "$(pwd)/ZineROM/patches/mods/Apps/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}.zip"
        else
            echo "- No internet connection available. Unable to download: Samsung_OCRDataProvider_Android_${ANDROID_VERSION}.zip"
            return 1
        fi
    fi

    if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system/app/OCRDataProvider" ] && \
        [ -f "$(pwd)/ZineROM/patches/mods/Apps/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}.zip" ]; then

        rm -rf "$(pwd)/ZineROM/patches/mods/Apps/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}"
        unzip -o "$(pwd)/ZineROM/patches/mods/Apps/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}.zip" \
            -d "$(pwd)/ZineROM/patches/mods/Apps/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}" >/dev/null 2>&1

        sed -i '/SEC_FLOATING_FEATURE_CAMERA_CONFIG_OCR_ENGINE_UNSUPPORT /d' "$TARGET_ROM_FLOATING_FEATURE"
        UPDATE_FLOATING_FEATURE "$TARGET_ROM_FLOATING_FEATURE" "SEC_FLOATING_FEATURE_CAMERA_CONFIG_STRIDE_OCR_VERSION" "V2"

        cp -rfa "$(pwd)/ZineROM/patches/mods/Apps/Samsung_OCRDataProvider_Android_${ANDROID_VERSION}/." "${EXTRACTED_FIRM_DIR}/"

		if [ ! -d "${EXTRACTED_FIRM_DIR}/system/system/app/OCRDataProvider" ]; then
	        cp -rfa "$(pwd)/ZineROM/patches/mods/Apps/OCR/." "${EXTRACTED_FIRM_DIR}/"
        fi
    fi

	echo "- Adding Samsung Important Apps."

    if [ ! -f "$(pwd)/ZineROM/patches/mods/Apps/Samsung_Important_Apps_Android_${ANDROID_VERSION}.zip" ]; then
        if curl -fsSL --connect-timeout 5 https://www.google.com >/dev/null; then
            wget -q --no-check-certificate\
                "https://github.com/SN-Abdullah-Al-Noman/Samsung_Special/releases/download/Android_${ANDROID_VERSION}/Samsung_Important_Apps_Android_${ANDROID_VERSION}.zip" \
               -O "$(pwd)/ZineROM/patches/mods/Apps/Samsung_Important_Apps_Android_${ANDROID_VERSION}.zip"
        else
            echo "No internet connection available. Unable to download: Samsung_Important_Apps_Android_${ANDROID_VERSION}.zip"
            return 1
        fi
    fi

    if [ -s "$(pwd)/ZineROM/patches/mods/Apps/Samsung_Important_Apps_Android_${ANDROID_VERSION}.zip" ]; then
        rm -rf "$(pwd)/ZineROM/patches/mods/Apps/Samsung_Important_Apps_Android_${ANDROID_VERSION}"
        unzip -o "$(pwd)/ZineROM/patches/mods/Apps/Samsung_Important_Apps_Android_${ANDROID_VERSION}.zip" \
            -d "$(pwd)/ZineROM/patches/mods/Apps/Samsung_Important_Apps_Android_${ANDROID_VERSION}" >/dev/null 2>&1

        cp -rfa "$(pwd)/ZineROM/patches/mods/Apps/Samsung_Important_Apps_Android_${ANDROID_VERSION}/." "${EXTRACTED_FIRM_DIR}/"
    fi
    fi

    chmod -R u+rwX "$EXTRACTED_FIRM_DIR"
}


APPLY_CUSTOM_FEATURES() {
    echo " "

    if [ "$#" -ne 1 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR>"
        return 1
    fi

	local EXTRACTED_FIRM_DIR="$1"

	echo -e "Applying usefull features."

    if [ -d "$(pwd)/ZineROM/media/docs" ]; then
        cp -a "$(pwd)/ZineROM/media/docs/." "$(pwd)/OUT"
    fi

	if [ ! -d "${EXTRACTED_FIRM_DIR}/system" ]; then
		echo "- No extracted firmware found."
        return 1
    fi

	echo -e "- Adding build prop tweak."
	BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.product.locale" "en-US"
    BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "fw.max_users" "5"
    BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "fw.show_multiuserui" "1"
    BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "wifi.interface=" "wlan0"
    BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "wlan.wfd.hdcp" "disable"
	BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.telephony.sim_slots.count" "2"
	BUILD_PROP "$EXTRACTED_FIRM_DIR" "system" "ro.surface_flinger.protected_contents" "true"
	BUILD_PROP "$EXTRACTED_FIRM_DIR" "product" "ro.product.locale" "en-US"

	APPLY_CUSTOM_FLOATING_FEATURE "$EXTRACTED_FIRM_DIR"

    chmod -R u+rwX "$EXTRACTED_FIRM_DIR"
}


DECODE_OMC() {
    echo " "

    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> <OUT_DIR>"
        return 1
    fi

    echo -e "-Decoding CSC - odm,optics."

    if ! command -v java >/dev/null 2>&1; then
        echo -e "- Java is not installed."
        return 1
    fi

    local FW_DIR="$1"
	local OUT_DIR="$2"

    if [ -d "${FW_DIR}/odm/etc/omc" ]; then
        rm -rf "${OUT_DIR}/odm_decoded"

        echo "- Decoding odm/etc/omc in ${OUT_DIR}"

        java -jar "$omc_decoder" \
            -i "${FW_DIR}/odm/etc/omc" \
            -o "${OUT_DIR}/odm_decoded" \
            >/dev/null 2>&1 || {
                echo -e "- Failed decoding odm/etc/omc."
            }
	else
	     echo "- No odm found."
    fi

    if [ -d "${FW_DIR}/optics" ]; then
        rm -rf "${OUT_DIR}/optics_decoded"

        echo "- Decoding optics in ${OUT_DIR}"

        java -jar "$omc_decoder" \
            -i "${FW_DIR}/optics" \
            -o "${OUT_DIR}/optics_decoded" \
            >/dev/null 2>&1 || {
                echo -e "- Failed decoding optics."
            }
	else
	     echo "- No optics found."
    fi
}


GEN_FS_CONFIG() {
    echo " "

    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> <PARTITION_FOLDER_NAME>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local PARTITION="$2"

    [ ! -d "${EXTRACTED_FIRM_DIR}/$PARTITION" ] && {
        echo -e "- Partition not found: $PARTITION"
        return 1
    }

    [ "$PARTITION" = "config" ] && return

    local FS_CONFIG="${EXTRACTED_FIRM_DIR}/config/${PARTITION}_fs_config"
    local TMP_EXISTING="$(mktemp)"

    touch "$FS_CONFIG"

    echo -e "Generating fs_config for partition: $PARTITION"

    awk '{print $1}' "$FS_CONFIG" | sort -u > "$TMP_EXISTING"

    find "${EXTRACTED_FIRM_DIR}/$PARTITION" -mindepth 1 \( -type f -o -type d -o -type l \) | while IFS= read -r item; do

        REL_PATH="${item#${EXTRACTED_FIRM_DIR}/$PARTITION/}"
        PATH_ENTRY="$PARTITION/$REL_PATH"

        grep -qxF "$PATH_ENTRY" "$TMP_EXISTING" && continue

        if [ -d "$item" ]; then
            echo -e "- Adding: $PATH_ENTRY 0 0 0755"
            printf "%s 0 0 0755\n" "$PATH_ENTRY" >> "$FS_CONFIG"

        else
            if [[ "$REL_PATH" == */bin/* ]]; then
                echo -e "- Adding: $PATH_ENTRY 0 2000 0755"
                printf "%s 0 2000 0755\n" "$PATH_ENTRY" >> "$FS_CONFIG"
            else
                echo -e "- Adding: $PATH_ENTRY 0 0 0644"
                printf "%s 0 0 0644\n" "$PATH_ENTRY" >> "$FS_CONFIG"
            fi
        fi

    done

    rm -f "$TMP_EXISTING"

    echo -e "- $PARTITION fs_config generated"
}


GEN_FILE_CONTEXTS() {
    echo " "

    if [ "$#" -ne 2 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> <PARTITION_FOLDER_NAME>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local PARTITION="$2"

	local CONTEXT="u:object_r:system_file:s0"
        
    if [[ "$PARTITION" == odm* || "$PARTITION" == vendor* ]]; then
        CONTEXT="u:object_r:vendor_file:s0"
    fi

    [ ! -d "${EXTRACTED_FIRM_DIR}/$PARTITION" ] && {
        echo -e "- Partition not found: $PARTITION"
        return 1
    }

    [ "$PARTITION" = "config" ] && return

    escape_path() {
        local path="$1"
        local result=""
        local c

        for ((i=0; i<${#path}; i++)); do
            c="${path:i:1}"

            case "$c" in
                '.'|'+'|'['|']'|'*'|'?'|'^'|'$'|'\\')
                    result+="\\$c"
                    ;;
                *)
                    result+="$c"
                    ;;
            esac
        done

        printf '%s' "$result"
    }

    local FILE_CONTEXTS="${EXTRACTED_FIRM_DIR}/config/${PARTITION}_file_contexts"

    touch "$FILE_CONTEXTS"

    echo -e "Generating file_contexts for partition: $PARTITION"

    declare -A EXISTING=()

    while IFS= read -r line || [[ -n "$line" ]]; do
        [ -z "$line" ] && continue

        local PATH_ONLY=$(echo -e "$line" | awk '{print $1}')

        EXISTING["$PATH_ONLY"]=1

    done < "$FILE_CONTEXTS"

    find "${EXTRACTED_FIRM_DIR}/$PARTITION" -mindepth 1 \( -type f -o -type d -o -type l \) | while IFS= read -r item; do

        local REL_PATH="${item#${EXTRACTED_FIRM_DIR}/$PARTITION}"
        local PATH_ENTRY="/$PARTITION$REL_PATH"

        local ESCAPED_PATH="/$(escape_path "${PATH_ENTRY#/}")"

        [[ -n "${EXISTING[$ESCAPED_PATH]-}" ]] && continue

        local BASENAME=$(basename "$item")

        if [[ "$BASENAME" == "linker" || "$BASENAME" == "linker64" ]]; then
            CONTEXT="u:object_r:system_linker_exec:s0"
        fi

        if [[ "$BASENAME" == "[" ]]; then
            CONTEXT="u:object_r:system_file:s0"
        fi

        printf "%s %s\n" "$ESCAPED_PATH" "$CONTEXT" >> "$FILE_CONTEXTS"

        echo -e "- Added: $ESCAPED_PATH"

        EXISTING["$ESCAPED_PATH"]=1

    done

    if ! grep -qE "^/${PARTITION}\(/\.\*\)\?[[:space:]]" "$FILE_CONTEXTS"; then
        printf "/%s(/.*)? %s\n" "$PARTITION" "$CONTEXT" >> "$FILE_CONTEXTS"
        echo "- Added: /${PARTITION}(/.*)? ${CONTEXT}"
    fi

    echo -e "- $PARTITION file_contexts generated"

    unset EXISTING
}


MERGE_FOR_DSU() {
    local EXTRACTED_FIRM_DIR="$1"
    echo "================================================="
    echo "🔄 Merging product & system_ext into system (DSU)"
    echo "================================================="

    local SYS_DIR="${EXTRACTED_FIRM_DIR}/system/system"
    local CONF_DIR="${EXTRACTED_FIRM_DIR}/config"

    # 1. Merge product
    if [ -d "${EXTRACTED_FIRM_DIR}/product" ]; then
        echo "- Merging product into system/system/product..."
        [ -L "${SYS_DIR}/product" ] && rm -f "${SYS_DIR}/product"
        mkdir -p "${SYS_DIR}/product" || true
        cp -rfa "${EXTRACTED_FIRM_DIR}/product/." "${SYS_DIR}/product/" 2>/dev/null || true
        rm -rf "${EXTRACTED_FIRM_DIR}/product"

        if [ -f "${CONF_DIR}/product_fs_config" ]; then
            sed 's|^product/|system/product/|' "${CONF_DIR}/product_fs_config" >> "${CONF_DIR}/system_fs_config"
            rm -f "${CONF_DIR}/product_fs_config"
        fi
        if [ -f "${CONF_DIR}/product_file_contexts" ]; then
            sed 's|^/product|/system/product|' "${CONF_DIR}/product_file_contexts" >> "${CONF_DIR}/system_file_contexts"
            rm -f "${CONF_DIR}/product_file_contexts"
        fi
    fi

    # 2. Merge system_ext
    if [ -d "${EXTRACTED_FIRM_DIR}/system_ext" ]; then
        echo "- Merging system_ext into system/system/system_ext..."
        [ -L "${SYS_DIR}/system_ext" ] && rm -f "${SYS_DIR}/system_ext"
        mkdir -p "${SYS_DIR}/system_ext" || true
        cp -rfa "${EXTRACTED_FIRM_DIR}/system_ext/." "${SYS_DIR}/system_ext/" 2>/dev/null || true
        rm -rf "${EXTRACTED_FIRM_DIR}/system_ext"

        if [ -f "${CONF_DIR}/system_ext_fs_config" ]; then
            sed 's|^system_ext/|system/system_ext/|' "${CONF_DIR}/system_ext_fs_config" >> "${CONF_DIR}/system_fs_config"
            rm -f "${CONF_DIR}/system_ext_fs_config"
        fi
        if [ -f "${CONF_DIR}/system_ext_file_contexts" ]; then
            sed 's|^/system_ext|/system/system_ext|' "${CONF_DIR}/system_ext_file_contexts" >> "${CONF_DIR}/system_file_contexts"
            rm -f "${CONF_DIR}/system_ext_file_contexts"
        fi
    fi
    echo "✅ Merge complete for DSU Single Image."
}


BUILD_IMG() {
    echo " "

    if [ "$#" -ne 4 ]; then
        echo -e "Usage: ${FUNCNAME[0]} <EXTRACTED_FIRM_DIR> all|img_name <FILE_SYSTEM> <OUT_DIR>"
        return 1
    fi

    local EXTRACTED_FIRM_DIR="$1"
    local MODE="$2"
    local FILE_SYSTEM="$3"
    local OUT_DIR="$4"

    mkdir -p "$OUT_DIR"

    # Auto merge for DSU Single Image if option is true
    if [ "$BUILD_DSU_SINGLE_IMG" = "true" ] || [ "$BUILD_DSU_SINGLE_IMG" = "True" ]; then
        MERGE_FOR_DSU "$EXTRACTED_FIRM_DIR"
    fi

    build_img() {
        local PARTITION="$1"

        mkdir -p "${EXTRACTED_FIRM_DIR}/${PARTITION}/lost+found"

        GEN_FS_CONFIG "$EXTRACTED_FIRM_DIR" "$PARTITION"
        GEN_FILE_CONTEXTS "$EXTRACTED_FIRM_DIR" "$PARTITION"

        local SOURCE_DIR="${EXTRACTED_FIRM_DIR}/$PARTITION"
        local OUT_IMG="$OUT_DIR/${PARTITION}.img"
        local FS_CONFIG="${EXTRACTED_FIRM_DIR}/config/${PARTITION}_fs_config"
        local FILE_CONTEXTS="${EXTRACTED_FIRM_DIR}/config/${PARTITION}_file_contexts"

        [[ -d "$SOURCE_DIR" ]] || return

        local EXTRACTED_SIZE=$(du -sb --apparent-size "$SOURCE_DIR" | cut -f1)
        local MOUNT_POINT="/$PARTITION"

        rm -rf "$OUT_IMG"

        [[ -f "$FS_CONFIG" ]] || {
            echo -e "Warning: $FS_CONFIG missing, skipping $PARTITION"
            return
        }

        [[ -f "$FILE_CONTEXTS" ]] || {
            echo -e "Warning: $FILE_CONTEXTS missing, skipping $PARTITION"
            return
        }

        sort -u "$FILE_CONTEXTS" -o "$FILE_CONTEXTS"
        sort -u "$FS_CONFIG" -o "$FS_CONFIG"

        if [[ "$FILE_SYSTEM" == "erofs" ]]; then
            echo " "
            echo -e "Building erofs image: $OUT_IMG"

            $mkfs_erofs \
                --mount-point="$MOUNT_POINT" \
                --fs-config-file="$FS_CONFIG" \
                --file-contexts="$FILE_CONTEXTS" \
                -z lz4hc \
                -b 4096 \
                -T 1199145600 \
                "$OUT_IMG" "$SOURCE_DIR" >/dev/null 2>&1

        elif [[ "$FILE_SYSTEM" == "ext4" ]]; then
            echo " "
            echo -e "Building ext4 image: $OUT_IMG"

            SIZE=$(((EXTRACTED_SIZE + 4095) / 4096 * 4096))
            EXTENDED_SIZE=$((SIZE + SIZE / 5))

            if [ "$EXTENDED_SIZE" -lt "4349952" ]; then
                EXTENDED_SIZE="4349952"
            fi

            $make_ext4fs \
                -l "$EXTENDED_SIZE" \
                -J \
                -b 4096 \
                -S "$FILE_CONTEXTS" \
                -C "$FS_CONFIG" \
                -a "$MOUNT_POINT" \
                -L "$PARTITION" \
                "$OUT_IMG" "$SOURCE_DIR"

            resize2fs -M "$OUT_IMG"

        elif [[ "$FILE_SYSTEM" == "f2fs" ]]; then
            echo " "
            echo -e "Building f2fs image: $OUT_IMG"

            SIZE=$(((EXTRACTED_SIZE + 511) / 512 * 512))
            EXTENDED_SIZE=$((SIZE + SIZE / 8))

            if [ "$EXTENDED_SIZE" -lt "60000000" ]; then
                EXTENDED_SIZE="60000000"
            fi

            truncate -s "$EXTENDED_SIZE" "$OUT_IMG"

            $make_f2fs \
                -f -q \
                -g android \
                -O extra_attr,inode_checksum,sb_checksum,compression \
                -l "$MOUNT_POINT" \
                "$OUT_IMG"

            $sload_f2fs \
                -f "$SOURCE_DIR" \
                -C "$FS_CONFIG" \
                -s "$FILE_CONTEXTS" \
                -t "$MOUNT_POINT" \
                -P \
                -c \
                -L 2 \
                -a lz4 \
                "$OUT_IMG"

            img2simg "$OUT_IMG" "${OUT_IMG}.sparse"
            rm -rf "$OUT_IMG"
            mv "${OUT_IMG}.sparse" "$OUT_IMG"

        else
            echo -e "- Unsupported filesystem: $FILE_SYSTEM"
            return
        fi
    }

    if [ "$MODE" = "all" ]; then

        for PART in "$EXTRACTED_FIRM_DIR"/*; do
            [[ -d "$PART" ]] || continue

            local PARTITION="$(basename "$PART")"

            [[ "$PARTITION" == "config" ]] && continue

            build_img "$PARTITION"
        done

    else
        build_img "$MODE"
    fi

    chmod -R u+rwX "$OUT_DIR"
}


BUILD_SUPER_IMG() {
    echo " "

    local IMG_DIR="$1"
    local OUTPUT_DIR="$2"
    local OUTPUT_IMG="$OUTPUT_DIR/super.img"

    echo "Building: super.img"

    [ ! -d "$IMG_DIR" ] && {
        echo "- Input folder not found: $IMG_DIR"
        return 1
    }

    local PARTITIONS=""
    local IMAGES=""
    local TOTAL_SIZE=0
    local VALID_IMAGES=0

    rm -f "$OUTPUT_IMG"

    for img in "$IMG_DIR"/*.img; do
        [ -e "$img" ] || continue

        local name="$(basename "$img")"

        case "$name" in
            boot.img|init_boot.img|recovery.img|vbmeta.img|vbmeta_system.img|vbmeta_vendor.img|dtbo.img|userdata.img|cache.img|metadata.img|vendor_boot.img|super.img)
                echo "- Skipping $name"
                continue
                ;;
        esac

        local part_name="${name%.img}"
        local size=$(stat -c%s "$img")

        [ "$size" -le 0 ] && {
            echo "- Skipping empty image: $name"
            continue
        }

        # The bundled lpmake is the upstream Android 11 build (see
        # tools/lp/README.md), whose backed_block.len is a 32-bit field: a
        # partition image of 4 GiB or more overflows it, and
        # sparse_file_write fails with EINVAL (-22) only after the whole ROM
        # has been built. Name the requirement here instead of publishing a
        # super.img that lpmake could not pack.
        if [ "$size" -ge 4294967296 ] && [ "${ZINEROM_LPM_64BIT_BACKED_BLOCK_LEN:-false}" != "true" ]; then
            echo "- $name is $size bytes (4 GiB or more), which the bundled lpmake cannot pack." >&2
            echo "  A 4 GiB+ input needs an lpmake with a 64-bit backed_block.len; the upstream Android 11 build fails sparse_file_write with EINVAL (-22)." >&2
            echo "  Install a patched lpmake and set ZINEROM_LPM_64BIT_BACKED_BLOCK_LEN=true only then." >&2
            return 1
        fi

        echo "Adding: $part_name ($size bytes)"

        PARTITIONS+=" --partition ${part_name}:readonly:${size}:main"
        IMAGES+=" --image ${part_name}=$img"
        TOTAL_SIZE=$((TOTAL_SIZE + size))
        VALID_IMAGES=1
    done

    [ "$VALID_IMAGES" -eq 0 ] && {
        echo "- No valid logical partition images found"
        return 1
    }

    TOTAL_SIZE=$((TOTAL_SIZE + 4194304))

    $lpmake \
	    --device super:$TOTAL_SIZE \
        --metadata-size 65536 \
        --metadata-slots 2 \
		--group main:$TOTAL_SIZE \
		--block-size 4096 \
        $PARTITIONS \
        $IMAGES \
        --output "$OUTPUT_IMG"
}
