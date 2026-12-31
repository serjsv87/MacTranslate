import Foundation
import AppKit
import Vision

/// Headless CLI runner for AI agents and shell workflows (Lite edition).
/// Supports text translation, on-device image OCR (`--image`), diagnostics (`doctor`), and language listing.
public enum CLIRunner {
    private static let edition = "lite"
    private static let languageSettingsURL = "x-apple.systempreferences:com.apple.Localization-Settings.extension"
    private static let accessibilitySettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    private static let screenRecordingSettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    
    private static let subcommands: Set<String> = [
        "--cli", "translate", "ocr", "batch-i18n", "doctor", "languages", "open-settings",
        "--version", "-v", "--help", "-h"
    ]
    
    public static func shouldRunCLI(arguments: [String] = CommandLine.arguments) -> Bool {
        guard arguments.count > 1 else { return false }
        return subcommands.contains(arguments[1])
    }
    
    public static func runAndExit(arguments: [String] = CommandLine.arguments) -> Never {
        var args = Array(arguments.dropFirst())
        if args.first == "--cli" {
            args.removeFirst()
        }
        
        final class ExitCodeBox: @unchecked Sendable {
            private let lock = NSLock()
            private var _done = false
            private var _code: Int32 = 0
            var done: Bool { lock.lock(); defer { lock.unlock() }; return _done }
            var code: Int32 { lock.lock(); defer { lock.unlock() }; return _code }
            func finish(_ c: Int32) { lock.lock(); _code = c; _done = true; lock.unlock() }
        }
        let exitBox = ExitCodeBox()
        
        Task.detached(priority: .userInitiated) {
            let code = await execute(args: args)
            exitBox.finish(code)
        }
        
        // Pump RunLoop.main so Apple Translation / XPC callbacks fire normally in CLI mode
        while !exitBox.done {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
        exit(exitBox.code)
    }
    
    private static func appVersion() -> String {
        return Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.6"
    }
    
    private static func architecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }
    
    // MARK: - Command Router
    
    private static func execute(args: [String]) async -> Int32 {
        guard let command = args.first else {
            printUsage()
            return 0
        }
        
        let rest = Array(args.dropFirst())
        switch command {
        case "--help", "-h", "help":
            printUsage()
            return 0
        case "--version", "-v":
            let jsonMode = rest.contains("--json")
            if jsonMode {
                emitJSON([
                    "ok": true,
                    "version": appVersion(),
                    "edition": edition,
                    "architecture": architecture(),
                    "macos": ProcessInfo.processInfo.operatingSystemVersionString
                ])
            } else {
                print("MacTranslate \(appVersion()) (\(edition), \(architecture()))")
            }
            return 0
        case "translate":
            return await handleTranslate(args: rest)
        case "ocr":
            return await handleOCR(args: rest)
        case "batch-i18n":
            return await handleBatchI18n(args: rest)
        case "doctor":
            return await handleDoctor(args: rest)
        case "languages":
            return handleLanguages(args: rest)
        case "open-settings":
            return handleOpenSettings(args: rest)
        default:
            return emitError(
                code: "UNKNOWN_COMMAND",
                message: "Unknown CLI subcommand '\(command)'. Run with --help to see supported commands.",
                jsonMode: rest.contains("--json")
            )
        }
    }
    
    // MARK: - translate
    
    private static func handleTranslate(args: [String]) async -> Int32 {
        let jsonMode = args.contains("--json")
        let offlineOnly = args.contains("--offline-only")
        let fromArg = optionValue("--from", in: args)
        let toArg = optionValue("--to", in: args)
        let toneArg = optionValue("--tone", in: args)?.lowercased() ?? "original"
        let fileArg = optionValue("--file", in: args)
        
        if toneArg != "original" {
            return emitError(
                code: "PRO_FEATURE_REQUIRED",
                message: "Tone adaptation ('\(toneArg)') is available in MacTranslate Pro. Lite supports '--tone original'.",
                hint: "Omit --tone (or pass --tone original), or upgrade to MacTranslate Pro for business/casual/grammar/simplify tones.",
                jsonMode: jsonMode
            )
        }
        
        let rawInput: String
        if let filePath = fileArg {
            let expanded = (filePath as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else {
                return emitError(code: "FILE_NOT_FOUND", message: "Input file not found: \(expanded)", jsonMode: jsonMode)
            }
            do {
                rawInput = try String(contentsOfFile: expanded, encoding: .utf8)
            } catch {
                return emitError(code: "FILE_READ_ERROR", message: "Failed to read UTF-8 text from \(expanded): \(error.localizedDescription)", jsonMode: jsonMode)
            }
        } else {
            let positional = positionalArguments(in: args, valueOptions: ["--from", "--to", "--tone", "--file"])
            if !positional.isEmpty {
                rawInput = positional.joined(separator: " ")
            } else if isatty(FileHandle.standardInput.fileDescriptor) == 0 {
                let data = FileHandle.standardInput.readDataToEndOfFile()
                rawInput = String(data: data, encoding: .utf8) ?? ""
            } else {
                rawInput = ""
            }
        }
        
        let normalized = TextNormalizer.normalizeLineBreaks(rawInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return emitError(
                code: "EMPTY_INPUT",
                message: "No text provided. Pass text as an argument, via --file <path>, or pipe via stdin.",
                jsonMode: jsonMode
            )
        }
        
        let detected = LanguageDetector.shared.detectLanguage(in: normalized)
        let sourceLang: String
        if let explicitFrom = fromArg, !explicitFrom.isEmpty, explicitFrom.lowercased() != "auto" {
            sourceLang = explicitFrom.lowercased()
        } else {
            sourceLang = detected ?? "en"
        }
        
        let targetLang: String
        if let explicitTo = toArg, !explicitTo.isEmpty {
            targetLang = explicitTo.lowercased()
        } else {
            targetLang = LanguagePairRouter.shared.resolveTargetLanguage(detectedLanguage: sourceLang)
        }
        
        do {
            let result = try await TranslationEngine.shared.translateWithInfo(
                text: normalized,
                from: sourceLang,
                to: targetLang,
                offlineOnly: offlineOnly
            )
            
            if jsonMode {
                var payload: [String: Any] = [
                    "ok": true,
                    "edition": edition,
                    "source_lang": sourceLang,
                    "detected_lang": detected ?? NSNull(),
                    "target_lang": targetLang,
                    "tone": "original",
                    "engine": result.isCloudFallback ? "cloud_fallback" : "apple_neural_engine",
                    "offline": !result.isCloudFallback,
                    "translation": result.text
                ]
                if result.isCloudFallback {
                    payload["warning"] = [
                        "code": "OFFLINE_PACK_MISSING",
                        "message": "Offline language pack for \(sourceLang)->\(targetLang) is not installed; used cloud fallback.",
                        "settings_url": languageSettingsURL,
                        "recovery_command": "open '\(languageSettingsURL)'"
                    ]
                }
                emitJSON(payload)
            } else {
                print(result.text)
            }
            return 0
        } catch TranslationEngineError.notInstalled(let s, let t) {
            return emitError(
                code: "MODEL_NOT_INSTALLED",
                message: "Offline translation pack for \(s) -> \(t) is not installed on this Mac.",
                action: "open_language_settings",
                settingsURL: languageSettingsURL,
                recoveryCommand: "open '\(languageSettingsURL)'",
                hint: "Open System Settings -> General -> Language & Region -> Translation Languages, download both '\(s)' and '\(t)', then re-run. Or omit --offline-only.",
                jsonMode: jsonMode
            )
        } catch TranslationEngineError.unsupportedLanguagePairing(let s, let t) {
            return emitError(
                code: "UNSUPPORTED_LANGUAGE_PAIR",
                message: "Language pair \(s) -> \(t) is not supported by macOS on-device Translation.",
                jsonMode: jsonMode
            )
        } catch {
            return emitError(code: "TRANSLATION_FAILED", message: error.localizedDescription, jsonMode: jsonMode)
        }
    }
    
    // MARK: - ocr (image file OCR via Apple Vision)
    
    private static func handleOCR(args: [String]) async -> Int32 {
        let jsonMode = args.contains("--json")
        let offlineOnly = args.contains("--offline-only")
        let screenMode = args.contains("--screen")
        let imageArg = optionValue("--image", in: args)
        let toArg = optionValue("--to", in: args)
        let fromArg = optionValue("--from", in: args)
        let toneArg = optionValue("--tone", in: args)?.lowercased() ?? "original"
        
        if screenMode {
            return emitError(
                code: "PRO_FEATURE_REQUIRED",
                message: "Interactive screen capture (`ocr --screen`) is a MacTranslate Pro feature.",
                hint: "Pass a local screenshot file via `ocr --image <path>` (works in Lite without Screen Recording permission), or use MacTranslate Pro.",
                jsonMode: jsonMode
            )
        }
        
        if toneArg != "original" {
            return emitError(
                code: "PRO_FEATURE_REQUIRED",
                message: "Tone adaptation ('\(toneArg)') is available in MacTranslate Pro.",
                jsonMode: jsonMode
            )
        }
        
        guard let imagePath = imageArg else {
            return emitError(
                code: "MISSING_OCR_SOURCE",
                message: "Specify --image <path> to extract text from a screenshot or image file.",
                jsonMode: jsonMode
            )
        }
        
        let expanded = (imagePath as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: expanded) else {
            return emitError(code: "FILE_NOT_FOUND", message: "Image file not found: \(expanded)", jsonMode: jsonMode)
        }
        guard let nsImage = NSImage(contentsOfFile: expanded),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return emitError(code: "UNREADABLE_IMAGE", message: "Could not decode image: \(expanded)", jsonMode: jsonMode)
        }
        
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US", "uk-UA", "ru-RU", "de-DE", "fr-FR", "es-ES", "pl-PL", "it-IT"]
        
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return emitError(code: "OCR_FAILED", message: "Apple Vision OCR failed: \(error.localizedDescription)", jsonMode: jsonMode)
        }
        
        let observations = request.results ?? []
        let rawText = observations.compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard !rawText.isEmpty else {
            return emitError(code: "NO_TEXT_DETECTED", message: "No readable text was detected in \(expanded).", jsonMode: jsonMode)
        }
        
        let normalized = TextNormalizer.normalizeLineBreaks(rawText)
        let detected = LanguageDetector.shared.detectLanguage(in: normalized)
        
        guard let explicitTo = toArg, !explicitTo.isEmpty else {
            if jsonMode {
                emitJSON([
                    "ok": true,
                    "edition": edition,
                    "ocr_source": "image_file",
                    "detected_lang": detected ?? NSNull(),
                    "ocr_text": normalized
                ])
            } else {
                print(normalized)
            }
            return 0
        }
        
        let sourceLang = (fromArg?.lowercased() == "auto" || fromArg == nil) ? (detected ?? "en") : fromArg!.lowercased()
        let targetLang = explicitTo.lowercased()
        
        do {
            let result = try await TranslationEngine.shared.translateWithInfo(
                text: normalized,
                from: sourceLang,
                to: targetLang,
                offlineOnly: offlineOnly
            )
            if jsonMode {
                emitJSON([
                    "ok": true,
                    "edition": edition,
                    "ocr_source": "image_file",
                    "ocr_text": normalized,
                    "source_lang": sourceLang,
                    "detected_lang": detected ?? NSNull(),
                    "target_lang": targetLang,
                    "tone": "original",
                    "engine": result.isCloudFallback ? "cloud_fallback" : "apple_neural_engine",
                    "offline": !result.isCloudFallback,
                    "translation": result.text
                ])
            } else {
                print(result.text)
            }
            return 0
        } catch TranslationEngineError.notInstalled(let s, let t) {
            return emitError(
                code: "MODEL_NOT_INSTALLED",
                message: "OCR succeeded, but offline translation pack for \(s) -> \(t) is not installed.",
                action: "open_language_settings",
                settingsURL: languageSettingsURL,
                recoveryCommand: "open '\(languageSettingsURL)'",
                extra: ["ocr_text": normalized, "detected_lang": detected ?? NSNull()],
                jsonMode: jsonMode
            )
        } catch {
            return emitError(code: "TRANSLATION_FAILED", message: error.localizedDescription, extra: ["ocr_text": normalized], jsonMode: jsonMode)
        }
    }
    
    // MARK: - doctor
    
    private static func handleDoctor(args: [String]) async -> Int32 {
        let jsonMode = args.contains("--json")
        let fromArg = optionValue("--from", in: args)?.lowercased()
        let toArg = optionValue("--to", in: args)?.lowercased()
        
        let accessibilityGranted = AccessibilityHelper.isAccessibilityTrusted()
        let arch = architecture()
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let osString = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        
        var issues: [[String: Any]] = []
        if !accessibilityGranted {
            issues.append([
                "code": "ACCESSIBILITY_PERMISSION_MISSING",
                "severity": "info",
                "message": "Accessibility permission is not granted (only needed for GUI double-tap hotkeys & in-place paste; CLI works without it).",
                "settings_url": accessibilitySettingsURL,
                "recovery_command": "open '\(accessibilitySettingsURL)'"
            ])
        }
        
        var modelCheck: [String: Any]? = nil
        if let f = fromArg, let t = toArg {
            let status = await TranslationEngine.shared.modelAvailabilityStatus(from: f, to: t)
            modelCheck = ["from": f, "to": t, "status": status, "offline_ready": status == "installed"]
            if status == "supported" {
                issues.append([
                    "code": "MODEL_NOT_INSTALLED",
                    "severity": "warning",
                    "message": "Offline language pack for \(f) -> \(t) is supported by macOS but not downloaded yet.",
                    "settings_url": languageSettingsURL,
                    "recovery_command": "open '\(languageSettingsURL)'"
                ])
            }
        }
        
        if jsonMode {
            var payload: [String: Any] = [
                "ok": true,
                "edition": edition,
                "version": appVersion(),
                "macos_version": osString,
                "architecture": arch,
                "apple_silicon": arch == "arm64",
                "capabilities": [
                    "translate": true,
                    "offline_neural_engine": true,
                    "tone_adaptation": false,
                    "tones": ["original"],
                    "ocr_image_file": true,
                    "ocr_screen_capture": false
                ],
                "permissions": [
                    "accessibility": accessibilityGranted
                ],
                "settings_urls": [
                    "languages": languageSettingsURL,
                    "accessibility": accessibilitySettingsURL,
                    "screen_recording": screenRecordingSettingsURL
                ],
                "issues": issues
            ]
            if let mc = modelCheck { payload["model_check"] = mc }
            emitJSON(payload)
        } else {
            print("MacTranslate \(appVersion()) (\(edition)) on macOS \(osString) (\(arch))")
            print("Accessibility: \(accessibilityGranted ? "Granted" : "Not granted (GUI hotkeys only)")")
        }
        return 0
    }
    
    // MARK: - languages & open-settings
    
    private static func handleLanguages(args: [String]) -> Int32 {
        let jsonMode = args.contains("--json")
        let items: [[String: String]] = LanguageDetector.supportedLanguages.map { code in
            [
                "code": code,
                "name": LanguageDetector.shared.localizedName(for: code, locale: Locale(identifier: "en")),
                "flag": LanguageDetector.shared.flagEmoji(for: code)
            ]
        }
        if jsonMode {
            emitJSON(["ok": true, "edition": edition, "languages": items, "tones": ["original"]])
        } else {
            for item in items {
                print("\(item["flag"] ?? "") \(item["code"] ?? "") — \(item["name"] ?? "")")
            }
        }
        return 0
    }
    
    private static func handleOpenSettings(args: [String]) -> Int32 {
        let jsonMode = args.contains("--json")
        let target = args.first(where: { !$0.hasPrefix("-") })?.lowercased() ?? "languages"
        let urlString: String
        switch target {
        case "languages", "translation":
            urlString = languageSettingsURL
        case "accessibility":
            urlString = accessibilitySettingsURL
        case "screen-recording", "screen", "ocr":
            urlString = screenRecordingSettingsURL
        default:
            return emitError(code: "INVALID_SETTINGS_TARGET", message: "Unknown settings target '\(target)'.", jsonMode: jsonMode)
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
        if jsonMode {
            emitJSON(["ok": true, "opened": target, "settings_url": urlString])
        } else {
            print("Opened System Settings: \(target)")
        }
        return 0
    }
    
    // MARK: - Helpers
    
    static func cliOptionValue(_ flag: String, in args: [String]) -> String? { optionValue(flag, in: args) }
    static func cliEmitJSON(_ object: [String: Any]) { emitJSON(object) }
    static func cliEmitError(
        code: String,
        message: String,
        action: String? = nil,
        settingsURL: String? = nil,
        recoveryCommand: String? = nil,
        hint: String? = nil,
        extra: [String: Any]? = nil,
        jsonMode: Bool
    ) -> Int32 {
        emitError(code: code, message: message, action: action, settingsURL: settingsURL, recoveryCommand: recoveryCommand, hint: hint, extra: extra, jsonMode: jsonMode)
    }
    
    private static func optionValue(_ flag: String, in args: [String]) -> String? {
        for (i, arg) in args.enumerated() {
            if arg == flag, i + 1 < args.count { return args[i + 1] }
            if arg.hasPrefix(flag + "=") { return String(arg.dropFirst(flag.count + 1)) }
        }
        return nil
    }
    
    private static func positionalArguments(in args: [String], valueOptions: Set<String>) -> [String] {
        var result: [String] = []
        var skipNext = false
        for arg in args {
            if skipNext { skipNext = false; continue }
            if valueOptions.contains(arg) { skipNext = true; continue }
            if arg.hasPrefix("-") { continue }
            result.append(arg)
        }
        return result
    }
    
    private static func emitJSON(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }
    
    private static func emitError(
        code: String,
        message: String,
        action: String? = nil,
        settingsURL: String? = nil,
        recoveryCommand: String? = nil,
        hint: String? = nil,
        extra: [String: Any]? = nil,
        jsonMode: Bool
    ) -> Int32 {
        if jsonMode {
            var errObj: [String: Any] = ["code": code, "message": message]
            if let action = action { errObj["action"] = action }
            if let settingsURL = settingsURL { errObj["settings_url"] = settingsURL }
            if let recoveryCommand = recoveryCommand { errObj["recovery_command"] = recoveryCommand }
            if let hint = hint { errObj["hint"] = hint }
            var payload: [String: Any] = ["ok": false, "edition": edition, "error": errObj]
            if let extra = extra { for (k, v) in extra { payload[k] = v } }
            emitJSON(payload)
        } else {
            var lines = ["Error [\(code)]: \(message)"]
            if let hint = hint { lines.append("Hint: \(hint)") }
            if let cmd = recoveryCommand { lines.append("Fix: \(cmd)") }
            FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
        }
        return 1
    }
    
    private static func printUsage() {
        print("""
        MacTranslate CLI (\(edition)) v\(appVersion())

        Usage:
          MacTranslate translate [text] [--file <path>] [--from <code|auto>] [--to <code>] [--offline-only] [--json]
          MacTranslate ocr --image <path> [--to <code>] [--offline-only] [--json]
          MacTranslate doctor [--from <code>] [--to <code>] [--json]
          MacTranslate languages [--json]
          MacTranslate open-settings <languages|accessibility|screen-recording> [--json]
          MacTranslate --version [--json]
        """)
    }
}
