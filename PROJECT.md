# Project: MacTranslate

## Overview
**MacTranslate** is a native macOS 15+ background menu-bar utility (`LSUIElement`) written in Swift 6.0 and AppKit (zero SwiftUI macro dependencies). It provides instant, offline-first translation via Apple's `Translation` framework (Apple Neural Engine) with transparent cloud fallback (`MyMemory`), smart bidirectional language routing, in-place text replacement, TTS pronunciation, bilingual UI (English / Ukrainian), and GitHub Releases update checking.

The repository is structured into two editions:
- **`lite/`** — Open-source edition (MIT), built and published via GitHub Actions (`.github/workflows/build-and-release.yml`).
- **`pro/`** — Full-featured Pro edition adding on-device Apple Vision Screen OCR (`⌥S`), Live Tone Switcher, Contextual App Profiles, and Vocabulary History with Anki CSV export (`⌘H`).

## Architecture & Module Map

### 1. Core (`Sources/MacTranslate/Core/`)
- `LanguageDetector.swift`: Language identification via `NLLanguageRecognizer`, supported language list, localized display names, and emoji flags.
- `TranslationEngine.swift`: On-device `TranslationSession` with LRU session cache + `LanguageAvailability` inspection and automatic fallback to `CloudTranslationService`.
- `LanguagePairRouter.swift`: Rule-based language routing (user-configurable rules + fallback target; in Pro, also per-app `appSpecificRules` with smart fallback when detected language equals the app's target language).
- `PreferencesManager.swift`: `UserDefaults` persistence for interface language, routing rules, fallback language, hotkeys, behavior flags, and (Pro) app profiles.
- `LocalizationManager.swift`: `en` / `uk` localization tables (`L10n(_:)`) and `languageDidChangeNotification` for live UI language switching.
- `TextNormalizer.swift`: Line-break normalization for OCR / PDF pastes.
- `TranslationHistoryManager.swift` *(Pro)*: Translation history storage, favorites, search, and Anki `.csv` export.

### 2. Services (`Sources/MacTranslate/Services/`)
- `HotkeyManager.swift`: Global double-tap (`⌘C+C`, `⌃C+C`) and alternate (`⌥Space`) trigger detection via `CGEventTap` + pasteboard change fallback.
- `ClipboardService.swift`: Selected text extraction via `AXUIElement` with clipboard fallback and copy helpers.
- `TextReplacementService.swift`: Refocuses previous active application and pastes/replaces selected text cleanly.
- `AccessibilityHelper.swift`: `AXIsProcessTrusted` and Screen Recording permission checks + deep links to System Settings.
- `CloudTranslationService.swift`: Fallback online translation via `api.mymemory.translated.net` with HTML entity decoding.
- `UpdateChecker.swift`: GitHub Releases (`serjsv87/MacTranslate`) update checker using ephemeral `URLSession` (no cache) and strict semver parsing (`parseSemver(_:)`).
- `ScreenOCRService.swift` *(Pro)*: Interactive `screencapture -i -s` + Apple Vision (`VNRecognizeTextRequest`) on-device OCR.
- `AIToneService.swift` *(Pro)*: Local rule-based style adaptation (`Original`, `Business`, `Casual`, `Grammar`, `Simplify`).

### 3. UI (`Sources/MacTranslate/UI/`)
- `FloatingHUDPanel.swift`: Resizable, borderless floating `NSPanel`, cursor clamping, `Esc` dismissal, `Enter`/`⌘V` paste-to-app handling.
- `HUDContentView.swift`: Translucent `NSVisualEffectView` HUD with source/target selectors, swap button, editable source, tone bar (active in Pro; upsell in Lite), copy/paste/TTS/OCR/history/coffee/settings actions, and live localization refresh.
- `StatusBarController.swift`: Menu bar `NSStatusItem` (`文/A`) with quick pair/hotkey pickers, dynamic missing-permission warnings, manual update check, and donation link.
- `SettingsWindowController.swift`: Scrollable preferences window for interface language, routing rules, app profiles (Pro), hotkeys, behavior, permissions, TRC20 support, and version/updates.
- `HistoryWindowController.swift` *(Pro)*: Searchable translation history & vocabulary table with favorites, Anki CSV export, and live localization.

### 4. Packaging & CI
- `lite/build_app.sh` & `pro/build_app.sh`: Builds release binary (`swift build -c release`), stamps clean semver `CFBundleShortVersionString` into `Info.plist`, ad-hoc signs `MacTranslate.app`, and packages `MacTranslate.zip` + `MacTranslate.dmg`.
- `.github/workflows/build-and-release.yml`: Runs on `v*` tags (`fetch-depth: 0`, exports `APP_VERSION`), runs unit tests, builds `lite/`, and publishes GitHub Release artifacts.

## Current Status
All core milestones (M0–M5) are implemented for both `lite/` and `pro/`. Active maintenance focuses on UX polish, localization completeness, update-checker reliability, and CI/release packaging.
