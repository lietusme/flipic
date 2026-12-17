import AppKit

/// 统一的照片 RAW / RAW+JPG 格式判定与克制徽标样式（看图窗口、胶片条、工作台宫格与大图共用）
enum RawFormatKind: Equatable {
    case none
    /// 独立 RAW 原片
    case raw
    /// 合并显示 JPG+RAW，当前正在看 RAW
    case pairShowingRaw
    /// 合并显示 JPG+RAW，当前正在看 JPG/HEIC（背后藏着同名 RAW）
    case pairShowingJpg

    static func classify(url: URL, hiddenPartners: [URL]) -> RawFormatKind {
        let curRaw = CleanupUnit.isRaw(url)
        let hasHiddenRaw = hiddenPartners.contains(where: CleanupUnit.isRaw)
        let hasHiddenStill = hiddenPartners.contains { !CleanupUnit.isRaw($0) }
        if curRaw {
            return hasHiddenStill ? .pairShowingRaw : .raw
        }
        return hasHiddenRaw ? .pairShowingJpg : .none
    }

    static let showThumbBadgeKey = "showRawThumbBadge"

    /// 缩略图角落是否显示克制暗底 RAW / R+J 标记（默认关闭，保持缩略图干净无遮挡；可在「设置 › 看图 › 格式角标」按需开启）
    static var showThumbBadge: Bool {
        get { UserDefaults.standard.bool(forKey: showThumbBadgeKey) }
        set { UserDefaults.standard.set(newValue, forKey: showThumbBadgeKey) }
    }

    var isVisible: Bool { self != .none }
    var isCurrentRaw: Bool { self == .raw || self == .pairShowingRaw }
    var isPair: Bool { self == .pairShowingRaw || self == .pairShowingJpg }

    /// 紧凑角标文字（缩略图 / 胶片条）：RAW 或 R+J
    var compactText: String {
        switch self {
        case .none: return ""
        case .raw, .pairShowingRaw: return "RAW"
        case .pairShowingJpg: return "R+J"
        }
    }

    /// 顶部胶囊 / 信息行徽标文字：更直白地区分独立 RAW 与合并对
    var barText: String {
        switch self {
        case .none: return ""
        case .raw: return "RAW"
        case .pairShowingRaw: return "RAW"
        case .pairShowingJpg: return "RAW+JPG"
        }
    }

    /// 统一的克制琥珀色调（暗底上暖金、浅底上暖棕，偏摄影编辑感、不荧光）
    static let rawAmberDark = NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.36, alpha: 1)
    static let rawAmberAdaptive = NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return dark
            ? NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.36, alpha: 1)
            : NSColor(calibratedRed: 0.72, green: 0.45, blue: 0.04, alpha: 1)
    }

    /// 供大图栏 / 单张底栏拼接在文件名后的小胶囊富文本
    static func inlineTag(for kind: RawFormatKind) -> NSAttributedString? {
        guard kind.isCurrentRaw else { return nil }
        return NSAttributedString(
            string: "  RAW",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: rawAmberAdaptive,
            ]
        )
    }

    /// 文件名拼接隐藏搭档扩展名（与工作台保持一致，如 IMG_0001.JPG + CR3）
    static func displayName(url: URL, hiddenPartners: [URL]) -> String {
        let base = url.lastPathComponent
        guard !hiddenPartners.isEmpty else { return base }
        let exts = hiddenPartners.map { $0.pathExtension.uppercased() }.filter { !$0.isEmpty }
        guard !exts.isEmpty else { return base }
        return base + " + " + exts.joined(separator: " + ")
    }
}

/// 缩略图角落用的小型格式 / RAW 角标（用于工作台宫格、工作台胶片条、看图窗口胶片条）
/// 开启「格式彩色角标」时按格式专属底色显示 JPG / PNG / HEIC / ARW / PSD 等；关闭时保持克制暗底 RAW / R+J。
final class RawCornerBadge: NSView {
    private let label = NSTextField(labelWithString: "")
    private var fontSize: CGFloat
    private var showingColorFormat = false

    private let hPad: CGFloat
    private let vPad: CGFloat

    init(fontSize: CGFloat = 9) {
        self.fontSize = fontSize
        self.hPad = fontSize <= 8.5 ? 2.5 : 3.5
        self.vPad = fontSize <= 8.5 ? 0.5 : 1.0
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = fontSize <= 8.5 ? 3.0 : 3.5
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor(calibratedWhite: 0, alpha: 0.66).cgColor
        label.font = .systemFont(ofSize: fontSize, weight: .semibold)
        label.alignment = .center
        label.lineBreakMode = .byClipping
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: hPad),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -hPad),
            label.topAnchor.constraint(equalTo: topAnchor, constant: vPad),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -vPad),
        ])
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 按当前开关状态更新：开启格式彩色角标时显示全格式彩色胶囊，关闭时回退到原 RAW / R+J 微标
    func configure(url: URL?, hiddenPartners: [URL], colorFontSize: CGFloat? = nil) {
        guard let url else {
            showingColorFormat = false
            kind = .none
            isHidden = true
            label.stringValue = ""
            return
        }
        if FormatBadgeStyle.enabled,
           let spec = FormatBadgeStyle.resolve(url: url, hiddenPartners: hiddenPartners, compact: true) {
            showingColorFormat = true
            isHidden = false
            label.stringValue = spec.text
            label.font = .systemFont(ofSize: colorFontSize ?? fontSize, weight: .bold)
            label.textColor = .white
            layer?.backgroundColor = spec.color.withAlphaComponent(0.93).cgColor
            layer?.borderWidth = 0.5
            layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
            invalidateIntrinsicContentSize()
            return
        }
        let wasColor = showingColorFormat
        showingColorFormat = false
        let nextKind = (RawFormatKind.showThumbBadge && !Video.isVideo(url))
            ? RawFormatKind.classify(url: url, hiddenPartners: hiddenPartners)
            : .none
        if wasColor {
            // 强制还原暗底样式（即使 nextKind 与旧 kind 相同）
            applyRawStyle(nextKind)
            kind = nextKind
        } else {
            kind = nextKind
        }
    }

    var kind: RawFormatKind = .none {
        didSet {
            guard !showingColorFormat else { return }
            guard kind != oldValue || isHidden == kind.isVisible else { return }
            applyRawStyle(kind)
        }
    }

    private func applyRawStyle(_ k: RawFormatKind) {
        isHidden = !k.isVisible
        guard k.isVisible else { label.stringValue = ""; return }
        label.font = .systemFont(ofSize: fontSize, weight: .semibold)
        label.stringValue = k.compactText
        label.textColor = k.isCurrentRaw
            ? RawFormatKind.rawAmberDark
            : NSColor(calibratedWhite: 0.94, alpha: 0.92)
        layer?.backgroundColor = NSColor(calibratedWhite: 0, alpha: 0.64).cgColor
        layer?.borderWidth = k.isCurrentRaw ? 0.5 : 0
        layer?.borderColor = k.isCurrentRaw
            ? RawFormatKind.rawAmberDark.withAlphaComponent(0.35).cgColor
            : nil
        invalidateIntrinsicContentSize()
    }

    var text: String { isHidden ? "" : label.stringValue }

    override var intrinsicContentSize: NSSize {
        guard !isHidden else { return .zero }
        let s = label.intrinsicContentSize
        return NSSize(width: ceil(s.width) + hPad * 2, height: ceil(s.height) + vPad * 2)
    }
}

/// 看图窗口顶部文件名胶囊内的 RAW / RAW+JPG 微徽标（有配对搭档时可点击切换 JPG ↔ RAW）
final class RawPillButton: NSButton {
    private let textField = NSTextField(labelWithString: "")
    private var hovered = false { didSet { updateVisuals() } }
    private var hoverArea: NSTrackingArea?
    private(set) var kind: RawFormatKind = .none

    override init(frame: NSRect) {
        super.init(frame: frame)
        title = ""
        image = nil
        imagePosition = .noImage
        isBordered = false
        bezelStyle = .inline
        focusRingType = .none
        refusesFirstResponder = true
        wantsLayer = true
        layer?.cornerRadius = 4.5
        layer?.cornerCurve = .continuous
        textField.font = .systemFont(ofSize: 9.5, weight: .semibold)
        textField.alignment = .center
        textField.lineBreakMode = .byClipping
        textField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textField)
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            textField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            textField.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 15),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(kind: RawFormatKind, ext: String) {
        self.kind = kind
        isHidden = !kind.isVisible
        guard kind.isVisible else {
            textField.stringValue = ""
            toolTip = nil
            isEnabled = false
            return
        }
        textField.stringValue = kind.barText
        isEnabled = kind.isPair
        if kind.isPair {
            let base = L10n.t("tip.switchPair", "点击切换看 JPG / RAW")
            toolTip = Shortcuts.tooltip(base, .switchPair)
        } else {
            let up = ext.uppercased()
            toolTip = up.isEmpty ? "RAW" : L10n.f("tip.rawFormat", "RAW 原片（.%@）", up)
        }
        invalidateIntrinsicContentSize()
        updateVisuals()
    }

    var badgeText: String { isHidden ? "" : textField.stringValue }

    override var intrinsicContentSize: NSSize {
        guard !isHidden else { return .zero }
        return NSSize(width: ceil(textField.intrinsicContentSize.width) + 10, height: 15)
    }

    override func draw(_ dirtyRect: NSRect) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        hovered = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
    }

    private func updateVisuals() {
        if kind.isCurrentRaw {
            textField.textColor = RawFormatKind.rawAmberDark
            let bgAlpha: CGFloat = hovered ? 0.28 : 0.17
            layer?.backgroundColor = RawFormatKind.rawAmberDark.withAlphaComponent(bgAlpha).cgColor
            layer?.borderWidth = 0.5
            layer?.borderColor = RawFormatKind.rawAmberDark.withAlphaComponent(hovered ? 0.6 : 0.38).cgColor
        } else {
            textField.textColor = NSColor.labelColor.withAlphaComponent(0.92)
            layer?.backgroundColor = NSColor.white.withAlphaComponent(hovered ? 0.22 : 0.12).cgColor
            layer?.borderWidth = 0.5
            layer?.borderColor = NSColor.white.withAlphaComponent(hovered ? 0.34 : 0.18).cgColor
        }
    }
}
