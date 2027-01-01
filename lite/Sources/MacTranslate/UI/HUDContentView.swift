import AppKit
import Foundation

@MainActor
public protocol HUDContentViewDelegate: AnyObject, Sendable {
    func hudContentViewDidRequestClose(_ view: HUDContentView)
    func hudContentViewDidRequestCopy(_ view: HUDContentView, text: String)
    func hudContentViewDidRequestReplace(_ view: HUDContentView, text: String)
    func hudContentViewDidRequestSpeak(_ view: HUDContentView, text: String, languageCode: String)
    func hudContentViewDidRequestOCR(_ view: HUDContentView)
    func hudContentViewDidRequestOpenSettings(_ view: HUDContentView)
    func hudContentViewDidChangeSourceLanguage(_ view: HUDContentView, newLanguage: String?)
    func hudContentViewDidChangeTargetLanguage(_ view: HUDContentView, newLanguage: String)
    func hudContentViewDidRequestSwap(_ view: HUDContentView)
    func hudContentViewDidEditSourceText(_ view: HUDContentView, newText: String)
}

@MainActor
private func handleTextViewCommandShortcut(_ textView: NSTextView, event: NSEvent, onEmptyCopy: (() -> Void)? = nil) -> Bool {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let key = event.charactersIgnoringModifiers?.lowercased()
    
    if flags == .command {
        if key == "a" || event.keyCode == 0 {
            textView.selectAll(nil)
            return true
        }
        if key == "c" || event.keyCode == 8 {
            if textView.selectedRange().length > 0 {
                textView.copy(nil)
            } else {
                onEmptyCopy?()
            }
            return true
        }
        if textView.isEditable {
            if key == "x" || event.keyCode == 7 {
                textView.cut(nil)
                return true
            }
            if key == "v" || event.keyCode == 9 {
                textView.paste(nil)
                return true
            }
            if key == "z" || event.keyCode == 6 {
                textView.undoManager?.undo()
                return true
            }
        }
    } else if flags == [.command, .shift] && textView.isEditable {
        if key == "z" || event.keyCode == 6 {
            textView.undoManager?.redo()
            return true
        }
    }
    return false
}

final class SourceTextView: NSTextView {
    var onEnter: (() -> Void)?
    
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleTextViewCommandShortcut(self, event: event) {
            return true
        }
        if (event.keyCode == 36 || event.keyCode == 76) && !event.modifierFlags.contains(.shift) {
            onEnter?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    
    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76) && !event.modifierFlags.contains(.shift) {
            onEnter?()
            return
        }
        super.keyDown(with: event)
    }
    
    override func paste(_ sender: Any?) {
        if let raw = NSPasteboard.general.string(forType: .string) {
            let normalized = TextNormalizer.normalizeLineBreaks(raw)
            insertText(normalized, replacementRange: selectedRange())
        } else {
            super.paste(sender)
        }
    }
}

final class TargetTextView: NSTextView {
    var onEnter: (() -> Void)?
    var onCopy: (() -> Void)?
    
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleTextViewCommandShortcut(self, event: event, onEmptyCopy: onCopy) {
            return true
        }
        if (event.keyCode == 36 || event.keyCode == 76) && !event.modifierFlags.contains(.shift) {
            onEnter?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    
    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76) && !event.modifierFlags.contains(.shift) {
            onEnter?()
            return
        }
        super.keyDown(with: event)
    }
}

/// The interactive content view inside the Floating HUD Panel.
@MainActor
public final class HUDContentView: NSView {
    public weak var delegate: HUDContentViewDelegate?
    
    // UI Elements
    private let visualEffectView = NSVisualEffectView()
    private let sourcePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let swapButton = NSButton()
    private let targetPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let closeButton = NSButton()
    
    private let sourceCardView = NSView()
    private var sourceScrollView: NSScrollView!
    private var sourceTextView: NSTextView!
    private let sourceCopyButton = NSButton()
    
    private let statusLabel = NSTextField(labelWithString: L10n("hud.ane_offline"))
    
    private let targetCardView = NSView()
    private var targetScrollView: NSScrollView!
    private var targetTextView: NSTextView!
    private let targetCopyButton = NSButton()
    private let dictionaryLabel = NSTextField(wrappingLabelWithString: "")
    private var dictionaryCollapsedConstraint: NSLayoutConstraint?
    
    private let copyButton = NSButton()
    private let replaceButton = NSButton()
    private let speakButton = NSButton()
    private let ocrButton = NSButton()
    private let historyButton = NSButton()
    private let coffeeButton = NSButton()
    private let settingsButton = NSButton()
    private let downloadModelButton = NSButton()
    private let toneSegmentedControl = NSSegmentedControl()
    private let toastLabel = NSTextField(labelWithString: "")
    
    private var detectedLanguage: String?
    private var isUpdatingUI: Bool = false
    private var textChangeTimer: Timer?
    
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }
    
    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }
    
    private func setupView() {
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        
        // Background vibrancy
        visualEffectView.material = .hudWindow
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(visualEffectView)
        
        NSLayoutConstraint.activate([
            visualEffectView.leadingAnchor.constraint(equalTo: leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: trailingAnchor),
            visualEffectView.topAnchor.constraint(equalTo: topAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        setupHeader()
        setupSourceText()
        setupStatusLine()
        setupToneSelector()
        setupTargetText()
        setupFooter()
        populateLanguages()
        refreshLocalizedStrings()
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLanguageChange),
            name: LocalizationManager.languageDidChangeNotification,
            object: nil
        )
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    @objc private func handleLanguageChange() {
        populateLanguages()
        refreshLocalizedStrings()
    }
    
    public func refreshLocalizedStrings() {
        copyButton.title = L10n("hud.copy")
        replaceButton.title = L10n("hud.replace")
        sourceCopyButton.toolTip = L10n("hud.copy_source_tooltip")
        targetCopyButton.toolTip = L10n("hud.copy_target_tooltip")
        speakButton.toolTip = L10n("hud.speak_tooltip")
        ocrButton.toolTip = L10n("hud.ocr_tooltip")
        historyButton.toolTip = L10n("hud.history_tooltip_pro")
        coffeeButton.toolTip = L10n("hud.coffee_tooltip")
        settingsButton.toolTip = "\(L10n("hud.settings_tooltip")) (v\(UpdateChecker.currentVersion))"
        swapButton.toolTip = L10n("hud.swap_tooltip")
        closeButton.toolTip = L10n("hud.close_tooltip")
        downloadModelButton.title = L10n("hud.btn_download_model")
        downloadModelButton.toolTip = L10n("hud.download_tooltip")
        toneSegmentedControl.setLabel(L10n("hud.tone_original"), forSegment: 0)
        toneSegmentedControl.setLabel(L10n("hud.tone_business_pro"), forSegment: 1)
        toneSegmentedControl.setLabel(L10n("hud.tone_casual_pro"), forSegment: 2)
        toneSegmentedControl.setLabel(L10n("hud.tone_grammar_pro"), forSegment: 3)
        toneSegmentedControl.setLabel(L10n("hud.tone_simplify_pro"), forSegment: 4)
        if downloadModelButton.isHidden {
            statusLabel.stringValue = L10n("hud.ane_offline")
        } else {
            statusLabel.stringValue = L10n("hud.cloud_online")
        }
    }
    
    private func setupHeader() {
        sourcePopUp.translatesAutoresizingMaskIntoConstraints = false
        sourcePopUp.target = self
        sourcePopUp.action = #selector(sourceLanguageChanged)
        sourcePopUp.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        addSubview(sourcePopUp)
        
        swapButton.translatesAutoresizingMaskIntoConstraints = false
        swapButton.title = "⇄"
        swapButton.font = NSFont.systemFont(ofSize: 14, weight: .bold)
        swapButton.bezelStyle = .texturedRounded
        swapButton.target = self
        swapButton.action = #selector(swapClicked)
        addSubview(swapButton)
        
        targetPopUp.translatesAutoresizingMaskIntoConstraints = false
        targetPopUp.target = self
        targetPopUp.action = #selector(targetLanguageChanged)
        targetPopUp.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        addSubview(targetPopUp)
        
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.title = "✕"
        closeButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        closeButton.bezelStyle = .circular
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        addSubview(closeButton)
        
        let popUpMaxWidth = targetPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: 230)
        popUpMaxWidth.priority = .defaultHigh
        
        NSLayoutConstraint.activate([
            sourcePopUp.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            sourcePopUp.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            sourcePopUp.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            
            swapButton.leadingAnchor.constraint(equalTo: sourcePopUp.trailingAnchor, constant: 8),
            swapButton.centerYAnchor.constraint(equalTo: sourcePopUp.centerYAnchor),
            swapButton.widthAnchor.constraint(equalToConstant: 32),
            
            targetPopUp.leadingAnchor.constraint(equalTo: swapButton.trailingAnchor, constant: 8),
            targetPopUp.centerYAnchor.constraint(equalTo: sourcePopUp.centerYAnchor),
            targetPopUp.widthAnchor.constraint(equalTo: sourcePopUp.widthAnchor),
            targetPopUp.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -10),
            popUpMaxWidth,
            
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            closeButton.centerYAnchor.constraint(equalTo: sourcePopUp.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
            closeButton.heightAnchor.constraint(equalToConstant: 24)
        ])
    }
    
    private func setupSourceText() {
        sourceCardView.wantsLayer = true
        sourceCardView.layer?.cornerRadius = 8
        sourceCardView.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.25).cgColor
        sourceCardView.layer?.borderWidth = 1
        sourceCardView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.2).cgColor
        sourceCardView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sourceCardView)
        
        let customSource = SourceTextView()
        customSource.isVerticallyResizable = true
        customSource.isHorizontallyResizable = false
        customSource.autoresizingMask = [.width]
        customSource.textContainer?.widthTracksTextView = true
        customSource.textContainerInset = NSSize(width: 4, height: 4)
        customSource.isEditable = true
        customSource.isSelectable = true
        customSource.isRichText = false
        customSource.font = NSFont.systemFont(ofSize: 14)
        customSource.textColor = NSColor.textColor
        customSource.insertionPointColor = NSColor.controlAccentColor
        customSource.drawsBackground = false
        customSource.delegate = self
        customSource.onEnter = { [weak self] in
            guard let self = self else { return }
            let target = self.targetTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty {
                self.replaceClicked()
            }
        }
        
        sourceCopyButton.translatesAutoresizingMaskIntoConstraints = false
        sourceCopyButton.bezelStyle = .inline
        sourceCopyButton.isBordered = false
        sourceCopyButton.imagePosition = .imageOnly
        if let symbolImage = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy Source") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            sourceCopyButton.image = symbolImage.withSymbolConfiguration(config)
        } else {
            sourceCopyButton.title = "📋"
        }
        sourceCopyButton.contentTintColor = NSColor.secondaryLabelColor
        sourceCopyButton.toolTip = L10n("hud.copy_source_tooltip")
        sourceCopyButton.target = self
        sourceCopyButton.action = #selector(sourceCopyClicked)
        sourceCardView.addSubview(sourceCopyButton)
        
        sourceScrollView = NSScrollView()
        sourceScrollView.translatesAutoresizingMaskIntoConstraints = false
        sourceScrollView.drawsBackground = false
        sourceScrollView.borderType = .noBorder
        sourceScrollView.hasVerticalScroller = true
        sourceScrollView.hasHorizontalScroller = false
        sourceScrollView.autohidesScrollers = true
        sourceScrollView.documentView = customSource
        sourceTextView = customSource
        
        sourceCardView.addSubview(sourceScrollView)
        
        NSLayoutConstraint.activate([
            sourceCardView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            sourceCardView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            sourceCardView.topAnchor.constraint(equalTo: sourcePopUp.bottomAnchor, constant: 10),
            sourceCardView.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),
            
            sourceCopyButton.topAnchor.constraint(equalTo: sourceCardView.topAnchor, constant: 6),
            sourceCopyButton.trailingAnchor.constraint(equalTo: sourceCardView.trailingAnchor, constant: -6),
            sourceCopyButton.widthAnchor.constraint(equalToConstant: 20),
            sourceCopyButton.heightAnchor.constraint(equalToConstant: 20),
            
            sourceScrollView.leadingAnchor.constraint(equalTo: sourceCardView.leadingAnchor, constant: 6),
            sourceScrollView.trailingAnchor.constraint(equalTo: sourceCopyButton.leadingAnchor, constant: -4),
            sourceScrollView.topAnchor.constraint(equalTo: sourceCardView.topAnchor, constant: 6),
            sourceScrollView.bottomAnchor.constraint(equalTo: sourceCardView.bottomAnchor, constant: -6)
        ])
    }
    
    private func setupStatusLine() {
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = NSColor.secondaryLabelColor
        addSubview(statusLabel)
        
        downloadModelButton.translatesAutoresizingMaskIntoConstraints = false
        downloadModelButton.bezelStyle = .inline
        downloadModelButton.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        downloadModelButton.contentTintColor = NSColor.systemBlue
        downloadModelButton.title = L10n("hud.btn_download_model")
        downloadModelButton.toolTip = L10n("hud.download_tooltip")
        downloadModelButton.target = self
        downloadModelButton.action = #selector(downloadModelClicked)
        downloadModelButton.isHidden = true
        addSubview(downloadModelButton)
        
        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            statusLabel.topAnchor.constraint(equalTo: sourceCardView.bottomAnchor, constant: 6),
            
            downloadModelButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            downloadModelButton.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            downloadModelButton.heightAnchor.constraint(equalToConstant: 18)
        ])
    }
    
    @objc private func downloadModelClicked() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
    
    private func setupToneSelector() {
        toneSegmentedControl.translatesAutoresizingMaskIntoConstraints = false
        toneSegmentedControl.segmentCount = 5
        toneSegmentedControl.setLabel(L10n("hud.tone_original"), forSegment: 0)
        toneSegmentedControl.setLabel(L10n("hud.tone_business_pro"), forSegment: 1)
        toneSegmentedControl.setLabel(L10n("hud.tone_casual_pro"), forSegment: 2)
        toneSegmentedControl.setLabel(L10n("hud.tone_grammar_pro"), forSegment: 3)
        toneSegmentedControl.setLabel(L10n("hud.tone_simplify_pro"), forSegment: 4)
        toneSegmentedControl.selectedSegment = 0
        toneSegmentedControl.target = self
        toneSegmentedControl.action = #selector(toneClicked)
        toneSegmentedControl.segmentStyle = .texturedRounded
        toneSegmentedControl.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        addSubview(toneSegmentedControl)
        
        NSLayoutConstraint.activate([
            toneSegmentedControl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            toneSegmentedControl.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            toneSegmentedControl.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 6),
            toneSegmentedControl.heightAnchor.constraint(equalToConstant: 22)
        ])
    }
    
    @objc private func toneClicked() {
        if toneSegmentedControl.selectedSegment != 0 {
            toneSegmentedControl.selectedSegment = 0
            showToast(L10n("hud.toast_pro_tones"))
        }
    }
    
    private func setupTargetText() {
        targetCardView.wantsLayer = true
        targetCardView.layer?.cornerRadius = 8
        targetCardView.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35).cgColor
        targetCardView.layer?.borderWidth = 1
        targetCardView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.2).cgColor
        targetCardView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(targetCardView)
        
        let customTarget = TargetTextView()
        customTarget.isVerticallyResizable = true
        customTarget.isHorizontallyResizable = false
        customTarget.autoresizingMask = [.width]
        customTarget.textContainer?.widthTracksTextView = true
        customTarget.textContainerInset = NSSize(width: 4, height: 4)
        customTarget.isEditable = false
        customTarget.isSelectable = true
        customTarget.isRichText = false
        customTarget.font = NSFont.systemFont(ofSize: 15, weight: .medium)
        customTarget.textColor = NSColor.textColor
        customTarget.drawsBackground = false
        customTarget.onEnter = { [weak self] in
            self?.replaceClicked()
        }
        customTarget.onCopy = { [weak self] in
            self?.targetCopyClicked()
        }
        
        targetCopyButton.translatesAutoresizingMaskIntoConstraints = false
        targetCopyButton.bezelStyle = .inline
        targetCopyButton.isBordered = false
        targetCopyButton.imagePosition = .imageOnly
        if let symbolImage = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: "Copy Target") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            targetCopyButton.image = symbolImage.withSymbolConfiguration(config)
        } else {
            targetCopyButton.title = "📋"
        }
        targetCopyButton.contentTintColor = NSColor.secondaryLabelColor
        targetCopyButton.toolTip = L10n("hud.copy_target_tooltip")
        targetCopyButton.target = self
        targetCopyButton.action = #selector(targetCopyClicked)
        targetCardView.addSubview(targetCopyButton)
        
        targetScrollView = NSScrollView()
        targetScrollView.translatesAutoresizingMaskIntoConstraints = false
        targetScrollView.drawsBackground = false
        targetScrollView.borderType = .noBorder
        targetScrollView.hasVerticalScroller = true
        targetScrollView.hasHorizontalScroller = false
        targetScrollView.autohidesScrollers = true
        targetScrollView.documentView = customTarget
        targetTextView = customTarget
        
        targetCardView.addSubview(targetScrollView)
        
        let ratioConstraint = targetCardView.heightAnchor.constraint(equalTo: sourceCardView.heightAnchor, multiplier: 1.15)
        ratioConstraint.priority = .defaultHigh
        
        NSLayoutConstraint.activate([
            targetCardView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            targetCardView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            targetCardView.topAnchor.constraint(equalTo: toneSegmentedControl.bottomAnchor, constant: 6),
            targetCardView.heightAnchor.constraint(greaterThanOrEqualToConstant: 76),
            ratioConstraint,
            
            targetCopyButton.topAnchor.constraint(equalTo: targetCardView.topAnchor, constant: 6),
            targetCopyButton.trailingAnchor.constraint(equalTo: targetCardView.trailingAnchor, constant: -6),
            targetCopyButton.widthAnchor.constraint(equalToConstant: 20),
            targetCopyButton.heightAnchor.constraint(equalToConstant: 20),
            
            targetScrollView.leadingAnchor.constraint(equalTo: targetCardView.leadingAnchor, constant: 6),
            targetScrollView.trailingAnchor.constraint(equalTo: targetCopyButton.leadingAnchor, constant: -4),
            targetScrollView.topAnchor.constraint(equalTo: targetCardView.topAnchor, constant: 6),
            targetScrollView.bottomAnchor.constraint(equalTo: targetCardView.bottomAnchor, constant: -6)
        ])
    }
    
    private func setupFooter() {
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        copyButton.title = L10n("hud.copy")
        copyButton.bezelStyle = .rounded
        copyButton.keyEquivalent = "c"
        copyButton.keyEquivalentModifierMask = [.command]
        copyButton.target = self
        copyButton.action = #selector(copyClicked)
        addSubview(copyButton)
        
        replaceButton.translatesAutoresizingMaskIntoConstraints = false
        replaceButton.title = L10n("hud.replace")
        replaceButton.bezelStyle = .rounded
        replaceButton.keyEquivalent = "\r"
        replaceButton.keyEquivalentModifierMask = []
        replaceButton.target = self
        replaceButton.action = #selector(replaceClicked)
        addSubview(replaceButton)
        
        speakButton.translatesAutoresizingMaskIntoConstraints = false
        speakButton.title = "🔊"
        speakButton.bezelStyle = .rounded
        speakButton.target = self
        speakButton.action = #selector(speakClicked)
        addSubview(speakButton)
        
        ocrButton.translatesAutoresizingMaskIntoConstraints = false
        ocrButton.title = "📷"
        ocrButton.toolTip = L10n("hud.ocr_tooltip")
        ocrButton.bezelStyle = .rounded
        ocrButton.target = self
        ocrButton.action = #selector(ocrClicked)
        addSubview(ocrButton)
        
        historyButton.translatesAutoresizingMaskIntoConstraints = false
        historyButton.title = "📜"
        historyButton.toolTip = L10n("hud.history_tooltip_pro")
        historyButton.bezelStyle = .rounded
        historyButton.target = self
        historyButton.action = #selector(historyClicked)
        addSubview(historyButton)
        
        coffeeButton.translatesAutoresizingMaskIntoConstraints = false
        coffeeButton.title = "☕️"
        coffeeButton.toolTip = L10n("hud.coffee_tooltip")
        coffeeButton.bezelStyle = .rounded
        coffeeButton.target = self
        coffeeButton.action = #selector(coffeeClicked)
        addSubview(coffeeButton)
        
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.title = "⚙"
        settingsButton.bezelStyle = .rounded
        settingsButton.target = self
        settingsButton.action = #selector(settingsClicked)
        addSubview(settingsButton)
        
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastLabel.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        toastLabel.textColor = NSColor.systemGreen
        toastLabel.isHidden = true
        addSubview(toastLabel)
        
        dictionaryLabel.translatesAutoresizingMaskIntoConstraints = false
        dictionaryLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        dictionaryLabel.textColor = NSColor.secondaryLabelColor
        dictionaryLabel.maximumNumberOfLines = 3
        dictionaryLabel.lineBreakMode = .byTruncatingTail
        dictionaryLabel.isSelectable = true
        dictionaryLabel.isHidden = true
        addSubview(dictionaryLabel)
        
        let collapsedConstraint = dictionaryLabel.heightAnchor.constraint(equalToConstant: 0)
        collapsedConstraint.isActive = true
        dictionaryCollapsedConstraint = collapsedConstraint
        
        NSLayoutConstraint.activate([
            targetCardView.bottomAnchor.constraint(equalTo: dictionaryLabel.topAnchor, constant: -4),
            
            dictionaryLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            dictionaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            dictionaryLabel.bottomAnchor.constraint(equalTo: copyButton.topAnchor, constant: -8),
            
            copyButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            copyButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            copyButton.heightAnchor.constraint(equalToConstant: 28),
            
            replaceButton.leadingAnchor.constraint(equalTo: copyButton.trailingAnchor, constant: 8),
            replaceButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            replaceButton.heightAnchor.constraint(equalToConstant: 28),
            
            speakButton.leadingAnchor.constraint(equalTo: replaceButton.trailingAnchor, constant: 8),
            speakButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            speakButton.widthAnchor.constraint(equalToConstant: 32),
            speakButton.heightAnchor.constraint(equalToConstant: 28),
            
            ocrButton.leadingAnchor.constraint(equalTo: speakButton.trailingAnchor, constant: 6),
            ocrButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            ocrButton.widthAnchor.constraint(equalToConstant: 32),
            ocrButton.heightAnchor.constraint(equalToConstant: 28),
            
            historyButton.leadingAnchor.constraint(equalTo: ocrButton.trailingAnchor, constant: 6),
            historyButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            historyButton.widthAnchor.constraint(equalToConstant: 32),
            historyButton.heightAnchor.constraint(equalToConstant: 28),
            
            toastLabel.leadingAnchor.constraint(equalTo: historyButton.trailingAnchor, constant: 8),
            toastLabel.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            
            coffeeButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -6),
            coffeeButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            coffeeButton.widthAnchor.constraint(equalToConstant: 32),
            coffeeButton.heightAnchor.constraint(equalToConstant: 28),
            
            settingsButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            settingsButton.centerYAnchor.constraint(equalTo: copyButton.centerYAnchor),
            settingsButton.widthAnchor.constraint(equalToConstant: 32),
            settingsButton.heightAnchor.constraint(equalToConstant: 28)
        ])
    }
    
    @objc private func coffeeClicked() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(LocalizationManager.donationAddressTRC20, forType: .string)
        showToast(L10n("hud.toast_coffee_copied"))
    }
    
    @objc private func ocrClicked() {
        delegate?.hudContentViewDidRequestOCR(self)
    }
    
    @objc private func historyClicked() {
        showToast(L10n("hud.toast_pro_history"))
    }
    
    private func populateLanguages() {
        sourcePopUp.removeAllItems()
        sourcePopUp.addItem(withTitle: L10n("hud.auto_detect"))
        sourcePopUp.lastItem?.representedObject = nil
        
        targetPopUp.removeAllItems()
        
        let detector = LanguageDetector.shared
        let langs = LanguageDetector.supportedLanguages
        
        for lang in langs {
            let flag = detector.flagEmoji(for: lang)
            let name = detector.localizedName(for: lang)
            let title = "\(flag) \(name)"
            
            sourcePopUp.addItem(withTitle: title)
            sourcePopUp.lastItem?.representedObject = lang
            
            targetPopUp.addItem(withTitle: title)
            targetPopUp.lastItem?.representedObject = lang
        }
    }
    
    // MARK: - Public State Configuration
    
    public func update(
        sourceText: String,
        targetText: String,
        detectedLanguage: String?,
        selectedSourceLanguage: String?,
        selectedTargetLanguage: String,
        statusMessage: String? = nil,
        isCloudFallback: Bool = false,
        dictionaryDefinition: String? = nil,
        updateSource: Bool = true
    ) {
        isUpdatingUI = true
        defer { isUpdatingUI = false }
        
        self.detectedLanguage = detectedLanguage
        
        // Update source text only when not actively editing in sourceTextView
        if updateSource && sourceTextView.string != sourceText {
            let srcAttrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: NSColor.textColor,
                .font: NSFont.systemFont(ofSize: 14)
            ]
            sourceTextView.textStorage?.setAttributedString(NSAttributedString(string: sourceText, attributes: srcAttrs))
        }
        
        // Update target text with proper attributes
        let tgtAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.textColor,
            .font: NSFont.systemFont(ofSize: 15, weight: .medium)
        ]
        targetTextView.textStorage?.setAttributedString(NSAttributedString(string: targetText, attributes: tgtAttrs))
        
        if let def = dictionaryDefinition, !def.isEmpty {
            dictionaryLabel.stringValue = L10n("hud.dictionary_prefix") + def
            dictionaryLabel.isHidden = false
            dictionaryCollapsedConstraint?.isActive = false
        } else {
            dictionaryLabel.stringValue = ""
            dictionaryLabel.isHidden = true
            dictionaryCollapsedConstraint?.isActive = true
        }
        
        if let msg = statusMessage {
            statusLabel.stringValue = msg
            downloadModelButton.isHidden = true
        } else if isCloudFallback {
            statusLabel.stringValue = L10n("hud.cloud_online")
            downloadModelButton.isHidden = false
        } else {
            statusLabel.stringValue = L10n("hud.ane_offline")
            downloadModelButton.isHidden = true
        }
        
        // Update Source PopUp selection
        if let selSrc = selectedSourceLanguage {
            selectItem(in: sourcePopUp, withRepresentedObject: selSrc)
        } else {
            // Auto option
            sourcePopUp.selectItem(at: 0)
            if let detected = detectedLanguage {
                let flag = LanguageDetector.shared.flagEmoji(for: detected)
                let name = LanguageDetector.shared.localizedName(for: detected)
                sourcePopUp.item(at: 0)?.title = "\(L10n("hud.auto_prefix"))\(flag) \(name)"
            } else {
                sourcePopUp.item(at: 0)?.title = L10n("hud.auto_detect")
            }
        }
        
        // Update Target PopUp selection
        selectItem(in: targetPopUp, withRepresentedObject: selectedTargetLanguage)
    }
    
    public func setTranslatingState(isLoading: Bool) {
        if isLoading {
            statusLabel.stringValue = L10n("hud.translating")
            downloadModelButton.isHidden = true
        } else {
            if downloadModelButton.isHidden {
                statusLabel.stringValue = L10n("hud.ane_offline")
            } else {
                statusLabel.stringValue = L10n("hud.cloud_online")
            }
        }
    }
    
    public func showToast(_ message: String) {
        toastLabel.stringValue = message
        toastLabel.isHidden = false
        toastLabel.alphaValue = 1.0
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 1.5
            toastLabel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            DispatchQueue.main.async { [weak self] in
                self?.toastLabel.isHidden = true
                self?.toastLabel.alphaValue = 1.0
            }
        })
    }
    
    public func focusSourceText() {
        window?.makeFirstResponder(sourceTextView)
    }
    
    private func selectItem(in popUp: NSPopUpButton, withRepresentedObject object: String) {
        for item in popUp.itemArray {
            if let rep = item.representedObject as? String, rep == object {
                popUp.select(item)
                return
            }
        }
    }
    
    // MARK: - Actions
    
    @objc private func sourceLanguageChanged() {
        guard !isUpdatingUI else { return }
        let selectedLang = sourcePopUp.selectedItem?.representedObject as? String
        delegate?.hudContentViewDidChangeSourceLanguage(self, newLanguage: selectedLang)
    }
    
    @objc private func targetLanguageChanged() {
        guard !isUpdatingUI else { return }
        if let target = targetPopUp.selectedItem?.representedObject as? String {
            delegate?.hudContentViewDidChangeTargetLanguage(self, newLanguage: target)
        }
    }
    
    @objc private func swapClicked() {
        delegate?.hudContentViewDidRequestSwap(self)
    }
    
    @objc private func closeClicked() {
        delegate?.hudContentViewDidRequestClose(self)
    }
    
    @objc private func sourceCopyClicked() {
        let textToCopy: String
        let range = sourceTextView.selectedRange()
        if range.length > 0, let str = (sourceTextView.string as NSString?)?.substring(with: range) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            textToCopy = trimmed.isEmpty ? sourceTextView.string : trimmed
        } else {
            textToCopy = sourceTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !textToCopy.isEmpty else { return }
        showToast(L10n("hud.toast_copied"))
        delegate?.hudContentViewDidRequestCopy(self, text: textToCopy)
    }
    
    @objc private func targetCopyClicked() {
        let textToCopy: String
        let range = targetTextView.selectedRange()
        if range.length > 0, let str = (targetTextView.string as NSString?)?.substring(with: range) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            textToCopy = trimmed.isEmpty ? targetTextView.string : trimmed
        } else {
            textToCopy = targetTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !textToCopy.isEmpty else { return }
        showToast(L10n("hud.toast_copied"))
        delegate?.hudContentViewDidRequestCopy(self, text: textToCopy)
    }
    
    public func getSmartSelectionText() -> String? {
        let isSourceFirstResponder = (window?.firstResponder === sourceTextView)
        let isTargetFirstResponder = (window?.firstResponder === targetTextView)
        
        if isSourceFirstResponder {
            let range = sourceTextView.selectedRange()
            if range.length > 0, let str = (sourceTextView.string as NSString?)?.substring(with: range) {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        } else if isTargetFirstResponder {
            let range = targetTextView.selectedRange()
            if range.length > 0, let str = (targetTextView.string as NSString?)?.substring(with: range) {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        
        let srcRange = sourceTextView.selectedRange()
        if srcRange.length > 0, let str = (sourceTextView.string as NSString?)?.substring(with: srcRange) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        
        let tgtRange = targetTextView.selectedRange()
        if tgtRange.length > 0, let str = (targetTextView.string as NSString?)?.substring(with: tgtRange) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        
        return nil
    }
    
    public func copySmartSelectionOrTranslation() {
        let textToCopy: String
        if let selected = getSmartSelectionText(), !selected.isEmpty {
            textToCopy = selected
        } else {
            textToCopy = targetTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !textToCopy.isEmpty else { return }
        showToast(L10n("hud.toast_copied"))
        delegate?.hudContentViewDidRequestCopy(self, text: textToCopy)
    }
    
    @objc public func copyClicked() {
        copySmartSelectionOrTranslation()
    }
    
    public var targetText: String {
        return targetTextView.string
    }
    
    private var isReplacingText = false
    
    @objc public func replaceClicked() {
        guard !isReplacingText else { return }
        let text = targetTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        
        isReplacingText = true
        showToast(L10n("hud.toast_replaced"))
        delegate?.hudContentViewDidRequestReplace(self, text: text)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.isReplacingText = false
        }
    }
    
    @objc private func speakClicked() {
        let text = targetTextView.string
        guard !text.isEmpty else { return }
        let lang = (targetPopUp.selectedItem?.representedObject as? String) ?? "en"
        delegate?.hudContentViewDidRequestSpeak(self, text: text, languageCode: lang)
    }
    
    @objc private func settingsClicked() {
        delegate?.hudContentViewDidRequestOpenSettings(self)
    }
}

// MARK: - NSTextViewDelegate
extension HUDContentView: NSTextViewDelegate {
    public func textDidChange(_ notification: Notification) {
        guard !isUpdatingUI else { return }
        let newText = sourceTextView.string
        
        // Debounce text changes (500ms)
        textChangeTimer?.invalidate()
        textChangeTimer = Timer.scheduledTimer(withTimeInterval: 0.50, repeats: false) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.delegate?.hudContentViewDidEditSourceText(self, newText: newText)
            }
        }
    }
}
