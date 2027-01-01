import Foundation
import CoreServices

/// Native, 100% offline macOS Apple Dictionary lookup for single words and short phrases.
/// Uses CoreServices.DictionaryServices (`DCSCopyTextDefinition`) with zero external dependencies.
public final class DictionaryService: @unchecked Sendable {
    public static let shared = DictionaryService()
    
    private init() {}
    
    /// Returns a concise plain-text definition from macOS built-in Apple Dictionary
    /// if the input is a single word or short 2-word term (and contains no sentence punctuation).
    public func lookup(_ text: String, maxLength: Int = 260) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40 else { return nil }
        
        // Skip multi-word sentences or text containing newlines / sentence punctuation
        if trimmed.contains("\n") { return nil }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        guard words.count >= 1 && words.count <= 2 else { return nil }
        
        let sentencePunctuation = CharacterSet(charactersIn: ".!?;:")
        if trimmed.rangeOfCharacter(from: sentencePunctuation) != nil {
            return nil
        }
        
        let cfText = trimmed as CFString
        let range = CFRange(location: 0, length: trimmed.utf16.count)
        guard let rawCF = DCSCopyTextDefinition(nil, cfText, range) else {
            return nil
        }
        
        let raw = rawCF.takeRetainedValue() as String
        return formatDefinition(raw, maxLength: maxLength)
    }
    
    /// Cleans whitespace and trims overly long dictionary entries into a compact HUD snippet.
    public func formatDefinition(_ raw: String, maxLength: Int = 260) -> String? {
        let collapsed = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard !collapsed.isEmpty else { return nil }
        if collapsed.count <= maxLength {
            return collapsed
        }
        let endIdx = collapsed.index(collapsed.startIndex, offsetBy: maxLength)
        return String(collapsed[..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}
