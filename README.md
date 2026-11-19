![ZineROM logo](ZineROM/media/logo/ZineROM.png)

# ZineROM Engine

> A flexible Samsung One UI ROM engine for custom firmware bases, system modifications, performance, and experimentation.
> Maintained by **ZineFather**.

Firmware can be acquired in either of two ways from the build workflow. Select **Samloader** and enter the base firmware's three-character CSC/region code to let Samloader check and download firmware. Or select **SamFW Direct Link** and paste the direct HTTPS file URL produced by SamFW's download button; do not paste the SamFW model or firmware information page URL.

All builds and tests run on GitHub Actions. The repository does not need to be built locally.

---

## 📱 One UI Support

Supported One UI Versions:
* **One UI 4**
* **One UI 5**
* **One UI 6**
* **One UI 7**
* **One UI 8**
* **One UI 8.5**
* **One UI 9.0**

> 💡 **Note:** **ZineROM** is *not* locked to one specific base per One UI version. We work with different Samsung bases depending on the device target and the goal of each build.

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

## 📦 Build workflow

Workflow: **ZineROM Engine build** (`.github/workflows/zinerom-build.yml`)

1. Pick a `STOCK_DEVICE` target from the list (short names and profile ids are both accepted by the engine).
2. Set `TARGET_DEVICE` to the base firmware model and choose the firmware source.
3. Choose the filesystem, debloat and patch options.

The workflow resolves the target, validates it, applies the engine patches, builds
the images and produces:

| Output | Name |
| --- | --- |
| ROM package | `ZineROM_<Target>_V<version>.zip` + `.sha256` |
| Recovery installer | `ZineROM_<Target>_V<version>_Recovery.zip` + `.sha256` |

One complete package per device is produced; the final ZIP is never split. Both
files are mirrored on GoFile, and the release always carries their `.sha256`
sidecars. GitHub refuses release assets above 2 GiB, so a package that large is
listed in the release body as a mirror-only download instead of failing the
build. Workflow artifacts are uploaded too, but the account's artifact storage
quota is shared and frequently exhausted; when that happens the run adds an
explicit warning instead of failing or pretending the upload worked.

---

## 🧱 Recovery installer

`ZineROM/engine/package_installer.sh <target> <image-dir> <zip>` builds a
device-gated installer for **one** target. Inside the ZIP:

* `installer.conf` - target name, accepted device ids, partition list, image size, image SHA-256 and magic;
* `META-INF/com/google/android/update-binary` - the installer logic;
* `system.img`, `product.img` - raw, stored entries.

The recovery side (`ZineROM/engine/installer/update-binary`):

1. refuses unknown models and unknown active-slot suffixes;
2. verifies every image (size, SHA-256, sparse/xz magic, presence);
3. verifies every partition exists and is large enough;
4. unmounts the target filesystems;
5. streams each image straight from the ZIP into its partition (no `/tmp` staging, so a 6 GB image cannot exhaust tmpfs);
6. reads the partition back, compares SHA-256, and names the failing partition on error.

Progress lines are printed to the recovery UI and written to
`/tmp/zinerom-install.log`; the same log is mirrored to the first writable
persistent path (`/sdcard`, `/data/media/0`, `/cache`) so it survives a reboot
and can be sent in a bug report.

It never writes boot, vendor, dtbo or vbmeta. `tests/test_installer_safety.sh`
runs the unmodified installer against simulated partitions and proves the happy
path, the capacity guard, the checksum read-back and the sparse-image rejection.

> ⚠️ The installer logic is regression-tested, but no build is described as
> boot-verified until it has actually been flashed and booted on hardware.

---

## ✅ Validation

Workflow: **ZineROM validation** (`.github/workflows/zinerom-validate.yml`) runs on
every push to `main` and on pull requests:

* `bash -n` / `sh -n` over every shell file;
* target registry, per-target identity and media-slot coverage;
* boot-animation inclusion and rejection;
* installer packaging (raw + sparse input);
* installer safety with a mocked recovery;
* firmware source, MTK Bluetooth, optional apps and Android 17 app gate tests.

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
