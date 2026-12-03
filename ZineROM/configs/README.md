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
| `INSTALLER_FILESYSTEM` | `target/<Short>/config` | filesystem the recovery installer enforces (`ext4`, or `any` to skip the check) |
| `TARGET_FS_DEFAULT` | `target/<Short>/config` | filesystem built for `OUTPUT_FILESYSTEM=target-default` (default `ext4`) |
| `TARGET_FS_VERIFIED` | `target/<Short>/config` | filesystems that may be built and packaged; **absent means `ext4` only** |

## Filesystem contract

`ZineROM/engine/resolve-filesystem.sh <target> [target-default|ext4|erofs|f2fs]`
is the only place that decides which filesystem a build may use. It fails
closed:

1. the resolved filesystem must be `ext4`, `erofs` or `f2fs`;
2. it must appear in the target's `TARGET_FS_VERIFIED` (or `ext4` when the key is
   absent), so EROFS/F2FS stay disabled until someone records evidence;
3. a concrete `INSTALLER_FILESYSTEM` must equal it, otherwise the package would
   enforce a different filesystem than the one that was built.

The A52s is `TARGET_FS_DEFAULT=ext4` and `TARGET_FS_VERIFIED=ext4`: the reported
erofs package black-screened, so EROFS is refused until a real boot report
proves it. The same gate runs in `validate_compatibility.sh`,
`package_installer.sh` and the build workflow, so there is no path that packages
an unverified filesystem. `tests/test_filesystem_policy.sh` covers it.

## CSC selection

`TARGET_DEVICE_CSC` accepts either a three-character Samsung region code or
`Automatic` (`AUTO`, `auto`). `ZineROM/engine/resolve-csc.sh <model> <oneui>
[code|Automatic]` is the only resolver:

* an explicit CSC must be exactly three alphanumeric characters; it is validated
  and uppercased, never silently corrected;
* `Automatic` (or an empty value) derives the CSC from
  `samloader-version-pins.conf`, so a CSC is only chosen when an exact
  model/generation firmware pin exists;
* zero pins or more than one distinct pinned CSC is an error. There is no
  "newest" or "first match" fallback, because both produce a tuple that
  samloader rejects or that downloads the wrong region.

`csc-policy.conf` records documented regional features
(`csc|call_recording|notes`). The resolver reports `declared` or `unlisted` from
it and labels the result *not device-verified*: a build never proves that native
call recording works. `tests/test_csc_policy.sh` covers resolution, ambiguity,
explicit validation, the catalog format and the policy format.

## Camera compatibility

`camera-compatibility.conf` is one explicit row per target and One UI
generation: `target|oneui|donor_model|state|dependencies|notes`. `state` is only
`integrated` (the target's own stock stack), `config-only` (a pinned camera
configuration payload is applied; HAL and ISP are **not** converted) or
`unsupported`. `dependencies` names what is still missing for that row and must
be `none` only for `integrated`.

`ZineROM/engine/camera-compatibility.sh` validates the whole table and is the
only reader. `--require` blocks a production build (exit `3`) when the selected
target/generation has no declared camera path, and a `config-only` row prints a
`WARNING:` instead of claiming working camera hardware. `--report-only` reports
the same `UNSUPPORTED` declaration for an acknowledged experimental port. A
target's own `profile.conf` `CAMERA=` declaration must agree with the row.

## Donor (source firmware) selection

`TARGET_DEVICE` accepts a Samsung model id or `Automatic`.
`ZineROM/engine/resolve-donor.sh <target> <oneui> [model|Automatic]` is the only
resolver and reads `donor-compatibility.conf`:

```text
model|oneui|chipset|status|notes
SM-A528B|6.1|Qualcomm|documented|A52s 5G itself; safest One UI 6.1 base
```

* `status` is only `documented`: the model is listed in this repository as a
  base for that One UI generation. It is **not** a compatibility or boot claim.
* `chipset` values are only the ones the repository already declares
  elsewhere. `Unknown` means "not stated here", never a guess.
* Ranking, in order: the target's own model, then a row whose chipset family
  matches the target, then the remaining rows by model id. The choice and the
  reason are printed, so a build log explains itself.
* A generation with no row fails closed and asks for an explicit model instead
  of downloading an unrelated device.

One UI 8.0 currently has **no** documented donor, so `TARGET_DEVICE=Automatic`
refuses it on purpose until a real base is added to the table. One UI 8.5 has one
(`SM-S711B`, Galaxy S23 FE), recorded together with the A52s port profile
`target/A52s/ports/s711b-oneui85-port.conf`; that row is still a download
filter, not a compatibility claim, and the profile stays experimental and not
boot-verified. `tests/test_donor_selection.sh` covers the ranking, the fail-closed
generations, explicit donors and table integrity.

`tests/test_target_registry.sh` enforces that this file, the target folders and
the resolver agree, so a typo fails CI instead of a build.
