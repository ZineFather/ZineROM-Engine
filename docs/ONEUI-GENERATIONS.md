# One UI generation map

ZineROM Engine must know which Samsung One UI generation a firmware tree is,
because the number in `ro.build.version.oneui` is **not** the same as the
marketing label. One UI 6.1 is `60100`; One UI 6.1.1 is `60110`. They are
different framework generations built on the same Android 14 base.

Historically every engine script hardcoded its own `case` table:

```sh
case "$generation" in
  6.1) EXPECTED_UI=60100; EXPECTED_ANDROID=14; EXPECTED_SDK=34 ;;
  ...
esac
```

That duplication caused two real bugs:

1. **One UI 6.1.1 could not be selected.** There was no `6.1.1` arm, so a
   60110 firmware was rejected as an unknown generation.
2. **Correct One UI 6.1 builds warned.** `firmware-metadata.sh` compared the
   label `6.1` against the code `60100` and printed a false mismatch warning on
   every correct build.

## Single source of truth

`ZineROM/configs/oneui-generations.conf` is now the only table. Format:

```
generation|oneui_code|android_release|android_sdk
```

Shipped rows:

| One UI | `ro.build.version.oneui` | Android | SDK |
| --- | --- | --- | --- |
| 6.1 | 60100 | 14 | 34 |
| 6.1.1 | 60110 | 14 | 34 |
| 7.0 | 70000 | 15 | 35 |
| 8.0 | 80000 | 16 | 36 |
| 8.5 | 80500 | 16 | 36 |
| 9.0 | 90000 | 17 | 37 |

`ZineROM/engine/oneui-generation.sh` is the reader:

```sh
bash ZineROM/engine/oneui-generation.sh validate      # fail closed on bad rows
bash ZineROM/engine/oneui-generation.sh list          # 6.1, 6.1.1, 7.0, ...
bash ZineROM/engine/oneui-generation.sh known 6.1.1   # exit 0 / 1
bash ZineROM/engine/oneui-generation.sh code 6.1.1    # 60110
bash ZineROM/engine/oneui-generation.sh android 6.1.1 # 14
bash ZineROM/engine/oneui-generation.sh sdk 6.1.1     # 34
bash ZineROM/engine/oneui-generation.sh generation 60110 # 6.1.1
bash ZineROM/engine/oneui-generation.sh regex         # ^(6[.]1|6[.]1[.]1|...)$
```

`validate` rejects a row with the wrong field count, a duplicate code, or a
duplicate generation, so a malformed map fails before it can silently drop a
generation.

## Consumers

These scripts no longer carry a generation `case` table; they ask the reader:

- `validate_compatibility.sh` — preflight generation + Android + SDK checks
- `validate-build-profile.sh` — build-profile guard and evidence table
- `firmware-metadata.sh` — request-vs-firmware comparison (by code)
- `generation-profile.sh` — per-generation component matrix
- `resolve-donor.sh`, `resolve-csc.sh`, `resolve-samloader-version.sh`,
  `record-samloader-pin.sh` — resolver validation
- `a52s-dual-firmware-preflight.sh` — donor evidence collection

## Adding a generation

1. Add one row to `oneui-generations.conf`.
2. If a target claims support, add its component rows to
   `generation-profiles.conf` and its status to `compatibility.conf`.
3. Record boot evidence in `boot-evidence.conf` before calling it `supported`.

Adding a row is **not** a compatibility claim. A target/generation pair still
needs its own declared components and, for `supported`, a real device boot
report.

## One UI 6.1.1 on the A52s

The A52s shipped One UI 6.1 (`60100`). One UI 6.1.1 (`60110`) is a different
framework generation on the same Android 14 base, so the A52s retains its own
Android 14 vendor, kernel and HAL.

- `compatibility.conf` marks `A52s|6.1.1|experimental`.
- The build requires `ALLOW_EXPERIMENTAL_PORT=true`.
- No 6.1.1 donor is documented, so `Automatic` donor selection fails closed. An
  explicit donor (`resolve-donor.sh A52s 6.1.1 SM-S911B`) is accepted and
  labelled an undocumented custom donor.
- No 6.1.1 boot test exists. The build must not be called bootable.

## Tests

`tests/test_oneui_generation_map.sh` pins the table, the reader, the preflight
acceptance of 6.1 and 6.1.1, the actionable mismatch messages in both
directions, and fail-closed behaviour for unknown or unpinned generations.
`tests/test_firmware_metadata.sh` covers the false-warning regression.
