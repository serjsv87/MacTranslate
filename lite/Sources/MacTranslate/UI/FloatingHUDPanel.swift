import AppKit
import Foundation

@MainActor
public protocol FloatingHUDPanelDelegate: AnyObject {
    func floatingHUDPanelDidDismiss(_ panel: FloatingHUDPanel)
}

/// Floating, non-activating NSPanel for instantaneous HUD display without stealing focus.
public final class FloatingHUDPanel: NSPanel {
    public weak var panelDelegate: FloatingHUDPanelDelegate?
    public let hudContentView: HUDContentView
    
    nonisolated(unsafe) private var globalClickMonitor: Any?
    nonisolated(unsafe) private var resizeObserver: Any?
    
    private static let widthKey = "hudWindowWidth"
    private static let heightKey = "hudWindowHeight"
    private static let defaultWidth: CGFloat = 500
    private static let defaultHeight: CGFloat = 340
    
    public init() {
        let savedWidth = UserDefaults.standard.double(forKey: Self.widthKey)
        let savedHeight = UserDefaults.standard.double(forKey: Self.heightKey)
        let initialWidth = savedWidth >= 440 ? CGFloat(savedWidth) : Self.defaultWidth
        let initialHeight = savedHeight >= 290 ? CGFloat(savedHeight) : Self.defaultHeight
        
        self.hudContentView = HUDContentView(frame: NSRect(x: 0, y: 0, width: initialWidth, height: initialHeight))
        
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: initialWidth, height: initialHeight),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        minSize = NSSize(width: 440, height: 290)
        maxSize = NSSize(width: 1200, height: 900)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = hudContentView
        
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                UserDefaults.standard.set(Double(self.frame.width), forKey: Self.widthKey)
                UserDefaults.standard.set(Double(self.frame.height), forKey: Self.heightKey)
            }
        }
    }
    
    public override var canBecomeKey: Bool {
        return true
    }
    
    public override var canBecomeMain: Bool {
        return false
    }
    
    public override func cancelOperation(_ sender: Any?) {
        dismiss()
    }
    
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // When a text view is focused, let it handle native editing shortcuts (Cmd+A/C/V/X/Z) first.
        if firstResponder is NSTextView {
            if super.performKeyEquivalent(with: event) {
                return true
            }
        }
        
        let isEnter = (event.keyCode == 36 || event.keyCode == 76)
        let hasShift = event.modifierFlags.contains(.shift)
        if isEnter && !hasShift {
            let target = hudContentView.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty {
                hudContentView.replaceClicked()
                return true
            }
        }
        
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isVKey = (event.keyCode == 9 || event.charactersIgnoringModifiers?.lowercased() == "v")
        if isVKey && (flags == .command || flags == .control) && !(firstResponder is NSTextView) {
            let target = hudContentView.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty {
                hudContentView.replaceClicked()
                return true
            }
        }
        
        let isCKey = (event.keyCode == 8 || event.charactersIgnoringModifiers?.lowercased() == "c")
        if isCKey && flags == .command && !(firstResponder is NSTextView) {
            hudContentView.copySmartSelectionOrTranslation()
            return true
        }
        
        return super.performKeyEquivalent(with: event)
    }
    
    public override func keyDown(with event: NSEvent) {
        // Handle Escape
        if event.keyCode == 53 {
            dismiss()
            return
        }
        // Handle Enter / Return
        if (event.keyCode == 36 || event.keyCode == 76) && !event.modifierFlags.contains(.shift) {
            let target = hudContentView.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty {
                hudContentView.replaceClicked()
                return
            }
        }
        super.keyDown(with: event)
    }
    
    /// Positions and presents the panel near the cursor or center of screen.
    public func showNearCursor() {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLoc, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let screenRect = screen.visibleFrame
        
        let savedWidth = UserDefaults.standard.double(forKey: Self.widthKey)
        let savedHeight = UserDefaults.standard.double(forKey: Self.heightKey)
        let desiredWidth = savedWidth >= 440 ? CGFloat(savedWidth) : Self.defaultWidth
        let desiredHeight = savedHeight >= 290 ? CGFloat(savedHeight) : Self.defaultHeight
        
        let panelWidth = min(desiredWidth, screenRect.width - 20)
        let panelHeight = min(desiredHeight, screenRect.height - 20)
        
        // Target position: slightly offset from mouse cursor
        var targetX = mouseLoc.x + 12
        var targetY = mouseLoc.y - panelHeight - 12
        
        // Clamp to screen bounds
        if targetX + panelWidth > screenRect.maxX {
            targetX = screenRect.maxX - panelWidth - 10
        }
        if targetX < screenRect.minX {
            targetX = screenRect.minX + 10
        }
        
        if targetY < screenRect.minY {
            targetY = mouseLoc.y + 20
        }
        if targetY + panelHeight > screenRect.maxY {
            targetY = screenRect.maxY - panelHeight - 10
        }
        
        setFrame(NSRect(x: targetX, y: targetY, width: panelWidth, height: panelHeight), display: true)
        
        makeKeyAndOrderFront(nil)
        makeFirstResponder(nil)
        setupOutsideClickMonitor()
    }
    
    public func dismiss() {
        orderOut(nil)
        removeOutsideClickMonitor()
        panelDelegate?.floatingHUDPanelDidDismiss(self)
    }
    
    private func setupOutsideClickMonitor() {
        removeOutsideClickMonitor()
        
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self else { return }
            Task { @MainActor in
                if PreferencesManager.shared.autoDismissOnBlur {
                    let clickLocation = NSEvent.mouseLocation
                    if !NSPointInRect(clickLocation, self.frame) {
                        self.dismiss()
                    }
                }
            }
        }
    }
    
    private func removeOutsideClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }
    
    deinit {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let observer = resizeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
