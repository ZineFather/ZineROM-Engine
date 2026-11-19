![ZineROM logo](ZineROM/media/logo/ZineROM.png)

# ZineROM Engine

> A flexible Samsung One UI ROM engine for custom firmware bases, system modifications, performance, and experimentation.

Firmware can be acquired in either of two ways from the build workflow. Select **Samloader** and enter the base firmware's three-character CSC/region code to let Samloader check and download firmware. Or select **SamFW Direct Link** and paste the direct HTTPS file URL produced by SamFW's download button; do not paste the SamFW model or firmware information page URL.

---

## 📱 One UI Support

Supported One UI Versions:
* **One UI 4**
* **One UI 5**
* **One UI 6**
* **One UI 7**
* **One UI 8**
* **One UI 8.5**
* **One UI 9.0**

> 💡 **Note:** **KryptonROM** is *not* locked to one specific base per One UI version. We work with different Samsung bases depending on the device target and the goal of each build.

---

## 🧩 Example Bases

We utilize and port multiple compatible Samsung device bases, including:

* **Galaxy A34**
* **Galaxy A73**
* **Galaxy S21 FE**
* **Galaxy S21**
* **Galaxy S23 FE**
* **Galaxy S23**
* **Galaxy S23 Ultra**
* **Galaxy S26 Ultra**
* **Stock Samsung Base Firmware**
* *And other cross-compatible bases...*

---

## 🛠️ What We Do

- 🔄 **Adapt** different One UI generations seamlessly across devices.
- 🧩 **Combine & Modify** system structures from different device bases.
- ⚙️ **Build & Patch** custom system binaries and framework libraries (`services.jar`, `ssrm.jar`, etc.).
- 🚀 **Boost Performance** and maximize overall system responsiveness.
- 🔋 **Optimize Power** consumption and refine battery profiles.
- 🔬 **Experiment** with cross-generation system components and features.
- 🧪 **Test** various framework and base image combinations for peak stability.

### A52s recovery package and optional apps

The GitHub Actions form has separate `ADD_ZINEROM_INFO_APP` and `ADD_ZINDEX_APP` checkboxes. ZineROM Info defaults on to preserve prior builds; ZinDeX defaults off. Enabling ZinDeX installs the supplied signed APK as an optional privileged app and allowlists only its declared `WRITE_SECURE_SETTINGS` permission. Select `BUILD_A52S_RECOVERY_INSTALLER` to produce a separate raw-image TWRP ZIP when `A52s5G` is selected. The installer checks model and partition sizes and writes only system/product; it still requires real-device validation before describing a ROM as boot-tested.

---

## 💡 Experimental Concepts

**KryptonROM** continuously tests and implements concepts such as:

```text
• One UI 5 System  ➔  Newer Firmware Binary Integration
• S21 FE Base       ➔  Ported & Adapted to Target Devices
• A73 Base          ➔  Custom Optimized One UI Build
• Custom Libraries  ➔  Enhanced System Performance & Stability
