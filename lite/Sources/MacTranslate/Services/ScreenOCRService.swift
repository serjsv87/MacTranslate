import Foundation
import AppKit
import Vision

public enum ScreenOCRError: Error, LocalizedError, Sendable {
    case fileNotFound(String)
    case unreadableImage(String)
    case screenRecordingDenied
    case captureCancelled
    case noTextDetected
    case visionFailed(String)
    
    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "Image file not found: \(path)"
        case .unreadableImage(let path):
            return "Could not decode image file: \(path)"
        case .screenRecordingDenied:
            return "macOS Screen Recording permission is not granted. Enable MacTranslate in System Settings -> Privacy & Security -> Screen Recording."
        case .captureCancelled:
            return "Interactive screen capture was cancelled or produced no image."
        case .noTextDetected:
            return "No readable text was detected in the image."
        case .visionFailed(let reason):
            return "Apple Vision OCR failed: \(reason)"
        }
    }
}

/// Service responsible for interactive screen selection and on-device Vision OCR.
public final class ScreenOCRService: @unchecked Sendable {
    public static let shared = ScreenOCRService()
    
    private static let defaultRecognitionLanguages = [
        "en-US", "uk-UA", "ru-RU", "de-DE", "fr-FR", "es-ES", "pl-PL", "it-IT",
        "pt-BR", "nl-NL", "ja-JP", "zh-Hans", "ko-KR", "tr-TR"
    ]
    
    private init() {}
    
    /// Launches interactive macOS screen capture and performs on-device OCR on the captured rectangle.
    /// Returns nil on cancel/failure (used by GUI flows).
    public func captureAndRecognizeText() async -> String? {
        return try? await captureScreenAndRecognizeText()
    }
    
    /// Silent Screenshot OCR (⌥⇧S): captures screen area, runs on-device Apple Vision OCR,
    /// normalizes line breaks, and copies recognized text directly to the clipboard without opening the HUD.
    public func captureSilentOCRToClipboard() async -> String? {
        guard let raw = try? await captureScreenAndRecognizeText() else {
            return nil
        }
        let normalized = TextNormalizer.normalizeLineBreaks(raw)
        guard !normalized.isEmpty else { return nil }
        HotkeyManager.shared.temporarilyIgnoreClipboard(duration: 1.5)
        ClipboardService.shared.copyToClipboard(text: normalized)
        return normalized
    }
    
    /// Launches interactive macOS screen capture with explicit permission check and typed errors.
    public func captureScreenAndRecognizeText() async throws -> String {
        guard AccessibilityHelper.isScreenRecordingTrusted() else {
            throw ScreenOCRError.screenRecordingDenied
        }
        
        let tempPath = NSTemporaryDirectory() + "mactranslate_ocr_\(UUID().uuidString).png"
        let tempURL = URL(fileURLWithPath: tempPath)
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-s", tempPath]
        
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw ScreenOCRError.visionFailed(error.localizedDescription)
        }
        
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: tempPath) else {
            throw ScreenOCRError.captureCancelled
        }
        
        return try await recognizeText(atImagePath: tempPath)
    }
    
    /// Performs on-device Apple Vision OCR on any local image file (PNG, JPG, HEIC, TIFF, WebP).
    /// Does NOT require Screen Recording permission.
    public func recognizeText(atImagePath path: String) async throws -> String {
        let expandedPath = (path as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: expandedPath) else {
            throw ScreenOCRError.fileNotFound(expandedPath)
        }
        
        guard let nsImage = NSImage(contentsOfFile: expandedPath),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw ScreenOCRError.unreadableImage(expandedPath)
        }
        
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = Self.defaultRecognitionLanguages
        
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw ScreenOCRError.visionFailed(error.localizedDescription)
        }
        
        guard let observations = request.results, !observations.isEmpty else {
            throw ScreenOCRError.noTextDetected
        }
        
        let lines = observations.compactMap { observation in
            observation.topCandidates(1).first?.string
        }
        
        let recognizedText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !recognizedText.isEmpty else {
            throw ScreenOCRError.noTextDetected
        }
        return recognizedText
    }
}
