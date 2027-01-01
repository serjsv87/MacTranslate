# Project: MacTranslate

## Overview
**MacTranslate** is a native macOS 15+ background menu-bar utility (`LSUIElement`) written in Swift 6.0 and AppKit (zero SwiftUI macro dependencies). It provides instant, offline-first translation via Apple's `Translation` framework (Apple Neural Engine) with transparent cloud fallback (`MyMemory`), offline Apple Dictionary definitions (`CoreServices.DictionaryServices`), on-device Apple Vision Screen OCR (`⌥S`) and Silent OCR (`⌥⇧S`), Safari AppleScript selection capture, opt-in floating hover lookup icon, smart bidirectional language routing, in-place text replacement, TTS pronunciation, bilingual UI (English / Ukrainian), and GitHub Releases update checking.

The repository is structured into two editions:
- **`lite/`** — Open-source edition (MIT), including offline Apple Neural Engine translation, Screen OCR (`⌥S`), Silent OCR (`⌥⇧S`), Offline Apple Dictionary, Safari selection capture, opt-in hover lookup icon, and Homebrew Cask distribution (`homebrew/Casks/mactranslate.rb`).
- **`pro/`** — Full-featured Pro edition adding Live AI Tone Switcher (zero-setup offline built-in rules by default + optional local Ollama or OpenAI-compatible BYOK LLM), Contextual App Profiles, and Vocabulary History with Anki CSV export (`⌘H`).

## Architecture & Module Map

### 1. Core (`Sources/MacTranslate/Core/`)
- `LanguageDetector.swift`: Language identification via `NLLanguageRecognizer`, supported language list, localized display names, and emoji flags.
- `TranslationEngine.swift`: On-device `TranslationSession` with LRU session cache + `LanguageAvailability` inspection and automatic fallback to `CloudTranslationService`.
- `DictionaryService.swift`: Offline macOS Dictionary lookup via `DCSCopyTextDefinition` for 1–2 word terms (zero setup, collapsible HUD snippet).
- `LanguagePairRouter.swift`: Rule-based language routing (user-configurable rules + fallback target; in Pro, also per-app `appSpecificRules` with smart fallback when detected language equals the app's target language).
- `PreferencesManager.swift`: `UserDefaults` persistence for interface language, routing rules, fallback language, hotkeys, behavior flags (`showSelectionIcon`, `showAppleDictionary`), and (Pro) app profiles + optional LLM Tone Engine settings (`llmProviderMode`, `llmEndpointURL`, `llmModelName`, `llmAPIKey`).
- `LocalizationManager.swift`: `en` / `uk` localization tables (`L10n(_:)`) and `languageDidChangeNotification` for live UI language switching.
- `TextNormalizer.swift`: Line-break normalization for OCR / PDF pastes.
- `TranslationHistoryManager.swift` *(Pro)*: Translation history storage, favorites, search, and Anki `.csv` export.

### 2. Services (`Sources/MacTranslate/Services/`)
- `HotkeyManager.swift`: Global double-tap (`⌘C+C`, `⌃C+C`), alternate (`⌥Space`), Screen OCR (`⌥S`), and Silent OCR (`⌥⇧S`) trigger detection via `CGEventTap` + Carbon hotkeys + pasteboard fallback.
- `ClipboardService.swift`: Selected text extraction via `AXUIElement`, Safari AppleScript (`window.getSelection().toString()`), and clipboard fallback (`getSelectedTextNonDestructively()`).
- `SelectionPopupManager.swift`: Opt-in floating `NSPanel` hover lookup icon (`文`) near cursor on mouse selection (disabled by default, excludes password managers).
- `ScreenOCRService.swift`: Interactive `screencapture -i -s` + Apple Vision (`VNRecognizeTextRequest`) on-device OCR (`captureAndRecognizeText()` and `captureSilentOCRToClipboard()`).
- `TextReplacementService.swift`: Refocuses previous active application and pastes/replaces selected text cleanly.
- `AccessibilityHelper.swift`: `AXIsProcessTrusted` and Screen Recording permission checks + deep links to System Settings.
- `CloudTranslationService.swift`: Fallback online translation via `api.mymemory.translated.net` with HTML entity decoding.
- `UpdateChecker.swift`: GitHub Releases (`serjsv87/MacTranslate`) update checker using ephemeral `URLSession` (no cache) and strict semver parsing (`parseSemver(_:)`).
- `AIToneService.swift` *(Pro)*: Tone adaptation (`Original`, `Business`, `Casual`, `Grammar`, `Simplify`) with zero-setup built-in offline rules by default, plus optional Ollama / OpenAI-compatible BYOK LLM with automatic fallback to built-in rules.

### 3. UI (`Sources/MacTranslate/UI/`)
- `FloatingHUDPanel.swift`: Resizable, borderless floating `NSPanel`, cursor clamping, `Esc` dismissal, `Enter`/`⌘V` paste-to-app handling.
- `HUDContentView.swift`: Translucent `NSVisualEffectView` HUD with source/target selectors, swap button, editable source, collapsible offline Apple Dictionary definition, tone bar (active in Pro with optional `(LLM)` badge; upsell in Lite), copy/paste/TTS/OCR/history/coffee/settings actions, and live localization refresh.
- `StatusBarController.swift`: Menu bar `NSStatusItem` (`文/A`) with quick actions (Translate Selection, Screen OCR, Silent OCR, History in Pro), temporary status feedback (`✓ OCR`), dynamic missing-permission warnings, manual update check, and donation link.
- `SettingsWindowController.swift`: Scrollable preferences window for interface language, routing rules, app profiles (Pro), hotkeys, behavior (hover icon, Apple Dictionary), optional AI Tone Engine (Pro), permissions, TRC20 support, and version/updates.
- `HistoryWindowController.swift` *(Pro)*: Searchable translation history & vocabulary table with favorites, Anki CSV export, and live localization.

### 4. Packaging, Signing & Distribution
- `lite/build_app.sh` & `pro/build_app.sh`: Builds release binary (`swift build -c release`), stamps clean semver `CFBundleShortVersionString` into `Info.plist`, supports optional `DEVELOPER_ID` (hardened runtime + timestamp) and `NOTARY_PROFILE` (`xcrun notarytool` + `stapler`) with ad-hoc fallback for local builds, and packages `MacTranslate.zip` + `MacTranslate.dmg`.
- `homebrew/Casks/mactranslate.rb`: Homebrew Cask formula for `brew install --cask mactranslate`.
- `.github/workflows/build-and-release.yml`: Runs on `v*` tags (`fetch-depth: 0`, exports `APP_VERSION`), runs unit tests, builds `lite/`, and publishes GitHub Release artifacts.
