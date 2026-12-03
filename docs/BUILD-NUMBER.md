# Build number and firmware identity

ZineROM Engine distinguishes two things that the old implementation conflated:

- **Firmware identity** — what Samsung built and signed. This is provenance and
  must never be rewritten.
- **ROM version** — what ZineROM adds. It is stored independently and may be
  displayed.

`SHOW_CUSTOM_BUILD_NUMBER` controls only the *display* string.

## Workflow input

`.github/workflows/zinerom-build.yml` exposes a required boolean:

```
SHOW_CUSTOM_BUILD_NUMBER:
  description: "true appends the ROM branding to the original firmware display ID; false preserves ro.build.display.id exactly. Firmware provenance properties are never changed either way."
  required: true
  type: boolean
  default: true
```

It replaces the old manual `USE_UI_8_TETHERING_APEX` input. The tethering APEX
is now derived from the generation (`8.0|8.5 → true`), which keeps the workflow
within GitHub's hard cap of 25 `workflow_dispatch` inputs.

## Behaviour

| Mode | `ro.build.display.id` |
| --- | --- |
| `true` | `<original> \| <ROM_NAME> V<ROM_VERSION> \| <device label>` |
| `false` | `<original>` (byte-for-byte) |
| unset (function API) | `<original>` (the function defaults to preserve) |

Example (`true`):

```
S711BXXU6CXH7 | ZineROM V4.0 | S23FE
```

The device label comes from `TARGET_BUILD_LABEL` in `target/<name>/config`
(`A52s`, `A15`, `A16`, `A24`). If it is absent the model code is used without
the `SM-` prefix.

Both `build/run.sh` (local runner) and the workflow default to `true`. Calling
`SET_ROM_BUILD_ID` with the variable unset preserves the original, so a library
caller is never surprised.

## Provenance is read-only

`SET_ROM_BUILD_ID` captures and re-verifies these properties before and after
the write; a change is a hard error:

- `ro.build.id`
- `ro.build.version.incremental`
- `ro.build.fingerprint`
- `ro.build.version.security_patch`
- `ro.build.PDA`
- `ro.build.version.oneui`

It also never writes an original PDA/CSC/PHONE value.

## Independent ROM version

Every existing `build.prop` (system, product, system_ext) receives:

```
ro.zinerom.version=<ROM_VERSION>
ro.zinerom.firmware.display.id=<original display id>
```

`ro.zinerom.version` is the ROM version independently of the firmware string.
`ro.zinerom.firmware.display.id` records what the firmware actually shipped,
even when branding is enabled. The function exports `CUSTOM_BUILD_ID`,
`ORIGINAL_FIRMWARE_DISPLAY_ID`, `ON_DEVICE_BUILD_ID` and `ZINEROM_ROM_VERSION`,
and writes `CUSTOM_BUILD_ID` / `ORIGINAL_FIRMWARE_DISPLAY_ID` /
`ZINEROM_ROM_VERSION` to `$GITHUB_ENV` when present.

The build log prints all three so a run is auditable:

```
Original firmware display ID: S711BXXU6CXH7
Applied on-device build ID: S711BXXU6CXH7 | ZineROM V4.0 | S23FE
ROM version stored independently: ro.zinerom.version=4.0
```

## Safety details

- The value is written with `awk` and environment variables, so `|`, `&` and
  other sed/awk metacharacters are literal. CRLF build.prop files stay CRLF.
- A value containing a line break is refused.
- A firmware with no `ro.build.display.id` is refused; the engine never invents
  a firmware identifier.
- Re-running branding strips a previous ` | <ROM_NAME> V...` suffix, so the
  suffix is never stacked.
- `SHOW_CUSTOM_BUILD_NUMBER` accepts `true/false/1/0/yes/no/on/off`; anything
  else is rejected before the firmware is touched.

## Tests

`tests/test_build_number_branding.sh` covers:

- `true` appends to system **and** product, with the exact expected string.
- `false` preserves system and product exactly.
- unset defaults to preserving.
- an invalid value is rejected without modifying the tree.
- provenance properties are unchanged in both modes.
- `ro.zinerom.version` and `ro.zinerom.firmware.display.id` are written.
- branding is idempotent.
- a missing original ID is refused, not invented.
- `BUILD_PROP` round-trips `a | b & c`.
- a product `build.prop` without a display ID is not given one.
