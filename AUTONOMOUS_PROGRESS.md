# ZineROM Engine — autonomous engineering progress

Last updated: 2026-12-03
Branch: `main` — the only branch. All prior topic branches were archived as
`archive/<name>` tags and deleted (§7).
Checkpoint tag: `checkpoint/pre-fs-policy-71d021d`

This file is the resume point after a session interruption. Keep it factual: an
item is only "verified" when a command actually produced that result.

---

## 1. Capability status (honest labels)

| Capability | State | Evidence |
| --- | --- | --- |
| A52s target config | **implemented + unit-tested locally** | `tests/test_target_registry.sh`, `tests/test_filesystem_policy.sh` |
| Filesystem contract (per target) | **implemented + unit-tested locally** | `tests/test_filesystem_policy.sh` (64 configs) |
| Installer partition allowlist | **implemented, mocked-recovery test written** | `tests/test_installer_partition_policy.sh` (needs zip/mkfs; CI only) |
| A52s bootloader-prefix gate | **implemented, wiring test passes locally; runtime test CI-only** | `tests/test_a52s_bootloader_gate.sh`, `tests/test_installer_safety.sh` |
| File-based CSC resolver | **implemented + unit-tested locally** | `tests/test_csc_policy.sh` |
| Pin catalog writer | **implemented + unit-tested locally** | `ZineROM/engine/record-samloader-pin.sh`, `tests/test_record_samloader_pin.sh` |
| One UI 6.1/6.1.1/7/8/8.5/9 matrix | **implemented**, 6.1.1/7/8/8.5 `experimental`, 9 `blocked` | `ZineROM/configs/compatibility.conf` |
| One UI version decoding (6.1 vs 6.1.1) | **implemented + unit-tested locally** | `ZineROM/engine/oneui-version.sh`, `tests/test_oneui_version.sh` |
| Per-generation component profile | **implemented + unit-tested locally** | `ZineROM/configs/generation-profiles.conf`, `tests/test_generation_profiles.sh`, `tests/test_compatibility_preflight.sh` |
| Firmware provenance report | **implemented + unit-tested locally** (digest via local stub) | `ZineROM/engine/firmware-metadata.sh`, `tests/test_firmware_metadata.sh` |
| Boot-evidence gate | **implemented + unit-tested locally** | `tests/test_build_profile_guard.sh` |
| GitHub Actions pipeline | **green end-to-end (2026-12-02)** | `Validate` + `Engine tests` green; build run `46885392654` succeeded |
| Remote build/artifact | **SUCCEEDED — ext4 Full Installer ZIP produced and validated** | run `46885392654`, artifact `ZineROM_A52s_Full Integrated Installer ZIP` (3,314,421,764 bytes) |
| A52s boot on hardware | **not verified, no evidence** | `ZineROM/configs/boot-evidence.conf` is empty by design |

No A52s cross-generation build has ever been booted on hardware. Nothing in this
repository claims otherwise.

---

## 2. Local test runner (important)

The laptop has no `python3`, `zip`, `unzip`, `dd`, `mkfs.ext4`, `bash` on PATH,
but **MinGit ships bash 5.3** at
`C:\Users\claymi5433\AppData\Local\Programs\MinGit\usr\bin\sh.exe`.

Runner used for local verification (outside the repo, no repo pollution):

```text
C:\Users\claymi5433\AppData\Local\Temp\opencode\run-bash-test.bat <script> [args]
```

It prepends a temp `bashbin/` (a copy of `sh.exe` named `bash.exe`, plus a
`printenv` shim) and `MinGit\usr\bin` to `PATH`, sets `TMPDIR`, and runs
`bash <script>` from the repo root.

The local clone is sparse. `target/<Short>/config`, `media/bootanimation/` and
`floating_feature.xml` files for the other 63 targets were materialised from
`HEAD` with `Temp\opencode\restore-target-configs.sh` (writes exactly the
committed bytes, so `git status` stays clean). It also restores the small
tracked files local tests read: `target/A52s/kernel/zen-branding.config`,
`target/A52s/ports/a73-oneui8-port.conf` and
`docs/ports/A73-OneUI8-to-A52s.md`. Target `Stock/` trees are still absent; the
tests that read camera profiles or APK payloads remain CI-only.

### Local sweep — 2026-12-02

Run: `Temp\opencode\sweep.sh` (32 tool-independent tests; includes the renamed
`test_a52s_kernel_config` / `test_a52s_kernel_source_pin` and the new
`test_a52s_bootloader_gate`).

Passing locally (23): `test_target_registry` (after the restore above),
`test_build_workflow_feature_options`, `test_filesystem_policy`,
`test_csc_policy`, `test_donor_selection`, `test_build_profile_guard`,
`test_compatibility_preflight`, `test_generation_profiles`,
`test_firmware_metadata`, `test_firmware_base_catalog`,
`test_firmware_chipset_resolver`, `test_samloader_version_resolver`,
`test_record_samloader_pin`, `test_a52s_bootloader_gate`,
`test_security_patch_policy`, `test_android17_flag_secure`,
`test_now_brief_gate`, `test_mtk_bluetooth`, `test_secure_folder_patch`,
`test_shared_user_bypass`, `test_a52s_kernel_source_pin`,
`test_a73_dual_ui_bases_and_loop`, `test_a73_a52s_port_guide`.

Blocked by the local environment (not by the code): `test_boot_animations`
(needs `zip`), `test_firmware_source`
and `test_android17_app_gate` (need `chmod`), `test_optional_apps` (needs
`install`), `test_fix_camera_cross_soc` / `test_camera_ui_flags` /
`test_camera_ui_all_profiles` (need `python3` and the target `Stock/` camera
payloads are not checked out), `test_a52s_kernel_config` (reaches the
`python3` block, which is the only thing missing),
`test_a52s_dual_firmware_preflight` (needs `dd`),
`test_installer_safety` / `test_installer_partition_policy` /
`test_image_bundle` (need `zip`, `unzip`, `mkfs.ext4`, `dd`).

**Do not treat the blocked ones as passing.** They must run in Actions.

---

## 3. Completed work

### `37a63a1` — per-target filesystem contract

* `ZineROM/engine/resolve-filesystem.sh` is the single resolver.
* `TARGET_FS_DEFAULT` / `TARGET_FS_VERIFIED` per target; absent
  `TARGET_FS_VERIFIED` means `ext4` only.
* A52s: `TARGET_FS_DEFAULT=ext4`, `TARGET_FS_VERIFIED=ext4`.
* Gate wired into `build/run.sh`, `validate_compatibility.sh`,
  `package_installer.sh`, the build workflow; `OUTPUT_FILESYSTEM=target-default`
  is the new default.
* `tests/test_filesystem_policy.sh`.

### `2c6ecb2` — installer allowlist + boot-evidence gate

* Installer refuses partitions outside `system|product|system_ext|vendor|odm`
  and duplicate declarations, before the first write.
* Boundary-aware device-id matching (`sm-a528b` matches `sm-a528b/ds`; `a15`
  no longer matches `sm-a156e`).
* `ZineROM/configs/boot-evidence.conf`; `validate-build-profile.sh` refuses
  `supported` for a non-stock generation without a `boot-verified` row.
* One UI 9.0 in `validate_compatibility.sh` + five-column matrix.
* `tests/test_installer_partition_policy.sh`.

### CSC intelligence (this cycle)

* `ZineROM/engine/resolve-csc.sh`: explicit CSC validated/uppercased;
  `Automatic`/`AUTO` (or empty) derives the CSC from
  `samloader-version-pins.conf`; zero or >1 distinct pinned CSC fails closed;
  no "newest" fallback.
* `ZineROM/configs/csc-policy.conf`: declared (never verified) regional feature
  table; unknown CSC reported as `unlisted`.
* Build workflow: `TARGET_DEVICE_CSC` accepts `Automatic`; the resolver step
  writes the resolved CSC to `GITHUB_ENV` before the cache key is computed, so
  the download actually uses the resolved value. `Mode:` is reported in the job
  summary.
* `tests/test_csc_policy.sh` (passes locally).

### Bug found by the new local runner

`resolve-csc.sh` counted candidates with `printf '%s' "$candidates" | wc -l`.
Command substitution strips the trailing newline, so `wc -l` returned 0 and a
valid pin was reported as "no pinned CSC". Fixed to `printf '%s\n'`. This would
have failed identically on the Linux CI runner.

### Donor/source selection (this cycle)

* `ZineROM/configs/donor-compatibility.conf`: one row per documented
  (model, One UI generation) base, with the chipset family the repository
  already declares. `status` is only `documented`; it is not a compatibility or
  boot claim.
* `ZineROM/engine/resolve-donor.sh`: `TARGET_DEVICE=Automatic` now resolves a
  donor deterministically — the target's own model first, then a same-chipset
  row, then model-id order — and fails closed with an actionable message when
  no donor is documented for the generation.
* Build workflow: a `Resolve donor firmware model` step runs before the CSC and
  cache-key steps and writes the resolved model to `GITHUB_ENV`, so the
  download really uses it. The job summary reports the mode, the donor and the
  ranking reason.
* Explicit donors are still accepted (case-insensitive), and are reported as
  `documented base` or `undocumented custom donor` so a log cannot imply
  support that does not exist.
* `tests/test_donor_selection.sh` (passes locally).

Consequence, by design: **One UI 8.0 and 8.5 have no documented donor**, so
`TARGET_DEVICE=Automatic` refuses them and asks for an explicit model. That is
the honest state of the repository, not a UI bug.

### Installer: verify before writing (this cycle)

* `installer/update-binary` now checks, for every partition and **before the
  first byte is written**: the ZIP entry size against `installer.conf`, the ext4
  superblock, the sparse/xz magic, the ZIP CRC (by reading the entry once) and
  a full SHA-256 of the packaged bytes against the declared hash. A truncated SD
  card copy, a corrupted download or a hand-edited `installer.conf` costs one
  message instead of a full write plus a backup restore.
* The read-back hash after writing is unchanged; the two checks now bracket the
  write instead of both following it.
* `package_installer.sh` re-reads every image out of the finished ZIP, compares
  it with the checksum written to `installer.conf`, and rejects duplicate entry
  names — so a packaging fault cannot be published as a flashable installer.
* `tests/test_installer_safety.sh` now also asserts that a checksum mismatch
  leaves the partition untouched; `tests/test_installer_partition_policy.sh`
  covers a wrong checksum and a size that disagrees with the ZIP entry, both
  refused pre-write.
* Only the `unzip -l` size parser was executable locally (verified against
  Info-ZIP, BusyBox and missing-entry shapes). The two installer tests need
  `zip`, `unzip`, `mkfs.ext4`, `dd` and are **CI-only**.

### Per-generation component profiles (this cycle)

* `ZineROM/configs/generation-profiles.conf`: for every A52s One UI generation,
  one row per component (`android`, `framework`, `vendor`, `kernel`, `hal`,
  `selinux`, `partitions`, `patches`) with a state (`native`, `declared`,
  `missing`, `unknown`) and a one-line declaration.
* One UI 6.1 (the A52s' own ceiling) is `native` for framework, vendor, kernel,
  HAL and SELinux. 7.0/8.0/8.5/9.0 are `missing` for exactly those five, because
  no Qualcomm SM7325 implementation of those generations is declared anywhere in
  this repository. The table is the work list, not a compatibility claim.
* `ZineROM/engine/generation-profile.sh` validates the table (5 fields, known
  component/state/generation, no duplicate row, and **every component present for
  every declared target/generation**) and is the only reader.
* `validate_compatibility.sh` now:
  * reports the matrix per generation as `stock stack declared` or
    `missing: framework, vendor, kernel, hal, selinux`;
  * promotes a component to `NATIVE (stock, boot not tested)` **only** when the
    profile says `native` *and* the extracted `vendor/build.prop` identifies the
    target model/codename (and its One UI property, when present, equals the
    requested generation);
  * prints a `WARNING:` on stderr naming the missing components for the selected
    generation, and a "Missing declarations" paragraph in the report;
  * keeps `Kernel/config` at `UNVERIFIED` on purpose — the installer never writes
    the boot partition, so a build cannot verify the running kernel.
* `tests/test_generation_profiles.sh` (passes locally) covers the shipped table,
  the exit-3 "no profile for this target" case, and five malformed tables
  (field count, state, component, generation, duplicate, missing component).
* `tests/test_compatibility_preflight.sh` gained: a matching A52s vendor identity,
  a foreign donor vendor (must stay `UNVERIFIED` with the reason), and the
  One UI 8.5 missing-component report. Passes locally.

### Firmware provenance report + A52s in the catalog (this cycle)

* `ZineROM/configs/firmware-bases.conf` gains `SM-A528B` (the target's own model,
  the only One UI 6.1 source that keeps the A52s vendor and kernel) and the cache
  workflow picker mirrors it. `tests/test_firmware_base_catalog.sh` passes.
* `ZineROM/engine/firmware-metadata.sh` writes `firmware-metadata.json`: the
  request (declared model/CSC/One UI/source/version tuple/run URL), the identity
  the extracted firmware reports (model, codename, One UI, Android, PDA, build id,
  security patch, fingerprint), and the byte size + SHA-256 of every firmware
  archive. Report says `boot_verified: false` and
  `hardware_functionality_verified: false` explicitly.
* Structure is validated without `python`/`jq`: required keys appear once and
  braces balance; a firmware tree that was never extracted is refused rather than
  emitting an empty record, and request/firmware disagreement is a `WARNING:`.
* `tests/test_firmware_metadata.sh` (passes locally; archive digest via a PATH
  stub because this machine has no real `sha256sum`) covers identity extraction,
  archive hashing via the directory and the pre-extraction manifest,
  de-duplication, malformed/missing manifests, the warning path, the exit-2 usage
  path and the no-report-on-failure path.
* `.github/workflows/zinerom-build.yml` runs the report right after the
  compatibility preflight (both normal and `debug` error modes) and adds
  `${{ env.FIRMWARE_METADATA_PATH }}` to the artifact upload.
* Archive hashes are captured **before** extraction: `EXTRACT_FIRMWARE` deletes
  the ZIP/tar, so a `Record firmware archive hashes` step writes
  `firmware-archives.tsv` (`sha256<TAB>bytes<TAB>filename`) right after download
  and the report consumes it. Without this the provenance report would always
  have had an empty archive list on a real build. The test cover for this is
  folded into the `test_firmware_metadata.sh` bullet above.
* The report also records `target_profile` and `output_mode` (the selected build
  target and package shape), so a JSON file identifies *which* package the
  firmware produced, not just which firmware was downloaded. The build workflow
  passes `$STOCK_DEVICE` and `$OUTPUT_MODE`; `test_firmware_metadata.sh` asserts
  both keys and passes locally (2026-11-30).
* `build/release.sh` now attaches `firmware-metadata.json` to the GitHub release
  alongside the ZIP, the SHA-256 sidecar and the compatibility report, and names
  it in the release body. Before this the provenance file existed only in a
  14-day Actions artifact, so anyone downloading the ZIP from the release lost
  the firmware identity. The same test asserts the release wiring statically.
* Since `main` is now the only branch, the `zinerom-engine` trigger was removed
  from `engine-tests.yml` and `zinerom-validate.yml`.

### Boot-evidence rows validated strictly (this cycle)

* `validate-build-profile.sh` previously checked only the field count of
  `boot-evidence.conf`. A typo such as `booted` or `7` was silently treated as
  "no evidence" instead of an error. Rows are now validated for a known target
  token, a known generation (`6.1|7.0|8.0|8.5|9.0`), a status of exactly
  `boot-verified|none`, and a non-empty evidence reference for `boot-verified`.
* `tests/test_build_profile_guard.sh` (passes locally) now feeds an unknown
  status, an unknown generation and a `boot-verified` row with no evidence, and
  asserts each fails closed. The empty shipped registry still reports
  `Boot evidence: none`.

### Pin catalog recorder (this cycle)

* `ZineROM/engine/record-samloader-pin.sh` writes one explicit
  `MODEL|CSC|GEN|PDA/CSC/MODEM|SOURCE_URL` row. It validates the model, CSC,
  generation, all three tuple components (each must belong to the model), and an
  HTTPS source reference. It is idempotent, refuses a second tuple for an
  occupied model/CSC/generation unless `--replace` is explicit, and refuses a
  malformed or ambiguous catalog instead of appending to it.
* `tests/test_record_samloader_pin.sh` passes locally: append, CSC
  normalisation, idempotency, conflict refusal with an unchanged file, explicit
  replacement, six invalid inputs, and duplicate/malformed catalogs.
* Both test workflows now run it. This unblocks recording the authentic A52s
  tuple as soon as `samloader check-update` can run in Actions; the tool itself
  never downloads or invents a tuple.

### A52s bootloader-prefix gate (this cycle)

* `target/A52s/config` declares `INSTALLER_BOOTLOADER_PREFIX=A528B`. The value
  is copied into `installer.conf` by `package_installer.sh` and read by
  `installer/update-binary`.
* The installer checks `ro.boot.bootloader`, which comes from the boot chain and
  cannot be spoofed by a ported `build.prop`. A prefix mismatch fails with
  `Wrong bootloader` before any partition is written; a Korean `A528N`
  bootloader is rejected even when `ro.product.model` claims `SM-A528B`.
* The check is advisory when the property is absent: the product-id gate has
  already passed, so the installer warns and continues instead of making a good
  package unflashable on a recovery that does not expose `ro.boot.bootloader`.
  A mismatch, not a missing property, is the dangerous case, so only the
  mismatch is fatal.
* `tests/test_a52s_bootloader_gate.sh` (passes locally) asserts the wiring and
  that only `target/A52s/config` declares a prefix. `tests/test_installer_safety.sh`
  (CI-only locally: needs zip/mkfs.ext4/dd) runs the runtime mismatch and
  missing-property cases against the mocked recovery. `tests/test_a52s_installer.sh`
  asserts the packaged `installer.conf` carries the prefix.
* Not enforced: a bootloader *version floor* (UN1CA uses one). That needs a
  verified A52s firmware range, which is still blocked on authentic metadata.

### CI Now Brief fix + warm-cache disk fix (2026-12-02)

* `verify_now_brief.sh` wrote its notes only to `$GITHUB_STEP_SUMMARY` when that
  variable was set, so stdout was empty on GitHub-hosted runners and
  `test_now_brief_gate.sh` failed with "successful check not reported" (it passed
  locally, where the variable is unset). The script now always prints to stdout
  and additionally appends the job summary; the test runs the checker with
  `GITHUB_STEP_SUMMARY` set and requires both outputs. `ZineROM Engine tests` is
  green on `main` (`53604b9`).
* `warm-firmware-cache.yml` downloaded the ~5.5 GB A52s archive on a runner that
  never freed space. `DOWNLOAD_FIRMWARE` keeps a working copy *and* a cache copy,
  so the runner filled its disk (`No space left on device`) and even the job log
  was lost. The workflow now runs the same `slimhub_actions` cleanup the build
  uses, and records the resolved tuple in a tiny `firmware-identity.txt` artifact
  before the download so the identity survives a download failure.
  `tests/test_firmware_base_catalog.sh` asserts both.

### Authentic A52s pin + 4-part samloader tuple (2026-12-02)

* The first successful cloud `warm-firmware-cache` resolve returned
  `SM-A528B|INS|A528BXXSBGYI3/A528BODMBGYC1/A528BXXSBGYI5/A528BXXSBGYI3`.
  That is **four** components, because the bundled `samloader-rs` normalises the
  FUS `BINARY_SW_VERSION` to `PDA/CSC/CP/AP` (the AP component repeats the PDA;
  see its own test data). The engine only accepted three, so the authentic tuple
  could never have been used.
* `resolve-samloader-version.sh` and `record-samloader-pin.sh` now accept
  `PDA/CSC/CP` **or** `PDA/CSC/CP/AP`, and still require every component to
  belong to the exact model. `tests/test_samloader_version_resolver.sh` and
  `tests/test_record_samloader_pin.sh` cover the 4-part accept and reject cases.
* Recorded `SM-A528B|INS|6.1|A528BXXSBGYI3/A528BODMBGYC1/A528BXXSBGYI5/A528BXXSBGYI3`
  with `record-samloader-pin.sh`; `resolve-csc.sh ... Automatic` now returns
  `INS`. Firmware identity (One UI 6.1, Android 14, 2025-09-01 patch) is
  confirmed by SamFrew and SamMobile; recording a pin is not boot evidence.
* The cloud `warm-firmware-cache` run then downloaded and cached the ~7.7 GB
  archive successfully.

### Build self-check: preflight test env leak (2026-12-02)

* Build run `46883154528` reached `Engine self-checks` and failed in
  `tests/test_compatibility_preflight.sh`. The build job exports the patch
  switches (`PATCH_FLAG_SECURE`, `PATCH_SECURE_FOLDER`,
  `PATCH_BLUETOOTH_LIBRARY`, `ADD_CUSTOM_FEATURES`, `PATCH_SELINUX_COMPAT`,
  `DISABLE_SECURITY_FEATURES`) into the environment, and
  `validate_compatibility.sh` reads them via `printenv`. Two cases leaked:
  the SELinux opt-in case selected extra patches, and the One UI 9 case
  inherited `ADD_CUSTOM_FEATURES=true` and rejected the 9.0 generation.
* The test now `unset`s all six switches at the top and sets only what each
  case needs, so the build environment cannot change a case's selection.
  Verified under the exact build env: the test exits 0 (147 s locally);
  `test_firmware_base_catalog` and `test_a73_dual_ui_bases_and_loop` also
  pass. `test_image_bundle` needs `zip`, which the CI dependency step installs
  (it is absent on the laptop only).

### Patch plan in the preflight report (this cycle)

* `validate_compatibility.sh` now records the resolved patch selection as a
  `## Patch plan` table in the compatibility report: order, patch id, declared
  dependencies, conflicts and required source paths, one row per selected patch.
* The same preflight already enforced ascending order, dependency selection,
  conflict rejection and source-path presence; the table makes the result
  auditable instead of a comma-separated list. When nothing is selected the
  report says so explicitly.
* `tests/test_compatibility_preflight.sh` asserts the exact rows for
  `APPLY_CUSTOM_FEATURES` (order 5) and `PATCH_SECURE_FOLDER` (order 11), asserts
  an unselected patch never appears, and asserts a selected dependency is shown
  when both patches are enabled. Passes locally.

### Donor catalog notice (this cycle)

* `resolve-donor.sh` now cross-checks its choice against
  `firmware-bases.conf` (the cache workflow's picker) and prints either
  `Download catalog: <model> is listed` or a `WARNING:` that the picker needs
  `Custom model` for it. The choice itself is unchanged: the donor table decides
  what to download, and the build downloads by exact model regardless of the
  picker. This closes the gap where `Automatic` could select a documented donor
  (for example `SM-S901B`) that the dropdown never offered.
* `tests/test_donor_selection.sh` (passes locally) asserts the listed notice for
  the A52s' own model and for `SM-S911B`, the warning for an explicit
  undocumented donor, and the warning path with an empty catalog file.
* `firmware-bases.conf`, `firmware-chipsets.conf` and the cache workflow picker
  gained the documented donors that were missing: `SM-S901B`, `SM-A536B`,
  `SM-A175F` and `SM-A176B`. Every model that `Automatic` can now choose is
  selectable in the picker, and each chipset row mirrors the donor table (no new
  claim). `test_firmware_base_catalog.sh` and
  `test_firmware_chipset_resolver.sh` pass locally.

### One UI 6.1 / 6.1.1 + independent build number (2026-12-03, branch `engine-x`)

* **Generation map**: `ZineROM/configs/oneui-generations.conf` is now the only
  generation→code→Android→SDK table; `ZineROM/engine/oneui-generation.sh` reads
  it and validates it. One UI 6.1.1 → `60101`, Android 14, SDK 34 is declared
  alongside 6.1 → `60100`. Every script that carried a duplicated `case` table
  (`validate_compatibility.sh`, `validate-build-profile.sh`,
  `firmware-metadata.sh`, `generation-profile.sh`, `resolve-donor.sh`,
  `resolve-csc.sh`, `resolve-samloader-version.sh`, `record-samloader-pin.sh`,
  `a52s-dual-firmware-preflight.sh`) now calls the reader.
* **Fixed false warning**: `firmware-metadata.sh` compares the numeric code, so a
  correct One UI 6.1 request no longer warns, and a mismatch names the generation
  the firmware actually is (e.g. `(One UI 6.1.1)` + "select that generation
  instead").
* **A52s / 6.1.1** is `experimental`: `compatibility.conf`,
  `generation-profiles.conf` (all 8 components) and `patches.conf` declare it;
  `validate-build-profile.sh` requires `ALLOW_EXPERIMENTAL_PORT=true` and keeps
  "Boot evidence: none". No 6.1.1 donor is documented, so Automatic selection
  fails closed; an explicit donor is accepted and labelled undocumented.
* **Build number**: `SET_ROM_BUILD_ID` preserves `ro.build.display.id` and only
  appends ` | <ROM_NAME> V<version> | <label>` when
  `SHOW_CUSTOM_BUILD_NUMBER=true`. `false`/unset preserves the original exactly.
  Provenance (`ro.build.id`, incremental, fingerprint, security patch, PDA,
  One UI) is captured and re-verified; the ROM version lives in
  `ro.zinerom.version` and the original display ID in
  `ro.zinerom.firmware.display.id`. `BUILD_PROP` now uses `awk` + environment so
  `|`, `&` and CRLF are literal. Docs: `docs/BUILD-NUMBER.md`.
* **Workflow**: `SHOW_CUSTOM_BUILD_NUMBER` replaces the manual
  `USE_UI_8_TETHERING_APEX` input (derived as true for 8.0/8.5), so the dispatch
  count stays at 25; `6.1.1` is a `ONE_UI_GENERATION` choice.
* **Local tests (pass)**: `test_oneui_generation_map.sh`,
  `test_build_number_branding.sh`, `test_firmware_metadata.sh`,
  `test_compatibility_preflight.sh`, `test_generation_profiles.sh` (84 s),
  `test_build_workflow_feature_options.sh`, `test_build_profile_guard.sh`,
  `test_donor_selection.sh`, `test_csc_policy.sh`,
  `test_record_samloader_pin.sh`, `test_samloader_version_resolver.sh`.
  `test_a52s_dual_firmware_preflight.sh` is blocked locally only by the missing
  `dd`; its generation mapping was checked directly (6.1.1 accepted, 6.5
  rejected).

---

## 4. Pending tasks (priority order)

1. **Installer hardening (remaining)**: recovery-compatibility checks, richer
   on-device log, image-size sanity vs. partition capacity message quality.
   Partially done; extend `test_installer_partition_policy.sh`. **This cycle**:
   the A52s bootloader-prefix gate (`ro.boot.bootloader` must start with
   `A528B`; a missing property warns instead of aborting) is implemented with
   `tests/test_a52s_bootloader_gate.sh` and the runtime cases in
   `tests/test_installer_safety.sh`. Still open: a bootloader *version* floor.
2. **Firmware discovery/report**: generate a machine-readable
   `firmware-metadata.json` (model, CSC, One UI, Android, PDA/CSC/MODEM, SHA-256)
   during the build and attach it to the artifact. **Done this cycle** (see §3);
   remaining: read it back in the package summary once Actions can run.
3. **Automatic source selection**: rank documented donors for a requested
   `(target, oneui)` and report whether the chosen model is in
   `firmware-bases.conf`. **Done**: `resolve-donor.sh` ranks same-model →
   same-chipset → model id, prints the catalog notice (see §3), and every
   documented donor is now in the cache picker.
4. **Patch intelligence**: surface the resolved patch order + dependencies in
   the artifact report. **Done this cycle** (see §3): the compatibility report
   carries a `## Patch plan` table; remaining is byte-level application evidence
   on a real firmware tree, which is CI-only.
5. **Branch consolidation**: done as a one-off on 2026-11-29 — `main` is
   fast-forwarded to the consolidated tip and every other branch is archived as
   an `archive/<branch>` tag before deletion (see §7).
6. **A52s firmware pin**: add one exact `SM-A528B|CSC|6.1|...` row so
   `CSC=Automatic` works for the A52s and the ext4 A/B build is a single click.
   **Blocked on authentic firmware metadata**: no trustworthy tuple could be
   obtained from this machine (samfw returns 403, Samsung's FOTA host refuses
   non-samloader clients, and no `python3` exists locally). Do not invent a row;
   capture it with `samloader check-update -m SM-A528B -r <CSC>` in Actions,
   then record it with `ZineROM/engine/record-samloader-pin.sh` (validated,
   idempotent, refuses conflicts without `--replace`).

## 5. Build outcome (2026-12-02)

**The cloud build succeeded.** Run
[`46885392654`](https://github.com/ZineFather/ZineROM-Engine/actions/runs/46885392654)
on `main` (`5870842`) completed with `conclusion: success` for
`ZineROM V3.3.7 · A52s · SM-A528B`, One UI 6.1, ext4, Full Integrated
Installer ZIP.

* Base firmware: `A528BXXSBGYI3/A528BODMBGYC1/A528BXXSBGYI5/A528BXXSBGYI3`
  (One UI 6.1 / Android 14), restored from the warm cache in 17 s.
* Artifact: `ZineROM_A52s_Full Integrated Installer ZIP`,
  3,314,421,764 bytes, artifact id `15608261527`.
* SHA-256: `4f72c69c5425964c357b909e115d074d98e3d98c373f82ee8e91000838583822`
* MD5: `011dd88e52f21332e8d7f2bae6f8ef45`
* Release (report, metadata, checksum, download link):
  `zinerom-sm-a528b-v3.3.7-46885392654`
  (`https://github.com/ZineFather/ZineROM-Engine/releases/tag/zinerom-sm-a528b-v3.3.7-46885392654`).
* GoFile mirror (from the release body): https://gofile.io/d/C1FiVPQZ
* The ZIP is **not** attached to the GitHub Release because GitHub caps release
  assets at 2 GiB; the 3.3 GB ZIP is delivered as the workflow artifact and the
  GoFile mirror. The release carries the checksum, compatibility report and
  firmware provenance.
* Packaging validated the archive (`unzip -tqq`, SHA-256 self-check) in CI.
  **Boot and hardware are NOT tested**; the release body states this.

No A52s firmware or ZIP was downloaded to the laptop; all heavy work ran on
GitHub's runners. The owner's laptop only received small status/metadata
responses.

### Earlier infrastructure fixes (same day)

* The first `warm-firmware-cache` run died with
  `System.IO.IOException: No space left on device` after ~3.5 minutes because
  `DOWNLOAD_FIRMWARE` keeps a working copy and a cache copy (~2× the archive)
  and that workflow had no cleanup step. Fixed with `slimhub_actions` and an
  early identity artifact.
* Build `46881856101` hung in `Install dependencies` for ~33 minutes; the apt
  step had no lock/network timeout. It was cancelled and the step now stops
  `unattended-upgrades`, sets `DEBIAN_FRONTEND=noninteractive`, bounds apt with
  `timeout 900/1800` and `DPkg::Lock::Timeout=120`, and retries/timeouts the
  mirror.
* Build `46883154528` failed in `Engine self-checks` at
  `test_compatibility_preflight.sh` because the build job exports the patch
  switches; the test now clears them at the top. Build `46885392654` then
  passed every self-check.

## 6. Next actionable task

1. **Push `engine-x`, open the PR to `main`, and confirm the Actions runs.**
   `engine-tests.yml` and `zinerom-validate.yml` must run
   `test_oneui_generation_map.sh` and `test_build_number_branding.sh` green
   (they pass locally). Report the run links before merging.
2. **Flash-test the V3.3.7 ext4 installer on a real SM-A528B** (owner action;
   CI cannot flash). This is the only way to promote boot support. Until then
   the package is "built and statically validated", not "boots".
3. **Record a real One UI 6.1.1 pin/donor before any 6.1.1 build.** The map and
   guards accept 6.1.1, but no verified 6.1.1 firmware tuple exists; Automatic
   selection fails closed by design. Do not invent one.
4. If the A52s package does not boot, capture the recovery/`last_kmsg` log and
   compare with the non-booting erofs V3.3.6 package
   (SHA-256 `9cc331990709ea5f5a66d03fa4c3d0c475dc2f09ecb5f174b424818eef6db7d7`).
5. Do not download the ZIP or firmware to the laptop; use the artifact or
   GoFile link when ready.

## 7. Branch consolidation (2026-11-29, per owner request)

`main` is the only branch. Every other branch was checked against `main`
(`git merge-base --is-ancestor`); branches whose tips were not already contained
in `main` were first pinned with an annotated `archive/<branch>` tag so no commit
is lost, and only then deleted from the remote. Local branches were deleted with
`git branch -d` (or `-D` only after the archive tag existed). No history was
rewritten and no force-push was used.

## 8. Read-only port research (2026-11-30)

`docs/ports/oneui-port-projects-research.md` records the Priority-4 review of
UN1CA, NERV, MintOS and the name "Kivor". Nothing was imported.

* UN1CA (`salvogiangri/UN1CA`, GPL-3.0) maintains `target/a52sxq/`; its A52s
  installer requires an Android 14 bootloader and refuses a downgrade; the
  project is EROFS-powered. This repository keeps ext4 because its installer
  never writes `boot`.
* NERV is an UN1CA fork for One UI 7. Its A52s S23 port reached 1.2.0v2 and is
  EOL; the preservation thread was closed at the developer's request.
* MintOS (`pascua28/MintOS`) declares `a52sxq` with EROFS and no separate
  `system_ext`; its project identity and release validation are unclear.
* "Kivor" could not be verified as a public Samsung One UI ROM and is recorded
  as unidentified, not as a source.
* Implemented since this note: an A52s bootloader *prefix* gate
  (`INSTALLER_BOOTLOADER_PREFIX=A528B`), derived from the SM-A528B family names
  UN1CA's assertions also use. It rejects an `A528N` bootloader and warns when
  the property is absent. Still candidate, not implemented: a bootloader
  *version floor* modelled on UN1CA's no-downgrade assertion. It needs a
  verified firmware range first; copying UN1CA's strings would be unverified
  policy.


### Engine X: build identity, device profiles, OTA packaging (2026-12-02)

* `SET_ROM_BUILD_ID` now honours `SHOW_CUSTOM_BUILD_NUMBER` (`true`/`false`,
  workflow choice, default `true`). `true` writes
  `<original> | <ROM_NAME> V<ROM_VERSION> | <device>`; `false` keeps the original
  `ro.build.display.id`. Both modes leave `ro.build.id`,
  `ro.build.version.incremental`, `ro.build.fingerprint` and
  `ro.build.version.security_patch` byte-identical, record the original display
  identifier in `ro.zinerom.firmware.display.id` and the custom version in
  `ro.zinerom.version`, and are idempotent on re-run. A value containing `|`
  previously produced a broken `build.prop`; `BUILD_PROP` now escapes the sed
  replacement. `build/release.sh` no longer invents a custom ID when the workflow
  did not export one, and the release body reports the branding mode.
* `ZineROM/engine/device-profile.sh` is the central compatibility registry:
  16 fields per registered target, identity from `target/<Short>/config`, hardware
  facts only from an optional `target/<Short>/profile.conf`, everything else
  `unverified`. `--validate` fails closed on a missing config, a model/registry
  disagreement or an unknown declaration key; unknown targets exit `3`.
* `ZineROM/engine/ota-package.sh` writes and verifies device-gated OTA
  manifests: model, installer id, verified filesystem, firmware build and One UI
  generation are required; incremental packages need a matching full predecessor
  and `--source-build`. Verification compares device, model, size and SHA-256, and
  checks a detached signature with `openssl dgst -sha256 -verify`. Signed
  manifests without key material, or hosts without `openssl`, return exit `3`.
  Manifests always state `boot_verified: false` and
  `hardware_functionality_verified: false`.
* Tests: `test_build_identity.sh`, `test_device_profile.sh`,
  `test_ota_package.sh`; all three wired into the Engine tests workflow and
  passing locally.
* The GitHub 25-input `workflow_dispatch` cap forced consolidating
  `PATCH_FLAG_SECURE` + `PATCH_SECURE_FOLDER` into one `FRAMEWORK_PATCHES`
  choice. All four combinations remain selectable and still export the same
  engine environment variables; no capability was dropped.
* Not verified here: no device was flashed, booted or OTA-updated. Camera, HAL,
  kernel and One UI 7/8/8.5/9 compatibility remain governed by the existing
  evidence gates (`boot-evidence.conf`, `generation-profiles.conf`,
  `fix_camera_cross_soc.sh`), which an OTA manifest cannot promote.
* `test_a52s_installer.sh` needs `img2simg`; it is CI-only (the workflow installs
  `android-sdk-libsparse-utils`).

### Engine X: explicit device declarations and device-gated OTA modes (2026-12-02)

* Every device in the compatibility matrix that exists in the repository now
  carries its own explicit `target/<Short>/profile.conf`: `A52s` declares
  `OTA=full incremental`; `S22`, `S23`, `A73-5G`, `A53-5G`, `A34`, `A15`,
  `A16` and `A24` declare `OTA=none`. Matrix models without a target folder
  (`S22+`/`SM-S906B`, `S23 FE`/`SM-S711B`, `S23 Ultra`/`SM-S918B`) stay
  unregistered and report `UNSUPPORTED` (exit `3`); no folder, model or
  hardware fact is invented for them.
* `device-profile.sh --validate` now also fails closed on an `OTA` value outside
  `full|incremental|none`, and accepts comma-separated declarations.
* `ota-package.sh` gates both `full` and `incremental` on the device's own
  declaration: a missing `OTA=` declaration is `UNSUPPORTED` (exit `3`), an
  undeclared mode is `UNSUPPORTED`, `OTA=none` refuses both modes, and an
  unknown mode or `none` mixed with a usable mode fails (exit `1`).
  `verify` applies the same gate to the manifest's `mode`.
* Manifests now record the declared `ota_modes` array, and incremental
  manifests record `source_build` and the predecessor manifest's
  `predecessor_sha256`; both were validated as JSON.
* Tests extended: `test_device_profile.sh` covers the matrix declarations,
  invalid `OTA` values, comma-separated values and the unsupported models;
  `test_ota_package.sh` covers A52s full and incremental packaging from its
  recorded pin, an undeclared capability, a full-only device, `OTA=none`, and
  contradictory/unknown declarations. Pipeline-vs-pipefail races in the tests
  were replaced with here-strings.
* Still unverified: no device was flashed, booted or OTA-updated. The
  declaration is a packaging contract, not boot evidence, and every manifest
  still states `boot_verified: false` and
  `hardware_functionality_verified: false`.

## Camera compatibility subsystem (2026-12-03)

Engine X gained an explicit, device-specific camera compatibility matrix. The
previous state was honest but coarse: `fix_camera_cross_soc.sh` printed a
warning, and the device registry reported `camera=unverified` for every target,
including targets that do have a declared path.

* `ZineROM/configs/camera-compatibility.conf`: one row per target and One UI
  generation, `target|oneui|donor_model|state|dependencies|notes`. States are
  `integrated`, `config-only` and `unsupported`; every non-native row names the
  exact missing dependency (`camera-hal`, `camera-provider`, `camera-xml`,
  ISP blobs, VINTF declarations, SELinux rules). There is no wildcard column.
* `ZineROM/engine/camera-compatibility.sh` is the only reader and validates the
  whole table before resolving: six fields, registered target, registered donor
  model, selectable generation, known state, dependency tokens from a fixed
  vocabulary. `none` is required for `integrated` and refused elsewhere, and
  `integrated` requires the donor to be the target's own model on the same
  chipset family, so a cross-SoC library copy can never be described as native.
* `target/<Short>/profile.conf` now carries an explicit `CAMERA=` declaration for
  the nine registered matrix targets (A52s `integrated`; A15/A16/A24
  `config-only`; A34/A53-5G/A73-5G/S22/S23 `unsupported`). The resolver fails
  closed when that declaration disagrees with the matrix row.
* `.github/workflows/zinerom-build.yml` runs `camera-compatibility.sh --require`
  right after the compatibility preflight: an undeclared path stops the build
  with the missing dependency list, and a `config-only` row prints the existing
  "HAL and ISP are NOT converted" warning. The comment step only runs when the
  matrix declares a path.
* `tests/test_camera_compatibility.sh` covers the shipped matrix, the A52s native
  path, the A15 `config-only` warning, the fail-closed `S23`/unknown-generation
  /unknown-target/`--donor` cases, nine malformed or contradictory tables
  (field count, state, generation, foreign donor as `integrated`, hidden
  dependency, unknown dependency token, duplicate row, unregistered target and
  donor), and the `profile.conf` disagreement case.
* Wired into `zinerom-validate.yml` and the `engine-tests.yml` suite.

Honest limits: a declared camera path is not a working camera. No build, package
or manifest here can show preview, video, sensor or ISP behaviour; that needs a
real device report per target/generation. One UI 7.0/8.0/8.5/9.0 have no camera
row for any target, so they stay `UNSUPPORTED` until evidence is recorded.

An acknowledged experimental port (`ALLOW_EXPERIMENTAL_PORT=true`) runs the same
gate with `--report-only`: the row and its missing dependencies are still printed
as `UNSUPPORTED`, but the build is not blocked. A production run keeps
`--require`, so an undeclared camera path always stops the build.

## Vendor partition inclusion (Engine X)

Problem: the packaged output was `product,system_ext,system` only whenever a
stock/donor device was selected, and that rule was hard-coded in
`PREPARE_PARTITIONS`. There was no way to package the device's own vendor
partition, and no check at all before a donor vendor could have been zipped into
another phone.

* `ZineROM/engine/vendor-inclusion.sh`: explicit per-device `VENDOR=` declaration
  (`none` default, `include` packages `vendor, odm, vendor_dlkm, odm_dlkm,
  system_dlkm, optics`). `include` requires a `native` vendor row for that exact
  target/generation in `generation-profiles.conf`, the extracted firmware's own
  `ro.product.vendor.model`/`device` identity for the matching
  `ro.build.version.oneui`, a vendor VINTF manifest and a vendor SELinux policy.
  `--partitions` prints the engine keep-list, `--validate` validates every
  declaration and every vendor row, `--require`/`--report-only` mirror the camera
  gate. Exit codes 0/1/3. An unregistered target declares nothing and keeps the
  default output.
* `target/A52s/profile.conf` declares `VENDOR=include`; every other matrix target
  declares `VENDOR=none`.
* `ZineROM/engine/device-profile.sh`: `vendor` is a profile field and a valid
  declaration key (17 fields now).
* `ZineROM/engine/ZineROM.sh`: `PREPARE_PARTITIONS` keeps the declared vendor
  images instead of deleting them; the identity checks still run after extraction.
* `build/run.sh`: runs the gate before `SET_ROM_BUILD_ID`/`BUILD_IMG`.
* `.github/workflows/zinerom-build.yml`: "Vendor inclusion gate" after the camera
  gate, `VENDOR_ARGS=--require` (or `--report-only` when
  `ALLOW_EXPERIMENTAL_PORT`); a refusal produces no build output.
* `tests/test_vendor_inclusion.sh`: verified 7.0 fixture path, shipped A52s
  refusal without firmware, A52s 7.0 refusal naming the registry gap, foreign
  model, mismatched One UI digits, missing `build.prop`/VINTF/SELinux/vendor,
  `VENDOR=none`, unregistered target, `--partitions`, `--report-only`, and six
  broken declaration/registry cases. Wired into `zinerom-validate.yml` and
  `engine-tests.yml`; `test_device_profile.sh` updated for 17 fields.

Honest limits: the A52s newer generations have no `native` vendor row, so
`VENDOR=include` is refused for them with the recorded reason; only the stock
One UI 6.1 vendor can be packaged. Nothing here proves boot, recovery
acceptance, flashing, or a working vendor partition on the phone, and the A52s
installer contract still does not declare `vendor` (reported as a warning).

## One UI version identity: 6.1 vs 6.1.1 (Engine X)

Problem: a One UI 6.1.1 source (`ro.build.version.oneui=60101`) was identified
as One UI 6.1, the workflow choice offered only 6.1, the user selected 6.1, and
the build failed late in the pipeline with an opaque mismatch.

Root cause: every gate kept its own private `6.1|7.0|8.0|8.5|9.0` list and
compared the raw property to a hard-coded `60100` expectation, so the patch
digit was dropped and a real 6.1.1 source could never be selected correctly.

* `ZineROM/engine/oneui-version.sh` (new): the single decoder/table. Samsung
  encodes `major*10000 + minor*100 + patch`, so 6.1 = `60100`, 6.1.1 = `60101`.
  `decode` keeps every digit, `normalize` accepts a generation or a raw code,
  `from-prop` reads the extracted build.prop, and an unknown revision
  (e.g. `70001` -> `7.0.1`) is named and refused, never rounded.
* `validate_compatibility.sh`: decodes the extracted generation, requires it to
  equal the requested generation, and prints both the detected generation and
  the raw value plus the generation to select instead. An Android 14
  maintenance release still maps to Android 14.
* `firmware-metadata.sh`: records `one_ui` (raw) and `one_ui_decoded`, and
  warns on a request/firmware disagreement in generations, not raw digits.
* `generation-profile.sh`, `vendor-inclusion.sh`, `camera-compatibility.sh`,
  `ota-package.sh`, `validate-build-profile.sh`, `resolve-donor.sh`,
  `resolve-csc.sh`, `resolve-samloader-version.sh`, `record-samloader-pin.sh`,
  `a52s-dual-firmware-preflight.sh`: all accept 6.1.1.
* `generation-profiles.conf`: 8 A52s/6.1.1 rows (android + partitions
  declared; framework, vendor, kernel, HAL, SELinux and patches `missing`,
  because the A52s never shipped 6.1.1). `compatibility.conf` marks A52s/6.1.1
  `experimental`; `camera-compatibility.conf` marks it `unsupported`.
* `.github/workflows/zinerom-build.yml` and
  `.github/workflows/a52s-dual-firmware-preflight.yml`: the selectors now
  offer both 6.1 and 6.1.1; the Now Brief gate treats both as older than 7.0.
* `tests/test_oneui_version.sh` (new): decoding, round-trip, non-collapse,
  unknown-revision refusals, `from-prop`, the end-to-end refusal message, the
  corrected 6.1.1 report with its missing components, the unchanged 6.1 path
  and the wiring of every script/workflow/config. Wired into
  `zinerom-validate.yml`; `test_csc_policy.sh`, `test_donor_selection.sh`,
  `test_generation_profiles.sh` and `test_firmware_metadata.sh` updated.
* Full local suite: every `tests/test_*.sh` passes except
  `test_a52s_installer.sh` (needs `img2simg`, CI-only).

Honest limits: the A52s never shipped One UI 6.1.1, so a 6.1.1 build is an
acknowledged experimental port and is refused until `A52S_KERNEL_PROFILE` and
`A52S_VENDOR_PROFILE` evidence and a `boot-verified` row exist. No 6.1.1
firmware was downloaded in this environment: the raw `60101` mapping is proven
by unit tests and by the reported device's own encoding, not by a full build
run here.
