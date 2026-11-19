# MediaTek Bluetooth APEX — Android SDK 37.0

This payload was imported from the original ZineROM/QuantumROM engine source at `zinerom48-tech/QuantumROM`, file `QuantumROM/MTK_SPECIAL/37.0/BT_APEX/system/apex/com.android.bt.apex`, upstream commit `c0d7f6a5577aa832770c1b91e632a8b4f4cc2028`.

The downloaded file was verified against the upstream Git blob SHA-1 `03fddbd0722ffb628c7b42402dbf6eef2a4f3ada` before inclusion. The local SHA-256 is recorded in `BT_APEX/SHA256SUMS`.

The companion code change comes from upstream commit `420c046980fe4bcb192c4eb612db68121296994c`, but the local implementation adds normalized chipset matching and fail-safe replacement so a missing payload cannot delete the donor's existing Bluetooth APEX files. This payload is selected only for MediaTek profiles and a matching SDK version.

Upstream repository license metadata reports GPL-3.0: https://github.com/zinerom48-tech/QuantumROM/blob/main/LICENSE
