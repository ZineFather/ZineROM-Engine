# S23 FE One UI 8.5 donor → A52s: what is declared and what is not

**Status: experimental and not boot-verified.** `target/A52s/ports/s711b-oneui85-port.conf` records a Galaxy S23 FE (`SM-S711B`, `EUX`, `dm3q`) One UI 8.5 / Android 16 framework donor and an A52s (`SM-A528B`, `a52sxq`) target. This is the highest One UI generation the A52s can currently be pointed at; it replaces the earlier assumption that no One UI 8.5 donor existed.

## Where the record comes from

The declarations mirror the published A52s One UI 8.5 / Android 16 port in `nova-arch008/QuantumROM`, branch `port/a52sxq-zinerom` (commit `54e6ab1`): `README.md`, `PORT_A52SXQ_FINDINGS.md` and `A52SXQ_CGROUPS_BOOTLOOP_FIX.md`. That project pins:

* donor firmware `S711BXXSFGZE2/S711BOXMFGZE2/S711BXXSFGZE2/S711BXXSFGZE2` (`EUX`);
* logical partitions `system`, `vendor`, `product`, `odm` inside a `super` image of `10643046400` bytes with a dynamic group of `10638852096` bytes;
* ext4 as the only output filesystem, because an EROFS package black-screened.

Those values are recorded as **declared provenance**, not as A52s hardware support.

## The three real blockers

1. **schedtune cgroups.** The donor One UI 8.5 userspace expects the `schedtune` controller. The A52s stock `5.4.254` kernel does not provide it, so `SetupCgroups` failed and init rebooted with `bootstrap-apexd-failed`. The referenced port fixes this by making `schedtune` optional, redirecting `JoinCgroup` to `cpu`, and replacing `STunePreferIdle` with `UClampLatencySensitive` where available. `REQUIRED_CHECKS` keeps `SCHEDTUNE_CGROUPS_COMPAT`.
2. **4 GiB lpmake overflow.** The bundled Android 11 `libsparse` stores `backed_block.len` as `unsigned int`, so coalescing blocks of a `system` image larger than 4 GiB overflows and `sparse_file_write` returns `EINVAL (-22)`. The fix widens that length to 64-bit; `REQUIRED_CHECKS` keeps `LPM_64BIT_BACKED_BLOCK_LEN`. `BUILD_SUPER_IMG` in `ZineROM/engine/ZineROM.sh` now refuses a 4 GiB+ input unless `ZINEROM_LPM_64BIT_BACKED_BLOCK_LEN=true` is set, so an unpatched `lpmake` fails before a broken `super.img` is published.
3. **Filesystem.** ext4 only. `OUTPUT_FILESYSTEM=ext4` and `EXT4_OUTPUT` remain required checks.

## What is deliberately not claimed

A successful build, a packaged ZIP or a logged `Switching root to '/system'` is **not** a boot. `BOOT_VERIFIED=false` until a real device report is added to `ZineROM/configs/boot-evidence.conf`. The target keeps its own kernel, boot chain, bootloader and modem; donor `boot`, `vendor`, `odm`, modem and bootloader images stay forbidden.

Remaining unverified work before any boot claim: VINTF manifest and compatibility-matrix comparison, SELinux policy merge, per-HAL validation (camera, audio, radio, sensors), and a real A52s revision test with recovery logs. One UI 8.0 and 9.0 still have no device port profile and stay refused.
