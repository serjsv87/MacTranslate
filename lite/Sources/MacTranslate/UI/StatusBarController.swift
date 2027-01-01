import AppKit
import Foundation

@MainActor
public protocol StatusBarControllerDelegate: AnyObject {
    func statusBarControllerDidRequestTranslateClipboard(_ controller: StatusBarController)
    func statusBarControllerDidRequestOCR(_ controller: StatusBarController)
    func statusBarControllerDidRequestSilentOCR(_ controller: StatusBarController)
    func statusBarControllerDidRequestOpenSettings(_ controller: StatusBarController)
    func statusBarControllerDidChangeLanguagePair(_ controller: StatusBarController, primary: String, secondary: String)
}

@MainActor
public final class StatusBarController: NSObject, NSMenuDelegate {
    public weak var delegate: StatusBarControllerDelegate?
    
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    
    public override init() {
        super.init()
        setupStatusItem()
        buildMenu()
        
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
        setupStatusItem()
        buildMenu()
    }
    
    private func setupStatusItem() {
        if let button = statusItem.button {
            button.title = "文/A"
            button.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            button.toolTip = "MacTranslate — \(L10n("hud.ane_offline"))"
        }
        menu.delegate = self
        statusItem.menu = menu
    }
    
    /// Temporarily flashes a brief confirmation badge in the menu bar (used by Silent OCR).
    public func flashFeedback(_ badge: String = "✓ OCR") {
        guard let button = statusItem.button else { return }
        button.title = badge
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            self?.statusItem.button?.title = "文/A"
        }
    }
    
    public func menuWillOpen(_ menu: NSMenu) {
        buildMenu()
    }
    
    public func buildMenu() {
        menu.removeAllItems()
        
        let headerItem = NSMenuItem(title: "MacTranslate v\(UpdateChecker.currentVersion) ⚡", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let translateItem = NSMenuItem(title: L10n("menu.translate_selection"), action: #selector(translateClipboardClicked), keyEquivalent: "t")
        translateItem.target = self
        menu.addItem(translateItem)
        
        let ocrItem = NSMenuItem(title: L10n("menu.screen_ocr"), action: #selector(ocrClicked), keyEquivalent: "s")
        ocrItem.keyEquivalentModifierMask = [.option]
        ocrItem.target = self
        menu.addItem(ocrItem)
        
        let silentOCRItem = NSMenuItem(title: L10n("menu.silent_ocr"), action: #selector(silentOCRClicked), keyEquivalent: "S")
        silentOCRItem.keyEquivalentModifierMask = [.option, .shift]
        silentOCRItem.target = self
        menu.addItem(silentOCRItem)
        
        let historyItem = NSMenuItem(title: L10n("menu.history_anki_lite"), action: #selector(proFeatureClicked), keyEquivalent: "")
        historyItem.target = self
        menu.addItem(historyItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Language Pair Quick Picker
        let pairsMenu = NSMenu()
        let isUkrainian = LocalizationManager.shared.effectiveLanguageCode == "uk"
        let presetPairs: [(String, String, String)] = isUkrainian ? [
            ("uk", "en", "🇺🇦 Українська ⇄ 🇬🇧 English"),
            ("ru", "en", "🇷🇺 Російська ⇄ 🇬🇧 English"),
            ("pl", "en", "🇵🇱 Польська ⇄ 🇬🇧 English"),
            ("de", "en", "🇩🇪 Німецька ⇄ 🇬🇧 English"),
            ("es", "en", "🇪🇸 Іспанська ⇄ 🇬🇧 English"),
            ("fr", "en", "🇫🇷 Французька ⇄ 🇬🇧 English")
        ] : [
            ("uk", "en", "🇺🇦 Ukrainian ⇄ 🇬🇧 English"),
            ("ru", "en", "🇷🇺 Russian ⇄ 🇬🇧 English"),
            ("pl", "en", "🇵🇱 Polish ⇄ 🇬🇧 English"),
            ("de", "en", "🇩🇪 German ⇄ 🇬🇧 English"),
            ("es", "en", "🇪🇸 Spanish ⇄ 🇬🇧 English"),
            ("fr", "en", "🇫🇷 French ⇄ 🇬🇧 English")
        ]
        
        let currentPrimary = PreferencesManager.shared.primaryLanguage
        let currentSecondary = PreferencesManager.shared.secondaryLanguage
        
        for (p, s, title) in presetPairs {
            let item = NSMenuItem(title: title, action: #selector(pairSelected(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = (p, s)
            if p == currentPrimary && s == currentSecondary {
                item.state = .on
            }
            pairsMenu.addItem(item)
        }
        
        let pairSubmenuItem = NSMenuItem(title: L10n("settings.section_rules"), action: nil, keyEquivalent: "")
        pairSubmenuItem.submenu = pairsMenu
        menu.addItem(pairSubmenuItem)
        
        // Hotkey Mode Quick Picker
        let hotkeyMenu = NSMenu()
        let currentMode = PreferencesManager.shared.hotkeyMode
        
        let hotkeyOptions: [(HotkeyMode, String)] = [
            (.doubleCommandC, L10n("settings.hotkey_double_cmd_c")),
            (.doubleControlC, L10n("settings.hotkey_double_ctrl_c")),
            (.alternate, L10n("settings.hotkey_alternate"))
        ]
        
        for (mode, title) in hotkeyOptions {
            let item = NSMenuItem(title: title, action: #selector(hotkeySelected(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode
            if mode == currentMode {
                item.state = .on
            }
            hotkeyMenu.addItem(item)
        }
        
        let hotkeySubmenuItem = NSMenuItem(title: L10n("settings.hotkey_shortcut"), action: nil, keyEquivalent: "")
        hotkeySubmenuItem.submenu = hotkeyMenu
        menu.addItem(hotkeySubmenuItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // Dynamic Permissions Warnings (Only shown if missing!)
        let axTrusted = AccessibilityHelper.isAccessibilityTrusted()
        let screenTrusted = AccessibilityHelper.isScreenRecordingTrusted()
        var hasMissing = false
        
        if !axTrusted {
            hasMissing = true
            let axItem = NSMenuItem(
                title: "⚠ \(L10n("settings.permissions_ax_missing"))",
                action: #selector(openAXClicked),
                keyEquivalent: ""
            )
            axItem.target = self
            menu.addItem(axItem)
        }
        
        if !screenTrusted {
            hasMissing = true
            let screenItem = NSMenuItem(
                title: "⚠ \(L10n("settings.permissions_screen_missing"))",
                action: #selector(openScreenClicked),
                keyEquivalent: ""
            )
            screenItem.target = self
            menu.addItem(screenItem)
        }
        
        if hasMissing {
            menu.addItem(NSMenuItem.separator())
        }
        
        // Settings
        let settingsItem = NSMenuItem(title: L10n("menu.settings"), action: #selector(settingsClicked), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        // Check for updates
        let updateItem = NSMenuItem(title: L10n("menu.check_updates"), action: #selector(checkUpdatesClicked), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)
        
        // Give me coffee (TRC20)
        let coffeeItem = NSMenuItem(title: L10n("menu.coffee"), action: #selector(coffeeClicked), keyEquivalent: "")
        coffeeItem.target = self
        menu.addItem(coffeeItem)
        
        // GitHub Repository
        let githubItem = NSMenuItem(title: L10n("menu.github"), action: #selector(githubClicked), keyEquivalent: "")
        githubItem.target = self
        menu.addItem(githubItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let quitItem = NSMenuItem(title: L10n("menu.quit"), action: #selector(quitClicked), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }
    
    // MARK: - Actions
    
    @objc private func translateClipboardClicked() {
        delegate?.statusBarControllerDidRequestTranslateClipboard(self)
    }
    
    @objc private func ocrClicked() {
        delegate?.statusBarControllerDidRequestOCR(self)
    }
    
    @objc private func silentOCRClicked() {
        delegate?.statusBarControllerDidRequestSilentOCR(self)
    }
    
    @objc private func proFeatureClicked() {
        let alert = NSAlert()
        alert.messageText = L10n("pro.alert_title")
        alert.informativeText = L10n("pro.alert_desc")
        alert.addButton(withTitle: L10n("pro.alert_btn"))
        alert.runModal()
    }
    
    @objc private func settingsClicked() {
        delegate?.statusBarControllerDidRequestOpenSettings(self)
    }
    
    @objc private func checkUpdatesClicked() {
        UpdateChecker.shared.checkForUpdates(force: true, showUpToDateAlert: true)
    }
    
    @objc private func coffeeClicked() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(LocalizationManager.donationAddressTRC20, forType: .string)
        
        let alert = NSAlert()
        alert.messageText = L10n("settings.section_support")
        alert.informativeText = "\(L10n("settings.support_desc"))\n\n\(LocalizationManager.donationAddressTRC20)\n\n\(L10n("settings.support_copied"))"
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    @objc private func githubClicked() {
        if let url = URL(string: "https://github.com/serjsv87/MacTranslate") {
            NSWorkspace.shared.open(url)
        }
    }
    
    @objc private func pairSelected(_ sender: NSMenuItem) {
        if let (p, s) = sender.representedObject as? (String, String) {
            PreferencesManager.shared.primaryLanguage = p
            PreferencesManager.shared.secondaryLanguage = s
            buildMenu()
            delegate?.statusBarControllerDidChangeLanguagePair(self, primary: p, secondary: s)
        }
    }
    
    @objc private func hotkeySelected(_ sender: NSMenuItem) {
        if let mode = sender.representedObject as? HotkeyMode {
            PreferencesManager.shared.hotkeyMode = mode
            HotkeyManager.shared.setMode(mode)
            buildMenu()
        }
    }
    
    @objc private func openAXClicked() {
        AccessibilityHelper.openAccessibilitySettings()
    }
    
    @objc private func openScreenClicked() {
        AccessibilityHelper.openScreenRecordingSettings()
    }
    
    @objc private func quitClicked() {
        NSApp.terminate(nil)
    }
}
