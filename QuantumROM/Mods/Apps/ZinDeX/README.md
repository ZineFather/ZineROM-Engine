# ZinDeX optional system app

This directory contains the APK supplied by the repository owner for optional inclusion in a ROM build. Package identity: `moe.n4tsu.dextop`, display name `ZinDeX`, version `3.2.2` (version code 37), min SDK 30, target SDK 36. It is signed (APK Signature Scheme v2); SHA-256 is recorded in `SHA256SUMS`.

The workflow option `ADD_ZINDEX_APP` defaults to false. If enabled, the APK is placed under `/system/priv-app/ZinDeX/` and a narrowly scoped privileged-permission allowlist grants `android.permission.WRITE_SECURE_SETTINGS`, which the APK declares. This permission allows changing secure system settings; enable the option only if you trust the supplied APK. No app is installed or permission granted when the option is disabled.
