# One UI port projects: read-only research notes

**Date:** 2026-11-30
**Scope:** NERV, UN1CA, MintOS, and the name "Kivor".
**Rule:** this is a read-only review. No source file, binary, patch, APK, image, or
script from these projects is imported into ZineROM Engine. Nothing here is a
boot or hardware claim.

The purpose is to record what each project actually publishes about the Galaxy
A52s 5G (`SM-A528B`, `a52sxq`, SM7325), so the engine can copy *constraints and
questions* rather than assets.

## Summary

| Project | Relationship | A52s material seen | Filesystem declared | Status observed |
| --- | --- | --- | --- | --- |
| UN1CA | Upstream project (`salvogiangri/UN1CA`, GPL-3.0) | `target/a52sxq/`, A52s release 3.0.0 (One UI 8.0) | README: "EROFS powered"; A52s target config does not override it | Maintained; A52s One UI 8 thread active in 2026 |
| NERV | Fork of UN1CA aimed at One UI 7 | A52s One UI 7 (S23 port), final 1.2.0v2 | Inherits the UN1CA/EROFS build | End of life; A52s mirror thread closed at the developer's request |
| MintOS | NERV/UN1CA-derived tree (`pascua28/MintOS`, GPL-3.0) | `target/a52sxq/` on branch `sixteen` | `TARGET_OS_FILE_SYSTEM="erofs"` | Identity and release validation unclear; no A52s boot evidence found |
| Kivor | Not identified | None | None | No verifiable public Samsung One UI ROM found under this name |

## UN1CA

Sources: <https://github.com/salvogiangri/UN1CA>,
<https://github.com/salvogiangri/UN1CA/blob/sixteen/target/a52sxq/config.sh>,
<https://github.com/salvogiangri/UN1CA/releases/tag/3.0.0>,
<https://github.com/salvogiangri/UN1CA/blob/sixteen/target/a52sxq/installer/assertions.edify>.

* GPL-3.0, latest default branch at review time is `sixteen`.
* The A52s target config names `sm7325`, shipping API level 30, platform SDK 34,
  `TARGET_SUPER_PARTITION_SIZE=10643046400`, and
  `TARGET_QTI_DYNAMIC_PARTITIONS_SIZE=10638852096`. These match the A52s
  dynamic-partition geometry ZineROM uses as its ceiling.
* The README calls the project "EROFS powered". The A52s target config does not
  override the filesystem, so the upstream default applies.
* The A52s installer assertions require an Android 14 bootloader and refuse a
  downgrade. The observed strings are `A528BXXU5FWK4`, `A528BZTU5FWK6` and
  `A528NKSU2FWL2`, checked with `verify_no_downgrade`.
* Release 3.0.0 (One UI 8.0) was rebased on Galaxy S22 firmware
  `S901EXXSCGYK2`, added A52s "newer bootloader support", and published a
  separate A52s download with MD5/SHA1. Published checksums and download links
  are not validation of any particular device.

**What transfers:** the A52s partition geometry, the no-downgrade bootloader
idea, and the expectation that One UI 8 on this device is paired with an Android
14-or-newer bootloader.

**What does not transfer automatically:** EROFS. UN1CA is a full custom-ROM
project; its package/kernel/recovery assumptions are not the same as a stock
recovery installer that never writes `boot`. The A52s package in this repository
is ext4-only until a real boot report says otherwise.

## NERV

Sources: <https://github.com/utkustnr/ProjectNERV>,
<https://xdaforums.com/t/closed-shared-rom-eol-archive-project-nerv-1-2-0v2-one-ui-7-s23-port-galaxy-a52s-5g.4796327>,
<https://github.com/utkustnr/ProjectNERV-Lite>.

* The public repository describes itself as an automated build system for
  Samsung SM7325/8350 devices based on UN1CA. The default branch is `fifteen`
  (Android 15 / One UI 7 era); the last push seen was 2025-05-19.
* The A52s release is a One UI 7 Galaxy S23 port, final version 1.2.0v2. The XDA
  preservation thread is marked **EOL** and was closed at the original
  developer's request; the download link was removed by a moderator.
* NERV therefore provides a useful precedent that a One UI 7 S23 port for this
  exact device exists, but no maintained source or current validation to copy.

**What transfers:** the donor-generation risk is real but manageable only with
kernel/vendor evidence; the project's lifecycle also shows why an experimental
profile must not be promoted to `supported` on the strength of a release post.

## MintOS

Sources: <https://github.com/pascua28/MintOS>,
<https://github.com/pascua28/MintOS/blob/sixteen/target/a52sxq/config.sh>.

* GPL-3.0 repository with an A52s target on branch `sixteen`. Its target config
  sets `TARGET_OS_FILE_SYSTEM="erofs"`, `TARGET_HAS_SYSTEM_EXT=false`, and the
  same `10643046400` / `10638852096` super-partition sizes.
* The README text is NERV-derived (it describes UN1CA and NERV, and its badges
  point at a NERV repository). Treat the project identity and release process as
  unclear; it is not evidence of A52s stability.
* No A52s-specific installer assertions, boot logs, or functional test report
  were found in the reviewed paths.

**What transfers:** independent confirmation that the A52s uses a single
`system` image with no separate `system_ext`, which matches
`STOCK_HAS_SEPARATE_SYSTEM_EXT=FALSE` and `INSTALLER_PARTITIONS=system product`.
Its EROFS choice does not change this repository's ext4 policy.

## "Kivor"

No public Samsung One UI ROM project under this name could be verified. Searches
returned an unrelated company, audio hardware, and a Go package. It is recorded
as **unidentified**, not as a source. If this was meant to be another project
(for example a similarly named ROM), the name needs confirmation before any
research or comparison is recorded.

## Resulting constraints for ZineROM Engine

1. **Keep the A52s ext4 default.** Every reviewed A52s custom-ROM tree either
   declares EROFS or inherits an EROFS default. Those projects can pair the
   filesystem with their own kernel/recovery; the ZineROM installer writes only
   `system`/`product` and never `boot`. Copying EROFS without boot support would
   repeat the known non-booting package, so `TARGET_FS_VERIFIED=ext4` stays.
2. **Keep the two-partition layout.** UN1CA and MintOS both describe `a52sxq`
   without a separate `system_ext`; the current installer allowlist already
   matches that.
3. **Bootloader floor is a candidate, not yet enforced.** UN1CA's A52s installer
   refuses an Android 13-or-older bootloader. ZineROM currently checks the
   model, the active slot, image magic, checksums, and capacity, but not the
   bootloader bit. Any future check must be based on a verified A52s firmware
   range, not copied strings.
4. **A release post is not boot evidence.** None of the reviewed material
   contains an A52s boot report tied to a ZineROM package. `boot-evidence.conf`
   stays empty until a real report exists.

## Sources reviewed

* UN1CA repository, A52s target config, A52s installer assertions, release 3.0.0
  notes (URLs above).
* Project NERV repository and NERV-Lite repository (URLs above).
* XDA Project NERV 1.2.0v2 A52s thread (URL above).
* MintOS repository and A52s target config (URLs above).
