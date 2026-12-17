import AppKit
import CoreText

/// 以输出像素排字，保留原始文字和段落属性。画面缩放与成品盒复用不栅格化文字。
struct CollageTextLayer: Equatable, Codable {
    var text: String
    var fontName: String = NSFont.systemFont(ofSize: 72, weight: .semibold).fontName
    var fontSize: CGFloat = 72
    var colorHex: String = "#222222"
    var paragraphSpacing: CGFloat = 16
    var firstLineIndent: CGFloat = 0
    var alignment: Int = 1
    var lineWidth: CGFloat = 1600

    private func typesetter() -> CTFramesetter {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment == 1 ? .center : (alignment == 2 ? .right : .left)
        paragraph.paragraphSpacing = paragraphSpacing
        paragraph.firstLineHeadIndent = firstLineIndent
        let font = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let source = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: CollageColorHex.color(colorHex), .paragraphStyle: paragraph
        ])
        return CTFramesetterCreateWithAttributedString(source)
    }

    private func size(_ setter: CTFramesetter) -> CGSize {
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil,
            CGSize(width: lineWidth, height: .greatestFiniteMagnitude), nil)
        return CGSize(width: lineWidth, height: max(ceil(fit.height + fontSize * 0.25), ceil(fontSize * 1.45)))
    }

    var naturalSize: CGSize { size(typesetter()) }

    func draw(in ctx: CGContext, rect: CGRect) {
        let setter = typesetter()
        let natural = size(setter)
        let scale = min(rect.width / natural.width, rect.height / natural.height)
        guard scale > 0 else { return }
        ctx.saveGState()
        ctx.translateBy(x: rect.midX - natural.width * scale / 2, y: rect.midY - natural.height * scale / 2)
        ctx.scaleBy(x: scale, y: scale)
        let oldMatrix = ctx.textMatrix
        ctx.textMatrix = .identity
        let path = CGPath(rect: CGRect(origin: .zero, size: natural), transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), path, nil), ctx)
        ctx.textMatrix = oldMatrix
        ctx.restoreGState()
    }
}

final class CollageTextEditor {
    let alert = NSAlert()
    let input = NSTextView()
    private let font = NSPopUpButton()
    private let size = NSTextField()
    private let spacing = NSTextField()
    private let indent = NSTextField()
    private let color = NSColorWell()
    private let align = NSSegmentedControl(frame: .zero)
    private let original: CollageTextLayer

    init(_ value: CollageTextLayer?) {
        let model = value ?? CollageTextLayer(text: "")
        original = model
        alert.messageText = value == nil ? L10n.t("collage.edit.textAdd", "添加文字…") : L10n.t("collage.edit.textEdit", "编辑文字…")
        alert.addButton(withTitle: L10n.t("collage.local.apply", "套用"))
        alert.addButton(withTitle: L10n.t("alert.cancel", "取消"))
        let form = NSStackView()
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 12
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 385, height: 120))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        input.frame = NSRect(origin: .zero, size: scroll.contentSize)
        input.isRichText = false
        input.isHorizontallyResizable = false
        input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.textContainerInset = NSSize(width: 6, height: 6)
        input.string = model.text
        input.isAutomaticQuoteSubstitutionEnabled = false
        input.font = .systemFont(ofSize: 16)
        input.allowsUndo = true
        scroll.documentView = input
        form.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalToConstant: 385).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 120).isActive = true

        func add(_ name: String, _ control: NSView, _ suffix: String = "") {
            let label = NSTextField(labelWithString: name)
            label.font = .systemFont(ofSize: 12)
            label.widthAnchor.constraint(equalToConstant: 158).isActive = true
            let row = NSStackView(views: [label, control])
            row.orientation = .horizontal
            row.spacing = 7
            if !suffix.isEmpty { row.addArrangedSubview(NSTextField(labelWithString: suffix)) }
            form.addArrangedSubview(row)
        }
        let families = NSFontManager.shared.availableFontFamilies.sorted()
        font.addItems(withTitles: families)
        if let name = NSFont(name: model.fontName, size: model.fontSize)?.familyName, families.contains(name) {
            font.selectItem(withTitle: name)
        } else {
            font.insertItem(withTitle: L10n.t("collage.edit.systemFont", "系统字体"), at: 0)
            font.selectItem(at: 0)
        }
        font.widthAnchor.constraint(equalToConstant: 213).isActive = true
        add(L10n.t("wm.f.font", "字体"), font)
        func number(_ label: String, _ field: NSTextField, _ value: CGFloat, _ range: ClosedRange<Int>) {
            field.integerValue = Int(value)
            field.widthAnchor.constraint(equalToConstant: 74).isActive = true
            let formatter = NumberFormatter()
            formatter.allowsFloats = false
            formatter.minimum = NSNumber(value: range.lowerBound)
            formatter.maximum = NSNumber(value: range.upperBound)
            field.formatter = formatter
            add(label, field, "px")
        }
        number(L10n.t("collage.edit.fontSize", "字号"), size, model.fontSize, 8...500)
        number(L10n.t("collage.edit.spacing", "段落间距"), spacing, model.paragraphSpacing, 0...500)
        number(L10n.t("collage.edit.indent", "首行缩进"), indent, model.firstLineIndent, 0...700)
        align.segmentCount = 3
        for (i, symbol) in ["text.alignleft","text.aligncenter","text.alignright"].enumerated() {
            align.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), forSegment: i)
            align.setWidth(40, forSegment: i)
        }
        align.selectedSegment = model.alignment
        add(L10n.t("collage.edit.align", "文字对齐"), align)
        color.color = CollageColorHex.color(model.colorHex)
        color.widthAnchor.constraint(equalToConstant: 72).isActive = true
        add(L10n.t("border.color", "颜色"), color)
        form.frame.size = form.fittingSize
        alert.accessoryView = form
        alert.window.initialFirstResponder = input
    }

    func value() -> CollageTextLayer? {
        guard !input.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var result = original
        result.text = input.string
        if let family = font.titleOfSelectedItem, family != NSFont(name: original.fontName, size: original.fontSize)?.familyName,
           let selected = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 24) {
            result.fontName = selected.fontName
        }
        result.fontSize = CGFloat(min(500, max(8, size.integerValue)))
        result.colorHex = CollageColorHex.hex(of: color.color)
        result.alignment = align.selectedSegment
        result.paragraphSpacing = CGFloat(min(500, max(0, spacing.integerValue)))
        result.firstLineIndent = CGFloat(min(700, max(0, indent.integerValue)))
        return result
    }

    func show(on window: NSWindow, apply: @escaping (CollageTextLayer) -> Void) {
        alert.beginSheetModal(for: window) { [self] response in
            color.deactivate()
            if response == .alertFirstButtonReturn, let text = value() { apply(text) }
        }
    }
}
