import AppKit

/// 和滑杆共用取值范围与提交动作。双击数值输入，回车或失焦提交，Esc 放弃本次输入。
final class CollageNumericField: NSTextField, NSTextFieldDelegate {
    private let limits: ClosedRange<CGFloat>
    private let unit: String
    private var number: CGFloat
    private let commit: (CGFloat) -> Void
    private var typing = false

    init(title: String, value: CGFloat, range: ClosedRange<CGFloat>, unit: String, commit: @escaping (CGFloat) -> Void) {
        self.limits = range
        self.unit = unit
        self.number = value
        self.commit = commit
        super.init(frame: .zero)
        delegate = self
        isBezeled = false
        drawsBackground = false
        isEditable = true
        isSelectable = true
        alignment = .right
        usesSingleLineMode = true
        font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        textColor = .controlAccentColor
        widthAnchor.constraint(equalToConstant: 62).isActive = true
        setAccessibilityLabel(title)
        identifier = NSUserInterfaceItemIdentifier("collage.numeric." + title)
        toolTip = L10n.t("collage.precise.input", "双击输入数值") + "  " + String(Int(range.lowerBound)) + "–" + String(Int(range.upperBound)) + " " + unit
        displayValue(value)
    }

    required init?(coder: NSCoder) { fatalError() }

    func displayValue(_ value: CGFloat) {
        number = value
        stringValue = String(Int(value.rounded())) + " " + unit
    }

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount >= 2 else { return }
        stringValue = String(Int(number.rounded()))
        typing = true
        selectText(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else { return false }
        typing = false
        abortEditing()
        displayValue(number)
        window?.makeFirstResponder(nil)
        return true
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        typing = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        let wasTyping = typing
        let text = ((notification.object as? NSText)?.string ?? stringValue).trimmingCharacters(in: .whitespacesAndNewlines)
        let movement = notification.userInfo?["NSTextMovement"] as? Int
        typing = false
        super.textDidEndEditing(notification)
        guard wasTyping else { return }
        guard movement != NSTextMovement.cancel.rawValue, let n = Int(text) else {
            displayValue(number)
            return
        }
        let v = min(limits.upperBound, max(limits.lowerBound, CGFloat(n)))
        let changed = v != number
        displayValue(v)
        if changed { commit(v) }
    }
}

enum CollageSpacingLink: String, Codable, CaseIterable {
    case margins, gaps, all

    var label: String {
        switch self {
        case .margins: return L10n.t("collage.precise.margins", "外边距")
        case .gaps: return L10n.t("collage.precise.gaps", "内间距")
        case .all: return L10n.t("collage.precise.all", "全部")
        }
    }

    func apply(_ value: CGFloat, to doc: inout CollageDocumentState) {
        let limited = max(0, min(self == .margins ? 240 : 160, value))
        if self != .gaps {
            doc.templateMarginH = limited
            doc.templateMarginV = limited
        }
        if self != .margins {
            doc.templateSpacingH = limited
            doc.templateSpacingV = limited
        }
    }
}
