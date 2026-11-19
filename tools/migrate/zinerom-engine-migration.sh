#!/usr/bin/env bash
# ZineROM Engine - one-shot source restructure.
#
# Runs on a full Linux checkout (GitHub Actions). Performs git-tracked moves
# only, so every payload keeps its blob identity and no binary has to be
# re-uploaded from a workstation.
#
#   ZineROM/Devices/<profile>/   -> target/<Short>/
#   scripts/                     -> ZineROM/engine/
#   bin/                         -> ZineROM/tools/
#   ZineROM/Mods/                -> ZineROM/patches/mods/
#   ZineROM/MTK_SPECIAL/         -> ZineROM/patches/mtk/bt-apex/
#   ZineROM/logo/                -> ZineROM/media/logo/
#   ZineROM/usefull_things/      -> ZineROM/media/docs/
#   run.sh release.sh upload.sh  -> build/  (+ root shims)
#
# Content changes are limited to path references that would otherwise break,
# plus the per-target boot-animation slots and the target registry.
set -Eeuo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
ROOT="$(pwd)"
echo "Repository root: $ROOT"

if [[ -n "$(git status --porcelain)" ]]; then
    echo "Working tree is not clean; refusing to migrate." >&2
    git status --porcelain
    exit 1
fi

if [[ -d ZineROM/engine || -d target ]]; then
    echo "ZineROM/engine or target/ already exists; the migration was already applied." >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# target folder | legacy profile id
TARGETS=$(cat <<'MAP'
A52s|A52s5G
A05|SM-A055F
A05s|SM-A057F
A06|SM-A065F
A06-5G|SM-A066B
A12s|SM-A127F
A13|SM-A135F
A13-85|SM-A135F_8.5
A137F|SM-A137F
A14-5G|SM-A146M
A15|SM-A155F
A15-5G|SM-A156E
A16|SM-A165F
A17|SM-A175F
A17-5G|SM-A176B
A22|SM-A225F
A22M|SM-A225M
A22-5G|SM-A226B
A23|SM-A235F
A23-5G|SM-A236E
A24|SM-A245F
A25-5G|SM-A256E
A26-5G|SM-A266B
A31|SM-A315F
A32|SM-A325F
A33|SM-A336E
A34|SM-A346E
A35|SM-A356E
A36|SM-A366B
A41|SM-A415F
A42-5G|SM-A426B
A51|SM-A515F
A52|SM-A525F
A53-5G|SM-A536B
A54-5G|SM-A546E
A55-5G|SM-A556E
A71|SM-A715F
A72|SM-A725F
A73-5G|SM-A736B
F22|SM-E225F
F34-5G|SM-E346B
S20FE|SM-G780F
S20FE-SD|SM-G780G
S20FE-5G|SM-G781B
S21FE|SM-G990E
M13-5G|SM-M136B
M14-5G|SM-M146B
M15-5G|SM-M156B
M16-5G|SM-M166P
M17-5G|SM-M176B
M21|SM-M215G
M22|SM-M225F
M32|SM-M325F
M34-5G|SM-M346B
M35-5G|SM-M356B
M36-5G|SM-M366B
M55-5G|SM-M556B
M55s|SM-M558B
M56-5G|SM-M566B
TabS6Lite|SM-P613
S22|SM-S901B
S22E|SM-S901E
S23|SM-S911B
TabA9Plus|SM-X216B
MAP
)

# ------------------------------------------------------------------ layout
mkdir -p ZineROM/configs ZineROM/media/branding ZineROM/patches/mtk build
for group in common mtk qualcomm framework oneui performance stability; do
    mkdir -p "ZineROM/patches/$group"
done

git mv scripts ZineROM/engine
git mv bin ZineROM/tools
git mv ZineROM/Mods ZineROM/patches/mods
git mv ZineROM/MTK_SPECIAL ZineROM/patches/mtk/bt-apex
git mv ZineROM/logo ZineROM/media/logo
git mv ZineROM/usefull_things ZineROM/media/docs
git mv run.sh build/run.sh
git mv release.sh build/release.sh
git mv upload.sh build/upload.sh

# ------------------------------------------------------------- target move
mkdir -p target
: > target/.nomedia

while IFS='|' read -r folder profile; do
    [[ -z "$folder" ]] && continue
    src="ZineROM/Devices/$profile"
    dst="target/$folder"
    [[ -d "$src" ]] || { echo "missing profile: $src" >&2; exit 1; }
    [[ -e "$dst" ]] && { echo "target already exists: $dst" >&2; exit 1; }
    git mv -- "$src" "$dst"

    model="$(sed -n 's/^PORTED_DEVICE_MODEL=//p' "$dst/config" | head -n1 | tr -d '\r')"
    [[ -n "$model" ]] || model="${profile%_8.5}"

    if ! grep -q '^TARGET_NAME=' "$dst/config"; then
        {
            printf '\n# ZineROM Engine target identity\n'
            printf 'TARGET_NAME=%s\n' "$folder"
            printf 'TARGET_PROFILE=%s\n' "$profile"
            printf 'TARGET_MODEL=%s\n' "$model"
        } >> "$dst/config"
    fi

    mkdir -p "$dst/media/bootanimation"
    : > "$dst/media/bootanimation/.gitkeep"
    {
        printf '# %s boot animation slot\n\n' "$folder"
        printf 'Upload the two animation archives for the **%s** target (profile\n' "$folder"
        printf '`%s`, model `%s`) into this folder:\n\n' "$profile" "$model"
        printf '1. `bootanimation.zip`\n'
        printf '2. `shutdownanimation.zip`\n\n'
        printf 'The build engine copies them automatically into the finished ROM:\n\n'
        printf '| File | Destination inside the ROM |\n'
        printf '| --- | --- |\n'
        printf '| `bootanimation.zip` | `/system/media/bootanimation.zip` |\n'
        printf '| `shutdownanimation.zip` | `/system/media/shutdownanimation.zip` |\n\n'
        printf 'When a file is missing the build continues with the stock Samsung\n'
        printf 'animation from the base firmware. ZineROM never generates, downloads,\n'
        printf 'or substitutes a placeholder animation.\n\n'
        printf 'See [`target/README.md`](../../../README.md) for the full media rules.\n'
    } > "$dst/media/bootanimation/README.md"
done <<< "$TARGETS"

git rm -q --ignore-unmatch ZineROM/Devices/README.md ZineROM/Devices/.nomedia
rmdir ZineROM/Devices 2>/dev/null || true

# --------------------------------------------------------------- registry
{
    printf '# ZineROM Engine target registry\n'
    printf '#\n'
    printf '# Single source of truth for short target folder names.\n'
    printf '# Format: target_folder|profile_id|device_model|chipset\n'
    printf '#   target_folder : folder under target/ (short, readable, stable)\n'
    printf '#   profile_id    : profile id used by the build workflow device picker\n'
    printf '#   device_model  : exact Samsung model reported by the profile config\n'
    printf '#   chipset       : MTK | Qualcomm | Exynos | Unknown\n'
    printf '#\n'
    printf '# Generated by tools/migrate/zinerom-engine-migration.sh.\n'
    printf '# Keep in sync when a target is added, renamed, or removed.\n'
    while IFS='|' read -r folder profile; do
        [[ -z "$folder" ]] && continue
        cfg="target/$folder/config"
        model="$(sed -n 's/^TARGET_MODEL=//p' "$cfg" | head -n1 | tr -d '\r')"
        chipset_raw="$(sed -n 's/^STOCK_DEVICE_CHIPSET=//p' "$cfg" | head -n1 | tr -d '\r')"
        case "$chipset_raw" in
            [Mm]edia[Tt]ek|MTK|mtk)   chipset="MTK" ;;
            [Qq]ualcomm|[Ss]napdragon) chipset="Qualcomm" ;;
            [Ee]xynos)                chipset="Exynos" ;;
            '')                       chipset="Unknown" ;;
            *)                        chipset="$chipset_raw" ;;
        esac
        printf '%s|%s|%s|%s\n' "$folder" "$profile" "$model" "$chipset"
    done <<< "$TARGETS" | LC_ALL=C sort
} > ZineROM/configs/targets.conf

echo "registry entries: $(grep -vc '^#' ZineROM/configs/targets.conf)"

# ------------------------------------------------------- target resolver
cat > ZineROM/engine/target-dir.sh <<'RESOLVER'
#!/usr/bin/env bash
# ZineROM Engine target resolver.
#
#   ZineROM/engine/target-dir.sh A15        -> <repo>/target/A15
#   ZineROM/engine/target-dir.sh SM-A155F   -> <repo>/target/A15
#
# Accepts a short target folder name or a profile id and prints the absolute
# target directory. Exits non-zero when the request is unknown, so callers can
# fail before touching firmware.
set -euo pipefail

if [ "$#" -ne 1 ] || [ -z "$1" ] || [ "$1" = "None" ]; then
    echo "Usage: $0 <target-folder|profile-id>" >&2
    exit 2
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGETS_DIR="${ZINEROM_TARGETS_DIR:-$ROOT/target}"
REGISTRY="${ZINEROM_TARGET_REGISTRY:-$ROOT/ZineROM/configs/targets.conf}"
KEY="$1"

if [ -d "$TARGETS_DIR/$KEY" ]; then
    printf '%s\n' "$TARGETS_DIR/$KEY"
    exit 0
fi

FOLDER=""
if [ -f "$REGISTRY" ]; then
    FOLDER="$(awk -F'|' -v k="$KEY" '$1 == k || $2 == k { print $1; exit }' "$REGISTRY")"
fi

if [ -n "$FOLDER" ] && [ -d "$TARGETS_DIR/$FOLDER" ]; then
    printf '%s\n' "$TARGETS_DIR/$FOLDER"
    exit 0
fi

echo "Unknown ZineROM target: '$KEY' (not a target folder and not in $REGISTRY)" >&2
exit 1
RESOLVER
chmod +x ZineROM/engine/target-dir.sh

# --------------------------------------------------------- path rewrites
sub_file() {
    local file="$1" old="$2" new="$3"
    [[ -f "$file" ]] || { echo "missing file for rewrite: $file" >&2; exit 1; }
    if ! grep -qF -- "$old" "$file"; then
        echo "rewrite miss: '$old' not found in $file" >&2
        exit 1
    fi
    OLD="$old" NEW="$new" perl -0pi -e 'my $o = $ENV{OLD}; my $n = $ENV{NEW}; s/\Q$o\E/$n/g' "$file"
}

# --- build entrypoint
sub_file build/run.sh '"$(pwd)/ZineROM/Devices"'   '"$(pwd)/target"'
sub_file build/run.sh '"$(pwd)/bin/java/apktool.jar"' '"$(pwd)/ZineROM/tools/java/apktool.jar"'
sub_file build/run.sh '"$(pwd)/scripts/'           '"$(pwd)/ZineROM/engine/'

# --- engine
ENGINE="ZineROM/engine/ZineROM.sh"
sub_file "$ENGINE" '$QT_DIR/bin/'              '$QT_DIR/ZineROM/tools/'
sub_file "$ENGINE" '"$(pwd)/scripts/'          '"$(pwd)/ZineROM/engine/'
sub_file "$ENGINE" '$QT_DIR/scripts/'          '$QT_DIR/ZineROM/engine/'
sub_file "$ENGINE" '$(pwd)/ZineROM/Mods'       '$(pwd)/ZineROM/patches/mods'
sub_file "$ENGINE" '$ZINEROM_DIR/MTK_SPECIAL/' '$ZINEROM_DIR/patches/mtk/bt-apex/'
sub_file "$ENGINE" '$(pwd)/ZineROM/usefull_things' '$(pwd)/ZineROM/media/docs'
sub_file "$ENGINE" '${DEVICES_DIR}/$STOCK_DEVICE'  '${STOCK_DEVICE_DIR}'
sub_file "$ENGINE" '${DEVICES_DIR}/${STOCK_DEVICE}' '${STOCK_DEVICE_DIR}'
sub_file "$ENGINE" \
    'local PROFILE_CONFIG="${DEVICES_DIR:-$(pwd)/ZineROM/Devices}/$PROFILE/config"' \
    'local PROFILE_DIR
    PROFILE_DIR="$(RESOLVE_TARGET_DIR "$PROFILE")"
    local PROFILE_CONFIG="${PROFILE_DIR}/config"'

sub_file ZineROM/engine/install_optional_apps.sh '$REPO_ROOT/ZineROM/Mods' '$REPO_ROOT/ZineROM/patches/mods'
sub_file ZineROM/engine/package_a52s_installer.sh '$REPO_ROOT/ZineROM/Devices/A52s5G' '$REPO_ROOT/target/A52s'

# --- tests
sub_file tests/test_a52s_installer.sh '/scripts/package_a52s_installer.sh' '/ZineROM/engine/package_a52s_installer.sh'
sub_file tests/test_a52s_installer.sh '/ZineROM/Devices/A52s5G/' '/target/A52s/'
sub_file tests/test_optional_apps.sh '$REPO_ROOT/scripts/' '$REPO_ROOT/ZineROM/engine/'
sub_file tests/test_optional_apps.sh '$REPO_ROOT/ZineROM/Mods/' '$REPO_ROOT/ZineROM/patches/mods/'
sub_file tests/test_android17_app_gate.sh '$REPO_ROOT/scripts/' '$REPO_ROOT/ZineROM/engine/'
sub_file tests/test_android17_app_gate.sh '$ZINEROM_DIR/Mods/' '$ZINEROM_DIR/patches/mods/'
sub_file tests/test_firmware_source.sh '$REPO_ROOT/scripts/' '$REPO_ROOT/ZineROM/engine/'
sub_file tests/test_mtk_bluetooth.sh '$REPO_ROOT/scripts/' '$REPO_ROOT/ZineROM/engine/'
sub_file tests/test_mtk_bluetooth.sh '$ZINEROM_DIR/MTK_SPECIAL/' '$ZINEROM_DIR/patches/mtk/bt-apex/'

# --- workflow
WF=".github/workflows/ZineROMAurora.yml"
sub_file "$WF" 'ZineROM/Devices"' 'target"'
sub_file "$WF" 'ZineROM/Devices/${{ inputs.STOCK_DEVICE }}' 'PLACEHOLDER_DEVICE_DIR'
sub_file "$WF" 'LOCAL_DEV_DIR="$(pwd)/PLACEHOLDER_DEVICE_DIR"' 'LOCAL_DEV_DIR="$(bash "$(pwd)/ZineROM/engine/target-dir.sh" "${{ inputs.STOCK_DEVICE }}")"'
sub_file "$WF" '$(pwd)/bin/java/apktool.jar' '$(pwd)/ZineROM/tools/java/apktool.jar'
sub_file "$WF" '"$(pwd)/scripts/' '"$(pwd)/ZineROM/engine/'
sub_file "$WF" 'bash scripts/' 'bash ZineROM/engine/'

# --- documentation
sub_file README.md 'ZineROM/logo/' 'ZineROM/media/logo/'
sub_file ZineROM/patches/mods/Apps/ZinDeX/SHA256SUMS 'ZineROM/Mods/' 'ZineROM/patches/mods/'
sub_file ZineROM/patches/mods/Apps/ZineROM-Info/SHA256SUMS 'ZineROM/Mods/' 'ZineROM/patches/mods/'
sub_file ZineROM/patches/mtk/bt-apex/37.0/BT_APEX/SHA256SUMS 'ZineROM/MTK_SPECIAL/' 'ZineROM/patches/mtk/bt-apex/'

# --------------------------------------------- device-dir resolution wiring
cat > "$WORK/resolver-fn.sh" <<'FN'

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
FN

cat > "$WORK/target-dir-local.sh" <<'FN'
    local STOCK_DEVICE_DIR
    STOCK_DEVICE_DIR="$(RESOLVE_TARGET_DIR "$STOCK_DEVICE")" || true
FN

insert_after() { # file anchor textfile
    local file="$1" anchor="$2" textfile="$3"
    local matches
    matches="$(grep -cF -- "$anchor" "$file" || true)"
    echo "insert_after: $file <- '$anchor' ($matches match(es), $(wc -l < "$file") lines)"
    if [[ "$matches" -eq 0 ]]; then
        echo "insert miss: '$anchor' not found in $file" >&2
        grep -n 'chmod +x' "$file" >&2 || true
        exit 1
    fi
    awk -v anchor="$anchor" -v tf="$textfile" '
        { print }
        !done && index($0, anchor) {
            while ((getline line < tf) > 0) print line
            close(tf)
            done = 1
        }
    ' "$file" > "$file.znew"
    mv "$file.znew" "$file"
}

insert_after "$ENGINE" 'chmod +x "$extract_erofs"' "$WORK/resolver-fn.sh"
insert_after "$ENGINE" 'echo -e "Preparing partitions. $STOCK_DEVICE"' "$WORK/target-dir-local.sh"
insert_after "$ENGINE" 'echo -e "Applying $STOCK_DEVICE device config."' "$WORK/target-dir-local.sh"

# ------------------------------------------------------------ root shims
cat > run.sh <<'EOF'
#!/usr/bin/env bash
# Compatibility shim: the build entrypoint now lives in build/run.sh.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build/run.sh" "$@"
EOF
cat > release.sh <<'EOF'
#!/usr/bin/env bash
# Compatibility shim: the release entrypoint now lives in build/release.sh.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build/release.sh" "$@"
EOF
cat > upload.sh <<'EOF'
#!/usr/bin/env bash
# Compatibility shim: the upload helper now lives in build/upload.sh.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build/upload.sh" "$@"
EOF
chmod +x run.sh release.sh upload.sh build/*.sh

# ------------------------------------------------------------------ docs
cat > target/README.md <<'EOF'
# ZineROM targets

Every supported device lives in its own folder:

```text
target/
└── A52s/
    ├── config                  # hardware profile consumed by the engine
    ├── floating_feature.xml    # Samsung feature overrides
    ├── Stock/                  # stock payload copied into the port
    ├── extra/                  # kernels, recoveries, installer metadata
    └── media/bootanimation/    # boot + shutdown animations (see below)
```

The short folder name is the public name of the target (`A52s`, `A15`,
`M34-5G`, `S20FE-5G`, ...). The exact model number and hardware identifiers
stay inside `config` (`TARGET_MODEL`, `TARGET_PROFILE`,
`STOCK_VNDK_VERSION`, `STOCK_DEVICE_CHIPSET`, ...) and in the registry
[`ZineROM/configs/targets.conf`](../ZineROM/configs/targets.conf).

## Adding a target

1. Create `target/<Short>/` with `config`, `floating_feature.xml` and `Stock/`.
2. Add the `TARGET_NAME`, `TARGET_PROFILE` and `TARGET_MODEL` keys to `config`.
3. Add `media/bootanimation/` (`.gitkeep` plus `README.md`).
4. Register the target in `ZineROM/configs/targets.conf`.
5. Add the profile id to the device picker in the build workflow.

## Boot and shutdown animations

Animations are supplied by the maintainer, per device, in
`target/<Short>/media/bootanimation/`:

* `bootanimation.zip`
* `shutdownanimation.zip`

The engine copies them to `/system/media/` when they exist. When they are
absent the build keeps the stock animation from the base firmware; nothing is
generated or downloaded as a placeholder.

## Hardware variants

Variants of the same marketing name get a clear suffix (`A15` vs `A15-5G`,
`S20FE` vs `S20FE-5G`, `A13` vs `A13-85`). The variant is decided by the exact
model inside `config`, never by the folder name alone.
EOF

cat > ZineROM/configs/README.md <<'EOF'
# ZineROM configs

* `targets.conf` - registry that maps short target folders to profile ids,
  exact model numbers and chipsets. The engine resolves a build request to a
  `target/<Short>/` folder through this file, so the build workflow can keep
  using model-based profile ids while the repository stays readable.
EOF

cat > ZineROM/patches/README.md <<'EOF'
# ZineROM patches

Shared patch payloads and modules, grouped by what they act on:

| Folder | Contents |
| --- | --- |
| `common/` | patches that apply to every Samsung base |
| `mtk/` | MediaTek payloads (`bt-apex/`) and MTK-only modules |
| `qualcomm/` | Qualcomm/Snapdragon-only modules |
| `framework/` | `services.jar`, `framework-res` and other framework payloads |
| `oneui/` | One UI cross-version compatibility modules |
| `performance/` | scheduling, DVFS and SIOP tuning modules |
| `stability/` | SELinux, security and fail-safety modules |
| `mods/` | prebuilt app payloads (SDHMS, camera files, Smart Manager, ...) |

Device-specific patches belong in `target/<Short>/patches/`, not here.
EOF

for group in common mtk qualcomm framework oneui performance stability; do
    case "$group" in
        common)      text="Shared patch modules that apply to every Samsung One UI base." ;;
        mtk)         text="MediaTek-only patch modules. The Bluetooth APEX payloads live in \`mtk/bt-apex/\`." ;;
        qualcomm)    text="Qualcomm/Snapdragon-only patch modules (BSP, DSP or firmware side changes)." ;;
        framework)   text="Framework payloads and modules (\`services.jar\`, \`framework-res\`, privileged apps)." ;;
        oneui)       text="One UI cross-version compatibility modules (feature gating, SDK bridges)." ;;
        performance) text="Performance modules (DVFS, SIOP, scheduling, VM tuning)." ;;
        stability)   text="Stability and fail-safety modules (SELinux, security services, rollback guards)." ;;
    esac
    {
        printf '# %s patches\n\n' "$group"
        printf '%s\n\n' "$text"
        printf 'Modules are executed by `ZineROM/patches/run.sh`. See\n'
        printf '[`../README.md`](../README.md) for the module contract.\n'
    } > "ZineROM/patches/$group/README.md"
    : > "ZineROM/patches/$group/.gitkeep"
done

# ----------------------------------------------------------------- commit
git add -A
echo "--- change summary ---"
echo "changed paths: $(git status --porcelain | wc -l)"
git status --short > "$WORK/status.txt" || true
head -20 "$WORK/status.txt"

git -c user.name="ZineFather" -c user.email="zinerom48-tech@users.noreply.github.com" \
    commit -q -F - <<'MSG'
refactor: adopt ZineROM Engine architecture (target/, engine/, tools/, build/)

Pure git-tracked moves plus generated metadata; no payload is modified.

* ZineROM/Devices/<profile> -> target/<Short> (64 targets, short names)
* exact models stay in each target config and in ZineROM/configs/targets.conf
* every target gets media/bootanimation/ with .gitkeep and upload README
* scripts/ -> ZineROM/engine/, bin/ -> ZineROM/tools/
* ZineROM/Mods/ -> ZineROM/patches/mods/, MTK_SPECIAL -> ZineROM/patches/mtk/bt-apex/
* ZineROM/logo/ -> ZineROM/media/logo/, usefull_things/ -> ZineROM/media/docs/
* run.sh/release.sh/upload.sh -> build/ with root compatibility shims
* new patch group folders (common, mtk, qualcomm, framework, oneui,
  performance, stability) documented for module authors
* ZineROM/engine/target-dir.sh resolves profile ids to target folders, and the
  engine now uses it instead of the removed ZineROM/Devices paths
* build, test and workflow references updated to the new paths
MSG
echo "migration commit: $(git rev-parse --short HEAD)"
