![ZineROM logo](ZineROM/media/logo/ZineROM.png)

# ZineROM Engine

> A flexible Samsung One UI ROM engine for custom firmware bases, system modifications, performance, and experimentation.
> Maintained by **ZineFather**.

Firmware can be acquired in either of two ways from the build workflow. Select **Samloader** and enter the base firmware's three-character CSC/region code to let Samloader check and download firmware. Or select **SamFW Direct Link** and paste the direct HTTPS file URL produced by SamFW's download button; do not paste the SamFW model or firmware information page URL.

All builds and tests run on GitHub Actions. The repository does not need to be built locally.


## Base firmware selection

All source download, extraction, patching, image creation, packaging and validation run in GitHub Actions. Choose the target profile separately from the donor firmware model. The selected One UI generation is checked against the extracted donor properties before any patches are applied.

## One UI generations and compatibility

The output workflow exposes One UI 6.1, 7.0, 8.0 and 8.5. The selected generation must match both Android release and ro.build.version.oneui in the extracted firmware. A mismatch stops the build.

The A52s target is identified as Qualcomm SM7325. One UI 7, 8 and 8.5 builds are source-integration candidates only: the repository does not currently pin a compatible kernel/firmware set or report a real-device boot test. The compatibility report marks kernel, vendor interface, firmware, HAL and SELinux status as unverified until evidence is added. A15, A16 and A24 use their checked-in chipset and partition profiles; cross-generation hardware compatibility is also unverified.

## Compatibility evidence

A successful source check confirms that the selected donor generation matches the extracted firmware properties and that declared partition and patch inputs are present. It does not establish that a port boots or that device hardware works.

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

## Build workflow

Workflow: ZineROM Engine build (.github/workflows/zinerom-build.yml).

Choose one target: A52s, A15, A16 or A24. Choose the One UI generation, donor firmware source and exactly one output mode:

| Mode | Output | Validation |
| --- | --- | --- |
| DSU System Image | ZineROM_DSU_<Target>.img | Requires ext4 and an Android sparse image round-trip. Target kernel DSU options, metadata partition, userdata filesystem, free space and loader support remain unverified; treat the image as a candidate. |
| Three-Image Recovery ZIP | ZineROM_Recovery_Images_<Target>.zip | A recovery-flashable package with only the system, product and system_ext images declared by the target layout. |
| Full Integrated Installer ZIP | ZineROM_Full_Installer_<Target>.zip | Device-gated package using the recovery installer, target metadata, image checksums, partition capacity checks, progress and persistent logs. |

A52s has no separate system_ext partition in its target profile; A15, A16 and A24 declare one. The workflow builds only the selected output. Every output is accompanied by a SHA-256 sidecar, compatibility report and build log. The full run log is also available from the Actions run.

The build summary separates source checks, image/package validation and hardware status. No build is described as boot-tested without a real device test. A selected package is considered downloadable only when the Actions artifact, GitHub release asset or GoFile mirror is available.

## Recovery installer

ZineROM/engine/package_installer.sh <target> <image-dir> <zip> [recovery-images|full-installer] builds a device-gated installer for one target. The package contains the target's configured system partitions and metadata for device IDs, mode, image size, SHA-256 and image magic.

The recovery installer checks exact model IDs and accepts only the system, product and system_ext destinations. It validates every image and partition capacity before writing, streams images without /tmp staging, verifies read-back checksums and writes a persistent installation log. The package builder verifies included image checksums and ZIP integrity. No boot, vendor, vbmeta or unrelated partition is written.

## Validation

Workflow: ZineROM validation (.github/workflows/zinerom-validate.yml) runs on pushes to main, zinerom-engine, feature/fix branches and pull requests. It checks shell syntax, registry consistency, installer packaging and mocked recovery safety, compatibility generation/layout/patch validation, firmware handling and existing feature regressions.

The compatibility report includes the selected generation and a per-generation matrix. Unknown kernel, vendor, firmware, HAL or SELinux compatibility remains explicitly unverified. Actual boot and hardware function tests require an A52s/A15/A16/A24 device and are not part of CI.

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
