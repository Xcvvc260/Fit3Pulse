import Combine
import Foundation

/// Supported in-app languages for instant runtime switching without restarting.
enum AppLanguage: String, CaseIterable, Identifiable {
    case polish = "pl"
    case english = "en"

    var id: String { rawValue }

    var flag: String {
        switch self {
        case .polish: return "🇵🇱"
        case .english: return "🇬🇧"
        }
    }

    var nativeName: String {
        switch self {
        case .polish: return "Polski"
        case .english: return "English"
        }
    }

    var subtitle: String {
        switch self {
        case .polish: return "Pełny interfejs po polsku"
        case .english: return "Full English interface"
        }
    }

    var locale: Locale {
        switch self {
        case .polish: return Locale(identifier: "pl_PL")
        case .english: return Locale(identifier: "en_US_POSIX")
        }
    }
}

/// Manages bilingual localization (PL / EN) and first-launch language selection state.
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()

    private static let languageKey = "fit3pulse.appLanguage"
    private static let hasSelectedKey = "fit3pulse.hasSelectedLanguage"

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
        }
    }

    @Published var hasSelectedLanguage: Bool {
        didSet {
            UserDefaults.standard.set(hasSelectedLanguage, forKey: Self.hasSelectedKey)
        }
    }

    init(userDefaults: UserDefaults = .standard) {
        if let raw = userDefaults.string(forKey: Self.languageKey),
           let saved = AppLanguage(rawValue: raw) {
            self.language = saved
        } else {
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            self.language = preferred.hasPrefix("pl") ? .polish : .english
        }

        self.hasSelectedLanguage = userDefaults.bool(forKey: Self.hasSelectedKey)
    }

    func selectLanguage(_ newLanguage: AppLanguage) {
        language = newLanguage
        hasSelectedLanguage = true
    }

    /// Returns the string matching the currently active app language.
    func t(_ english: String, pl polish: String) -> String {
        Self.translate(language: language, en: english, pl: polish)
    }

    static func translate(language: AppLanguage, en english: String, pl polish: String) -> String {
        switch language {
        case .polish: return polish
        case .english: return english
        }
    }
}
