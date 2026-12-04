# ZineROM Engine X — architecture of the new subsystems

This page documents the build-identity, device-profile and OTA subsystems added to
the engine. It is deliberately narrow: every claim here is covered by a test in
`tests/`, and nothing here claims that a device boots.

## 1. Build identity (`SET_ROM_BUILD_ID`)

`ZineROM/engine/ZineROM.sh` writes the on-device identifier from one input,
`SHOW_CUSTOM_BUILD_NUMBER` (`true`/`false`, workflow choice, default `true`).

| Mode | `ro.build.display.id` |
| --- | --- |
| `true` | `<original> \| <ROM_NAME> V<ROM_VERSION> \| <device>` |
| `false` | `<original>` (untouched) |

In both modes:

* `ro.build.id`, `ro.build.version.incremental`, `ro.build.fingerprint` and
  `ro.build.version.security_patch` are never rewritten, so PDA/CSC/PHONE
  provenance survives;
* the firmware identifier is captured once into
  `ro.zinerom.firmware.display.id` (re-running never appends twice);
* the custom version is stored independently in `ro.zinerom.version`.

`tests/test_build_identity.sh` covers both modes, provenance preservation,
idempotency and invalid input.

GitHub caps `workflow_dispatch` at 25 inputs, so the two former framework booleans
(`PATCH_FLAG_SECURE`, `PATCH_SECURE_FOLDER`) are now one `FRAMEWORK_PATCHES`
choice: `Secure Folder only` (default), `Flag secure only`, `Both`, `None`. All four
combinations map to the same `PATCH_FLAG_SECURE`/`PATCH_SECURE_FOLDER` environment
variables the engine already reads, and `Flag secure` still requires
`ACKNOWLEDGE_SECURITY_RISKS`.

## 2. Device profile registry (`device-profile.sh`)

One command reports a profile for any target registered in
`ZineROM/configs/targets.conf`:

```bash
bash ZineROM/engine/device-profile.sh --validate SM-A528B
bash ZineROM/engine/device-profile.sh --field camera A52s
```

Fields: `codename model soc chipset cpu_abi gpu kernel_abi vendor_version hal
camera partitions filesystem recovery firmware_acquisition oneui ota`.

Identity, CPU ABI, partitions, filesystem contract and the One UI ceiling come
from the existing `target/<Short>/config`. Hardware facts (`gpu`, `kernel_abi`,
`vendor_version`, `hal`, `camera`, `firmware_acquisition`, `ota`) come **only**
from an explicit `target/<Short>/profile.conf`; otherwise they are reported as
`unverified`. `--validate` fails closed on a missing config, a model that
disagrees with the registry, an unknown declaration key, or an `OTA` value that
is not `full`, `incremental` or `none`. An unregistered target exits `3`.

### Explicit per-device declarations

The compatibility matrix (`A52s S22 S22+ S23 S23 FE S23 Ultra A73 A53 A34 A15 A16
A24`) is represented by explicit declaration files, never by inference:

| Device | Declaration |
| --- | --- |
| A52s | `target/A52s/profile.conf` — `OTA=full incremental` |
| S22, S23, A73-5G, A53-5G, A34, A15, A16, A24 | own `profile.conf` — `OTA=none` |
| S22+, S23 FE, S23 Ultra | no target folder: the registry reports them `unsupported` (exit `3`); nothing is invented for them |

`OTA` is the device's own capability contract. It is the only way a device
becomes packageable, and it is a packaging contract, not a boot claim: every
manifest still states `boot_verified: false` and
`hardware_functionality_verified: false`.

This registry never derives compatibility from an Android release, a One UI
generation or a chipset family name. Adding a device means recording evidence in
its `profile.conf`, not copying another device's values.

## 3. OTA packaging (`ota-package.sh`)

```bash
bash ZineROM/engine/ota-package.sh manifest \
  --target SM-A528B --package out.zip --mode full --out ota-manifest.json

bash ZineROM/engine/ota-package.sh verify \
  --target SM-A528B --package out.zip --manifest ota-manifest.json \
  [--public-key key.pub --signature out.zip.sig]
```

The manifest is refused unless the target declares a model, an installer id, a
verified filesystem contract, a firmware build identity and a One UI generation
inside the selectable matrix (`6.1 6.1.1 7.0 8.0 8.5 9.0`). When the target config has
no `SOURCE`, the build is read from the exact matching row of
`samloader-version-pins.conf`; zero or several matching rows fail closed. The A52s
full-OTA path therefore uses its recorded pin
`A528BXXSBGYI3/A528BODMBGYC1/A528BXXSBGYI5/A528BXXSBGYI3`, and the test exercises it.

Full and incremental generation are additionally gated by the device's own
declaration in `target/<Short>/profile.conf`:

* no `OTA=` declaration → `UNSUPPORTED` (exit `3`), never a silent package;
* `OTA=full` → `full` only, an undeclared `incremental` request is `3`;
* `OTA=full incremental` → both modes (A52s);
* `OTA=none` → neither mode (exit `3`);
* an unknown mode, or `none` mixed with a usable mode → failure (exit `1`).

An incremental manifest additionally requires a full predecessor manifest for
the same device and a `--source-build` that matches its build, and it records
`source_build` and the predecessor manifest's `predecessor_sha256`. Every
manifest records the declared `ota_modes` array. `verify` applies the same
declaration gate to the manifest's `mode`, so an incremental manifest cannot be
verified against a full-only device.

`verify` re-hashes the package, compares device, model, size and SHA-256, and —
when the manifest names a signer — verifies the detached signature with
`openssl dgst -sha256 -verify`. A signed manifest without key material, or a
host without `openssl`, returns `UNSUPPORTED` (exit `3`), never success.

Exit codes for both tools: `0` success, `1` failure, `3` unsupported.

Every manifest states `"boot_verified": false` and
`"hardware_functionality_verified": false`. Neither packaging nor verification
places a package on a phone, so neither can establish boot, camera, telephony or
recovery behaviour.

Not implemented, deliberately: an on-device update client, non-A/B recovery
handoff, interruption/rollback handling and unattended flashing. Those require
verified recovery behaviour on the actual target and are not claimed here.

## 4. Camera compatibility (`camera-compatibility.sh`)

```bash
bash ZineROM/engine/camera-compatibility.sh --validate
bash ZineROM/engine/camera-compatibility.sh --require --oneui 6.1 A52s
bash ZineROM/engine/camera-compatibility.sh --oneui 6.1 --donor SM-S911B A15
```

`ZineROM/configs/camera-compatibility.conf` holds one explicit row per target
and One UI generation: `target|oneui|donor_model|state|dependencies|notes`. A
state is never inferred from a chipset family, an Android release or another
device:

| State | Meaning |
| --- | --- |
| `integrated` | the target keeps its own stock camera stack; nothing moves between chipsets |
| `config-only` | a pinned camera *configuration* payload is applied (`fix_camera_cross_soc.sh`); the HAL and ISP are **not** converted |
| `unsupported` | no camera integration path exists; the missing dependencies are named |

Shipped declarations: A52s (One UI 6.1) is `integrated`; A15, A16 and A24
(One UI 6.1) are `config-only` for the pinned MediaTek payload; A34, A53-5G,
A73-5G, S22 and S23 (One UI 6.1) are `unsupported`, each naming what is
missing (`camera-hal`, `camera-provider`, `camera-xml`, ISP blobs, VINTF
declarations or SELinux rules). A generation with no row is `UNSUPPORTED`
(exit `3`), never an optimistic fallback.

The resolver validates the whole table first: a row must have six fields, a
registered target, a registered donor model, a selectable generation, a known
state, and dependency tokens from the fixed vocabulary. `none` is required for
`integrated` and refused for every other state, so a missing cross-SoC dependency
cannot be hidden. `integrated` additionally requires the donor to be the target's
own model on the same chipset family, so a copied library set can never be
described as native. A target's `profile.conf` `CAMERA=` declaration must agree
with its row, otherwise the resolver fails closed.

`--require` gates the production build: an underspecified target/generation stops
the workflow with the exact missing dependency list, and a `config-only` row emits
`WARNING: ... the HAL and ISP are NOT converted`. An explicitly acknowledged
experimental port (`ALLOW_EXPERIMENTAL_PORT`) switches the gate to `--report-only`,
which reports the same `UNSUPPORTED` declaration without blocking. Nothing here
verifies that a camera previews or records; `fix_camera_cross_soc.sh` already says
the same.

## 5. Vendor partition inclusion (`vendor-inclusion.sh`)

The packaged output is `system` + `product` (and `system_ext` where it is
separate) by default: the phone keeps its own `vendor` partition untouched.
Including it is an explicit per-device declaration in
`target/<Short>/profile.conf`, never a workflow option:

```
VENDOR=none      # default: vendor, odm, vendor_dlkm, odm_dlkm, system_dlkm and
                 # optics stay on the device, unpackaged
VENDOR=include   # package those images with the build
```

```bash
bash ZineROM/engine/vendor-inclusion.sh --validate
bash ZineROM/engine/vendor-inclusion.sh --oneui 6.1 --firmware FW/A52s --require A52s
bash ZineROM/engine/vendor-inclusion.sh --partitions A52s   # engine keep-list
```

`include` is never accepted on a claim alone. The resolver requires all of:

* a generation row with state `native` for that exact target and generation in
  `generation-profiles.conf` (a vendor stack a device in this repository
  actually shipped);
* the extracted firmware's `vendor/build.prop` identifying the target's own
  model (`ro.product.vendor.model` / `ro.product.vendor.device`) for exactly
  that One UI generation (`ro.build.version.oneui`);
* a vendor VINTF manifest and a vendor SELinux policy in the extracted vendor.

A donor vendor stack from another model, chipset or generation is refused with
the exact reason: packaging it would replace the phone's own vendor partition
with another device's. Shipped declarations: A52s is `include` (its One UI 6.1
vendor row is `native`); every other target is `none`. For the A52s the newer
generations stay `UNSUPPORTED` (exit `3`) because `generation-profiles.conf`
records no `native` vendor source for them — the gate names that gap instead of
packaging a donor stack. A target whose installer contract does not list
`vendor` gets a `WARNING:` that the packaged vendor is only consumed by an
OTA/fastboot flow, not by the recovery installer.

`--require` gates the production build; `ALLOW_EXPERIMENTAL_PORT` switches the
gate to `--report-only`, which reports the same `UNSUPPORTED` resolution
without blocking. Nothing here verifies boot, recovery, flashing or any working
hardware.

## 6. What remains hardware-bound

* Boot, camera and hardware capability per donor/target pair are still governed
  by `validate-build-profile.sh`, `boot-evidence.conf`, `generation-profiles.conf`
  and `fix_camera_cross_soc.sh`; a manifest cannot promote them.
* Flashing and recovery-handoff behaviour remain unverified until a real device
  report exists; the OTA tooling deliberately provides no unattended flashing.
* One UI 7/8/8.5/9 remain `experimental`/`blocked` for the A52s until kernel,
  vendor, HAL and camera evidence is recorded per generation. The vendor gate
  therefore refuses `VENDOR=include` for those generations even though the
  declaration is accepted for the stock One UI 6.1.

## 7. One UI version identity (`oneui-version.sh`)

Samsung encodes the generation in `ro.build.version.oneui` as
`major * 10000 + minor * 100 + patch`, so One UI 6.1 is `60100` and One UI
6.1.1 is `60101`. Reading only the major digit collapsed a 6.1.1 source into
"6.1": it was offered as 6.1 in the workflow choice, selected as 6.1, and the
build then failed late with an opaque mismatch.

`ZineROM/engine/oneui-version.sh` is now the single decoder and the single
selectable list (`list`, `check`, `code`, `android`, `sdk`, `label`, `decode`,
`normalize`, `from-prop`). Every gate, resolver and workflow reads it instead
of keeping a private table:

* `validate_compatibility.sh` decodes the extracted `ro.build.version.oneui`,
  refuses a request that names a different generation, and prints both the
  detected generation and the raw value ("reports One UI 6.1.1
  (ro.build.version.oneui=60101)") plus the generation to select instead;
* an unknown revision such as `70001` decodes to `7.0.1` and is refused, never
  rounded to a selectable generation;
* `firmware-metadata.sh` records `one_ui` (raw) and `one_ui_decoded` and warns
  on a request/firmware disagreement;
* the build choice, the A52s dual-firmware preflight, the donor, CSC, Samloader
  and pin resolvers, OTA packaging, the generation profile reader, the camera and
  vendor matrices all accept `6.1.1`;
* `generation-profiles.conf`, `compatibility.conf` and
  `camera-compatibility.conf` declare A52s One UI 6.1.1 as an experimental
  cross-generation port whose framework, vendor, kernel, HAL and SELinux
  components are `missing`, because the A52s never shipped it.

`tests/test_oneui_version.sh` proves the decoding, the refusal, the report and
that the 6.1 path still accepts a `60100` source. Nothing here claims that a
One UI 6.1.1 build boots.
