# A52s Rio kernel source review

The likely Rio source is [`utkustnr/android_kernel_samsung_sm7325_old`](https://github.com/utkustnr/android_kernel_samsung_sm7325_old), branch `rio`, which declares GPL-2.0. The branch contains an A52s-related `a52sxq.config`. A downstream SM7325 project, [Nova-Kernel](https://github.com/m52xq/Nova-Kernel), describes itself as based on Rio and lists A52s among its intended Snapdragon 778G devices.

This evidence identifies a kernel source/configuration lineage. It does **not** prove that the Rio tree by itself builds a flashable A52s One UI kernel, matches the S23 One UI 6.1 donor, includes a matching vendor partition, or boots with this ROM. The repository contains kernel source and configuration; it is not a verified vendor image. The target profile therefore remains:

```text
A52S_KERNEL_PROFILE=UNVERIFIED
A52S_VENDOR_PROFILE=UNVERIFIED
```

The user's existing private [`ZineFather/ZineKernel`](https://github.com/ZineFather/ZineKernel) repository is populated, GPL-2.0, non-fork, and currently uses branch `ksu`. It contains separate kernel/vendor trees, so it must not be overwritten or silently relabeled as the Rio-derived A52s kernel.

A new fork would need a distinct repository name, retain GPL notices and upstream attribution, and be built and tested against the exact A52s One UI base before any kernel/vendor payload is added to a flashable installer. Until then, the ROM installer must not replace the A52s boot/vendor components with this unverified source.
