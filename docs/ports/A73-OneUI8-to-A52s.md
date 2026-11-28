# A73 One UI 8 donor → A52s target: safety gate

**Status: experimental and not flashable.** The profile `target/A52s/ports/a73-oneui8-port.conf` records an A73 (`SM-A736B`, `a73xq`) framework donor and an A52s (`SM-A528B`, `a52sxq`) target. Both are listed as SM7325-class Qualcomm devices, but a shared SoC does not establish compatible kernel, vendor, camera HAL, partitions, or boot chain.

## What may be evaluated

Only the donor `system` and `product` framework partitions may be inspected as candidate sources. `system_ext` is conditional and must be checked file by file. Preserve the target A52s kernel and its compatible boot chain. Do not transplant donor `boot`, `vendor`, `odm`, modem, or bootloader images. Do not generate a flashable package while the target kernel and vendor evidence remains `UNVERIFIED`.

## Required checks before any image can be considered

Record the exact donor build properties from `build.prop`, including Android release and One UI build. Compare `floating_feature.xml` values against the A52s target and remove entries that depend on donor-only hardware; XML flags do not add hardware support. Compare the VINTF manifests and compatibility matrix, then verify the framework-to-vendor VNDK/API level pairing. Review SELinux policy and init service dependencies. Validate each required HAL on the target, especially camera, audio, sensors, radio, and biometrics. Verify target partition sizes and filesystem constraints against the actual A52s layout; a matching image label or apparent free-space estimate is not sufficient. Check overlays and privileged-app permissions for dependencies on donor hardware or model allowlists.

Only a full successful build plus boot testing on the exact A52s revision, with recovery logs and functional tests, can change the profile status. A first boot or a successful recovery flash alone does not prove the port stable. If TWRP exits, reboots, or enters a bootloop, stop retrying the installer and inspect the recovery log and partition/image metadata; do not assume that manually flashing three images resolves a mismatched vendor/kernel stack.

## Current decision

This guide does not claim One UI 8 compatibility. The repository still declares `A52S_KERNEL_PROFILE=UNVERIFIED`, `A52S_VENDOR_PROFILE=UNVERIFIED`, and `OUTPUT_FLASHABLE=false` for this port. The build guard must continue to reject flashable A52s One UI 7+ output until the missing kernel/vendor evidence and device tests exist.
