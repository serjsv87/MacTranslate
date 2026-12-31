import Foundation

/// Native Swift batch i18n localization engine for `.json`, `.md`, and `.txt` files (Lite edition).
/// Runs inside a single MacTranslate process with zero Python or external runtime dependencies.
extension CLIRunner {
    private static let placeholderPattern = #"(\{\{[^{}]+\}\}|\$\{[^{}]+\}|\{[a-zA-Z0-9_.-]+\}|%\([a-zA-Z0-9_]+\)[sdif]|%[sdif]|</?[a-zA-Z][^>]*>)"#
    
    static func handleBatchI18n(args: [String]) async -> Int32 {
        let jsonMode = args.contains("--json")
        let offlineOnly = args.contains("--offline-only")
        let inputArg = cliOptionValue("--input", in: args)
        let outputArg = cliOptionValue("--output", in: args)
        let fromArg = cliOptionValue("--from", in: args)?.lowercased() ?? "auto"
        let toArg = cliOptionValue("--to", in: args)?.lowercased()
        let toneArg = cliOptionValue("--tone", in: args)?.lowercased() ?? "original"
        
        if toneArg != "original" {
            return cliEmitError(
                code: "PRO_FEATURE_REQUIRED",
                message: "Tone adaptation ('\(toneArg)') is available in MacTranslate Pro. Lite supports '--tone original'.",
                jsonMode: jsonMode
            )
        }
        
        guard let inputPathRaw = inputArg, !inputPathRaw.isEmpty,
              let outputPathRaw = outputArg, !outputPathRaw.isEmpty,
              let targetLang = toArg, !targetLang.isEmpty else {
            return cliEmitError(
                code: "MISSING_ARGUMENTS",
                message: "batch-i18n requires --input <path>, --output <path>, and --to <lang>.",
                jsonMode: jsonMode
            )
        }
        
        let inPath = (inputPathRaw as NSString).expandingTildeInPath
        let outPath = (outputPathRaw as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: inPath) else {
            return cliEmitError(code: "FILE_NOT_FOUND", message: "Input file not found: \(inPath)", jsonMode: jsonMode)
        }
        
        let ext = (inPath as NSString).pathExtension.lowercased()
        var translatedCount = 0
        var skippedCount = 0
        var firstWarning: [String: Any]? = nil
        
        func translatePreserving(_ raw: String) async throws -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                skippedCount += 1
                return raw
            }
            let (masked, tokens) = maskPlaceholders(in: raw)
            let srcLang = (fromArg == "auto") ? (LanguageDetector.shared.detectLanguage(in: masked) ?? "en") : fromArg
            let result = try await TranslationEngine.shared.translateWithInfo(
                text: masked,
                from: srcLang,
                to: targetLang,
                offlineOnly: offlineOnly
            )
            if result.isCloudFallback && firstWarning == nil {
                firstWarning = [
                    "code": "OFFLINE_PACK_MISSING",
                    "message": "Offline language pack for \(srcLang)->\(targetLang) is not installed; used cloud fallback.",
                    "settings_url": "x-apple.systempreferences:com.apple.Localization-Settings.extension",
                    "recovery_command": "open 'x-apple.systempreferences:com.apple.Localization-Settings.extension'"
                ]
            }
            translatedCount += 1
            return restorePlaceholders(in: result.text, tokens: tokens)
        }
        
        func walkJSON(_ node: Any) async throws -> Any {
            if let dict = node as? [String: Any] {
                var out: [String: Any] = [:]
                for (k, v) in dict { out[k] = try await walkJSON(v) }
                return out
            } else if let arr = node as? [Any] {
                var out: [Any] = []
                for item in arr { out.append(try await walkJSON(item)) }
                return out
            } else if let str = node as? String {
                return try await translatePreserving(str)
            }
            return node
        }
        
        do {
            let outURL = URL(fileURLWithPath: outPath)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            
            if ext == "json" {
                let data = try Data(contentsOf: URL(fileURLWithPath: inPath))
                let root = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                let translatedRoot = try await walkJSON(root)
                let outData = try JSONSerialization.data(withJSONObject: translatedRoot, options: [.prettyPrinted, .sortedKeys])
                var outStr = String(data: outData, encoding: .utf8) ?? "{}"
                if !outStr.hasSuffix("\n") { outStr += "\n" }
                try outStr.write(to: outURL, atomically: true, encoding: .utf8)
            } else if ext == "md" || ext == "markdown" || ext == "txt" {
                let content = try String(contentsOfFile: inPath, encoding: .utf8)
                let lines = content.components(separatedBy: "\n")
                var outLines: [String] = []
                var inCodeFence = false
                var inFrontmatter = false
                let inlineCodeRegex = try? NSRegularExpression(pattern: #"`[^`]+`"#)
                
                for (idx, line) in lines.enumerated() {
                    let stripped = line.trimmingCharacters(in: .whitespaces)
                    if idx == 0 && stripped == "---" { inFrontmatter = true; outLines.append(line); continue }
                    if inFrontmatter { outLines.append(line); if stripped == "---" { inFrontmatter = false }; continue }
                    if stripped.hasPrefix("```") { inCodeFence.toggle(); outLines.append(line); continue }
                    if inCodeFence || stripped.isEmpty { outLines.append(line); skippedCount += 1; continue }
                    
                    var codeTokens: [String] = []
                    var maskedLine = line
                    if let regex = inlineCodeRegex {
                        let matches = regex.matches(in: maskedLine, range: NSRange(maskedLine.startIndex..., in: maskedLine))
                        for m in matches.reversed() {
                            if let r = Range(m.range, in: maskedLine) {
                                let tokenIdx = codeTokens.count
                                codeTokens.append(String(maskedLine[r]))
                                maskedLine.replaceSubrange(r, with: "__MT_CODE_\(tokenIdx)__")
                            }
                        }
                    }
                    var translatedLine = try await translatePreserving(maskedLine)
                    for (cIdx, cVal) in codeTokens.enumerated() {
                        if let restoreRe = try? NSRegularExpression(pattern: "__\\s*MT_CODE_\(cIdx)\\s*__", options: .caseInsensitive) {
                            let range = NSRange(translatedLine.startIndex..., in: translatedLine)
                            let escaped = NSRegularExpression.escapedTemplate(for: cVal)
                            translatedLine = restoreRe.stringByReplacingMatches(in: translatedLine, range: range, withTemplate: escaped)
                        }
                    }
                    outLines.append(translatedLine)
                }
                try outLines.joined(separator: "\n").write(to: outURL, atomically: true, encoding: .utf8)
            } else {
                return cliEmitError(code: "UNSUPPORTED_FILE_TYPE", message: "batch-i18n supports .json, .md, and .txt files.", jsonMode: jsonMode)
            }
            
            if jsonMode {
                var payload: [String: Any] = [
                    "ok": true,
                    "edition": "lite",
                    "input": inPath,
                    "output": outPath,
                    "source_lang": fromArg,
                    "target_lang": targetLang,
                    "tone": "original",
                    "translated_strings": translatedCount,
                    "skipped_strings": skippedCount
                ]
                if let warn = firstWarning { payload["warning"] = warn }
                cliEmitJSON(payload)
            } else {
                print("Translated \(translatedCount) strings -> \(outPath)")
            }
            return 0
        } catch TranslationEngineError.notInstalled(let s, let t) {
            return cliEmitError(
                code: "MODEL_NOT_INSTALLED",
                message: "Offline translation pack for \(s) -> \(t) is not installed on this Mac.",
                action: "open_language_settings",
                settingsURL: "x-apple.systempreferences:com.apple.Localization-Settings.extension",
                recoveryCommand: "open 'x-apple.systempreferences:com.apple.Localization-Settings.extension'",
                jsonMode: jsonMode
            )
        } catch {
            return cliEmitError(code: "BATCH_I18N_FAILED", message: error.localizedDescription, jsonMode: jsonMode)
        }
    }
    
    private static func maskPlaceholders(in text: String) -> (String, [String]) {
        guard let regex = try? NSRegularExpression(pattern: placeholderPattern) else { return (text, []) }
        var result = text
        var tokens: [String] = []
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
        for m in matches.reversed() {
            if let r = Range(m.range, in: result) {
                let idx = tokens.count
                tokens.append(String(result[r]))
                result.replaceSubrange(r, with: "__MT_PH_\(idx)__")
            }
        }
        return (result, tokens)
    }
    
    private static func restorePlaceholders(in text: String, tokens: [String]) -> String {
        var result = text
        for (idx, original) in tokens.enumerated() {
            if let re = try? NSRegularExpression(pattern: "__\\s*MT_PH_\(idx)\\s*__", options: .caseInsensitive) {
                let range = NSRange(result.startIndex..., in: result)
                let escaped = NSRegularExpression.escapedTemplate(for: original)
                result = re.stringByReplacingMatches(in: result, range: range, withTemplate: escaped)
            }
        }
        return result
    }
}
