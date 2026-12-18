import AppKit

/// 画布外（纸外）背景色。只影响编辑时的显示，不进导出。选择存 UserDefaults。
enum CollagePasteboard: Int, CaseIterable {
    case dark, darkGray, gray, lightGray, white

    static let defaultsKey = "collage.pasteboardColor"
    static let didChange = Notification.Name("CollagePasteboardDidChange")

    private static var cached: CollagePasteboard?
    static var current: CollagePasteboard {
        get {
            if let cached { return cached }
            let raw = UserDefaults.standard.object(forKey: defaultsKey) as? Int
            let value = raw.flatMap(CollagePasteboard.init(rawValue:)) ?? .dark
            cached = value
            return value
        }
        set {
            guard newValue != cached || UserDefaults.standard.object(forKey: defaultsKey) == nil else { return }
            cached = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    var title: String {
        switch self {
        case .dark: return L10n.t("collage.pasteboard.dark", "深色（默认）")
        case .darkGray: return L10n.t("collage.pasteboard.darkGray", "深灰")
        case .gray: return L10n.t("collage.pasteboard.gray", "灰色")
        case .lightGray: return L10n.t("collage.pasteboard.lightGray", "浅灰")
        case .white: return L10n.t("collage.pasteboard.white", "白色")
        }
    }

    static var menuTitle: String { L10n.t("collage.pasteboard.menu", "画布外背景") }

    /// 红绿蓝分量（sRGB）。
    var rgb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .dark: return (0.095, 0.098, 0.106)
        case .darkGray: return (0.24, 0.245, 0.255)
        case .gray: return (0.50, 0.50, 0.51)
        case .lightGray: return (0.78, 0.78, 0.79)
        case .white: return (1, 1, 1)
        }
    }

    var cgColor: CGColor {
        let c = rgb
        return CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [c.0, c.1, c.2, 1])!
    }

    /// 亮度偏高时，参考线、边线、提示文字要换成深色描边。
    var isLight: Bool { rgb.1 > 0.6 }

    /// 提示文字在这块底色上的颜色。
    var hintTextColor: NSColor { isLight ? NSColor(white: 0.25, alpha: 0.95) : NSColor(white: 0.68, alpha: 0.92) }

    /// 「画布外背景」子菜单。target 为 nil 时沿响应链找 setPasteboardColor(_:)。
    static func makeMenuItem(target: AnyObject?, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: menuTitle, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: menuTitle)
        for option in allCases {
            let it = NSMenuItem(title: option.title, action: action, keyEquivalent: "")
            it.target = target
            it.tag = option.rawValue
            it.state = option == current ? .on : .off
            sub.addItem(it)
        }
        item.submenu = sub
        return item
    }
}

enum CollagePreviewText {
    static var title: String { L10n.t("collage.preview.title", "预览成品") }
    static var tooltip: String { L10n.t("collage.preview.tip", "预览成品：只显示导出的样子，不显示纸外素材和控制柄 (⌘⇧P)") }
}
