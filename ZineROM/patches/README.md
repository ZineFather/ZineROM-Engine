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
