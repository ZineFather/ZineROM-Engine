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

## Writing a module

`run.sh` executes modules in a fixed order:

```text
common -> mtk | qualcomm | exynos -> framework -> oneui
       -> performance -> stability -> target/<Short>/patches
```

A module is a shell file that defines `zinerom_patch()` and optionally
`zinerom_patch_applicable()`:

```sh
zinerom_patch_applicable() {
    # optional gate; returning non-zero skips the module
    [ "${ZINEROM_ANDROID_VERSION}" -ge 14 ]
}

zinerom_patch() {
    local firm="$1"          # extracted firmware directory
    # ... modify "$firm" ...
}
```

Modules run in their own subshell, so a module cannot leak variables or shell
options into the next one. Environment provided to every module:

| Variable | Meaning |
| --- | --- |
| `ZINEROM_FIRM_DIR` | extracted firmware directory |
| `ZINEROM_TARGET_DIR` | `target/<Short>` (empty when no target is selected) |
| `ZINEROM_TARGET_NAME` | short target name |
| `ZINEROM_CHIPSET` | chipset value from the target config |
| `ZINEROM_ANDROID_VERSION` | Android version of the base |
| `ZINEROM_ONEUI_VERSION` | One UI version of the base |

Each module writes a log to `WORK/patch-logs/`; a failing module stops the build
with its path and the last 20 log lines.

Run it directly:

```sh
ZINEROM_PATCH_LOG_DIR="$PWD/WORK/patch-logs" \
  bash ZineROM/patches/run.sh FW/SM-A528B target/A52s
```
