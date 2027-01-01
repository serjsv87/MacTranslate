# MacTranslate ⚡

<div align="center">

![macOS 15+](https://img.shields.io/badge/macOS-15%2B%20%7C%20Apple%20Silicon-blue?style=flat-square&logo=apple)
![Swift 6.0](https://img.shields.io/badge/Swift-6.0-orange?style=flat-square&logo=swift)
![License: MIT](https://img.shields.io/badge/License-MIT-green?style=flat-square)
![Privacy: 100% Offline](https://img.shields.io/badge/Privacy-100%25%20Offline-success?style=flat-square)
![Engine: Apple Neural Engine](https://img.shields.io/badge/Inference-Apple%20Neural%20Engine-purple?style=flat-square)
[![Give me coffee](https://img.shields.io/badge/☕%EF%B8%8F%20Give%20me%20coffee-TRC20-yellow?style=flat-square)](#️-give-me-coffee--support-the-project)

**Ultra-fast, native macOS offline-first translation utility running locally on Apple Silicon.**  
*Instant translation at your fingertips, just like DeepL — without character limits, telemetry, or mandatory subscriptions.*

[Screenshots](#-screenshots) • [Why MacTranslate?](#-why-mactranslate-speed-convenience--zero-limits) • [Features](#-unbeatable-speed--convenience) • [Lite vs Pro (soon)](#️-mactranslate-lite-vs-pro-soon) • [Shortcuts](#-keyboard-shortcuts) • [Installation](#-installation) • [Permissions](#-security--permissions) • [Give me coffee ☕️](#️-give-me-coffee--support-the-project)

</div>

---

## 📸 Screenshots

<div align="center">
  <img src="docs/screenshots/hud.png" alt="MacTranslate Floating HUD with Tone Switcher" width="680" />
  <p><em>Floating HUD near your cursor — instant translation, tone switching, voice playback, Screen OCR, and one-tap paste back into your active app.</em></p>
</div>

| Menu Bar Quick Actions | Language Pairs & App Profiles | Shortcuts & System Permissions |
| :---: | :---: | :---: |
| <img src="docs/screenshots/menubar.png" alt="Menu Bar Dropdown" width="240" /> | <img src="docs/screenshots/settings-rules.png" alt="Routing Rules & App Profiles" width="280" /> | <img src="docs/screenshots/settings-permissions.png" alt="Shortcuts & Permissions" width="280" /> |

---

## ⚡ Why MacTranslate? Speed, Convenience & Zero Limits

Most modern translation tools force you to trade away your privacy, pay monthly subscriptions, or struggle with restrictive free-tier character caps. **MacTranslate was built to eliminate these compromises entirely.**

| Metric / Feature | 🌐 DeepL / Google Cloud | ⚡ MacTranslate Lite |
| :--- | :---: | :---: |
| **Translation Speed** | 400ms – 1,200ms (Network ping + Cloud queue) | **< 80ms** (On-device Neural Engine when offline packs are installed) |
| **Character Limits** | 1,500 chars limit (DeepL Free) | **♾️ UNLIMITED offline** |
| **Daily / Monthly Quotas** | Strict API caps & rate limiting | **🚫 ZERO limits on-device** |
| **Offline Mode** | No (Fails on airplanes, trains, roaming) | **Offline-first** *(auto cloud fallback if a language pack isn't downloaded yet)* |
| **Clipboard Privacy** | Sent to remote 3rd-party servers | **🔒 On-device by default, zero telemetry** |
| **In-Place Replace (`Enter` / `⌘V`)** | Copy, Switch app, Select, Paste | **⚡ One-tap instant in-place replacement** |
| **Price** | Free with limits or $104+/year | **🆓 100% Free & Open Source (MIT)** |

---

## 🎯 Unbeatable Speed & Convenience

1. ⚡ **Instant Response (<80ms)**:
   Powered by Apple's on-device `Translation.framework` executing directly on the **Apple Neural Engine (ANE)**. Translation happens while you blink, using virtually zero CPU or battery.
2. 🙌 **Double-Tap Hotkey (`⌘C + C` or `⌥Space`)**:
   Select any word or passage anywhere in macOS, double-tap `⌘C`, and an elegant floating HUD appears instantly near your cursor.
3. ⚡ **One-Tap In-Place Replace (`⌘V` / Replace)**:
   Done reading the translation? Press `⌘V` (or click Replace) and MacTranslate automatically switches back to your active app (Telegram, Slack, Notes, Xcode, Mail, Word) and replaces the selected text with the translation.
4. 🔄 **Smart Bidirectional Language Routing**:
   No need to manually pick source and target languages:
   - 🇷🇺 Russian ➔ 🇬🇧 English
   - 🇬🇧 English ➔ 🇺🇦 Ukrainian
   - 🇺🇦 Ukrainian ➔ 🇬🇧 English
   - Custom user rules with fallback language support.
5. 🔊 **Native Voice Pronunciation**:
   Pronounce source or translated text with Apple's high-definition localized voice models via `AVSpeechSynthesizer`.
6. 🌐 **Bilingual Interface**:
   Seamlessly switch the app interface between **English** and **Ukrainian** in Settings.

---

## ⭐️ MacTranslate Lite vs Pro

MacTranslate is offered in two tiers: **Lite** (100% Free & Open-Source, zero setup) and **Pro** (Power Tools for Professionals, Developers & Language Learners).

| Feature | 🆓 MacTranslate Lite (Free) | ⭐️ MacTranslate Pro |
| :--- | :---: | :---: |
| **Unlimited Offline Translations (Apple Neural Engine)** | ✅ Included | ✅ Included |
| **Global Hotkeys (`⌘C + C`, `⌃C + C`, `⌥Space`)** | ✅ Included | ✅ Included |
| **Instant In-Place Paste (`Enter` / `⌘V`)** | ✅ Included | ✅ Included |
| **Safari Native Selection + Opt-in Hover Icon (`文`)** | ✅ Included | ✅ Included |
| **📖 Offline Apple Dictionary for Single Words** | ✅ Included | ✅ Included |
| **📸 Screen OCR (`⌥S`) & Silent OCR (`⌥⇧S`)** | ✅ Included (Apple Vision) | ✅ Included (Apple Vision) |
| **Smart Routing Rules & TTS Pronunciation** | ✅ Included | ✅ Included |
| **Bilingual UI (English & Ukrainian) + Homebrew Cask** | ✅ Included | ✅ Included |
| **🎭 Live AI Tone Switcher (Built-in + Optional Ollama/BYOK LLM)** | ❌ | ✅ **Zero-setup offline rules + optional LLM** |
| **🎯 Contextual App Profiles (Per-app target rules)** | ❌ | ✅ **Auto-adapts to active app** |
| **📚 Vocabulary History & Anki CSV Export (`⌘H`)** | ❌ | ✅ **1-Click CSV Spaced Repetition** |

---

## 🚀 Pro Features Overview

* **🎭 Live AI Tone Switcher (Zero-Setup + Optional LLM)**: Transform translations between **Original**, **Business**, **Casual**, **Grammar**, and **Simplify**. Works 100% offline out of the box with built-in rules (no setup required), and optionally connects to local **Ollama**, **OpenAI-compatible**, **Anthropic Claude**, or **Google Gemini** APIs with an editable System Context prompt and automatic fallback to built-in rules.
* **🎯 Contextual App Profiles**: Assign dedicated default target languages to individual apps (e.g., Xcode/Terminal ➔ English, Telegram ➔ Ukrainian) with smart fallback if text is already in that language.
* **📇 Vocabulary Bank & Anki CSV Export (`⌘H`)**: Save translated words to your personal study bank with one tap and export formatted `.csv` flashcards for **Anki**.

---

## ⌨️ Keyboard Shortcuts

| Shortcut | Description |
| :--- | :--- |
| **`⌘C + C`** | Trigger translation on selected text anywhere in macOS |
| **`Enter` (`↩`)** / **`⌘V`** | **Instant In-Place Paste**: Switches back to active app and pastes translation |
| **`Shift + Enter`** | Insert a newline while editing the source text area |
| **`⌘C`** | Copy selected text (or full translation if nothing is selected) |
| **`Esc`** | Dismiss floating HUD |
| **`⌥Space`** | Alternate global trigger shortcut (when selected in Settings) |
| **`⌥S`** | **Screen OCR Translation**: Drag crosshair over any screen area to translate |
| **`⌥⇧S`** | **Silent Screenshot OCR**: Recognize text from any screen region directly to clipboard |
| **`⌘H`** *(Pro)* | Open Vocabulary History and Anki Export window |
| **`⌘,`** | Open Preferences / Settings window |

---

## 🚀 Installation

### Option 1: Homebrew (Recommended)
```bash
brew install --cask serjsv87/mactranslate/mactranslate
xattr -cr /Applications/MacTranslate.app
open -a MacTranslate
```
*(Community builds are currently ad-hoc signed without paid Apple Developer ID notarization, so `xattr -cr` removes the macOS Gatekeeper quarantine flag on first launch. Alternatively, open **System Settings → Privacy & Security → Open Anyway**.)*

The Homebrew Cask also links the `mactranslate` CLI command into your `PATH` (`mactranslate --help`).

### Option 2: Pre-built Disk Image (DMG)
1. Download [`MacTranslate.dmg`](https://github.com/serjsv87/MacTranslate/releases/latest).
2. Open `MacTranslate.dmg` and drag `MacTranslate.app` into your `/Applications` folder.
3. On first launch, run `xattr -cr /Applications/MacTranslate.app` (or allow in **System Settings → Privacy & Security → Open Anyway**) and launch **MacTranslate**.

---

## 🛡️ Security & Permissions

MacTranslate works out of the box in **Zero-Permission Mode** — `⌘C+C`, `⌥Space`, Screen OCR (`⌥S`), Silent OCR (`⌥⇧S`), offline Apple Dictionary, and **Right-Click → Services → Translate with MacTranslate** all work **without** System & App Protection Override (formerly Accessibility). Grant Override only if you want Auto-Paste back into apps or the optional hover lookup icon (on macOS 27.3+, you can select **Choose Apps** to allow only specific apps).

* **Offline-First Architecture**: Translations run locally on Apple Neural Engine whenever the macOS offline language pack is installed. If a pack is missing, MacTranslate transparently falls back to online translation (`☁️ Cloud Translation (online)` in the HUD with a 1-click download button).
* **Transparent Update Checks**: Checks GitHub Releases at most once every 24 hours (or on manual click) to notify you of new versions.
* **Open Source & Zero Telemetry**: All Lite source code is public and auditable under the MIT license. No analytics, crash loggers, or tracking scripts.

For technical details, see [PERMISSIONS.md](PERMISSIONS.md).

---

## 🛠️ Building from Source

### Prerequisites
- macOS 15.0 or later (Sequoia)
- Xcode 16.0+ or Swift 6.0 toolchain
- Apple Silicon Mac (M1/M2/M3/M4) recommended

### Build & Package
```bash
# Clone the repository
git clone https://github.com/serjsv87/MacTranslate.git
cd MacTranslate/lite

# Build release bundle and DMG installer
./build_app.sh
```
The compiled `MacTranslate.app` and `MacTranslate.dmg` will be generated directly in the `lite/` folder.

---

## ☕️ Give me coffee / Support the Project

If you love **MacTranslate** and want to support its ongoing open-source development:

* **Network**: `TRON (TRC20)`
* **USDT Address**: `TByNXKW2VpECVUpTZFUbyo8YGgYsbC1HJV`

Every cup of coffee helps keep MacTranslate fast, 100% offline, privacy-first, and freely available for everyone! 🚀

---

## 📄 License

Distributed under the MIT License. See [`LICENSE`](LICENSE) for more details.
