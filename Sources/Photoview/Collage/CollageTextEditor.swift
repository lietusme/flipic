import AppKit

/// 直接嵌入检查器。只在切换选区时重建，输入法组字期间不改变第一响应者。
///
/// 模型是 `doc`。右栏输入框和画布原位编辑框只是它的两个视图：
/// 文字改动从视图读回模型；样式改动先改模型（作用于选中文字或整个文本框），再刷新两个视图。
final class CollageTextEditor: NSStackView, NSTextViewDelegate, NSTextFieldDelegate {
    let input = CollageRichTextView()
    let fontPicker = NSPopUpButton()
    private let face = NSPopUpButton()
    let fontMenu = CollageFontMenuController()
    let size = NSTextField()
    let paragraph = NSTextField()
    let indent = NSTextField()
    let color = NSColorWell()
    let hexField = NSTextField()
    let align = NSSegmentedControl(frame: .zero)
    let widthMode = NSSegmentedControl(frame: .zero)
    let orientationMode = NSSegmentedControl(frame: .zero)
    private(set) var arcField: CollageNumericField?
    private weak var widthLabel: NSTextField?
    private(set) var trackingField: CollageNumericField?
    private let scopeLabel = NSTextField(labelWithString: "")
    private let recentBox = NSStackView()
    private let savedBox = NSStackView()
    private let original: CollageTextLayer
    private(set) var doc: CollageTextLayer
    private var postScriptName: String
    private let done = NSButton(title: L10n.t("collage.text.done", "完成"), target: nil, action: nil)
    private var suppress = false
    private weak var lastActive: NSTextView?
    private var colorRecordTimer: Timer?
    private var panelWidth: CGFloat = 242
    var itemID: UUID?
    var changed = false
    /// 以 "~" 开头的键在 1.5 秒内合并成一步撤销（输入、拖数值），其余每次操作一步。
    var undoKey = "~text"
    var onChange: ((CollageTextLayer) -> Void)?
    var onFinish: ((Bool) -> Void)?
    var onBreakCoalescing: (() -> Void)?
    /// 画布原位编辑框（双击文字时出现）与它的显示比例。
    weak var overlayView: CollageRichTextView? {
        didSet { if overlayView != nil { refreshViews() } }
    }
    var overlayScale: CGFloat = 1

    init(_ value: CollageTextLayer?, width: CGFloat = 242) {
        var model = value ?? CollageTextLayer(text: "", autoWidth: true)
        if value == nil { model.lineWidth = 1600 }
        original = model
        doc = model
        postScriptName = model.fontName
        panelWidth = width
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
        input.isHorizontallyResizable = false
        input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.textContainerInset = NSSize(width: 4, height: 5)
        input.delegate = self
        input.onCancel = { [weak self] in self?.discard() }
        input.onUndo = { [weak self] in self?.onUndoRequest?() }
        input.onRedo = { [weak self] in self?.onRedoRequest?() }
        input.setAccessibilityLabel(L10n.t("collage.edit.textEdit", "编辑文字…"))
        scroll.documentView = input
        addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 84).isActive = true

        scopeLabel.font = .systemFont(ofSize: 10.5)
        scopeLabel.textColor = .secondaryLabelColor
        scopeLabel.lineBreakMode = .byTruncatingTail
        addArrangedSubview(scopeLabel)

        let labelFont = NSFont.systemFont(ofSize: 11.5)
        let sizeLabel = L10n.t("collage.edit.fontSize", "字号")
        let trackingLabel = L10n.t("collage.edit.tracking", "字间距")
        let spacingLabel = L10n.t("collage.edit.spacing", "段落间距")
        let indentLabel = L10n.t("collage.edit.indent", "首行缩进")
        // 对齐数值输入栏。长标签用掉单位右侧的空余空间，字体菜单仍保留完整宽度。
        let longest = [sizeLabel, trackingLabel, spacingLabel, indentLabel].map {
            ceil(($0 as NSString).size(withAttributes: [.font: labelFont]).width) + 4
        }.max() ?? 86
        let numberLabelWidth = min(width - 102, max(86, longest))
        func add(_ name: String, _ control: NSView, _ suffix: String = "") {
            let label = NSTextField(labelWithString: name)
            label.font = labelFont
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = name
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.widthAnchor.constraint(equalToConstant: suffix.isEmpty ? 86 : numberLabelWidth).isActive = true
            let row = NSStackView(views: [label, control])
            (control as? NSControl)?.controlSize = .small
            control.setAccessibilityLabel(name)
            row.spacing = 6
            if !suffix.isEmpty {
                let unit = NSTextField(labelWithString: suffix)
                unit.font = labelFont
                row.addArrangedSubview(unit)
            }
            addArrangedSubview(row)
        }
        fontMenu.attach(to: fontPicker)
        fontMenu.rebuild(selecting: NSFont(name: model.fontName, size: model.fontSize)?.familyName)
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
        let tracker = CollageNumericField(title: trackingLabel, value: model.tracking, range: -50...300, unit: "px",
                                          step: 0.5, decimals: 1, width: 74) { [weak self] value, done in
            guard let self else { return }
            self.setStyle(.tracking(value), key: "~tracking")
            if done { self.onBreakCoalescing?() }
        }
        trackingField = tracker
        add(trackingLabel, tracker, "px")
        number(spacingLabel, paragraph, model.paragraphSpacing)
        number(indentLabel, indent, model.firstLineIndent)

        widthMode.segmentCount = 2
        widthMode.setLabel(L10n.t("collage.text.widthAuto", "自动"), forSegment: 0)
        widthMode.setLabel(L10n.t("collage.text.widthFixed", "固定"), forSegment: 1)
        widthMode.setWidth(64, forSegment: 0)
        widthMode.setWidth(64, forSegment: 1)
        widthMode.selectedSegment = model.autoWidth ? 0 : 1
        widthMode.target = self
        widthMode.action = #selector(widthModeChanged)
        widthMode.toolTip = L10n.t("collage.text.widthHint", "自动：不换行，框随文字变宽。拖文字框左右边柄会变成固定宽度并换行。")
        add(L10n.t("collage.edit.width", "文字宽度"), widthMode)
        widthLabel = (arrangedSubviews.last as? NSStackView)?.arrangedSubviews.first as? NSTextField

        orientationMode.segmentCount = 2
        orientationMode.setLabel(L10n.t("collage.text.orientH", "横排"), forSegment: 0)
        orientationMode.setLabel(L10n.t("collage.text.orientV", "竖排"), forSegment: 1)
        orientationMode.setWidth(64, forSegment: 0)
        orientationMode.setWidth(64, forSegment: 1)
        orientationMode.selectedSegment = model.vertical ? 1 : 0
        orientationMode.target = self
        orientationMode.action = #selector(orientationChanged)
        add(L10n.t("collage.text.orient", "文字方向"), orientationMode)

        let arcLabel = L10n.t("collage.text.arc", "弧形")
        let arcControl = CollageNumericField(title: arcLabel, value: model.arc, range: -100...100, unit: "%",
                                             step: 1, decimals: 0, width: 74) { [weak self] value, done in
            self?.setArc(value, done: done)
        }
        arcField = arcControl
        arcControl.toolTip = L10n.t("collage.text.arcHint", "弧形：正值向上拱，负值向下弯，0 为直排。多行文字按同心弧各排一行。仅横排可用；双击编辑时按直排显示。")
        add(arcLabel, arcControl, "%")

        align.segmentCount = 3
        for (i, symbol) in ["text.alignleft","text.aligncenter","text.alignright"].enumerated() {
            align.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), forSegment: i)
            align.setWidth(38, forSegment: i)
        }
        align.selectedSegment = model.alignment
        align.target = self
        align.action = #selector(alignChanged)
        add(L10n.t("collage.edit.align", "文字对齐"), align)

        // 颜色：色块 + #RRGGBB 输入框
        color.color = CollageColorHex.color(model.colorHex)
        color.widthAnchor.constraint(equalToConstant: 34).isActive = true
        color.target = self
        color.action = #selector(wellChanged)
        color.isContinuous = true
        color.toolTip = L10n.t("collage.color.more", "更多颜色…")
        hexField.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        hexField.stringValue = model.colorHex
        hexField.placeholderString = "#RRGGBB"
        hexField.controlSize = .small
        hexField.delegate = self
        hexField.identifier = NSUserInterfaceItemIdentifier("collage.text.hex")
        hexField.setAccessibilityLabel(L10n.t("collage.color.hex", "色值"))
        hexField.widthAnchor.constraint(equalToConstant: 78).isActive = true
        let colorRow = NSStackView(views: [color, hexField])
        colorRow.spacing = 6
        add(L10n.t("border.color", "颜色"), colorRow)

        let more = NSButton(title: L10n.t("collage.color.more", "更多颜色…"), target: self, action: #selector(openColorPanel))
        more.controlSize = .small
        more.bezelStyle = .inline
        addArrangedSubview(captionRow(L10n.t("collage.color.recent", "最近用过的颜色"), more))
        recentBox.orientation = .vertical
        recentBox.alignment = .leading
        addArrangedSubview(recentBox)
        let save = NSButton(title: L10n.t("collage.color.save", "存为常用色"), target: self, action: #selector(saveCurrentColor))
        save.controlSize = .small
        save.bezelStyle = .inline
        addArrangedSubview(captionRow(L10n.t("collage.color.saved", "常用色"), save))
        savedBox.orientation = .vertical
        savedBox.alignment = .leading
        addArrangedSubview(savedBox)
        rebuildSwatches()

        let cancel = NSButton(title: L10n.t("alert.cancel", "取消"), target: self, action: #selector(discard))
        done.target = self
        done.action = #selector(finish)
        done.isEnabled = !model.text.isEmpty
        done.bezelColor = .controlAccentColor
        let row = NSStackView(views: [cancel, done])
        row.distribution = .fillEqually
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        for b in [cancel, done] { b.controlSize = .small; b.bezelStyle = .rounded }
        addArrangedSubview(row)
        refreshViews()
        updateControlsFromSelection()
    }

    var onUndoRequest: (() -> Void)?
    var onRedoRequest: (() -> Void)?

    private func captionRow(_ title: String, _ button: NSButton) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 10.5)
        label.textColor = .secondaryLabelColor
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [label, spacer, button])
        row.spacing = 4
        row.widthAnchor.constraint(equalToConstant: panelWidth).isActive = true
        return row
    }

    // MARK: 颜色块

    func rebuildSwatches() {
        for box in [recentBox, savedBox] { box.arrangedSubviews.forEach { $0.removeFromSuperview() } }
        let pick: (String) -> Void = { [weak self] hex in
            self?.setStyle(.colorHex(hex), key: "!color-" + UUID().uuidString)
            CollageColorLibrary.noteUsed(hex)
            self?.rebuildSwatches()
        }
        let recent = CollageColorLibrary.recent
        if !recent.isEmpty { recentBox.addArrangedSubview(collageSwatchRows(recent, width: panelWidth, onPick: pick)) }
        let saved = CollageColorLibrary.saved
        if !saved.isEmpty {
            savedBox.addArrangedSubview(collageSwatchRows(saved, width: panelWidth, onPick: pick) { [weak self] hex in
                CollageColorLibrary.removeSaved(hex)
                self?.rebuildSwatches()
            })
        }
    }

    @objc private func saveCurrentColor() {
        CollageColorLibrary.save(currentStyle.colorHex)
        rebuildSwatches()
    }

    @objc private func openColorPanel() {
        color.activate(true)
        NSColorPanel.shared.orderFront(nil)
    }

    @objc private func wellChanged() {
        let hex = CollageColorHex.hex(of: color.color)
        setStyle(.colorHex(hex), key: "~color")
        colorRecordTimer?.invalidate()
        colorRecordTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            CollageColorLibrary.noteUsed(hex)
            self?.rebuildSwatches()
        }
    }

    // MARK: 字体

    private func populateFaces() {
        face.removeAllItems()
        if !fontMenu.isSystemSelected, let family = fontPicker.titleOfSelectedItem {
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
        if fontMenu.isSystemSelected {
            postScriptName = NSFont.systemFont(ofSize: 24, weight: .semibold).fontName
        } else if let font = manager.font(withFamily: family, traits: [], weight: 5, size: 24) {
            postScriptName = font.fontName
        } else if let name = manager.availableMembers(ofFontFamily: family)?.first?.first as? String {
            postScriptName = name
        }
        populateFaces()
        setStyle(.fontName(postScriptName), key: "!font-" + UUID().uuidString)
    }

    @objc private func faceChanged() {
        guard let name = face.selectedItem?.representedObject as? String else { return }
        postScriptName = name
        face.toolTip = face.titleOfSelectedItem
        setStyle(.fontName(name), key: "!face-" + UUID().uuidString)
    }

    @objc private func alignChanged() {
        doc.alignment = align.selectedSegment
        commit(key: "!align-" + UUID().uuidString)
    }

    /// 弧形弯曲度（-100...100）。连续拖动合并成一步撤销。
    func setArc(_ value: CGFloat, done: Bool = true) {
        syncTextFromViews()
        doc.arc = max(-100, min(100, value))
        commit(key: "~arc")
        updateControlsFromSelection()
        if done { onBreakCoalescing?() }
    }

    @objc private func orientationChanged() {
        let vertical = orientationMode.selectedSegment == 1
        guard vertical != doc.vertical else { return }
        syncTextFromViews()
        // 换行范围跟着方向走：固定宽度变成固定列高，反之亦然。
        if vertical { doc.columnHeight = doc.lineWidth; doc.arc = 0 } else { doc.lineWidth = doc.columnHeight }
        doc.vertical = vertical
        commit(key: "!orient-" + UUID().uuidString)
        updateControlsFromSelection()
    }

    @objc private func widthModeChanged() {
        let auto = widthMode.selectedSegment == 0
        guard auto != doc.autoWidth else { return }
        if !auto {
            if doc.vertical { doc.columnHeight = max(doc.maxFontSize, doc.naturalSize.height) }
            else { doc.lineWidth = max(doc.maxFontSize, doc.naturalSize.width) }
        }
        doc.autoWidth = auto
        commit(key: "!width-" + UUID().uuidString)
    }

    // MARK: 范围与样式

    /// 当前操作的文本视图：画布原位编辑优先，其次最后一次点选的视图。
    private var activeTextView: NSTextView {
        if let overlay = overlayView, window?.firstResponder === overlay { return overlay }
        if window?.firstResponder === input { return input }
        if let last = lastActive, last === overlayView || last === input { return last }
        return input
    }

    /// 选中了一部分文字时返回选区；没有选区或选了全部时为 nil（作用于整个文本框）。
    var scopeRange: NSRange? {
        let r = activeTextView.selectedRange()
        return r.length > 0 && r.length < doc.utf16Count ? r : nil
    }

    private var currentStyle: CollageTextLayer.Style {
        scopeRange.map { doc.style(at: $0.location) } ?? doc.baseStyle
    }

    /// 样式作用到选区（或整个文本框），刷新视图并通知画布。
    func setStyle(_ attr: CollageTextLayer.Attr, key: String) {
        syncTextFromViews()
        doc.apply(attr, to: scopeRange)
        if case .fontName(let name) = attr {
            CollageFontLibrary.noteUsed(postScriptName: name)
            fontMenu.rebuildIfRecentChanged()   // 之后 updateControlsFromSelection 会重新选中
        }
        commit(key: key)
        updateControlsFromSelection()
    }

    /// 视图里的文字可能被程序直接改过（如自测写 input.string），先读回模型。
    private func syncTextFromViews() {
        guard !input.hasMarkedText(), input.string != doc.text else { return }
        doc = CollageRichText.layer(from: input.textStorage ?? NSTextStorage(string: input.string), base: doc)
    }

    private func commit(key: String) {
        undoKey = key
        refreshViews()
        update(notify: true)
    }

    func refreshViews(except skip: NSTextView? = nil) {
        var targets: [(NSTextView, Bool)] = [(input, false)]
        if let overlayView { targets.append((overlayView, true)) }
        suppress = true
        defer { suppress = false }
        for (view, isOverlay) in targets where view !== skip && !view.hasMarkedText() {
            let display = isOverlay
                ? CollageRichText.display(doc, scale: overlayScale, clipLines: doc.autoWidth, vertical: doc.vertical)
                : CollageRichText.display(doc, scale: 15 / max(8, doc.fontSize), sizeRange: 9...30)
            let selection = skip?.selectedRange() ?? view.selectedRange()   // 文字是另一个视图改的，选区跟着它
            view.textStorage?.setAttributedString(display)
            let length = view.textStorage?.length ?? 0
            let location = min(selection.location, length)
            view.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
            if !isOverlay {
                let background = CollageRichText.panelBackground(for: doc)
                view.backgroundColor = background
                view.drawsBackground = true
                let light = (background.usingColorSpace(.sRGB)?.redComponent ?? 0) > 0.5
                view.insertionPointColor = light ? .black : .white
            }
        }
    }

    private func updateControlsFromSelection() {
        let style = currentStyle
        suppress = true
        defer { suppress = false }
        postScriptName = style.fontName
        fontMenu.select(family: NSFont(name: style.fontName, size: style.fontSize)?.familyName)
        populateFaces()
        if window?.firstResponder !== size.currentEditor() { size.integerValue = Int(style.fontSize.rounded()) }
        trackingField?.displayValue(style.tracking)
        if hexField.currentEditor() == nil { hexField.stringValue = style.colorHex.uppercased() }
        color.color = CollageColorHex.color(style.colorHex)
        widthMode.selectedSegment = doc.autoWidth ? 0 : 1
        align.selectedSegment = doc.alignment
        orientationMode.selectedSegment = doc.vertical ? 1 : 0
        widthLabel?.stringValue = doc.vertical ? L10n.t("collage.edit.height", "文字高度") : L10n.t("collage.edit.width", "文字宽度")
        let alignSymbols = doc.vertical ? ["align.vertical.top", "align.vertical.center", "align.vertical.bottom"]
                                        : ["text.alignleft", "text.aligncenter", "text.alignright"]
        for (i, symbol) in alignSymbols.enumerated() {
            align.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), forSegment: i)
        }
        widthMode.isEnabled = !doc.isArc
        arcField?.isEnabled = !doc.vertical
        arcField?.alphaValue = doc.vertical ? 0.4 : 1
        arcField?.displayValue(doc.arc)
        scopeLabel.stringValue = scopeRange == nil ? L10n.t("collage.text.scopeAll", "样式作用于整个文本框")
                                                   : L10n.t("collage.text.scopeSel", "样式作用于选中的文字")
    }

    /// 读回当前文字与全部控件。控件值与当前样式不同才写入，所以只改一项不会覆盖其他分段样式。
    func value() -> CollageTextLayer? {
        syncTextFromViews()
        var result = doc
        let scope = scopeRange
        let current = scope.map { result.style(at: $0.location) } ?? result.baseStyle
        if postScriptName != current.fontName { result.apply(.fontName(postScriptName), to: scope) }
        let wantedSize = CGFloat(min(500, max(8, size.integerValue)))
        if wantedSize != current.fontSize.rounded() { result.apply(.fontSize(wantedSize), to: scope) }
        let wantedHex = CollageColorHex.hex(of: color.color)
        if wantedHex != current.colorHex.uppercased() { result.apply(.colorHex(wantedHex), to: scope) }
        if let t = trackingField?.number, t != current.tracking { result.apply(.tracking(t), to: scope) }
        result.alignment = max(0, align.selectedSegment)
        result.paragraphSpacing = CGFloat(min(500, max(0, paragraph.integerValue)))
        result.firstLineIndent = CGFloat(min(700, max(0, indent.integerValue)))
        guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return result
    }

    // MARK: 代理

    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView, !suppress, !view.hasMarkedText() else { return }
        doc = CollageRichText.layer(from: view.textStorage ?? NSTextStorage(), base: doc)
        undoKey = "~text"
        refreshViews(except: view)
        update(notify: true)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !suppress, let view = notification.object as? NSTextView else { return }
        lastActive = view
        updateControlsFromSelection()
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === hexField { return }
        guard Int(field.stringValue) != nil else { return }
        if field === size {
            setStyle(.fontSize(CGFloat(min(500, max(8, size.integerValue)))), key: "~size")
        } else {
            update()
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === hexField { commitHex(); return }
        let limit = field === indent ? 700 : 500
        field.integerValue = min(limit, max(field === size ? 8 : 0, field.integerValue))
        update()
    }

    private func commitHex() {
        guard let hex = CollageColorLibrary.parseHex(hexField.stringValue) else {
            hexField.stringValue = currentStyle.colorHex.uppercased()
            NSSound.beep()
            return
        }
        hexField.stringValue = hex
        color.color = CollageColorHex.color(hex)
        setStyle(.colorHex(hex), key: "!hex-" + UUID().uuidString)
        CollageColorLibrary.noteUsed(hex)
        rebuildSwatches()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if control === hexField, selector == #selector(NSResponder.insertNewline(_:)) { commitHex(); return true }
        return false
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(cancelOperation(_:)) { discard(); return true }
        return false
    }

    /// 读取所有控件并应用（输入数字、直接改控件后调用）。
    @objc func update() { update(notify: true, readControls: true) }

    private func update(notify: Bool, readControls: Bool = false) {
        if readControls {
            guard let value = value() else { done.isEnabled = false; return }
            doc = value
            refreshViews()
        }
        guard !doc.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { done.isEnabled = false; return }
        done.isEnabled = true
        if notify { onChange?(doc) }
    }

    @objc func discard() { onFinish?(false) }
    @objc func finish() {
        for hex in doc.usedColorHexes where hex != original.colorHex.uppercased() { CollageColorLibrary.noteUsed(hex) }
        onFinish?(true)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { color.deactivate(); colorRecordTimer?.invalidate() }
        super.viewWillMove(toWindow: newWindow)
    }
}
