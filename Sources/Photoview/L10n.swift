import Foundation

/// 让 Bundle 按 macOS 的 App 语言（默认跟随系统）选表。源码中的兜底文案是简体中文。
enum L10n {
    private static let english = Bundle.main.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:))

    private static func lookup(_ key: String, in bundle: Bundle, table: String?) -> String? {
        let s = bundle.localizedString(forKey: key, value: nil, table: table)
        return s.isEmpty || s == key ? nil : s
    }

    static func t(_ key: String, _ fallback: String) -> String {
        text(key, fallback, table: nil)
    }

    /// 单个键缺译时 Foundation 不会逐键重试英文表。带格式的文字也必须先选好整条译文再填参数。
    static func text(_ key: String, _ fallback: String, table: String?) -> String {
        if let value = lookup(key, in: .main, table: table) { return AppInfo.branded(value) }
        if Bundle.main.preferredLocalizations.first?.hasPrefix("zh") != true,
           let english, let value = lookup(key, in: english, table: table) {
            return AppInfo.branded(value)
        }
        return AppInfo.branded(fallback)
    }

    /// 某些语言专用的内容（例如微信号）只查当前语言，缺少时隐藏。
    static func optional(_ key: String) -> String? {
        lookup(key, in: .main, table: nil)
    }

    static func f(_ key: String, _ fallback: String, _ args: CVarArg...) -> String {
        String(format: t(key, fallback), arguments: args)
    }
}
