# AGENTS.md — Quick Guide for AI Coding Agents

This repository contains **MacTranslate**, a native macOS 15+ AppKit menu-bar translation utility (`LSUIElement`) written in Swift 6.0 (no SwiftUI macros required, compiles cleanly with Apple Command Line Tools / Xcode 16+).

## Repository Layout
- `lite/` — **Public open-source edition** (MIT). Built & released by `.github/workflows/build-and-release.yml`.
- `pro/` — **Full Pro edition** (gitignored in public releases, kept locally). Includes Screen OCR (`ScreenOCRService`), local Tone Switcher (`AIToneService`), Contextual App Profiles (`PreferencesManager.appSpecificRules`), and Vocabulary History + Anki CSV Export (`TranslationHistoryManager`, `HistoryWindowController`).
- `agensi/` & `marketplace/` & `dist/` — **Private marketplace skill packages** (gitignored — NEVER commit paid Agensi `SKILL.md` / scripts / zips to the public MIT GitHub repo).
- `docs/screenshots/` — Public UI screenshots embedded in `README.md`, `lite/README.md`, and `pro/README.md`.
- `.github/workflows/build-and-release.yml` — CI workflow triggered on `v*` tags (builds `lite/` and publishes `MacTranslate.dmg` + `MacTranslate.zip` to GitHub Releases).
- `README.md` — Root README (keep in sync with `lite/README.md`).
- `PERMISSIONS.md` — Root permissions guide (keep in sync with `lite/PERMISSIONS.md`; `pro/PERMISSIONS.md` also covers Screen Recording for OCR).
- `PROJECT.md` — Full architecture & module map.
- `Core/CLIRunner.swift` (in both `lite/` and `pro/`) — Headless CLI mode (`--cli`, `translate`, `ocr`, `doctor`, `languages`, `open-settings`) for AI agents and shell automation, returning structured JSON with actionable error codes and macOS System Settings recovery URLs.

## Critical Engineering Rules & Gotchas

### 1. Keep `lite/` and `pro/` in Sync for Shared Fixes
Both `lite/Sources/MacTranslate/` and `pro/Sources/MacTranslate/` share the same core services (`UpdateChecker`, `TranslationEngine`, `CloudTranslationService`, `HotkeyManager`, `ClipboardService`, `TextReplacementService`, `AccessibilityHelper`, `LanguageDetector`, `LanguagePairRouter`, `LocalizationManager`, `FloatingHUDPanel`, `HUDContentView`, `StatusBarController`, `SettingsWindowController`).
- Whenever fixing a shared bug (e.g., updates, hotkeys, HUD focus/paste, localization), check and apply the fix to **both** `lite/` and `pro/` unless the change is Pro-only.

### 2. Localization (`LocalizationManager` / `L10n`)
- Supported UI languages: **English (`en`)** and **Ukrainian (`uk`)**, plus `System Default`.
- **NEVER hardcode visible UI strings** (labels, segment titles, tooltips, alerts, window titles, table headers, toasts) in Cyrillic or English directly in View/Controller classes.
- Always add keys to **both** `"en"` and `"uk"` dictionaries in `LocalizationManager.swift` (in both `lite/` and `pro/` when applicable) and read them via `L10n("key")`.
- Every window/view with localized text must subscribe to `LocalizationManager.languageDidChangeNotification` and refresh all labels/tooltips/segments in `refreshLocalizedStrings()` / `refreshLocalization()`.

### 3. Versioning & `UpdateChecker`
- `UpdateChecker.currentVersion` reads `CFBundleShortVersionString` from `Bundle.main.infoDictionary` (fallback must match latest release tag, currently `"1.0.6"`).
- `build_app.sh` MUST always embed a clean semver (`X.Y.Z`, e.g., `1.0.6`) — **never** a raw git commit hash (e.g., `1346628` or `f2f0bda`) or `-N-gHASH` suffix.
- `.github/workflows/build-and-release.yml` uses `fetch-depth: 0` and exports `APP_VERSION="${GITHUB_REF_NAME#v}"` on tag pushes so CI builds always stamp the exact release tag into `Info.plist`.
- `UpdateChecker.parseSemver(_:)` strictly requires `major.minor[.patch]` integers; non-semver strings return `nil` so a numeric commit hash like `1346628` can never be misread as version `1346628.0.0`.
- `UpdateChecker` uses `URLSessionConfiguration.ephemeral` with `.reloadIgnoringLocalCacheData` and `urlCache = nil` so GitHub API responses are never stale.

### 4. Translation Engine & Privacy Accuracy
- `TranslationEngine` uses Apple's on-device `TranslationSession` (gated behind `#if compiler(>=6.4)` and `#available(macOS 26.0, *)`) with automatic fallback to `CloudTranslationService` (`api.mymemory.translated.net`) when an offline model isn't available.
- Keep promotional/docs claims honest: describe MacTranslate as **Offline-First with optional cloud fallback + GitHub update checks, zero telemetry** — not "zero network connections".

### 5. Build & Test Commands
```bash
# Run unit tests (Lite or Pro)
cd lite && swift test
cd pro && swift test

# Build .app, .zip, and .dmg (optional explicit version)
cd lite && APP_VERSION=1.0.6 ./build_app.sh
cd pro && APP_VERSION=1.0.6 ./build_app.sh
```
- When running `git` commands in sandboxed shells where repo ownership differs, use `git -c safe.directory=/Users/sikach/work/translatemacos ...`.
- Remember: rebuilding/re-signing `MacTranslate.app` invalidates macOS TCC Accessibility/Screen Recording trust; users may need to toggle or re-add the app in System Settings.
