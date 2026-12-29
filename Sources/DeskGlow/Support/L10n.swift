import Foundation
import os

/// 应用内语言选项（可覆盖系统语言）。
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case english = "en"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return L10n.t("跟随系统")
        case .zhHans: return "简体中文"
        case .english: return "English"
        }
    }
}

/// 本地化辅助：`L10n.t("sidebar.library")` 从 Localizable.strings 取当前语言文案，
/// 找不到 key 时原样返回 key（开发期可见）。
///
/// 支持应用内切换语言：`L10n.setLanguage(_:)` 会覆盖系统语言选择，
/// 并按目标语言直接从 app 包里的 `xx.lproj/Localizable.strings` 读取。
enum L10n {
    private static let languageKey = "DeskGlowLanguageOverride"
    private static let translations = OSAllocatedUnfairLock(initialState: loadTable(for: resolvedLanguageCode()))

    static var currentLanguage: AppLanguage {
        guard let raw = UserDefaults.standard.string(forKey: languageKey),
              let lang = AppLanguage(rawValue: raw) else { return .system }
        return lang
    }

    /// 解析出实际使用的语言代码（zh-Hans / en）。
    static func resolvedLanguageCode() -> String {
        let language = currentLanguage
        switch language {
        case .zhHans: return "zh-Hans"
        case .english: return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "zh-Hans"
            return preferred.lowercased().hasPrefix("zh") ? "zh-Hans" : "en"
        }
    }

    /// 启动时调用：初始化语言表。
    static func bootstrap() {
        let next = loadTable(for: resolvedLanguageCode())
        translations.withLock { $0 = next }
    }

    /// 切换应用内语言（.system 表示跟随系统）。返回是否发生变化。
    @discardableResult
    static func setLanguage(_ language: AppLanguage) -> Bool {
        let previous = resolvedLanguageCode()
        if language == .system {
            UserDefaults.standard.removeObject(forKey: languageKey)
        } else {
            UserDefaults.standard.set(language.rawValue, forKey: languageKey)
        }
        bootstrap()
        return previous != resolvedLanguageCode()
    }

    static func t(_ key: String) -> String {
        if let value = lookup(key) { return value }
        return NSLocalizedString(key, comment: "")
    }

    static func t(_ key: String, _ args: CVarArg...) -> String {
        let format = lookup(key) ?? NSLocalizedString(key, comment: "")
        return String(format: format, arguments: args)
    }

    /// 从当前语言的 Localizable.strings 读取；读取失败时回退到系统本地化。
    private static func lookup(_ key: String) -> String? {
        translations.withLock { $0[key] }
    }

    private static func loadTable(for code: String) -> [String: String] {
        guard let path = Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: code),
              let dict = NSDictionary(contentsOfFile: path) as? [String: String] else {
            return [:]
        }
        return dict
    }
}
