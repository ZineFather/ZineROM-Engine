# A52s Rio kernel source and branding review

The private ZineROM Engine records Rio as a Git submodule at `third_party/rio-kernel`, pointing to [`utkustnr/android_kernel_samsung_sm7325_old`](https://github.com/utkustnr/android_kernel_samsung_sm7325_old), branch `rio`, pinned to commit `176ef0d6a6e865bc40e9ae656828c8e557b8d141`. The upstream repository declares GPL-2.0. No separate fork was created and no kernel source files were copied into the engine's Git history. After cloning the private engine, fetch the pinned tree with `git submodule update --init --depth 1 third_party/rio-kernel`.

## Requested A52s label

The pinned Rio `rio_defconfig` sets `CONFIG_LOCALVERSION=""` and disables automatic Git suffixes. The A52s fragment `arch/arm64/configs/a52sxq.config` contains device-specific options but no branding. The word “Rio” identifies the upstream source/branch; it is not set as the A52s kernel release name by these two config files. The source's `build_kernel.sh` is for A73 (`PROJECT_NAME=a73xq`, `vendor/a73xq_eur_open_defconfig`), not an A52s build recipe.

The engine now has a separate branding fragment at `target/A52s/kernel/rio-branding.config`, setting `CONFIG_LOCALVERSION="-Zain-Kernel"` as most recently requested. The hyphen preserves one `uname -r`/module-path token; it is not a space-containing kernel release. `ZineROM/engine/prepare_rio_a52s_kernel_config.sh` merges the Rio base config, the A52s config fragment, and this branding fragment. It verifies that Kconfig keeps the setting and reports the expected `uname -r` value. It is a **configuration-preparation helper only**: it does not compile a kernel image, make a boot image, or change the ROM installer.

## Why About Phone may say “Kernel Version Unavailable”

Android 14 SettingsLib obtains the displayed release/version from `Os.uname()`. It returns “Unavailable” if `uname()` cannot be obtained or if its version field does not match the expected build-number/weekday-date form. It does not derive this kernel-version field from `build.prop`. See the [Android 14 SettingsLib implementation](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android14-release/packages/SettingsLib/src/com/android/settingslib/DeviceInfoUtils.java) and the [Settings kernel-version controller](https://android.googlesource.com/platform/packages/apps/Settings/+/refs/heads/main/src/com/android/settings/deviceinfo/firmwareversion/KernelVersionPreferenceController.java). The Linux [`/proc/version` documentation](https://man7.org/linux/man-pages/man5/proc_version.5.html) describes the corresponding running-kernel version string.

The branding fragment changes only the kernel release string when used in a future kernel build; it cannot repair or rename the currently booted kernel. The recovery installer writes only `system` and `product` and explicitly logs that boot is unchanged, so the device will not start showing “Zain Kernel” from this change alone. To confirm the “Unavailable” cause on the A52s, inspect the actual running device's `uname -r` and `uname -v` (or `/proc/version`) and compare them with the Android 14 parser. A built image must then be booted and rechecked on-device. No kernel image, matching vendor payload, hash pair, recovery flash, or device boot test has been verified here.

`target/A52s/config` therefore still deliberately contains:

```text
A52S_KERNEL_PROFILE=UNVERIFIED
A52S_VENDOR_PROFILE=UNVERIFIED
```

The A52s installer continues to write only `system` and `product`; it never writes `boot`, `vendor`, `dtbo`, `vbmeta`, or user data. Do not treat the requested label or the configuration helper as proof of a compatible or flashable kernel.
