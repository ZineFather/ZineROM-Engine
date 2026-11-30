# A52s recovery installer

The A52s target ships a TWRP-compatible installer named
`ZineROM_A52s_V<version>_Recovery.zip`, built by
`ZineROM/engine/package_installer.sh` from `target/A52s/config`.

It contains raw `system.img` and `product.img`, `installer.conf` (accepted
models, partition list, per-image size, SHA-256 and magic) and the recovery
`update-binary` template from `ZineROM/engine/installer/`.
The log may display the requested `a52s Kernel optimized @ZineFather` branding label, but marks it
as config metadata only: this package contains no kernel image and does not
write the `boot` partition.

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

## Reported failures and what this package does about them

The previous A52s packages were reported as black screen after install, USB
disconnection mid-flash and bootloop. Those symptoms match a few concrete
failure modes, and each is addressed by a guard rather than by a promise:

| Symptom | Likely cause | Guard in this package |
| --- | --- | --- |
| Black screen after "success" | `system` was written while the device still ran the stock AVB/vbmeta digest, or `system` and `product` came from different builds | images are written and verified per partition and all come from one build; the installer never claims success after a failed read-back; the matching patched vbmeta is shipped separately in `extra/A528BXXSBGYI3_patched_vbmeta.tar` and must be flashed for the device's own bootloader baseline |
| Black screen with a correct write | recovery wrote to the inactive slot, or the payload was not the filesystem the partition expects | the active-slot suffix is validated before any write, and the image magic plus capacity are checked against the real partition |
| USB disconnection / progress stalls | a multi-gigabyte image extracted to `/tmp` (recovery RAM) before writing, or the host was unplugged while `dd` was still running | images are streamed from the ZIP straight into the partition, each write ends with `fsync`, and the install screen states that unplugging aborts the install |
| Bootloop | a partial write was followed by a reboot, or data was left encrypted for a different Android version | every validation runs before the first byte, a failed partition stops the job without touching the next one, the installer never reboots by itself, and formatting data is documented for major-version moves |
| Wrong device flashed | one universal package was used on several models | the package is built per target from `target/<Short>/config` and refuses any model, codename or profile it does not list |

What is *not* claimed: none of these guards replace a real flash. They remove
the failure modes that can be detected in software. The package has not yet been
flashed and booted on hardware from this repository, so treat the first install
on a device as a test, keep a firmware backup, and report the log (kept on the
device at `/sdcard/zinerom-install.log` when `/sdcard` is writable).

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
