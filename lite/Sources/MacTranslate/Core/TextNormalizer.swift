import Foundation

/// Normalizes soft-wrapped line breaks (e.g., from screenshots/OCR/PDFs) while preserving real paragraphs and list items.
public enum TextNormalizer {
    private static let listMarkers: Set<Character> = [
        "•", "◦", "▪", "▫", "▸", "▹", "→", "⇒", "➜", "➤", "✓", "✔", "✕", "✖", "★", "☆"
    ]
    
    private static let sentenceEndings: Set<Character> = [".", "!", "?", "…", ":", ";"]
    private static let closingWrappers: Set<Character> = ["\"", "'", "”", "’", ")", "]", "»"]
    
    /// Joins soft-wrapped lines within paragraphs with a single space while preserving:
    /// - Double+ newlines (`\n\n`) as paragraph breaks
    /// - Lines starting with bullet/arrow/numbered list markers
    /// - Line breaks after sentence-ending or heading punctuation (`.`, `!`, `?`, `…`, `:`, `;`)
    public static func normalizeLineBreaks(_ text: String) -> String {
        let unified = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        
        // Quick exit if there are no newlines
        guard unified.contains("\n") else {
            return unified
        }
        
        let rawLines = unified.components(separatedBy: "\n")
        var paragraphs: [[String]] = []
        var currentParagraph: [String] = []
        
        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !currentParagraph.isEmpty {
                    paragraphs.append(currentParagraph)
                    currentParagraph = []
                }
            } else {
                currentParagraph.append(trimmed)
            }
        }
        if !currentParagraph.isEmpty {
            paragraphs.append(currentParagraph)
        }
        
        let normalizedParagraphs = paragraphs.map { lines -> String in
            guard let first = lines.first else { return "" }
            var merged: [String] = [first]
            
            for nextLine in lines.dropFirst() {
                let prevLine = merged[merged.count - 1]
                if shouldPreserveLineBreak(between: prevLine, and: nextLine) {
                    merged.append(nextLine)
                } else {
                    merged[merged.count - 1] = prevLine + " " + nextLine
                }
            }
            return merged.joined(separator: "\n")
        }
        
        return normalizedParagraphs.joined(separator: "\n\n")
    }
    
    private static func shouldPreserveLineBreak(between prevLine: String, and nextLine: String) -> Bool {
        if startsWithListOrBullet(nextLine) {
            return true
        }
        if endsWithSentencePunctuation(prevLine) {
            return true
        }
        return false
    }
    
    private static func startsWithListOrBullet(_ line: String) -> Bool {
        guard let firstChar = line.first else { return false }
        if listMarkers.contains(firstChar) {
            return true
        }
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("— ") || line.hasPrefix("– ") {
            return true
        }
        // Check numbered list prefix like "1. " or "12) "
        var idx = line.startIndex
        var digitCount = 0
        while idx < line.endIndex, line[idx].isNumber {
            digitCount += 1
            idx = line.index(after: idx)
        }
        if digitCount > 0, idx < line.endIndex, (line[idx] == "." || line[idx] == ")") {
            let afterPunct = line.index(after: idx)
            if afterPunct < line.endIndex, line[afterPunct].isWhitespace {
                return true
            }
        }
        return false
    }
    
    private static func endsWithSentencePunctuation(_ line: String) -> Bool {
        var idx = line.endIndex
        while idx > line.startIndex {
            idx = line.index(before: idx)
            let ch = line[idx]
            if closingWrappers.contains(ch) || ch.isWhitespace {
                continue
            }
            return sentenceEndings.contains(ch)
        }
        return false
    }
}
