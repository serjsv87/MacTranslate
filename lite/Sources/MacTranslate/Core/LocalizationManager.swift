import Foundation

public enum AppInterfaceLanguage: String, CaseIterable, Codable, Sendable {
    case system = "system"
    case en = "en"
    case uk = "uk"
    
    public var displayName: String {
        switch self {
        case .system: return "System Default"
        case .en: return "English"
        case .uk: return "Українська"
        }
    }
}

public final class LocalizationManager: @unchecked Sendable {
    public static let shared = LocalizationManager()
    public static let languageDidChangeNotification = Notification.Name("MacTranslateAppLanguageDidChangeNotification")
    public static let donationAddressTRC20 = "TByNXKW2VpECVUpTZFUbyo8YGgYsbC1HJV"
    public static let donationNetwork = "USDT (TRC20)"
    
    private let lock = NSLock()
    private var cachedLanguage: AppInterfaceLanguage = .system
    
    private init() {
        self.cachedLanguage = PreferencesManager.shared.appLanguage
    }
    
    public var currentLanguage: AppInterfaceLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return cachedLanguage
        }
        set {
            lock.lock()
            cachedLanguage = newValue
            PreferencesManager.shared.appLanguage = newValue
            lock.unlock()
            
            NotificationCenter.default.post(name: Self.languageDidChangeNotification, object: nil)
        }
    }
    
    /// The effective language code ("en" or "uk")
    public var effectiveLanguageCode: String {
        let lang = currentLanguage
        if lang == .system {
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            if preferred.hasPrefix("uk") {
                return "uk"
            }
            return "en"
        }
        return lang.rawValue
    }
    
    public var currentLocale: Locale {
        return Locale(identifier: effectiveLanguageCode)
    }
    
    public func localized(_ key: String) -> String {
        let lang = effectiveLanguageCode
        if let dict = strings[lang], let val = dict[key] {
            return val
        }
        // Fallback to English
        if let dict = strings["en"], let val = dict[key] {
            return val
        }
        return key
    }
    
    private let strings: [String: [String: String]] = [
        "en": [
            // HUD
            "hud.auto_detect": "Auto-detect",
            "hud.auto_prefix": "Auto: ",
            "hud.ane_offline": "⚡ Apple Neural Engine (offline)",
            "hud.cloud_online": "☁️ Cloud Translation (online)",
            "hud.btn_download_model": "⬇ Download Offline",
            "hud.download_tooltip": "Open macOS settings to download offline language model",
            "hud.translating": "⏳ Translating...",
            "hud.inference": "⏳ Local inference...",
            "hud.type_prompt": "Type text to translate",
            "hud.copy": "Copy [ ⌘C ]",
            "hud.replace": "Paste to App [ ↩ ]",
            "hud.copy_source_tooltip": "Copy original text",
            "hud.copy_target_tooltip": "Copy translation",
            "hud.toast_copied": "Copied! ✓",
            "hud.toast_replaced": "Pasted to App! ✓",
            "hud.speak_tooltip": "Pronounce text",
            "hud.settings_tooltip": "Settings",
            "hud.swap_tooltip": "Swap languages",
            "hud.close_tooltip": "Close",
            "hud.coffee_tooltip": "Give me coffee (TRC20): TByNXKW2VpECVUpTZFUbyo8YGgYsbC1HJV",
            "hud.toast_coffee_copied": "☕️ TRC20 address copied! Thank you!",
            "hud.tone_original": "⚡ Original",
            "hud.tone_business_pro": "💼 Business [PRO]",
            "hud.tone_casual_pro": "💬 Casual [PRO]",
            "hud.tone_grammar_pro": "✍️ Grammar [PRO]",
            "hud.tone_simplify_pro": "✂️ Simplify [PRO]",
            "hud.ocr_tooltip": "Screen OCR Translation (⌥S)",
            "hud.history_tooltip_pro": "Vocabulary & Anki [PRO]",
            "hud.dictionary_prefix": "📖 Dictionary: ",
            "hud.toast_silent_ocr_copied": "📷 OCR text copied! ✓",
            "hud.toast_pro_tones": "⭐️ AI Tone styles are available in MacTranslate Pro ($12/yr)",
            "hud.toast_pro_history": "⭐️ Vocabulary & Anki are available in MacTranslate Pro ($12/yr)",
            
            // Menu Bar
            "menu.header": "MacTranslate ⚡ Apple Neural Engine",
            "menu.translate_selection": "Translate Selection",
            "menu.screen_ocr": "📷 Screen OCR Translation [ ⌥S ]",
            "menu.silent_ocr": "📋 Silent Screenshot OCR [ ⌥⇧S ]",
            "menu.history_anki_lite": "📜 Vocabulary & Anki [PRO]",
            "menu.coffee": "☕️ Give me coffee (TRC20)",
            "menu.settings": "Settings...",
            "menu.github": "GitHub Repository",
            "menu.about": "About MacTranslate",
            "menu.quit": "Quit MacTranslate",
            
            // Pro Upsell
            "pro.alert_title": "Feature available in MacTranslate Pro",
            "pro.alert_desc": "Screen OCR, AI Tone Switcher, History, Anki Vocabulary, and App Profiles are included in the Pro version ($12/year).",
            "pro.alert_btn": "Got it",
            
            // Settings Window
            "settings.title": "MacTranslate Settings",
            "settings.section_general": "General & Interface",
            "settings.section_rules": "Language Pairs & Routing Rules",
            "settings.section_hotkeys": "Shortcuts & Timing",
            "settings.section_behavior": "Behavior & Permissions",
            
            "settings.app_language": "App Language:",
            "settings.primary_lang": "Primary Language:",
            "settings.secondary_lang": "Secondary Language:",
            "settings.fallback_lang": "Fallback Target Language:",
            "settings.fallback_desc": "Used when the detected language matches no rule.",
            
            "settings.rules_header": "Default Translation Pairs (Routing Rules):",
            "settings.rule_if_detected": "When detected:",
            "settings.rule_translate_to": "Translate to:",
            "settings.btn_add_rule": "+ Add New Language Rule",
            
            "settings.hotkey_shortcut": "Trigger Shortcut:",
            "settings.hotkey_double_cmd_c": "Double ⌘C (⌘C+C)",
            "settings.hotkey_double_ctrl_c": "Double ⌃C (⌃C+C)",
            "settings.hotkey_alternate": "Alternate (⌥Space)",
            "settings.hotkey_timing": "Double-tap Timing Window:",
            
            "settings.dismiss_outside": "Dismiss popup when clicking outside",
            "settings.dismiss_on_copy": "Close HUD automatically after copying",
            "settings.replace_directly": "Replace selected text directly on shortcut trigger",
            "settings.show_selection_icon": "Show floating translate icon on mouse selection (opt-in)",
            "settings.show_apple_dictionary": "Show offline Apple Dictionary definition for single words",
            "settings.launch_at_login": "Launch MacTranslate automatically at login",
            
            "settings.permissions_title": "System Permissions (Optional):",
            "settings.permissions_ax_title": "Protection Override / Accessibility (Auto-Paste):",
            "settings.permissions_ax_missing": "Grant Accessibility Permission (Click)",
            "settings.permissions_screen_title": "Screen Recording (Screen OCR):",
            "settings.permissions_screen_missing": "Grant Screen Recording Permission (Click)",
            "settings.permissions_granted": "✓ Granted",
            "settings.permissions_missing": "○ Not enabled (Zero-Permission Mode active)",
            "settings.btn_open_ax": "Open Override Settings",
            "settings.btn_open_screen": "Open Screen Recording Settings",
            "settings.permissions_reset_tip": "💡 Zero-Permission Mode: ⌘C+C, ⌥Space, OCR (⌥S), and Right-Click → Services → Translate work WITHOUT System & App Protection Override. Only grant Override if you want Auto-Paste or the hover icon (on macOS 27.3+, you can pick 'Choose Apps' to allow only specific apps).",
            "settings.btn_open_privacy": "Open Privacy Settings",
            
            // Support / Give me coffee
            "settings.section_support": "☕️ Give me coffee / Support the Project",
            "settings.support_desc": "If you enjoy using MacTranslate, consider supporting its development with a coffee via USDT (TRC20):",
            "settings.btn_copy_trc20": "Copy TRC20 Address",
            "settings.support_copied": "✓ TRC20 Address Copied! Thank you! ☕️",
            
            // Updates & Version
            "menu.check_updates": "Check for Updates...",
            "settings.section_about": "About & Version",
            "settings.version_label": "Version:",
            "settings.btn_check_updates": "Check for Updates",
            "update.new_version_title": "New Version Available",
            "update.new_version_desc": "A new release of MacTranslate is available on GitHub:",
            "update.btn_download": "Download Update",
            "update.btn_later": "Later",
            "update.up_to_date_title": "MacTranslate is Up to Date",
            "update.up_to_date_desc": "You are running the latest version.",
            "update.check_failed_title": "Update Check Failed",
            "update.check_failed_desc": "Could not connect to GitHub. Please check your internet connection."
        ],
        "uk": [
            // HUD
            "hud.auto_detect": "Автовизначення",
            "hud.auto_prefix": "Авто: ",
            "hud.ane_offline": "⚡ Apple Neural Engine (офлайн)",
            "hud.cloud_online": "☁️ Хмарний переклад (онлайн)",
            "hud.btn_download_model": "⬇ Завантажити офлайн",
            "hud.download_tooltip": "Відкрити системні налаштування macOS для завантаження офлайн-мови",
            "hud.translating": "⏳ Перекладаємо...",
            "hud.inference": "⏳ Локальний інференс...",
            "hud.type_prompt": "Введіть текст для перекладу",
            "hud.copy": "Скопіювати [ ⌘C ]",
            "hud.replace": "Вставити [ ↩ ]",
            "hud.copy_source_tooltip": "Скопіювати оригінал",
            "hud.copy_target_tooltip": "Скопіювати переклад",
            "hud.toast_copied": "Скопійовано! ✓",
            "hud.toast_replaced": "Вставлено! ✓",
            "hud.speak_tooltip": "Озвучити текст",
            "hud.settings_tooltip": "Налаштування",
            "hud.swap_tooltip": "Поміняти напрямок",
            "hud.close_tooltip": "Закрити",
            "hud.coffee_tooltip": "Пригостити кавою (TRC20): TByNXKW2VpECVUpTZFUbyo8YGgYsbC1HJV",
            "hud.toast_coffee_copied": "☕️ TRC20 адресу скопійовано! Дякую!",
            "hud.tone_original": "⚡ Оригінал",
            "hud.tone_business_pro": "💼 Діловий [PRO]",
            "hud.tone_casual_pro": "💬 Розмовний [PRO]",
            "hud.tone_grammar_pro": "✍️ Граматика [PRO]",
            "hud.tone_simplify_pro": "✂️ Спростити [PRO]",
            "hud.ocr_tooltip": "Знімок екрана та переклад (⌥S)",
            "hud.history_tooltip_pro": "Словник та Anki [PRO]",
            "hud.dictionary_prefix": "📖 Словник: ",
            "hud.toast_silent_ocr_copied": "📷 Текст з OCR скопійовано! ✓",
            "hud.toast_pro_tones": "⭐️ ШІ-стилі доступні в MacTranslate Pro ($12/рік)",
            "hud.toast_pro_history": "⭐️ Словник та Anki доступні у Pro ($12/рік)",
            
            // Menu Bar
            "menu.header": "MacTranslate ⚡ Apple Neural Engine",
            "menu.translate_selection": "Перекласти виділене",
            "menu.screen_ocr": "📷 Знімок екрана та переклад [ ⌥S ]",
            "menu.silent_ocr": "📋 Тихий OCR у буфер [ ⌥⇧S ]",
            "menu.history_anki_lite": "📜 Словник та Anki [PRO]",
            "menu.coffee": "☕️ Пригостити кавою (TRC20)",
            "menu.settings": "Налаштування...",
            "menu.github": "Репозиторій на GitHub",
            "menu.about": "Про MacTranslate",
            "menu.quit": "Вийти з MacTranslate",
            
            // Pro Upsell
            "pro.alert_title": "Функція доступна в MacTranslate Pro",
            "pro.alert_desc": "Знімок екрана (OCR), ШІ-стилі перекладу, Історія, Словник Anki та профілі додатків входять у Pro-версію ($12/рік).",
            "pro.alert_btn": "Зрозуміло",
            
            // Settings Window
            "settings.title": "Налаштування MacTranslate",
            "settings.section_general": "Загальні та мова інтерфейсу",
            "settings.section_rules": "Пари мов та правила перекладу",
            "settings.section_hotkeys": "Гарячі клавіші та таймінг",
            "settings.section_behavior": "Поведінка та дозволи",
            
            "settings.app_language": "Мова інтерфейсу:",
            "settings.primary_lang": "Основна мова:",
            "settings.secondary_lang": "Друга мова:",
            "settings.fallback_lang": "Мова за замовчуванням (Fallback):",
            "settings.fallback_desc": "Використовується, якщо для розпізнаної мови немає окремого правила.",
            
            "settings.rules_header": "Пари перекладу за замовчуванням (Routing Rules):",
            "settings.rule_if_detected": "Якщо розпізнано:",
            "settings.rule_translate_to": "перекладати на:",
            "settings.btn_add_rule": "+ Додати нове мовне правило",
            
            "settings.hotkey_shortcut": "Швидка клавіша:",
            "settings.hotkey_double_cmd_c": "Подвійний ⌘C (⌘C+C)",
            "settings.hotkey_double_ctrl_c": "Подвійний ⌃C (⌃C+C)",
            "settings.hotkey_alternate": "Альтернативна (⌥Space)",
            "settings.hotkey_timing": "Швидкість подвійного натискання:",
            
            "settings.dismiss_outside": "Закривати вікно при кліку поза ним",
            "settings.dismiss_on_copy": "Закривати вікно після копіювання",
            "settings.replace_directly": "Вставляти переклад одразу замість виділеного",
            "settings.show_selection_icon": "Показувати спливаючу іконку при виділенні мишею",
            "settings.show_apple_dictionary": "Показувати офлайн-словник Apple для окремих слів",
            "settings.launch_at_login": "Запускати MacTranslate автоматично при вході",
            
            "settings.permissions_title": "Системні дозволи (Опціонально):",
            "settings.permissions_ax_title": "Protection Override / Доступ (Автовставка):",
            "settings.permissions_ax_missing": "Надати дозвіл «Універсальний доступ» (Натисніть)",
            "settings.permissions_screen_title": "Запис екрана (Переклад знімка OCR):",
            "settings.permissions_screen_missing": "Надати дозвіл «Запис екрана» (Натисніть)",
            "settings.permissions_granted": "✓ Надано",
            "settings.permissions_missing": "○ Вимкнено (Режим без дозволів активний)",
            "settings.btn_open_ax": "Відкрити Override",
            "settings.btn_open_screen": "Відкрити «Запис екрана»",
            "settings.permissions_reset_tip": "💡 Режим без дозволів: ⌘C+C, ⌥Space, OCR (⌥S) та ПКМ → Служби → Translate працюють БЕЗ System & App Protection Override. Дозвіл потрібен лише для автовставки або спливаючої іконки (у macOS 27.3+ можна обрати 'Choose Apps' лише для окремих програм).",
            "settings.btn_open_privacy": "Відкрити налаштування приватності",
            
            // Support / Give me coffee
            "settings.section_support": "☕️ Give me coffee / Підтримати проєкт",
            "settings.support_desc": "Подобається MacTranslate? Ви можете підтримати розвиток проєкту та пригостити автора кавою через USDT (TRC20):",
            "settings.btn_copy_trc20": "Скопіювати адресу TRC20",
            "settings.support_copied": "✓ Адресу TRC20 скопійовано! Дякуємо за каву! ☕️",
            
            // Updates & Version
            "menu.check_updates": "Перевірити наявність оновлень...",
            "settings.section_about": "Про програму та версія",
            "settings.version_label": "Версія:",
            "settings.btn_check_updates": "Перевірити оновлення",
            "update.new_version_title": "Доступна нова версія",
            "update.new_version_desc": "На GitHub вийшов новий реліз MacTranslate:",
            "update.btn_download": "Завантажити оновлення",
            "update.btn_later": "Пізніше",
            "update.up_to_date_title": "У вас найновіша версія",
            "update.up_to_date_desc": "MacTranslate оновлено до актуальної версії.",
            "update.check_failed_title": "Помилка перевірки оновлень",
            "update.check_failed_desc": "Не вдалося з'єднатися з GitHub. Перевірте підключення до інтернету."
        ]
    ]
}

public func L10n(_ key: String) -> String {
    return LocalizationManager.shared.localized(key)
}
