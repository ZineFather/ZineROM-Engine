![ZineROM logo](ZineROM/media/logo/ZineROM.png)

# ZineROM Engine

> A flexible Samsung One UI ROM engine for custom firmware bases, system modifications, performance, and experimentation.
> Maintained by **ZineFather**.
> Primary development branch: `main`. All ongoing work, validation and builds target `main`; older topic branches were archived as `archive/<name>` tags and removed.

Firmware can be acquired in either of two ways from the build workflow. Select **Samloader** and enter the base firmware's three-character CSC/region code to let Samloader check and download firmware. Or select **SamFW Direct Link** and paste the direct HTTPS file URL produced by SamFW's download button; do not paste the SamFW model or firmware information page URL.

All builds and tests run on GitHub Actions. The repository does not need to be built locally.


## 📋 Copy-paste firmware presets

Use these presets in **Actions → ZineROM Engine build**:

- Set `FIRMWARE_SOURCE` to `Samloader`.
- Set `TARGET_DEVICE` to the exact model shown below.
- Set `TARGET_DEVICE_CSC` to `EGY` as the first call-recording CSC choice, or to `Automatic` to derive it from the exact firmware pin catalog.
- Keep `TARGET_DEVICE_FIRMWARE_URL` empty in Samloader mode.
- Keep `TARGET_FW_VERSION` empty to let Samloader resolve the latest firmware available for that model/CSC.

> **Important:** An empty `TARGET_FW_VERSION` means latest available firmware; it does **not** pin the One UI version written beside the device. To obtain a specific older One UI release, enter that release's exact Samsung firmware version tuple. Do not guess the tuple. Also, `EGY` must be available in that model's firmware CSC package; call recording is not guaranteed merely by entering the code. Samsung's community guidance identifies EGY as a call-recording CSC, while noting model/software compatibility matters ([Samsung Members: EGY guidance](https://community.samsung.com/eg/conversations/7c6e84/Call-recording-is-disabled/r2_14367048), [A53 CSC compatibility discussion](https://community.samsung.com/eg/conversations/a/No-call-recording-option-on-A53-5G/r2_12819303)).

### Galaxy A series

| Base device | One UI bases requested | `TARGET_DEVICE` |
| --- | --- | --- |
| Galaxy A34 | 6.1, 9.0 | `SM-A346E` |
| Galaxy A17 4G | 9.0 | `SM-A175F` |
| Galaxy A17 5G | 9.0 | `SM-A176B` |
| Galaxy A53 5G | 6.1 | `SM-A536B` |
| Galaxy A52s 5G | 6.1 | `SM-A528B` |
| Galaxy A73 5G | 6.1 | `SM-A736B` |

### Galaxy S series

| Base device | One UI bases requested | `TARGET_DEVICE` |
| --- | --- | --- |
| Galaxy S22 | 6.1, 7.0 | `SM-S901B` |
| Galaxy S22+ | 6.1, 7.0 | `SM-S906B` |
| Galaxy S21 | 6.1, 7.0 | `SM-G991B` |
| Galaxy S21 FE 5G | 6.1, 7.0 | `SM-G990B` |
| Galaxy S23 | 6.1, 9.0 | `SM-S911B` |
| Galaxy S23 FE | 6.1, 9.0 | `SM-S711B` |
| Galaxy S23 Ultra | 6.1, 9.0 | `SM-S918B` |

### Samloader fields — copy for each device above

```text
FIRMWARE_SOURCE=Samloader
TARGET_DEVICE_CSC=EGY
TARGET_DEVICE_FIRMWARE_URL=
TARGET_FW_VERSION=
```

Only change `TARGET_DEVICE` to the model in the tables. For a pinned release, fill `TARGET_FW_VERSION` with the exact firmware tuple for that same model and CSC. Do not use a model/page URL in `TARGET_DEVICE_FIRMWARE_URL`; that field is only for a direct HTTPS firmware-file URL when `FIRMWARE_SOURCE` is `SamFW Direct Link`.

### How to Fill Workflow Inputs (Samloader Mode)

1. **`TARGET_DEVICE`**: Enter the exact Samsung model code (e.g., `SM-A528B`, `SM-S911B`), or `Automatic` to let the engine choose the documented donor for the selected `STOCK_DEVICE` and `ONE_UI_GENERATION` from `ZineROM/configs/donor-compatibility.conf`. `Automatic` prefers the target's own model, then a donor on the same chipset family, and fails closed when no donor is documented for that generation.
2. **`FIRMWARE_SOURCE`**: Keep selected as `Samloader`.
3. **`TARGET_DEVICE_CSC`**: Enter `INS` (or `THL` / `XXV`) to get native Call Recording, or `Automatic` to derive the CSC from `ZineROM/configs/samloader-version-pins.conf`. `Automatic` fails closed when that model/One UI generation has no pin, or has more than one pinned CSC; it never falls back to "newest".
4. **`TARGET_DEVICE_FIRMWARE_URL`**: **LEAVE BLANK** (Only used when switching source to SamFW Direct Link).
5. **`TARGET_FW_VERSION`**:
   - **For One UI 6.1 or 7.0:** Paste the exact `PDA/CSC/PHONE` tuple from the table below.
   - **For Latest (One UI 9.0):** **LEAVE BLANK** to auto-fetch the newest build.

To add an exact pin for `Automatic` CSC or for an empty version field, record a
tuple you have actually obtained instead of editing by hand:

```bash
bash ZineROM/engine/record-samloader-pin.sh \
  --model SM-A528B --csc INS --oneui 6.1 \
  --version A528BXXS9GXF1/A528BOXM9GXF1/A528BXXS9GXF1 \
  --source-url https://samfw.com/firmware/SM-A528B/INS/A528BXXS9GXF1
```

The recorder validates the model, CSC, generation, tuple components and HTTPS
reference; it appends one row, is idempotent, refuses a second tuple for the
same model/CSC/generation unless `--replace` is explicit, and never changes the
catalog on invalid input. Recording a pin is a request record, not download,
package, or boot evidence.
---

## ZineROM Engine - Base Firmware Tuples (Call Recording Enabled CSCs)

> **Usage in GitHub Actions Workflow:**
> - **`TARGET_DEVICE`**: Model code below.
> - **`TARGET_DEVICE_CSC`**: Use `INS` (India), `THL` (Thailand), or `XXV` (Vietnam) for native call recording.
> - **`TARGET_FW_VERSION`**: Paste the exact `PDA/CSC/PHONE` tuple below to force a specific One UI version (leave blank for latest).

| Device | One UI (Android) | `TARGET_DEVICE` | `TARGET_DEVICE_CSC` | `TARGET_FW_VERSION` (Exact Tuple) | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Galaxy A34 5G** | One UI 6.1 (A14) | `SM-A346E` | `INS` | `A346EXXS9CXK1/A346EOJM9CXK1/A346EXXS9CXK1` | Last One UI 6.1 build before A15 |
| **Galaxy A34 5G** | One UI 9.0 (Latest) | `SM-A346E` | `INS` | *(Leave Blank)* | Pulls latest available on server |
| **Galaxy A17 / A16** | One UI 9.0 (Latest) | `SM-A175F` / `SM-A165F` | `INS` | *(Leave Blank)* | Use `SM-A165F` if A17 isn't indexed yet |
| **Galaxy A53 5G** | One UI 6.1 (A14) | `SM-A536E` | `INS` | `A536EXXSCEXK1/A536EOJMCEXK1/A536EXXSCEXK1` | Stable One UI 6.1 build |
| **Galaxy A52s 5G** | One UI 6.1 (A14) | `SM-A528B` | `INS` | `A528BXXSAGXK2/A528BOJMAGXK2/A528BXXSAGXK2` | Final One UI 6.1 (can also leave blank) |
| **Galaxy A73 5G** | One UI 6.1 (A14) | `SM-A736B` | `INS` | `A736BXXS9EXK2/A736BOJM9EXK2/A736BXXS9EXK2` | Final One UI 6.1 build |
| **Galaxy S22** | One UI 6.1 (A14) | `SM-S901E` | `INS` | `S901EXXSCEXK1/S901EOJMCEXK1/S901EXXSCEXK1` | Snapdragon India/Global (`E` variant) |
| **Galaxy S22** | One UI 7.0 (A15) | `SM-S901E` | `INS` | `S901EXXSDDYD1/S901EOJMDDYD1/S901EXXSDDYD1` | One UI 7.0 build |
| **Galaxy S21** | One UI 6.1 (A14) | `SM-G991B` | `INS` | `G991BXXSDGXK1/G991BOJMDGXK1/G991BXXSDGXK1` | Exynos Global (`B` variant) |
| **Galaxy S21** | One UI 7.0 (A15) | `SM-G991B` | `INS` | `G991BXXSEHYD1/G991BOJMEHYD1/G991BXXSEHYD1` | Final major One UI 7.0 build |
| **Galaxy S21 FE** | One UI 6.1 (A14) | `SM-G990E` | `INS` | `G990EXXSBGXK1/G990EOJMBGXK1/G990EXXSBGXK1` | Use `SM-G990B2` if Snapdragon variant |
| **Galaxy S21 FE** | One UI 7.0 (A15) | `SM-G990E` | `INS` | `G990EXXSCHYD1/G990EOJMCHYD1/G990EXXSCHYD1` | One UI 7.0 build |
| **Galaxy S22 FE** | N/A | *N/A* | *N/A* | *Device never existed* | Samsung skipped S22 FE |
| **Galaxy S23** | One UI 6.1 (A14) | `SM-S911B` | `INS` | `S911BXXS7CXK2/S911BOJM7CXK2/S911BXXS7CXK2` | One UI 6.1.1 / 6.1 build |
| **Galaxy S23** | One UI 9.0 (Latest) | `SM-S911B` | `INS` | *(Leave Blank)* | Pulls latest One UI 8.5 / 9.0 on server |
| **Galaxy S23 FE** | One UI 6.1 (A14) | `SM-S711B` | `INS` | `S711BXXS6DXK1/S711BOJM6DXK1/S711BXXS6DXK1` | One UI 6.1.1 / 6.1 build |
| **Galaxy S23 FE** | One UI 9.0 (Latest) | `SM-S711B` | `INS` | *(Leave Blank)* | Pulls latest One UI 8.5 / 9.0 on server |
| **Galaxy S23 Ultra** | One UI 6.1 (A14) | `SM-S918B` | `INS` | `S918BXXS7CXK2/S918BOJM7CXK2/S918BXXS7CXK2` | One UI 6.1.1 / 6.1 build |
| **Galaxy S23 Ultra** | One UI 9.0 (Latest) | `SM-S918B` | `INS` | *(Leave Blank)* | Pulls latest One UI 8.5 / 9.0 on server |
---

## 📱 One UI compatibility policy

The current remote build workflow exposes these donor generations:

* **One UI 6.1** — Android 14 (`ro.build.version.oneui=60100`)
* **One UI 6.1.1** — Android 14 (`ro.build.version.oneui=60101`)
* **One UI 7.0** — Android 15
* **One UI 8.0** — Android 16
* **One UI 8.5** — Android 16

The workflow checks the extracted donor's `ro.build.version.oneui` and Android release before applying patch modules. `ZineROM/engine/oneui-version.sh` is the only decoder of that property: One UI 6.1 and One UI 6.1.1 are separate generations, so a 6.1.1 source selected as 6.1 stops with `reports One UI 6.1.1 (ro.build.version.oneui=60101)` and the generation to select instead, rather than failing later in the pipeline. An unknown revision (for example `70001`) is named as `7.0.1` and refused instead of being rounded to a selectable generation. One UI 9.x is not selectable in this build pipeline yet; it must not be treated as supported merely because another source branch contains related work.

Compatibility states are deliberately separate from boot testing:

* **A52s / One UI 6.1:** native-generation source path is configured.
* **A52s / One UI 6.1.1:** experimental; the A52s never shipped it, so `generation-profiles.conf` records its framework, vendor, kernel, HAL and SELinux components as `missing` and a build names them instead of pretending a 6.1 configuration fits.
* **A52s / One UI 7.0, 8.0, 8.5:** blocked until explicit A52s kernel and vendor profile evidence is supplied. Acknowledging an experimental port does not bypass missing evidence.
* **A15, A16, A24:** candidate build paths are configured, but generation-specific device compatibility remains unverified.

A successful source check or package build is not proof of a successful device boot or working hardware.

---

## 🧩 Example Bases

We utilize and port multiple compatible Samsung device bases, including:

* **Galaxy A34**
* **Galaxy A73**
* **Galaxy S21 FE**
* **Galaxy S21**
* **Galaxy S23 FE**
* **Galaxy S23**
* **Galaxy S23 Ultra**
* **Galaxy S26 Ultra**
* **Stock Samsung Base Firmware**
* *And other cross-compatible bases...*

---

## 🛠️ What We Do

- 🔄 **Adapt** different One UI generations seamlessly across devices.
- 🧩 **Combine & Modify** system structures from different device bases.
- ⚙️ **Build & Patch** custom system binaries and framework libraries (`services.jar`, `ssrm.jar`, etc.).
- 🚀 **Boost Performance** and maximize overall system responsiveness.
- 🔋 **Optimize Power** consumption and refine battery profiles.
- 🔬 **Experiment** with cross-generation system components and features.
- 🧪 **Test** various framework and base image combinations for peak stability.

---

## 🗂️ Repository layout

```text
.
├── .github/workflows/       ZineROM Engine build + validation workflows
├── ZineROM/
│   ├── engine/              ROM engine, installer template and packagers
│   ├── patches/             patch modules: common, mtk, qualcomm, framework,
│   │                        oneui, performance, stability + mods/ assets
│   ├── configs/             targets.conf registry and documentation
│   ├── tools/               bundled binaries (lpunpack, samloader, apktool, ...)
│   └── media/               logo, docs
├── target/                  one folder per device target (A52s, A15, S23, ...)
│   └── <Short>/
│       ├── config           target identity + hardware flags
│       ├── Stock/           stock overlay applied during the build
│       ├── extra/           files copied into the output directory
│       ├── patches/         target-only patch modules (optional)
│       └── media/bootanimation/
│           ├── .gitkeep
│           └── README.md
├── build/                   local entrypoints (run.sh, release.sh, upload.sh)
├── tests/                   engine, installer and registry regression tests
└── tools/migrate/           one-shot migration tooling (history only)
```

`target/` folders use short, readable names (`A52s`, `A15`, `M55s`, `S20FE`...). The
exact Samsung model and hardware flags live inside each `config`. The
authoritative mapping between short name and profile id is
`ZineROM/configs/targets.conf`.

---

## 🎨 Boot and shutdown animations (per target)

Every target has an empty, tracked slot:

```text
target/<Short>/media/bootanimation/
├── .gitkeep
└── README.md
```

Upload your own files there:

* `bootanimation.zip`
* `shutdownanimation.zip`

During the build, `APPLY_BOOT_ANIMATIONS()` copies any file that exists into
`system/media/`. If a file is absent, the stock animation from the base firmware
is kept untouched. Nothing is generated or downloaded, and an empty or corrupt
archive fails the build instead of producing a device with no boot animation.

---

## 📦 Remote build workflow

Workflow: **ZineROM Engine build** (`.github/workflows/zinerom-build.yml`)

All firmware preparation, dependency downloads, patching, image generation, packaging, validation and uploading run on GitHub-hosted Linux runners. No full source tree or build directory is downloaded to the developer's laptop.

Select one output mode per run:

| Mode | Output | Meaning |
| --- | --- | --- |
| **DSU System Image** | `ZineROM_DSU_<Target>.img` + `.sha256` | Ext4 system-image candidate. Kernel DSU config, metadata partition, userdata filesystem, free space and loader support remain unverified. |
| **Three-Image Recovery ZIP** | `ZineROM_Recovery_Images_<Target>.zip` + `.sha256` | Flashable recovery ZIP for exactly system, product and system_ext. Reuses the device-gated installer core with pre-write checks, partition-capacity validation, checksums, readback verification and logs. |
| **Full Integrated Installer ZIP** | `ZineROM_Full_Installer_<Target>.zip` + `.sha256` | Device-gated recovery installer containing every partition listed in the target config. This is the flashable ZIP output; CI never flashes devices. |

The three modes are independent: only the selected output is assembled and uploaded. The three-image mode is available only for targets configured with system, product and system_ext; A52s currently has two partitions and is intentionally rejected for that mode. It is a flashable recovery ZIP, not a manual image bundle.

Every successful output includes a SHA-256 sidecar and compatibility report. The workflow summary records the selected target, One UI generation, output mode, build/package status, checksum, and the Actions run URL for logs. The selected output, checksum and compatibility report are uploaded as an Actions artifact and attached to the release when size limits allow; GoFile remains a mirror fallback. Artifact quota failures are reported explicitly rather than shown as successful uploads.

### Firmware provenance report

Next to the package, the build writes `firmware-metadata.json`
(`ZineROM/engine/firmware-metadata.sh`). It records the request (declared model,
CSC, One UI generation, source, exact version tuple, run URL) and the identity the
extracted firmware actually reports (`ro.product.*`, `ro.build.version.oneui`,
PDA, build id, security patch, fingerprint), plus the size and SHA-256 of every
downloaded firmware archive. Because the extractor deletes the archive, the hash
is captured in a `firmware-archives.tsv` manifest immediately after download and
handed to the report; the report also de-duplicates a filename seen in both the
manifest and a surviving directory. It also records the selected target profile
and output mode, so the JSON identifies which package the firmware produced. The
values are read from `build.prop` or measured from the files; the report states
explicitly that boot and hardware functionality are **not** verified. A package can therefore always be traced back to an exact
firmware archive without guessing. If the extracted firmware disagrees with the
request, the build logs a `WARNING:` instead of silently relabelling it. The same
file is uploaded with the Actions artifact **and** attached to the GitHub release
next to the ZIP, so the provenance survives after the artifact expires.

---

## 🧱 Recovery installer

`ZineROM/engine/package_installer.sh <target> <image-dir> <zip>` builds a
device-gated installer for **one** target. Inside the ZIP:

* `installer.conf` - target name, accepted device ids, partition list, image size, image SHA-256 and magic;
* `META-INF/com/google/android/update-binary` - the installer logic;
* Every partition listed in `INSTALLER_PARTITIONS` (for example `system.img`, `product.img`, and `system_ext.img`) - raw, stored entries.

The recovery side (`ZineROM/engine/installer/update-binary`):

1. refuses unknown models and unknown active-slot suffixes;
2. on the A52s, refuses a `ro.boot.bootloader` that does not start with `A528B` (for example a Korean `A528N` bootloader), and warns instead of aborting when the recovery does not expose the property;
3. refuses any declared partition outside `system`, `product`, `system_ext`, `vendor` and `odm`, and any duplicate declaration, so a tampered package cannot reach `boot`, `dtbo`, `vbmeta`, `persist` or `super`;
4. verifies every image before writing anything: ZIP entry size, ext4 superblock, sparse/xz magic, and a full SHA-256 of the packaged bytes compared with `installer.conf`, so a truncated copy or hand-edited package is refused with nothing written;
5. verifies every partition exists and is large enough;
6. unmounts the target filesystems;
7. streams each image straight from the ZIP into its partition (no `/tmp` staging, so a 6 GB image cannot exhaust tmpfs);
8. reads the partition back, compares SHA-256, and names the failing partition on error.

Progress lines are printed to the recovery UI and written to
`/tmp/zinerom-install.log`; the same log is mirrored to the first writable
persistent path (`/sdcard`, `/data/media/0`, `/cache`) so it survives a reboot
and can be sent in a bug report.

It only writes the explicitly configured installer partitions; the current target profiles do not include boot, vendor, dtbo or vbmeta. CI tests the write path against temporary regular-file fixtures only, never real block devices.

`tests/test_installer_safety.sh`
runs the unmodified installer against simulated partitions and proves the happy
path, the capacity guard, the checksum read-back, the sparse-image rejection,
and the A52s bootloader gate (foreign prefix refused, missing property warned).

> ⚠️ The installer logic is regression-tested, but no build is described as
> boot-verified until it has actually been flashed and booted on hardware.

### Filesystem selection

Each target declares its own filesystem contract in `target/<Short>/config`:

```text
TARGET_FS_DEFAULT=ext4     # what OUTPUT_FILESYSTEM=target-default means
TARGET_FS_VERIFIED=ext4    # what this target is allowed to build and package
```

`ZineROM/engine/resolve-filesystem.sh` is the only resolver. It refuses a
filesystem the target has not verified, and it refuses a build whose filesystem
disagrees with the installer's `INSTALLER_FILESYSTEM`. With no
`TARGET_FS_VERIFIED`, only `ext4` is accepted, so EROFS and F2FS stay disabled
for every target until real evidence is recorded. The A52s is explicitly
`ext4`-only after the erofs package was reported not to boot; selecting `erofs`
now stops the build before firmware is downloaded. `tests/test_filesystem_policy.sh`
covers the resolver, the packager and the preflight.

---

## 🧬 Engine X: build identity, device profiles, OTA

### Configurable on-device build number

The build workflow takes **`SHOW_CUSTOM_BUILD_NUMBER`** (`true` / `false`, default
`true`).

| Value | `ro.build.display.id` |
| --- | --- |
| `true` | `<original> \| <ROM_NAME> V<ROM_VERSION> \| <device>` |
| `false` | `<original>` (untouched) |

Neither mode rewrites `ro.build.id`, `ro.build.version.incremental`,
`ro.build.fingerprint` or `ro.build.version.security_patch`. The original display
identifier is recorded in `ro.zinerom.firmware.display.id` and the custom version in
`ro.zinerom.version`, so a package always keeps its firmware provenance.
`tests/test_build_identity.sh` covers both modes, provenance, idempotency and invalid
input.

Because GitHub caps `workflow_dispatch` at 25 inputs, the two former framework
booleans were consolidated into one **`FRAMEWORK_PATCHES`** choice
(`Secure Folder only` (default), `Flag secure only`, `Both`, `None`). All four
combinations remain selectable and still map to `PATCH_SECURE_FOLDER` and
`PATCH_FLAG_SECURE`; `Flag secure` remains a SECURITY RISK that needs
`ACKNOWLEDGE_SECURITY_RISKS`.

### Per-device compatibility registry

```bash
bash ZineROM/engine/device-profile.sh --validate SM-A528B
bash ZineROM/engine/device-profile.sh --field camera A52s
bash ZineROM/engine/device-profile.sh --declared A73-5G
```

Every registered target reports 17 fields (`codename`, `model`, `soc`, `chipset`,
`cpu_abi`, `gpu`, `kernel_abi`, `vendor`, `vendor_version`, `hal`, `camera`,
`partitions`, `filesystem`, `recovery`, `firmware_acquisition`, `oneui`, `ota`).
Identity fields
come from `target/<Short>/config`; hardware facts come only from an explicit
`target/<Short>/profile.conf` and are otherwise `unverified`. An unregistered
target exits `3`, a model/registry disagreement exits `1`, and an unknown
declaration key or invalid `OTA` value fails validation.

Each device in the compatibility matrix that exists in the repository carries its
own declaration: `A52s` declares `OTA=full incremental`; `S22`, `S23`, `A73-5G`,
`A53-5G`, `A34`, `A15`, `A16` and `A24` declare `OTA=none`. Matrix models with
no target folder (`S22+`, `S23 FE`, `S23 Ultra`) are reported `unsupported`
(exit `3`) instead of being invented.

### Vendor partition inclusion

```bash
bash ZineROM/engine/vendor-inclusion.sh --validate
bash ZineROM/engine/vendor-inclusion.sh --oneui 6.1 --firmware FW/A52s --require A52s
```

The packaged output is `system` + `product` by default: the phone keeps its own
`vendor` partition untouched. Including it is an explicit per-device declaration
in `target/<Short>/profile.conf` (`VENDOR=none` is the default, `VENDOR=include`
packages `vendor`, `odm`, `vendor_dlkm`, `odm_dlkm`, `system_dlkm` and `optics`).
Only `A52s` declares `include`; every other target declares `none`.

`include` requires a `native` vendor row for that exact target/generation in
`ZineROM/configs/generation-profiles.conf` **and** the extracted firmware
identifying itself as the target's own model for that One UI generation, with a
vendor VINTF manifest and SELinux policy. A donor vendor stack from another
model, chipset or generation is refused (exit `3`) with the exact reason, and
`--require` blocks the production build. Because the A52s newer generations have
no `native` vendor row, `VENDOR=include` is only accepted for its stock One UI
6.1; `tests/test_vendor_inclusion.sh` covers the verified path and every refusal.
This declares packaging, not boot, recovery or working hardware.

### OTA manifests and signature verification

```bash
bash ZineROM/engine/ota-package.sh manifest --target SM-A528B \
  --package out.zip --mode full --out ota-manifest.json
bash ZineROM/engine/ota-package.sh verify --target SM-A528B \
  --package out.zip --manifest ota-manifest.json
```

Manifests are device-gated (model, installer id, verified filesystem, firmware
build, One UI generation from `6.1 6.1.1 7.0 8.0 8.5 9.0`, and the device's own
`OTA=full`/`OTA=full incremental` declaration — a missing declaration or an
undeclared mode exits `3`), carry the real SHA-256 and size, record the declared
`ota_modes`, and state `boot_verified: false` and
`hardware_functionality_verified: false`. Incremental manifests require a matching
full predecessor, `--source-build` and a device that declares `incremental`, and
they record `source_build` and `predecessor_sha256`. A detached signature is verified with
`openssl dgst -sha256 -verify`; a signed manifest without key material, or a host
without `openssl`, returns `UNSUPPORTED` (exit `3`), never success.

Architecture and remaining hardware-bound limits:
[`docs/engine-x-architecture.md`](docs/engine-x-architecture.md).

---

## ✅ Validation

Workflow: **ZineROM validation** (`.github/workflows/zinerom-validate.yml`) runs on
every push to `main` and on pull requests:

* `bash -n` / `sh -n` over every shell file;
* target registry, per-target identity and media-slot coverage;
* per-target filesystem policy (resolver, packager and preflight agree);
* CSC resolution from exact pins and the declared regional-feature policy;
* donor (source firmware) selection, including the generations that must fail
  closed;
* boot-animation inclusion and rejection;
* installer packaging (raw + sparse input);
* installer safety with a mocked recovery, including the A52s
  `ro.boot.bootloader` prefix gate (`A528B`), which fails a foreign bootloader
  such as `A528N` and warns (rather than aborts) when the property is absent;
* A52s bootloader-gate wiring (config → packager → installer);
* firmware provenance metadata (identity from `build.prop`, archive SHA-256, fail-closed on an unextracted tree);
* patch-plan resolution (order, dependencies, conflicts, required source paths);
* firmware source, MTK Bluetooth, optional apps and Android 17 app gate tests.

The Engine X subsystems above are covered by `tests/test_build_identity.sh`,
`tests/test_device_profile.sh`, `tests/test_ota_package.sh`,
`tests/test_camera_compatibility.sh` and `tests/test_vendor_inclusion.sh`, which
run in the **Engine tests** workflow.

Read-only background on the A52s port ecosystem (UN1CA, NERV, MintOS, and the
unidentified name "Kivor") is in
[`docs/ports/oneui-port-projects-research.md`](docs/ports/oneui-port-projects-research.md).
It records why this repository keeps ext4 instead of copying an upstream EROFS
default, and nothing from those projects is imported.

---

## 💡 Experimental Concepts

**ZineROM** continuously tests and implements concepts such as:

```text
• One UI 5 System  ➔  Newer Firmware Binary Integration
• S21 FE Base       ➔  Ported & Adapted to Target Devices
• A73 Base          ➔  Custom Optimized One UI Build
• Custom Libraries  ➔  Enhanced System Performance & Stability
```

---

## ⚖️ Credits

ZineROM Engine is maintained by **ZineFather**. Original licenses and credits of
bundled tools and third-party components are preserved in `LICENSE` and in the
respective tool directories.

## Donor firmware archive cache

The firmware cache is shared by the **Warm Samsung firmware cache**, **ZineROM Engine build**, and **A52s dual-firmware preflight** workflows. Cache identity is consistent across these workflows:

- Samloader: exact model + CSC + firmware version.
- SamFW direct link: exact model + optional version label + URL path. Signed query parameters are excluded from the cache key.

The selectable catalog is maintained in `ZineROM/configs/firmware-bases.conf`. Current exact model entries:

| Device base | Exact model |
|---|---|
| Galaxy A73 5G | `SM-A736B` |
| Galaxy M55 5G | `SM-M556B` |
| Galaxy S23+ Global / Korea | `SM-S916B` / `SM-S916N` |
| Galaxy S23 | `SM-S911B` |
| Galaxy S23 FE | `SM-S711B` |
| Galaxy S23 Ultra | `SM-S918B` |
| Galaxy S21 FE (Exynos variant) | `SM-G990E` |
| Galaxy S21 (Global variant) | `SM-G991B` |
| Galaxy A34 5G | `SM-A346E` |
| Galaxy A52s 5G | `SM-A528B` |
| Galaxy S22 | `SM-S901B` |
| Galaxy A53 5G | `SM-A536B` |
| Galaxy A17 4G | `SM-A175F` |
| Galaxy A17 5G | `SM-A176B` |

These are download-catalog entries, not compatibility claims. Select the CSC that belongs to the exact model. For another regional variant or a newer base, choose **Custom model** in the cache workflow and enter its exact Samsung model. The cache workflow supports Samloader and direct HTTPS firmware-file URLs. Donor selection (`TARGET_DEVICE=Automatic`) also reports whether its chosen model appears in this catalog; a documented donor that the picker omits is still downloaded by exact model, and the log names the picker gap instead of hiding it.

### How to use it

For the A73 → A52s work, the two pinned Egypt (EGY) bases are:

| Base | Exact Samloader version tuple | Firmware archive |
|---|---|---:|
| Galaxy A73 One UI 6.1 / Android 14 | `A736BXXU7EXDC/A736BOJM7EXDC/A736BXXU7EXDC` | about 7.48 GB |
| Galaxy A73 One UI 8.0 / Android 16 | `A736BXXSCGZH1/A736BOJMCGZH1/A736BXXSCGZH1` | about 8.14 GB |

Sources: [A73 One UI 6.1 EGY firmware](https://samfw.com/firmware/SM-A736B/EGY/A736BXXU7EXDC) · [A73 One UI 8.0 EGY firmware](https://samfw.com/firmware/SM-A736B/EGY/A736BXXSCGZH1).

1. Open **Actions → Warm Samsung firmware cache → Run workflow**.
2. Choose `SM-A736B`, source **Samloader**, and CSC **EGY**.
3. Choose **6.1** in `A73_ONE_UI_BASE`, leave `FIRMWARE_VERSION` empty, and run the workflow.
4. Run it again with **8.0** selected.
5. Each run restores its exact matching cache entry first; on a miss, it downloads the pinned archive and saves it.
6. In **ZineROM Engine build**, select `TARGET_DEVICE=SM-A736B` and the matching `ONE_UI_GENERATION`. If `TARGET_FW_VERSION` is empty, the build pins the same exact version tuple automatically.
7. The A52s dual-firmware preflight accepts both generations and uses the same archive cache keys.

The normal build's `TARGET_DEVICE` field remains free-text so custom models are possible without exceeding GitHub's 25-input workflow limit. GitHub's workflow-dispatch form cannot dynamically populate a dropdown from live cache contents, so the cache workflow provides the static preset selector and the run summary confirms whether the archive was a cache hit.

### Storage and retention

GitHub Actions cache is temporary, not a permanent firmware archive. The default allowance is **10 GB per repository**, and entries unused for more than **7 days** can be removed. When the cache limit is reached, older least-recently-used entries are evicted. Storage above 10 GB requires an eligible paid configuration and is billed separately. Avoid warming every firmware version blindly: Samsung archives are large, all cache keys share the same repository allowance, and saving many archives can evict entries you wanted to keep. Check **Actions → Caches** to review current entries and their sizes.

Official details: [GitHub dependency caching and eviction](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching) · [GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions).

**Important:** Firmware caching only avoids repeat downloads. It does not port firmware, establish A52s compatibility, or prove that camera, fingerprint, telephony, or any other hardware function works. A cached donor is not automatically a supported target generation.


### A52s One UI 9 selection status

One UI 9.0 is now present in the build selector so the requested generation is represented explicitly. The A52s compatibility registry marks it **blocked** until a verified donor integration, A52s kernel/vendor/HAL profile, Android release mapping, and real-device validation are available. Selecting it must stop during preflight; this is intentional and does not create a flashable build.

For One UI 8.0 donor research, use exact model IDs **SM-M556B (Galaxy M55)** and **SM-A736B (Galaxy A73)**. For the pinned Egypt A73 One UI 8.0 base, use `A736BXXSCGZH1`; the matching One UI 6.1 base is `A736BXXU7EXDC`. Other CSCs can have different available builds. M55 One UI 8.5 is a different Android 16 source track, including `M556BXXU5DZE3`; do not select it when the requested generation is 8.0. A73 is the closer starting point for the A52s Snapdragon 778G platform, while M55 is a separate Snapdragon 7 Gen 1 donor. Similar SoC family does not establish firmware or hardware compatibility.
