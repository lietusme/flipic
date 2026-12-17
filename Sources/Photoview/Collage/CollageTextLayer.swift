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

/// 直接嵌入检查器。只在切换选区时重建，输入法组字期间不改变第一响应者。
final class CollageTextEditor: NSStackView, NSTextViewDelegate, NSTextFieldDelegate {
    let input = NSTextView()
    let fontPicker = NSPopUpButton()
    private let face = NSPopUpButton()
    let size = NSTextField()
    let paragraph = NSTextField()
    let indent = NSTextField()
    let color = NSColorWell()
    let align = NSSegmentedControl(frame: .zero)
    private let original: CollageTextLayer
    private var postScriptName: String
    private let done = NSButton(title: L10n.t("collage.text.done", "完成"), target: nil, action: nil)
    var itemID: UUID?
    var changed = false
    var onChange: ((CollageTextLayer) -> Void)?
    var onFinish: ((Bool) -> Void)?

    init(_ value: CollageTextLayer?, width: CGFloat = 242) {
        let model = value ?? CollageTextLayer(text: "")
        original = model
        postScriptName = model.fontName
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        configure(width, model)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func configure(_ width: CGFloat, _ model: CollageTextLayer) {
        spacing = 7
        widthAnchor.constraint(equalToConstant: width).isActive = true
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: 84))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        input.frame = NSRect(origin: .zero, size: scroll.contentSize)
        input.isRichText = false
        input.isHorizontallyResizable = false
        input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.textContainerInset = NSSize(width: 4, height: 5)
        input.string = model.text
        input.isAutomaticQuoteSubstitutionEnabled = false
        input.font = .systemFont(ofSize: 14)
        input.allowsUndo = true
        input.delegate = self
        input.setAccessibilityLabel(L10n.t("collage.edit.textEdit", "编辑文字…"))
        scroll.documentView = input
        addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 84).isActive = true

        let labelFont = NSFont.systemFont(ofSize: 11.5)
        let sizeLabel = L10n.t("collage.edit.fontSize", "字号")
        let spacingLabel = L10n.t("collage.edit.spacing", "段落间距")
        let indentLabel = L10n.t("collage.edit.indent", "首行缩进")
        // 对齐数值输入栏。长标签用掉单位右侧的空余空间，字体菜单仍保留完整宽度。
        let longest = [sizeLabel, spacingLabel, indentLabel].map {
            ceil(($0 as NSString).size(withAttributes: [.font: labelFont]).width) + 4
        }.max() ?? 86
        let numberLabelWidth = min(width - 102, max(86, longest))
        func add(_ name: String, _ control: NSControl, _ suffix: String = "") {
            let label = NSTextField(labelWithString: name)
            label.font = labelFont
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = name
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.widthAnchor.constraint(equalToConstant: suffix.isEmpty ? 86 : numberLabelWidth).isActive = true
            let row = NSStackView(views: [label, control])
            control.controlSize = .small
            control.setAccessibilityLabel(name)
            row.spacing = 6
            if !suffix.isEmpty {
                let unit = NSTextField(labelWithString: suffix)
                unit.font = labelFont
                row.addArrangedSubview(unit)
            }
            addArrangedSubview(row)
        }
        let manager = NSFontManager.shared
        let families = manager.availableFontFamilies.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        fontPicker.addItem(withTitle: L10n.t("collage.edit.systemFont", "系统字体"))
        fontPicker.addItems(withTitles: families)
        if let family = NSFont(name: model.fontName, size: model.fontSize)?.familyName, families.contains(family) {
            fontPicker.selectItem(withTitle: family)
        }
        fontPicker.target = self
        fontPicker.action = #selector(familyChanged)
        face.target = self
        face.action = #selector(faceChanged)
        for popup in [fontPicker, face] {
            popup.widthAnchor.constraint(equalToConstant: width-92).isActive = true
            popup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            popup.cell?.lineBreakMode = .byTruncatingTail
        }
        populateFaces()
        add(L10n.t("wm.f.font", "字体"), fontPicker)
        add(L10n.t("collage.text.face", "字形"), face)

        func number(_ name: String, _ field: NSTextField, _ v: CGFloat) {
            field.integerValue = Int(v)
            field.widthAnchor.constraint(equalToConstant: 74).isActive = true
            field.delegate = self
            add(name, field, "px")
        }
        number(sizeLabel, size, model.fontSize)
        number(spacingLabel, paragraph, model.paragraphSpacing)
        number(indentLabel, indent, model.firstLineIndent)
        align.segmentCount = 3
        for (i, symbol) in ["text.alignleft","text.aligncenter","text.alignright"].enumerated() {
            align.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), forSegment: i)
            align.setWidth(38, forSegment: i)
        }
        align.selectedSegment = model.alignment
        align.target = self
        align.action = #selector(update)
        add(L10n.t("collage.edit.align", "文字对齐"), align)
        color.color = CollageColorHex.color(model.colorHex)
        color.widthAnchor.constraint(equalToConstant: 74).isActive = true
        color.target = self
        color.action = #selector(update)
        color.isContinuous = true
        add(L10n.t("border.color", "颜色"), color)
        let cancel = NSButton(title: L10n.t("alert.cancel", "取消"), target: self, action: #selector(discard))
        done.target = self
        done.action = #selector(finish)
        done.isEnabled = !input.string.isEmpty
        done.bezelColor = .controlAccentColor
        let row = NSStackView(views: [cancel, done])
        row.distribution = .fillEqually
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        for b in [cancel, done] { b.controlSize = .small; b.bezelStyle = .rounded }
        addArrangedSubview(row)
    }

    private func populateFaces() {
        face.removeAllItems()
        if fontPicker.indexOfSelectedItem > 0, let family = fontPicker.titleOfSelectedItem {
            for member in NSFontManager.shared.availableMembers(ofFontFamily: family) ?? [] {
                guard let name = member.first as? String,
                      let font = NSFont(name: name, size: 14) else { continue }
                let title = member.count > 1 ? member[1] as? String : nil
                face.addItem(withTitle: title ?? font.displayName ?? name)
                face.lastItem?.representedObject = name
            }
        }
        if let item = face.itemArray.first(where: { $0.representedObject as? String == postScriptName }) {
            face.select(item)
        } else {
            let font = NSFont(name: postScriptName, size: 14)
            let style = font?.fontDescriptor.object(forKey: .face) as? String
            face.insertItem(withTitle: style ?? font?.displayName ?? postScriptName, at: 0)
            face.item(at: 0)?.representedObject = postScriptName
            face.selectItem(at: 0)
        }
        face.isEnabled = face.numberOfItems > 1
        fontPicker.toolTip = fontPicker.titleOfSelectedItem
        face.toolTip = face.titleOfSelectedItem
    }

    @objc private func familyChanged() {
        let family = fontPicker.titleOfSelectedItem ?? ""
        let manager = NSFontManager.shared
        if fontPicker.indexOfSelectedItem == 0 {
            postScriptName = NSFont.systemFont(ofSize: 24, weight: .semibold).fontName
        } else if let font = manager.font(withFamily: family, traits: [], weight: 5, size: 24) {
            postScriptName = font.fontName
        } else if let name = manager.availableMembers(ofFontFamily: family)?.first?.first as? String {
            postScriptName = name
        }
        populateFaces()
        update()
    }

    @objc private func faceChanged() {
        guard let name = face.selectedItem?.representedObject as? String else { return }
        postScriptName = name
        face.toolTip = face.titleOfSelectedItem
        update()
    }

    func value() -> CollageTextLayer? {
        guard !input.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var result = original
        result.text = input.string
        result.fontName = postScriptName
        result.fontSize = CGFloat(min(500, max(8, size.integerValue)))
        result.colorHex = CollageColorHex.hex(of: color.color)
        result.alignment = align.selectedSegment
        result.paragraphSpacing = CGFloat(min(500, max(0, paragraph.integerValue)))
        result.firstLineIndent = CGFloat(min(700, max(0, indent.integerValue)))
        return result
    }

    func textDidChange(_ notification: Notification) {
        if !input.hasMarkedText() { update() }
    }
    func controlTextDidChange(_ notification: Notification) {
        if let field = notification.object as? NSTextField, Int(field.stringValue) != nil { update() }
    }
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let limit = field === indent ? 700 : 500
        field.integerValue = min(limit, max(field === size ? 8 : 0, field.integerValue))
        update()
    }
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(cancelOperation(_:)) { discard(); return true }
        return false
    }
    @objc func update() {
        guard let value = value() else { done.isEnabled = false; return }
        done.isEnabled = true
        onChange?(value)
    }
    @objc func discard() { onFinish?(false) }
    @objc func finish() { onFinish?(true) }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { color.deactivate() }
        super.viewWillMove(toWindow: newWindow)
    }
}
