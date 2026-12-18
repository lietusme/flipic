import AppKit

/// 文字颜色用的最近用色和常用色。与背景纯色选择器共用 CollagePalette，
/// 所以在任何拼图里用过的颜色都会出现在这里，常用色两边通用。
enum CollageColorLibrary {
    static let recentLimit = 10

    /// "#RRGGBB"、"RRGGBB"、"#RGB"、"RGB"，大小写不限，前后空白忽略。非法返回 nil。
    static func parseHex(_ input: String) -> String? { CollagePalette.normalized(input) }

    static var recent: [String] { CollagePalette.colors(CollagePalette.recentKey) }
    static var saved: [String] { CollagePalette.colors(CollagePalette.pinsKey) }

    static func noteUsed(_ hex: String) { CollagePalette.remember(hex) }

    static func save(_ hex: String) {
        guard let value = parseHex(hex), !saved.contains(value) else { return }
        CollagePalette.remember(value, pin: true)
    }

    static func removeSaved(_ hex: String) {
        guard let value = parseHex(hex), saved.contains(value) else { return }
        CollagePalette.remember(value, pin: true)   // 已固定时再次固定即取消
    }
}

/// 一个 16 点的颜色块。单击应用；常用色可右键或按住 Option 点击移除。
final class CollageSwatch: NSView {
    let hex: String
    private let onPick: (String) -> Void
    private let onRemove: ((String) -> Void)?
    private var hovering = false

    init(hex: String, onPick: @escaping (String) -> Void, onRemove: ((String) -> Void)? = nil) {
        self.hex = hex
        self.onPick = onPick
        self.onRemove = onRemove
        super.init(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 18).isActive = true
        heightAnchor.constraint(equalToConstant: 18).isActive = true
        toolTip = onRemove == nil ? hex : hex + "  " + L10n.t("collage.color.removeHint", "右键移除")
        setAccessibilityRole(.button)
        setAccessibilityLabel(hex)
        identifier = NSUserInterfaceItemIdentifier("collage.swatch." + hex)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
        CollageColorHex.color(hex).setFill()
        path.fill()
        (hovering ? NSColor.controlAccentColor : NSColor(white: 1, alpha: 0.28)).setStroke()
        path.lineWidth = hovering ? 1.8 : 1
        path.stroke()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.option), let onRemove { onRemove(hex) } else { onPick(hex) }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard onRemove != nil else { return }
        let menu = NSMenu()
        let item = NSMenuItem(title: L10n.t("collage.color.remove", "移除常用色"), action: #selector(remove), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc private func remove() { onRemove?(hex) }
    override func accessibilityPerformPress() -> Bool { onPick(hex); return true }
}

/// 一行或多行颜色块，每行最多 10 个（242 宽的右栏刚好放下）。
func collageSwatchRows(_ hexes: [String], width: CGFloat, perRow: Int = 10,
                       onPick: @escaping (String) -> Void, onRemove: ((String) -> Void)? = nil) -> NSStackView {
    let column = NSStackView()
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 3
    var index = 0
    while index < hexes.count {
        let row = NSStackView(views: hexes[index..<min(hexes.count, index + perRow)].map {
            CollageSwatch(hex: $0, onPick: onPick, onRemove: onRemove)
        })
        row.spacing = 2
        column.addArrangedSubview(row)
        index += perRow
    }
    return column
}
