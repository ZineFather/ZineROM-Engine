# ZineROM configs

* `targets.conf` - registry that maps short target folders to profile ids,
  exact model numbers and chipsets. The engine resolves a build request to a
  `target/<Short>/` folder through this file, so the build workflow can keep
  using model-based profile ids while the repository stays readable.

## Format

```text
# target_folder|profile_id|device_model|chipset
A15|SM-A155F|SM-A155F|MTK
A52s|A52s5G|SM-A528B|Unknown
```

* `target_folder` - folder under `target/`; this is the public, stable name.
* `profile_id` - the id the build workflow and the device source repository use.
* `device_model` - the exact Samsung model written to `ro.product.*.model`.
* `chipset` - `MTK`, `Qualcomm`, `Exynos` or `Unknown`; selects the chipset
  patch group in `ZineROM/patches/run.sh`.

`A52s` keeps the historical profile id `A52s5G` so existing workflow
selections and device payloads keep working.

## Per-target keys used by the engine and the installer

| Key | Where | Purpose |
| --- | --- | --- |
| `TARGET_NAME` | `target/<Short>/config` | must equal the folder name |
| `TARGET_PROFILE` | `target/<Short>/config` | profile id, must match the registry |
| `TARGET_MODEL` | `target/<Short>/config` | exact model, written to the ROM and the installer |
| `STOCK_DEVICE_CHIPSET` | `target/<Short>/config` | chipset patch group |
| `TARGET_DISPLAY` | `target/<Short>/config` | human name shown by the recovery installer |
| `INSTALLER_MODELS` | `target/<Short>/config` | ids a recovery may report (model, codename, profile) |
| `INSTALLER_PARTITIONS` | `target/<Short>/config` | partitions the installer writes (default `system product`) |

`tests/test_target_registry.sh` enforces that this file, the target folders and
the resolver agree, so a typo fails CI instead of a build.
