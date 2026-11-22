# ZineROM patches

Shared patch payloads and modules, grouped by what they act on:

| Folder | Contents |
| --- | --- |
| `common/` | patches that apply to every Samsung base |
| `mtk/` | MediaTek payloads (`bt-apex/`) and MTK-only modules |
| `qualcomm/` | Qualcomm/Snapdragon-only modules |
| `framework/` | `services.jar`, `framework-res` and other framework payloads |
| `oneui/` | One UI cross-version compatibility modules |
| `performance/` | scheduling, DVFS and SIOP tuning modules |
| `stability/` | SELinux, security and fail-safety modules |
| `mods/` | prebuilt app payloads (SDHMS, camera files, Smart Manager, ...) |

Device-specific patches belong in `target/<Short>/patches/`, not here.

## Writing a module

`run.sh` executes modules in a fixed order:

```text
common -> mtk | qualcomm | exynos -> framework -> oneui
       -> performance -> stability -> target/<Short>/patches
```

A module is a shell file that defines `zinerom_patch()` and optionally
`zinerom_patch_applicable()`:

```sh
zinerom_patch_applicable() {
    # optional gate; returning non-zero skips the module
    [ "${ZINEROM_ANDROID_VERSION}" -ge 14 ]
}

zinerom_patch() {
    local firm="$1"          # extracted firmware directory
    # ... modify "$firm" ...
}
```

Modules run in their own subshell, so a module cannot leak variables or shell
options into the next one. Environment provided to every module:

| Variable | Meaning |
| --- | --- |
| `ZINEROM_FIRM_DIR` | extracted firmware directory |
| `ZINEROM_TARGET_DIR` | `target/<Short>` (empty when no target is selected) |
| `ZINEROM_TARGET_NAME` | short target name |
| `ZINEROM_CHIPSET` | chipset value from the target config |
| `ZINEROM_ANDROID_VERSION` | Android version of the base |
| `ZINEROM_ONEUI_VERSION` | One UI version of the base |

Each module writes a log to `WORK/patch-logs/`; a failing module stops the build
with its path and the last 20 log lines.

Run it directly:

```sh
ZINEROM_PATCH_LOG_DIR="$PWD/WORK/patch-logs" \
  bash ZineROM/patches/run.sh FW/SM-A528B target/A52s
```


## QuantumROM upstream audit — 2026-11-22

Reviewed upstream `SN-Abdullah-Al-Noman/QuantumROM` at commit
`228ef2d4d06a691c3f8f77db029ac58ee2f50ad5` (main).

### Imported into this engine

- Android 17 `ScreenRecordingCallbackController.dispatchCallbacks()`
  handling was added to `PATCH_FLAG_SECURE`. It is selected only for Android 17;
  Android 15/16 retain their existing three-method patch set.
- Regression coverage is in `tests/test_android17_flag_secure.sh` and is
  included in both the engine test workflow and the build self-checks.

### Already implemented; do not duplicate

- Android 17 Bluetooth library signature/replacement patterns are already in
  `PATCH_BT_LIB`.
- Android 17 Secure Folder method handling is already in `PATCH_SECURE_FOLDER`.
- Android 17 Photo Editor AI handling is already in
  `ADD_SAMSUNG_FLAGSHIP_APPS`. OCR and Important Apps payloads remain gated
  off for Android 17 because the upstream workflow does not establish verified
  Android 17 payload compatibility for them.
- Private Share, HEX patching, OMC decoding, and flagship-app integration
  already have ZineROM implementations.
- The MediaTek SDK 37.0 Bluetooth APEX payload is already maintained under
  `mtk/bt-apex/37.0` with an upstream blob check and local SHA-256 manifest.

### Imported behind explicit opt-in controls

- `PATCH_APK_SHARED_USER_ID_VERIFICATION` is now available as
  `PATCH_SHARED_USER_ID_BYPASS`. It is restricted to Android 15/17, defaults
  to off, and requires explicit `ACKNOWLEDGE_SECURITY_RISKS=true` because it
  forces `canJoinSharedUserId()` to succeed and weakens package-signature
  compatibility enforcement.
- `PATCH_PRIVATE_SHARE`, `PATCH_KNOX_GUARD`, and the existing
  `DISABLE_SIGNATURE_VERIFICATION` function are exposed as separate
  opt-in workflow choices. Their risk descriptions are shown on the Run
  workflow screen.
- `PATCH_SECURE_FOLDER` is enabled by default at the user's request.
  QuantumROM's implementation has explicit Android 15/16/17 branches and
  patches `DarManagerService.isDeviceRootKeyInstalled()` plus
  `isKnoxKeyInstallable()` to return false. For Android 17 / One UI 9 it
  targets `smali/com/android/server/knox/dar/DarManagerService.smali`.
  This is a Knox DAR compatibility workaround, not proof that every Secure
  Folder dependency works on every One UI 9 device. It overrides Knox
  root-key availability checks and may affect other Knox-dependent features.
  A regression test checks the Android 16/17 method paths; real-device setup
  and runtime validation are still required.
- `PATCH_FLAG_SECURE` remains off by default. Its screenshot/privacy
  implications are stated beside the workflow choice.
- `PATCH_SELINUX` and `DISABLE_SECURITY` are no longer run unconditionally.
  They are separately selectable; the latter changes FRP and FBE/FDE
  configuration and is marked high risk.
- Bluetooth library patching remains independently selectable and guarded by
  Android-version byte signatures.

### Not copied as a blind upstream transplant

- OCR and Important Apps ZIP payloads are only verified by the inspected
  upstream implementation for Android 14–16. They remain version-gated; no
  Android 17 support is claimed.
- QuantumROM's SSRM policy patch depends on target-specific DVFS/SIOP policy
  filenames. It was not copied wholesale because those source-side target
  values are not validated as a complete mapping for ZineROM target profiles.
- QuantumROM's firmware/download helpers and device payload layout are not
  copied over ZineROM's own cache, source validation, target registry, and
  compatibility preflight pipeline.

### Optional patch risk controls

The build workflow exposes optional patch inputs directly on the **Run workflow**
screen. China Smart Manager and Samsung flagship apps share one version-gated
feature-pack switch so the workflow stays within GitHub's 25-input limit. All security- or integrity-weakening options default to `false` and
are checked by `ZineROM/engine/security-patch-policy.sh` before firmware work
starts. Enabling any of them also requires
`ACKNOWLEDGE_SECURITY_RISKS=true`.

| Workflow input | Effect | Risk |
| --- | --- | --- |
| `PATCH_FLAG_SECURE` | Removes screenshot / screen-record restrictions | Privacy protection is reduced |
| `PATCH_SECURE_FOLDER` | Bypasses selected Knox Secure Folder key checks | Secure Folder trust and protection may be impaired |
| `PATCH_PRIVATE_SHARE` | Forces Private Share integrity verification to return true | Integrity result can be misleading |
| `PATCH_SHARED_USER_ID_BYPASS` | Imports QuantumROM's Android 15/17 shared-user signing bypass | Weakens package-signature compatibility enforcement |
| `LOWER_APK_SIGNATURE_SCHEME` | Lowers the minimum APK signature scheme requirement | Permits weaker legacy signing schemes |
| `PATCH_KNOX_GUARD` | Disables Knox Guard service behavior | Removes an anti-theft / device-protection layer |
| `PATCH_SELINUX_COMPAT` | Removes selected incompatible SELinux policy entries | May weaken or alter SELinux enforcement |
| `DISABLE_SECURITY_FEATURES` | Disables FRP markers and FBE/FDE configuration; removes TLC ICC components | High risk to device/data protection; requires careful clean-install planning |

Bluetooth library patching remains separately selectable and version-guarded.
The safe default preserves FRP, encryption configuration, Knox checks,
signature enforcement, screenshot protections, and SELinux policy.

Do not enable a risk option just to make a build pass. First inspect the
compatibility failure and confirm that the specific patch is required for the
selected Android base and device.

### Workflow policy

Keep ZineROM's existing ordered pipeline: target resolution and policy checks,
firmware cache/download, extraction, compatibility preflight, target config,
patch modules, feature integrations, framework patches, image build, selected
package validation, checksums, artifact upload, and fatal-error reporting.
QuantumROM's shorter workflow is a reference for feature coverage, not a
replacement for ZineROM's device/output guards and debug reporting.
