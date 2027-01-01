import Foundation
import AppKit
import ApplicationServices

/// Protocol abstraction over NSPasteboard to allow unit testing with mock pasteboards.
public protocol PasteboardProtocol: AnyObject, Sendable {
    func string(forType dataType: NSPasteboard.PasteboardType) -> String?
    func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool
    func clearContents() -> Int
    var changeCount: Int { get }
}

extension NSPasteboard: @retroactive @unchecked Sendable {}
extension NSPasteboard: PasteboardProtocol {}

/// Service responsible for clipboard interactions and extracting selected text.
public final class ClipboardService: @unchecked Sendable {
    public static let shared = ClipboardService()
    
    private let pasteboard: PasteboardProtocol
    
    public init(pasteboard: PasteboardProtocol = NSPasteboard.general) {
        self.pasteboard = pasteboard
    }
    
    /// Conforms to PROJECT.md: func getSelectedText() -> String?
    public func getSelectedText() -> String? {
        // Method 1: Non-destructive AXUIElement / Safari AppleScript inspection
        if let nonDestructive = getSelectedTextNonDestructively(), !nonDestructive.isEmpty {
            return nonDestructive
        }
        
        // Method 2: Fallback to NSPasteboard.general
        if let pbText = pasteboard.string(forType: .string) {
            let trimmed = pbText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return pbText
            }
        }
        
        return nil
    }
    
    /// Extracts selected text without touching the clipboard (AXUIElement first, then Safari AppleScript).
    public func getSelectedTextNonDestructively() -> String? {
        if let axText = getSelectedTextViaAccessibility(), !axText.isEmpty {
            return axText
        }
        if let safariText = getSelectedTextViaSafariAppleScript(), !safariText.isEmpty {
            return safariText
        }
        return nil
    }
    
    /// Conforms to PROJECT.md: func copyToClipboard(text: String)
    public func copyToClipboard(text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = pasteboard.clearContents()
        _ = pasteboard.setString(clean, forType: .string)
    }
    
    public func getClipboardText() -> String? {
        return getSelectedText()
    }
    
    public func extractSelectedText() -> String? {
        return getSelectedTextNonDestructively() ?? getSelectedText()
    }
    
    /// Extracts selected text from Safari via AppleScript (`window.getSelection().toString()`),
    /// avoiding Edit-menu flashing and clipboard clobbering when Safari's AX tree omits selection.
    public func getSelectedTextViaSafariAppleScript() -> String? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleId = frontApp.bundleIdentifier else {
            return nil
        }
        
        let appName: String
        if bundleId == "com.apple.Safari" {
            appName = "Safari"
        } else if bundleId == "com.apple.SafariTechnologyPreview" {
            appName = "Safari Technology Preview"
        } else {
            return nil
        }
        
        let source = """
        tell application "\(appName)"
            if (count of windows) > 0 then
                return do JavaScript "window.getSelection().toString()" in current tab of front window
            end if
        end tell
        """
        guard let script = NSAppleScript(source: source) else { return nil }
        var errorDict: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorDict)
        guard errorDict == nil, let text = descriptor.stringValue else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : text
    }
    
    /// Direct inspection of focused UI element selected text via Accessibility API.
    public func getSelectedTextViaAccessibility() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        
        let systemWide = AXUIElementCreateSystemWide()
        var focusedAppRef: CFTypeRef?
        let appResult = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedApplicationAttribute as CFString,
            &focusedAppRef
        )
        guard appResult == .success, let focusedApp = focusedAppRef else {
            return nil
        }
        
        let appElement = unsafeDowncast(focusedApp, to: AXUIElement.self)
        var focusedElementRef: CFTypeRef?
        let elemResult = AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedElementRef
        )
        guard elemResult == .success, let focusedElement = focusedElementRef else {
            return nil
        }
        
        let targetElement = unsafeDowncast(focusedElement, to: AXUIElement.self)
        var selectedTextRef: CFTypeRef?
        let textResult = AXUIElementCopyAttributeValue(
            targetElement,
            kAXSelectedTextAttribute as CFString,
            &selectedTextRef
        )
        guard textResult == .success, let text = selectedTextRef as? String else {
            return nil
        }
        
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : text
    }
}
