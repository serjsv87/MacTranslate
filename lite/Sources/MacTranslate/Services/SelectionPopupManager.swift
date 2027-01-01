import AppKit
import Foundation

/// Optional floating lookup icon (`文/A`) that appears near the cursor after selecting text with the mouse.
/// Strictly opt-in (`PreferencesManager.shared.showSelectionIcon`, default `false`).
@MainActor
public final class SelectionPopupManager: NSObject {
    public static let shared = SelectionPopupManager()
    
    public var onTranslateRequested: ((String) -> Void)?
    
    private var panel: NSPanel?
    private var button: NSButton?
    private var mouseDownMonitor: Any?
    private var mouseUpMonitor: Any?
    private var dismissMonitor: Any?
    private var autoDismissTimer: Timer?
    private var mouseDownLocation: NSPoint?
    private var lastMouseUpTime: TimeInterval = 0
    private var pendingText: String?
    
    /// Sensitive or internal apps where the hover icon should never appear.
    private static let excludedBundleIds: Set<String> = [
        "com.mactranslate.app",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.apple.keychainaccess",
        "com.bitwarden.desktop"
    ]
    
    private override init() {
        super.init()
    }
    
    public func syncWithPreferences() {
        if PreferencesManager.shared.showSelectionIcon {
            start()
        } else {
            stop()
        }
    }
    
    public func start() {
        stop()
        
        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleGlobalMouseDown()
            }
        }
        
        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            let clickCount = event.clickCount
            Task { @MainActor [weak self] in
                self?.handleGlobalMouseUp(clickCount: clickCount)
            }
        }
        
        dismissMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .scrollWheel, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }
    }
    
    public func stop() {
        if let m = mouseDownMonitor { NSEvent.removeMonitor(m); mouseDownMonitor = nil }
        if let m = mouseUpMonitor { NSEvent.removeMonitor(m); mouseUpMonitor = nil }
        if let m = dismissMonitor { NSEvent.removeMonitor(m); dismissMonitor = nil }
        dismiss()
    }
    
    public func dismiss() {
        autoDismissTimer?.invalidate()
        autoDismissTimer = nil
        pendingText = nil
        panel?.orderOut(nil)
    }
    
    private func handleGlobalMouseDown() {
        let loc = NSEvent.mouseLocation
        mouseDownLocation = loc
        if let panel = panel, panel.isVisible, !panel.frame.contains(loc) {
            dismiss()
        }
    }
    
    private func handleGlobalMouseUp(clickCount: Int) {
        guard PreferencesManager.shared.showSelectionIcon else { return }
        
        let currentLoc = NSEvent.mouseLocation
        let dragged: Bool
        if let downLoc = mouseDownLocation {
            let dx = currentLoc.x - downLoc.x
            let dy = currentLoc.y - downLoc.y
            dragged = hypot(dx, dy) > 8.0
        } else {
            dragged = false
        }
        mouseDownLocation = nil
        
        guard dragged || clickCount >= 2 else { return }
        
        // Ignore excluded apps (MacTranslate itself, password managers)
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           let bundleId = frontApp.bundleIdentifier,
           Self.excludedBundleIds.contains(bundleId) {
            return
        }
        
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMouseUpTime < 0.15 { return }
        lastMouseUpTime = now
        
        // Give the target app ~80ms to finalize its selection, then read non-destructively (AX / Safari AppleScript)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self = self, PreferencesManager.shared.showSelectionIcon else { return }
            
            let text = ClipboardService.shared.getSelectedTextNonDestructively()
            guard let clean = text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  clean.count >= 2 else {
                return
            }
            self.showIcon(near: currentLoc, text: clean)
        }
    }
    
    private func showIcon(near point: NSPoint, text: String) {
        pendingText = text
        ensurePanel()
        guard let panel = panel else { return }
        
        let size = NSSize(width: 34, height: 28)
        var origin = NSPoint(x: point.x + 10, y: point.y + 10)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX + 6), visible.maxX - size.width - 6)
            origin.y = min(max(origin.y, visible.minY + 6), visible.maxY - size.height - 6)
        }
        
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        
        autoDismissTimer?.invalidate()
        autoDismissTimer = Timer.scheduledTimer(withTimeInterval: 4.5, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }
    }
    
    private func ensurePanel() {
        guard panel == nil else { return }
        
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 34, height: 28),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        
        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 34, height: 28))
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 8
        bg.layer?.borderWidth = 1
        bg.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        
        let btn = NSButton(frame: bg.bounds)
        btn.title = "文"
        btn.font = NSFont.systemFont(ofSize: 13, weight: .bold)
        btn.isBordered = false
        btn.target = self
        btn.action = #selector(iconClicked)
        btn.toolTip = L10n("menu.translate_selection")
        bg.addSubview(btn)
        
        p.contentView = bg
        self.panel = p
        self.button = btn
    }
    
    @objc private func iconClicked() {
        guard let text = pendingText else {
            dismiss()
            return
        }
        dismiss()
        onTranslateRequested?(text)
    }
}
