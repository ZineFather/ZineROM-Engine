# A52s kernel label and OTA feasibility

## Kernel label and “Kernel Version Unavailable”

The requested display label is `a52s Kernel optimized @ZineFather`. The A52s-only Kconfig overlay therefore sets `CONFIG_LOCALVERSION="-a52s-Kernel-optimized-@ZineFather"`. Spaces are represented as hyphens in `uname -r`, keeping the kernel release usable as one module-directory token. The Installer may print the exact human-readable label as metadata, but it still writes only `system` and `product`; it does not include or flash a kernel image.

Android 14 SettingsLib obtains the displayed kernel release and version from `Os.uname()`. It prints the release as the first line. The second line is accepted only when `uname.version` matches a build-number and weekday/date pattern; otherwise Settings displays “Unavailable”. Changing `CONFIG_LOCALVERSION` changes the release only. It cannot repair a malformed `uname.version` in the currently running kernel. The correct fix is to build a matching kernel whose generated version string satisfies SettingsLib, then boot it and inspect `uname -r` and `uname -v` on the A52s. No kernel image or hardware verification is claimed here. [1] [2]

The pinned kernel source remains the upstream Rio repository at `third_party/rio-kernel`, commit `176ef0d6a6e865bc40e9ae656828c8e557b8d141`, branch `rio`. “Rio” is source attribution, not the requested product label. Keep the upstream repository, commit and GPL notices attributed; branding is not a fork or transfer of ownership. The source's existing `build_kernel.sh` targets A73, so it is not an A52s build recipe.

## OTA update feasibility

A self-updating client is technically possible as a **device-specific recovery-package delivery system**, but it is not a universal “web flash” feature. Android's non-A/B OTA flow downloads and verifies a signed package, reboots into recovery, and lets recovery apply that package to partitions. Package format, signing keys, recovery implementation and target partition map must agree. AOSP documents its legacy non-A/B methodology as deprecated, so a modern Samsung port must use the recovery behavior actually available on its target rather than assume stock AOSP recovery behavior. [3] [4]

UN1CA's README advertises an integrated OTA updates app. Its public source tree also contains scripts to generate an OTA manifest and build full and incremental OTA ZIPs. Those are useful architectural references, but they belong to UN1CA's build and recovery pipeline; copying an app or manifest alone would not make ZineROM's installer safe or compatible. [5] [6] [7]

The MintOS repository describes work-in-progress Samsung custom firmware and its README credits LineageOS's updater implementation. The public README and repository landing page do not establish that MintOS's updater/recovery flow supports this Engine's A52s package format. Treat it as a source to inspect, not proof that a generic updater can flash every One UI target. [8]

For ZineROM, a safer first milestone would be an A52s-only updater that checks a manifest, downloads a **full recovery ZIP**, validates its SHA-256 and target/profile metadata, then asks the user to reboot to recovery and confirm installation. Automated recovery handoff should be added only after the exact recovery (for example, the tested TWRP build) is identified and its command/queue behavior is verified. Do not put a long-lived GitHub token in an APK. If releases remain private, the client needs an authenticated delivery design that does not expose repository credentials.

Do not start with incremental OTAs or unattended flashing. Incremental packages need a precisely matching source build and tested patch operations. Unattended flashing needs a trusted signing/update chain, reliable recovery handoff, and rollback/recovery plan. The current A52s Installer checks model, the `ro.boot.bootloader` prefix (`A528B`), partition capacity, ext4 image magic and read-back hashes for `system` and `product`; it does not install `boot`, `vendor`, `dtbo` or `vbmeta`. The target configuration marks kernel and vendor profiles `UNVERIFIED`. Therefore, the current output must not be presented as a complete OTA that safely replaces all required firmware components.

A cross-device One UI updater is not a single workflow switch. Each target needs its own verified model identifiers, partition/layout map, recovery behavior, package contents, signing policy and upgrade/downgrade rules. The current build workflow exposes A52s, A15, A16 and A24 profiles, but that does not establish OTA compatibility for all four. Start with one device and one recovery, test install, interruption and rollback, then add targets individually.

## References

[1]: https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android14-release/packages/SettingsLib/src/com/android/settingslib/DeviceInfoUtils.java "Android 14 SettingsLib kernel version formatter"
[2]: https://android.googlesource.com/platform/packages/apps/Settings/+/refs/heads/main/src/com/android/settings/deviceinfo/firmwareversion/KernelVersionPreferenceController.java "Android Settings kernel version controller"
[3]: https://source.android.com/docs/core/ota/nonab "AOSP non-A/B system updates"
[4]: https://source.android.com/docs/core/ota/nonab/inside_packages "AOSP OTA package structure and updater"
[5]: https://github.com/salvogiangri/UN1CA "UN1CA project and integrated OTA feature"
[6]: https://raw.githubusercontent.com/salvogiangri/UN1CA/sixteen/scripts/generate_ota_manifest.sh "UN1CA OTA manifest generation script"
[7]: https://raw.githubusercontent.com/salvogiangri/UN1CA/sixteen/scripts/internal/build_full_ota_zip.sh "UN1CA full OTA ZIP build script"
[8]: https://github.com/pascua28/MintOS "MintOS Samsung firmware project"
