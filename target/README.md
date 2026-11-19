# ZineROM targets

Every supported device lives in its own folder:

```text
target/
└── A52s/
    ├── config                  # hardware profile consumed by the engine
    ├── floating_feature.xml    # Samsung feature overrides
    ├── Stock/                  # stock payload copied into the port
    ├── extra/                  # kernels, recoveries, installer metadata
    └── media/bootanimation/    # boot + shutdown animations (see below)
```

The short folder name is the public name of the target (`A52s`, `A15`,
`M34-5G`, `S20FE-5G`, ...). The exact model number and hardware identifiers
stay inside `config` (`TARGET_MODEL`, `TARGET_PROFILE`,
`STOCK_VNDK_VERSION`, `STOCK_DEVICE_CHIPSET`, ...) and in the registry
[`ZineROM/configs/targets.conf`](../ZineROM/configs/targets.conf).

## Adding a target

1. Create `target/<Short>/` with `config`, `floating_feature.xml` and `Stock/`.
2. Add the `TARGET_NAME`, `TARGET_PROFILE` and `TARGET_MODEL` keys to `config`.
3. Add `media/bootanimation/` (`.gitkeep` plus `README.md`).
4. Register the target in `ZineROM/configs/targets.conf`.
5. Add the profile id to the device picker in the build workflow.

## Boot and shutdown animations

Animations are supplied by the maintainer, per device, in
`target/<Short>/media/bootanimation/`:

* `bootanimation.zip`
* `shutdownanimation.zip`

The engine copies them to `/system/media/` when they exist. When they are
absent the build keeps the stock animation from the base firmware; nothing is
generated or downloaded as a placeholder.

## Hardware variants

Variants of the same marketing name get a clear suffix (`A15` vs `A15-5G`,
`S20FE` vs `S20FE-5G`, `A13` vs `A13-85`). The variant is decided by the exact
model inside `config`, never by the folder name alone.
