# A52s recovery installer

The A52s target ships a TWRP-compatible installer named
`ZineROM_A52s_V<version>_Recovery.zip`, built by
`ZineROM/engine/package_installer.sh` from `target/A52s/config`.

It contains raw `system.img` and `product.img`, `installer.conf` (accepted
models, partition list, per-image size, SHA-256 and magic) and the recovery
`update-binary` template from `ZineROM/engine/installer/`.

The installer:

* rejects any recovery identity that is not `SM-A528B`, `a52sxq` or `A52s5G`;
* rejects an unrecognised active-slot suffix;
* refuses Android-sparse or `.xz` images and images that do not fit the
  partition;
* unmounts `/system`, `/system_root` and `/product` when mounted;
* streams each image from the ZIP straight into `system` and `product`, so no
  temporary copy is made on the device;
* reads both partitions back and compares their SHA-256 with the packaged value;
* never touches boot, vendor, dtbo, vbmeta or user data.

The old `META-INF/` files that used to live in this folder were removed: they
were an earlier installer and could be flashed by mistake from inside the ROM
package. The generic, tested installer above replaces them.

## Install

1. Confirm the phone is a Galaxy A52s 5G (`SM-A528B`). Back up personal data and
   the current firmware first.
2. Boot a recovery that exposes the logical partitions (`system`, `product`).
3. Verify the download with the provided `.sha256` file.
4. Flash `ZineROM_A52s_V<version>_Recovery.zip`.
5. Format data only when moving between Android major versions; that erases
   user data.
6. Reboot only after recovery reports "Install completed and verified". If a
   partition fails, do not reboot; restore the backup or reflash known-good
   firmware.

The guards are covered by `tests/test_installer_safety.sh`, but no build is
described as boot-tested until it has actually been flashed on hardware.
