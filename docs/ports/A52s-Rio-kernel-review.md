# A52s Rio kernel source review

The ZineROM Engine private repository now records Rio Kernel as a Git submodule at `third_party/rio-kernel`. It points to the public upstream [`utkustnr/android_kernel_samsung_sm7325_old`](https://github.com/utkustnr/android_kernel_samsung_sm7325_old), branch `rio`, pinned to commit `176ef0d6a6e865bc40e9ae656828c8e557b8d141`. The source repository declares GPL-2.0. No new public fork was created and no kernel source files were copied into the engine's Git history. To materialize the source after cloning the private engine, run `git submodule update --init --depth 1 third_party/rio-kernel`.

The pinned Rio tree contains `arch/arm64/configs/a52sxq.config`. Its `build_kernel.sh`, however, sets `PROJECT_NAME=a73xq` and selects `vendor/a73xq_eur_open_defconfig`; that script is not an A52s build recipe. The A52s config file proves that a target-specific configuration exists in the tree, but not that it builds or boots with the desired firmware.

No exact A52s One UI 6.1/S23 donor kernel build, matching vendor payload, image hashes, device boot test, or recovery-flash test has been verified. The source-only submodule does not alter the ROM build, choose a kernel, produce `boot.img`, or supply vendor files. `target/A52s/config` therefore intentionally retains:

```text
A52S_KERNEL_PROFILE=UNVERIFIED
A52S_VENDOR_PROFILE=UNVERIFIED
```

The current A52s installer continues to write only `system` and `product`; it does not touch `boot`, `vendor`, `dtbo`, `vbmeta`, or user data. Do not use the Rio source as a flashable A52s kernel until a reproducible A52s build against an exact target firmware is completed and validated on hardware.
