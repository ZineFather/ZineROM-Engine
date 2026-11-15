# A52s5G recovery installer

`ZineROM_*_Recovery.zip` is a separate TWRP-compatible installer generated only when the `A52s5G` stock profile is selected. It contains raw `system.img` and `product.img` plus the recovery update-binary.

The installer validates the recovery-reported device identity (`a52sxq*` or `SM-A528B`), extracts both images, rejects Android sparse and `.xz` files, resolves both logical partitions, and verifies both partition capacities before writing either image. It unmounts `/system`, `/system_root`, and `/product` if mounted, then writes only `system` and `product`; it does not flash boot, vendor, dtbo, vbmeta, or wipe user data. The main image bundle may independently use `.xz` compression; the recovery installer always carries uncompressed raw images so it does not depend on a recovery-provided xz decoder.

## Install

1. Confirm the phone is a Galaxy A52s 5G, model `SM-A528B`, and that the build is intended for its current firmware/vendor baseline. Back up personal data and the current firmware first.
2. Boot into a compatible A52s recovery with logical partitions exposed (the installer refuses to proceed if `system` or `product` is not available or its size cannot be checked).
3. Select the generated `*_Recovery.zip` in recovery and install it. Do not use this package on another model.
4. If moving between Android major versions, format data in recovery before first boot; this erases user data. Otherwise, follow the release-specific instructions.
5. Reboot only after recovery reports the install completed. If either write reports failure, do not reboot; restore the backup or reflash known-good firmware.

The script's guards reduce common packaging and wrong-device failures, but do not prove a ROM boots. This installer must be validated on real A52s hardware before distribution as a tested/bootable release.
