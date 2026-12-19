import Testing
import Foundation
@testable import MacTranslate

@Suite("Text Normalizer Tests")
struct TextNormalizerTests {
    @Test("Joins soft-wrapped screenshot lines while preserving bullets and paragraphs")
    func testScreenshotTextNormalization() {
        let input = """
        & About me
        KL Malay Skinny Timid Overly chill but
        Easily irritated just a babygirl Lover girl
        looking for her other half Love courting
        and everything romantic f
        • Win my heart
        and love
        Appreciate if you fully
        introduce yourself when matched e
        or ill
        just ignore g
        Happy swiping
        →
        males
        on this app are good at making
        themselves UNLIKEABLE. Lucky I have
        plenty of options and like the nicest
        """
        
        let expected = [
            "& About me KL Malay Skinny Timid Overly chill but Easily irritated just a babygirl Lover girl looking for her other half Love courting and everything romantic f",
            "• Win my heart and love Appreciate if you fully introduce yourself when matched e or ill just ignore g Happy swiping",
            "→ males on this app are good at making themselves UNLIKEABLE. Lucky I have plenty of options and like the nicest"
        ].joined(separator: "\n")
        
        #expect(TextNormalizer.normalizeLineBreaks(input) == expected)
    }
    
    @Test("Preserves explicit double-newline paragraph breaks")
    func testParagraphBreaksPreserved() {
        let input = "First line wrapped\nonto second line.\n\nSecond paragraph\ncontinues here"
        let expected = "First line wrapped onto second line.\n\nSecond paragraph continues here"
        #expect(TextNormalizer.normalizeLineBreaks(input) == expected)
    }
    
    @Test("Preserves line breaks after sentence-ending punctuation and numbered lists")
    func testSentenceEndingsAndNumberedLists() {
        let input = "First sentence ends here.\nSecond sentence starts here.\n1. First item\nwrapped item\n2. Second item"
        let expected = "First sentence ends here.\nSecond sentence starts here.\n1. First item wrapped item\n2. Second item"
        #expect(TextNormalizer.normalizeLineBreaks(input) == expected)
    }
    
    @Test("Single-line text is returned unchanged")
    func testSingleLineUnchanged() {
        let input = "Hello world"
        #expect(TextNormalizer.normalizeLineBreaks(input) == input)
    }
}
