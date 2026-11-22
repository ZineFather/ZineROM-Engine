# Galaxy A73 One UI 8.0 -> Galaxy A52s Porting Guide

**Project:** ZineROM experimental port  
**Donor:** Samsung Galaxy A73 5G, SM-A736B, codename `a73xq`  
**Target:** Samsung Galaxy A52s 5G, SM-A528B, codename `a52sxq`, Snapdragon 778G / SM7325  
**Donor OS:** One UI 8.0 / Android 16 (API 36)  
**Status:** Experimental research only. This guide does not certify a bootable or flashable build.

## 1. Non-negotiable partition ownership

Treat this as a framework port, not a full-firmware cross-flash.

| Partition / component | Source policy |
|---|---|
| `system`, `product` | A73 donor, after compatibility review |
| `system_ext` | A73 donor only if present and proven compatible |
| `vendor`, `odm`, `vendor_dlkm` | A52s target firmware |
| `boot`, kernel, ramdisk, DTB/DTBO | A52s-compatible boot chain only |
| modem, radio, bootloader | Never take from the A73 donor |

The A73 and A52s sharing the Snapdragon 778G family does **not** make their device trees, display, camera, sensors, power, audio, fingerprint, or vendor interfaces interchangeable. Never flash an A73 boot, vendor, ODM, modem, or bootloader image to the A52s.

## 2. Establish reproducible firmware inputs

1. Download and extract the exact A73 SM-A736B One UI 8.0 firmware.
2. Download and extract the exact A52s SM-A528B stock firmware matching the target's intended hardware baseline.
3. Record the complete firmware version, CSC, bootloader revision, security patch, archive checksum, and extraction tool version for both.
4. Keep donor and target trees separate. Do not overwrite one with the other.
5. Run `.github/workflows/a52s-dual-firmware-preflight.yml` and save its artifact before changing images.

The preflight verifies extracted model identity and collects SDK, VNDK, VINTF, HAL, and policy evidence. A successful evidence-collection run is **not** a compatibility pass and does not produce a ROM.

## 3. System / vendor compatibility

Compare the donor framework against the A52s hardware stack before assembling anything:

- Android release and SDK/API level.
- VNDK version and linker namespaces.
- Framework compatibility matrix versus the A52s vendor/ODM VINTF manifests.
- HAL names, versions, instances, and declared interfaces.
- Init services, rc imports, property triggers, and service binaries.
- SELinux policy versions, types, attributes, file contexts, property contexts, and service contexts.
- Device-specific overlays, permissions, feature declarations, and partition mount configuration.
- Partition sizes, filesystem format, dynamic-partition metadata, and compression assumptions.

Do not treat matching SDK numbers, a parsed XML file, or a matching SoC name as proof of runtime compatibility. Resolve every required HAL and VINTF mismatch against the actual A52s implementation.

## 4. build.prop and product identity

Inventory all property files separately in donor `system`, `product`, and optional `system_ext`, and target `vendor` / `odm`.

For each property, classify it as:
- framework release/build metadata;
- device identity;
- hardware capability or interface selection;
- vendor implementation detail;
- region/CSC customization.

Only change a property when its consumer and expected value are known. Keep the target identity consistent where Android and Samsung services expect the A52s (`SM-A528B` / `a52sxq`). Do not blindly replace every `ro.product.*` value: partition-specific properties (`ro.product.system.*`, `ro.product.vendor.*`, `ro.product.odm.*`, and `ro.product.product.*`) have distinct purposes.

Do not fake the Android SDK, vendor API, VNDK, security patch, or build fingerprint to silence a compatibility check. A property edit cannot add a missing HAL or make an incompatible vendor binary work.

## 5. floating_feature.xml

1. Locate donor and target copies under the extracted `system`, `product`, and CSC/feature locations.
2. Parse each XML file and compare keys, values, and duplicate definitions.
3. Classify each feature as framework-only, Samsung service/UI behavior, or hardware-dependent.
4. Keep A52s hardware-dependent declarations unless the A52s actually implements the required interface.
5. Add donor features one at a time, then test the owning Samsung service and UI behavior.
6. Validate XML syntax and ensure there are no duplicate/conflicting keys after merging.

Do not copy the A73 file wholesale. A feature flag can expose a UI entry without providing the required camera, sensor, display, audio, or vendor implementation.

## 6. SELinux policy integration

Use the A52s policy as the hardware baseline and inspect donor framework policy requirements against it.

- Compare `plat_sepolicy.cil`, vendor/ODM policy CIL, and all relevant `*_file_contexts`, `*_property_contexts`, and `*_service_contexts` files.
- Identify the exact denied source domain, target type, object class, and permission from logs.
- Check whether the target type/context already exists and whether the service should use a different existing interface.
- Add the smallest justified rule to the correct policy partition, then compile and run policy validation.
- Preserve `neverallow` constraints and enforcing mode.

Never solve a boot issue by globally setting SELinux permissive, deleting policy wholesale, adding broad wildcard allows, or disabling neverallow checks. Those approaches hide the underlying defect and weaken device security.

## 7. Common bootloop triage

Change one category at a time and preserve the logs from every attempt.

| Symptom / evidence | First area to inspect |
|---|---|
| Early boot failure before animation | boot image, ramdisk, fstab, init imports, mount points |
| Reboot during framework start | framework/vendor API mismatch, VINTF, linker namespaces |
| System server crash | missing framework dependency, service configuration, property mismatch |
| Repeated HAL service restarts | A52s vendor HAL interface, service rc, VINTF instance/version |
| SELinux denials | exact AVC source/target/class/permission and context mapping |
| UI starts but hardware is broken | camera, fingerprint, sensors, audio, display, radio and power HALs |
| Storage or package scan failures | filesystem metadata, permissions, encryption and partition sizing |

Collect boot logs, kernel logs, pstore/last-kernel logs when available, and the complete first fatal exception. Do not infer the root cause from a generic boot animation stall.

## 8. Validation gates before any flashable output

A port is not ready until all gates are evidenced:

- [ ] Donor and target firmware identities verified from extracted properties.
- [ ] Framework/vendor VINTF compatibility checked, not merely XML presence.
- [ ] Required HALs and service instances resolve.
- [ ] Property and floating-feature XML files parse and have reviewed diffs.
- [ ] SELinux policy compiles in enforcing mode without bypassing neverallows.
- [ ] Init services and mount configuration validated.
- [ ] A52s kernel, DTB/DTBO, vendor, ODM, and vendor_dlkm provenance recorded.
- [ ] Partition sizes and filesystem metadata verified.
- [ ] Build artifact passes static integrity checks.
- [ ] Real A52s boot and hardware functions are tested with recoverable backups.

Until every required gate is passed, keep `A52S_KERNEL_PROFILE=UNVERIFIED`, `A52S_VENDOR_PROFILE=UNVERIFIED`, and `OUTPUT_FLASHABLE=false` in the port profile. Do not remove the engine's compatibility guard to force a build.

## 9. ZineROM automation

The supported starting point is:

- Workflow: `.github/workflows/a52s-dual-firmware-preflight.yml`
- Evidence collector: `ZineROM/engine/a52s-dual-firmware-preflight.sh`
- Port metadata: `target/A52s/ports/a73-oneui8-port.conf`
- Build compatibility guard: `ZineROM/engine/validate-build-profile.sh`

The preflight is intentionally read-only. A separate, reviewed integration implementation and real-device validation are required before enabling a flashable A52s One UI 8 profile.
