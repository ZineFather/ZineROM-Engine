# Experimental camera UI flags

The `EXPERIMENTAL_FEATURES` choice in `workflow_dispatch` exposes camera UI as **No** or **Yes**. It can also run the independent Now Brief evidence check. The default is **No**.

With **Yes**, the engine modifies only the selected target's `camera-feature.xml` in the build workspace. It adds the resolution maps for 8K at 30/24 fps, 4K at 120/60/30 fps, and FHD at 120/60 fps. It also enables the UI flags for Pro Video 8K, global video HDR, Auto HDR, wide-lens Pro Video at 120/60 fps, and flash in the wide lens. The XML is validated before an atomic replacement, and an original copy is kept outside the system image. The Camera app's data is not cleared.

The option only exposes software choices. It does not add camera sensor, ISP, HAL, firmware, encoder, kernel, or vendor support. Unsupported modes can fail to record or crash the Camera app. No real-device camera behavior has been validated. Selecting **No** leaves the XML byte-for-byte unchanged.

The reusable patcher accepts either one `camera-feature.xml` or a target directory. Regression coverage currently applies it to all 55 camera XML profiles in the repository. That is not the same as having a complete flashable build pipeline for every device: the full ROM workflow currently has output profiles only for A52s, A15, A16, and A24. Other targets need their own verified firmware, kernel/vendor, partition, and installer paths before a full ROM can be claimed.

Feature names were implemented independently from the public feature inventory in [Camera-Enchantment-Samsung](https://github.com/GueRapii/Camera-Enchantment-Samsung). Its README requires explicit permission to copy/reuse its code, so the module script was not copied. Its original runtime behavior clears Camera app data; ZineROM does not do that during image construction.
