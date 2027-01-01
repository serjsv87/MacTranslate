import AppKit
import Foundation
import AVFoundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, HUDContentViewDelegate, StatusBarControllerDelegate, FloatingHUDPanelDelegate {
    private var statusBarController: StatusBarController!
    private var floatingHUDPanel: FloatingHUDPanel!
    private var speechSynthesizer: AVSpeechSynthesizer?
    
    // Active translation context
    private var currentSourceText: String = ""
    private var currentDetectedLanguage: String? = nil
    private var currentSelectedSource: String? = nil
    private var currentSelectedTarget: String = "en"
    private var activeTranslationTask: Task<Void, Never>? = nil
    private var previousActiveApp: NSRunningApplication? = nil
    private var lastActiveExternalApp: NSRunningApplication? = nil
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as background agent without Dock icon
        NSApp.setActivationPolicy(.accessory)
        
        // Register zero-permission macOS Service (Right-click -> Services -> Translate with MacTranslate)
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        
        setupComponents()
        setupHotkeys()
        setupSelectionPopup()
        
        // Check for updates on startup (at most once every 24h, or on explicit request)
        UpdateChecker.shared.checkForUpdates()
        setupAppFocusTracking()
    }
    
    /// Zero-permission macOS Service handler invoked from Right-Click -> Services -> Translate with MacTranslate.
    @objc func translateSelectionService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let text = pboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return
        }
        if let currentFront = NSWorkspace.shared.frontmostApplication,
           currentFront != NSRunningApplication.current {
            previousActiveApp = currentFront
        }
        startTranslation(for: text)
    }
    
    private func setupAppFocusTracking() {
        // Track the frontmost third-party application so we can reliably refocus it on Cmd+V paste
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let self = self else { return }
            if let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app != NSRunningApplication.current {
                Task { @MainActor [weak self] in
                    self?.lastActiveExternalApp = app
                    self?.previousActiveApp = app
                }
            }
        }
    }
    
    private func setupComponents() {
        floatingHUDPanel = FloatingHUDPanel()
        floatingHUDPanel.hudContentView.delegate = self
        floatingHUDPanel.panelDelegate = self
        
        statusBarController = StatusBarController()
        statusBarController.delegate = self
        
        speechSynthesizer = AVSpeechSynthesizer()
    }
    
    private func setupHotkeys() {
        let prefs = PreferencesManager.shared
        let hotkeyManager = HotkeyManager.shared
        
        hotkeyManager.setMode(prefs.hotkeyMode)
        hotkeyManager.setTimingWindow(prefs.shortcutTimingWindow)
        
        hotkeyManager.onDetailedTrigger = { [weak self] trigger in
            Task { @MainActor [weak self] in
                self?.handleHotkeyTrigger(trigger)
            }
        }
        
        hotkeyManager.start()
    }
    
    private func setupSelectionPopup() {
        SelectionPopupManager.shared.onTranslateRequested = { [weak self] text in
            if let currentFront = NSWorkspace.shared.frontmostApplication,
               currentFront != NSRunningApplication.current {
                self?.previousActiveApp = currentFront
            }
            self?.startTranslation(for: text)
        }
        SelectionPopupManager.shared.syncWithPreferences()
    }
    
    // MARK: - Translation Trigger Workflow
    
    private func handleHotkeyTrigger(_ trigger: HotkeyTriggerType) {
        SelectionPopupManager.shared.dismiss()
        if let currentFront = NSWorkspace.shared.frontmostApplication,
           currentFront != NSRunningApplication.current {
            previousActiveApp = currentFront
        }
        if trigger == .screenOCR {
            floatingHUDPanel.dismiss()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 200_000_000)
                if let text = await ScreenOCRService.shared.captureAndRecognizeText() {
                    self?.startTranslation(for: text)
                }
            }
            return
        }
        if trigger == .silentOCR {
            runSilentOCR()
            return
        }
        let pasteboard = NSPasteboard.general
        let initialChangeCount = pasteboard.changeCount
        
        // If trigger is doubleControlC or alternate, simulate Cmd+C to copy selected text
        if trigger == .doubleControlC || trigger == .alternate {
            simulateCommandC()
        }
        
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            
            // Poll for up to 250ms (12 x 20ms) for the active application to finish copying
            for _ in 0..<12 {
                try? await Task.sleep(nanoseconds: 20_000_000)
                if pasteboard.changeCount != initialChangeCount {
                    break
                }
            }
            
            var text = ClipboardService.shared.getClipboardText()
            if text == nil || text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                text = ClipboardService.shared.extractSelectedText()
            }
            
            if let validText = text?.trimmingCharacters(in: .whitespacesAndNewlines), !validText.isEmpty {
                self.startTranslation(for: validText)
            } else {
                // If nothing was selected, open empty HUD so user can type directly
                self.showEmptyHUD()
            }
        }
    }
    
    private func simulateCommandC() {
        guard AccessibilityHelper.isAccessibilityTrusted() else { return }
        let src = CGEventSource(stateID: .combinedSessionState)
        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
    
    public func showEmptyHUD() {
        currentSourceText = ""
        currentDetectedLanguage = nil
        currentSelectedSource = nil
        currentSelectedTarget = PreferencesManager.shared.secondaryLanguage
        
        floatingHUDPanel.hudContentView.update(
            sourceText: "",
            targetText: "",
            detectedLanguage: nil,
            selectedSourceLanguage: nil,
            selectedTargetLanguage: currentSelectedTarget,
            statusMessage: L10n("hud.type_prompt")
        )
        floatingHUDPanel.showNearCursor()
        floatingHUDPanel.hudContentView.focusSourceText()
    }
    
    public func startTranslation(for text: String) {
        let normalizedText = TextNormalizer.normalizeLineBreaks(text)
        currentSourceText = normalizedText
        
        // 1. Detect language
        let detected = LanguageDetector.shared.detectLanguage(in: normalizedText)
        currentDetectedLanguage = detected
        currentSelectedSource = nil // default to Auto
        
        // 2. Resolve default target language via smart pairing
        let target = LanguagePairRouter.shared.resolveTargetLanguage(detectedLanguage: detected)
        currentSelectedTarget = target
        
        // 3. Show HUD immediately near cursor with loading state
        floatingHUDPanel.hudContentView.update(
            sourceText: normalizedText,
            targetText: L10n("hud.translating"),
            detectedLanguage: detected,
            selectedSourceLanguage: nil,
            selectedTargetLanguage: target,
            statusMessage: L10n("hud.inference")
        )
        floatingHUDPanel.showNearCursor()
        
        // 4. Perform translation
        executeTranslation(sourceText: normalizedText, from: detected ?? "en", to: target)
    }
    
    private func executeTranslation(sourceText: String, from sourceLang: String, to targetLang: String, updateSource: Bool = true) {
        activeTranslationTask?.cancel()
        
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            floatingHUDPanel.hudContentView.update(
                sourceText: "",
                targetText: "",
                detectedLanguage: currentDetectedLanguage,
                selectedSourceLanguage: currentSelectedSource,
                selectedTargetLanguage: targetLang,
                statusMessage: L10n("hud.ane_offline"),
                updateSource: updateSource
            )
            return
        }
        
        floatingHUDPanel.hudContentView.setTranslatingState(isLoading: true)
        
        activeTranslationTask = Task { @MainActor in
            do {
                let result = try await TranslationEngine.shared.translateWithInfo(
                    text: trimmed,
                    from: sourceLang,
                    to: targetLang
                )
                
                guard !Task.isCancelled else { return }
                
                let dictDef: String? = PreferencesManager.shared.showAppleDictionary
                    ? DictionaryService.shared.lookup(trimmed)
                    : nil
                
                floatingHUDPanel.hudContentView.update(
                    sourceText: sourceText,
                    targetText: result.text,
                    detectedLanguage: currentDetectedLanguage,
                    selectedSourceLanguage: currentSelectedSource,
                    selectedTargetLanguage: targetLang,
                    isCloudFallback: result.isCloudFallback,
                    dictionaryDefinition: dictDef,
                    updateSource: updateSource
                )
                floatingHUDPanel.hudContentView.setTranslatingState(isLoading: false)
            } catch {
                guard !Task.isCancelled else { return }
                floatingHUDPanel.hudContentView.update(
                    sourceText: sourceText,
                    targetText: "Translation error: \(error.localizedDescription)",
                    detectedLanguage: currentDetectedLanguage,
                    selectedSourceLanguage: currentSelectedSource,
                    selectedTargetLanguage: targetLang,
                    statusMessage: "⚠️ Error",
                    updateSource: updateSource
                )
                floatingHUDPanel.hudContentView.setTranslatingState(isLoading: false)
            }
        }
    }
    
    // MARK: - HUDContentViewDelegate
    
    func hudContentViewDidRequestClose(_ view: HUDContentView) {
        floatingHUDPanel.dismiss()
    }
    
    func hudContentViewDidRequestCopy(_ view: HUDContentView, text: String) {
        ClipboardService.shared.copyToClipboard(text: text)
        
        if PreferencesManager.shared.autoCopyOnEnter {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.floatingHUDPanel.dismiss()
            }
        }
    }
    
    func hudContentViewDidRequestReplace(_ view: HUDContentView, text: String) {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else { return }
        
        // 1. Copy translation to pasteboard first so it is immediately ready and stays there!
        ClipboardService.shared.copyToClipboard(text: cleanText)
        
        // 2. Prevent HotkeyManager's clipboard monitor from detecting our paste as a double-copy
        HotkeyManager.shared.temporarilyIgnoreClipboard(duration: 2.0)
        
        let appToRestore = previousActiveApp ?? lastActiveExternalApp ?? NSWorkspace.shared.frontmostApplication
        
        // 3. Hide HUD panel
        floatingHUDPanel.dismiss()
        
        Task { @MainActor in
            if let app = appToRestore, app != NSRunningApplication.current {
                NSApp.yieldActivation(to: app)
                app.activate(options: [.activateAllWindows])
            }
            // Allow macOS window manager 180ms to refocus the text input target
            try? await Task.sleep(nanoseconds: 180_000_000)
            
            // 4. Perform direct replacement or synthetic paste (translation remains in clipboard)
            TextReplacementService.shared.replaceSelectedText(with: cleanText, targetApp: appToRestore)
        }
    }
    
    func hudContentViewDidRequestSpeak(_ view: HUDContentView, text: String, languageCode: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: languageCode)
        speechSynthesizer?.stopSpeaking(at: .immediate)
        speechSynthesizer?.speak(utterance)
    }
    
    func hudContentViewDidRequestOCR(_ view: HUDContentView) {
        floatingHUDPanel.dismiss()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            if let recognized = await ScreenOCRService.shared.captureAndRecognizeText() {
                self?.startTranslation(for: recognized)
            }
        }
    }
    
    func hudContentViewDidRequestOpenSettings(_ view: HUDContentView) {
        SettingsWindowController.shared.showWindow(nil)
        NSApp.activate()
    }
    
    func hudContentViewDidChangeSourceLanguage(_ view: HUDContentView, newLanguage: String?) {
        currentSelectedSource = newLanguage
        let effectiveSource = newLanguage ?? currentDetectedLanguage ?? "en"
        executeTranslation(sourceText: currentSourceText, from: effectiveSource, to: currentSelectedTarget)
    }
    
    func hudContentViewDidChangeTargetLanguage(_ view: HUDContentView, newLanguage: String) {
        currentSelectedTarget = newLanguage
        let effectiveSource = currentSelectedSource ?? currentDetectedLanguage ?? "en"
        executeTranslation(sourceText: currentSourceText, from: effectiveSource, to: newLanguage)
    }
    
    func hudContentViewDidRequestSwap(_ view: HUDContentView) {
        let oldSource = currentSelectedSource ?? currentDetectedLanguage ?? "en"
        let oldTarget = currentSelectedTarget
        
        currentSelectedSource = oldTarget
        currentSelectedTarget = oldSource
        
        executeTranslation(sourceText: currentSourceText, from: oldTarget, to: oldSource)
    }
    
    func hudContentViewDidEditSourceText(_ view: HUDContentView, newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            currentSourceText = ""
            floatingHUDPanel.hudContentView.update(
                sourceText: newText,
                targetText: "",
                detectedLanguage: nil,
                selectedSourceLanguage: currentSelectedSource,
                selectedTargetLanguage: currentSelectedTarget,
                statusMessage: L10n("hud.type_prompt"),
                updateSource: false
            )
            return
        }
        
        currentSourceText = newText
        
        // Auto re-detect language when user types or edits
        let detected = LanguageDetector.shared.detectLanguage(in: trimmed)
        currentDetectedLanguage = detected
        
        // If user hasn't explicitly locked source, update target via smart routing
        if currentSelectedSource == nil {
            let target = LanguagePairRouter.shared.resolveTargetLanguage(detectedLanguage: detected)
            currentSelectedTarget = target
        }
        
        let effectiveSource = currentSelectedSource ?? detected ?? "en"
        executeTranslation(sourceText: newText, from: effectiveSource, to: currentSelectedTarget, updateSource: false)
    }
    
    // MARK: - StatusBarControllerDelegate
    
    func statusBarControllerDidRequestTranslateClipboard(_ controller: StatusBarController) {
        if let text = ClipboardService.shared.getClipboardText(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            startTranslation(for: text)
        } else {
            showEmptyHUD()
        }
    }
    
    func statusBarControllerDidRequestOCR(_ controller: StatusBarController) {
        floatingHUDPanel.dismiss()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            if let recognized = await ScreenOCRService.shared.captureAndRecognizeText() {
                self?.startTranslation(for: recognized)
            }
        }
    }
    
    func statusBarControllerDidRequestSilentOCR(_ controller: StatusBarController) {
        runSilentOCR()
    }
    
    private func runSilentOCR() {
        floatingHUDPanel.dismiss()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            if let _ = await ScreenOCRService.shared.captureSilentOCRToClipboard() {
                self?.statusBarController.flashFeedback("✓ OCR")
            }
        }
    }
    
    func statusBarControllerDidRequestOpenSettings(_ controller: StatusBarController) {
        SettingsWindowController.shared.showWindow(nil)
        NSApp.activate()
    }
    
    func statusBarControllerDidChangeLanguagePair(_ controller: StatusBarController, primary: String, secondary: String) {
        // If HUD is currently showing, re-resolve and update
        if floatingHUDPanel.isVisible {
            let target = LanguagePairRouter.shared.resolveTargetLanguage(detectedLanguage: currentDetectedLanguage)
            currentSelectedTarget = target
            let effectiveSource = currentSelectedSource ?? currentDetectedLanguage ?? "en"
            executeTranslation(sourceText: currentSourceText, from: effectiveSource, to: target)
        }
    }
    
    // MARK: - FloatingHUDPanelDelegate
    
    func floatingHUDPanelDidDismiss(_ panel: FloatingHUDPanel) {
        activeTranslationTask?.cancel()
        speechSynthesizer?.stopSpeaking(at: .immediate)
    }
}

// MARK: - Application Entry Point

@main
enum MacTranslateMain {
    static func main() {
        if CLIRunner.shouldRunCLI() {
            CLIRunner.runAndExit()
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
