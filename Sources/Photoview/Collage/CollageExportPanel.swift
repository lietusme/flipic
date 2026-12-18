import AppKit
import UniformTypeIdentifiers

/// 棋盘只绘制在输出矩形之内，预览之外的留空不属于文件。
final class CollageOutputPreview: NSView {
    var image: CGImage? { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        guard let image, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let factor = min((bounds.width - 10) / w, (bounds.height - 10) / h)
        guard factor > 0 else { return }
        let rect = CGRect(x: bounds.midX - w * factor / 2, y: bounds.midY - h * factor / 2,
                          width: w * factor, height: h * factor).integral
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.setFillColor(CGColor(gray: 0.94, alpha: 1))
        ctx.fill(rect)
        ctx.setFillColor(CGColor(gray: 0.72, alpha: 1))
        for row in 0...Int(rect.height / 6) {
            for col in stride(from: row % 2, through: Int(rect.width / 6), by: 2) {
                ctx.fill(CGRect(x: rect.minX + CGFloat(col * 6), y: rect.minY + CGFloat(row * 6), width: 6, height: 6))
            }
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        ctx.restoreGState()
    }
}

/// 一个面板只使用打开时的文档、图层顺序和选区快照。
final class CollageExportPanel: NSObject, NSTextFieldDelegate, NSOpenSavePanelDelegate {
    let panel = NSSavePanel()
    let formatPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let scalePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let rangePicker: NSSegmentedControl
    let preview = CollageOutputPreview()
    let dimensions = NSTextField(labelWithString: "")
    let widthField = NSTextField(string: "")
    let heightField = NSTextField(string: "")
    let transparent = NSButton(checkboxWithTitle: L10n.t("collage.flow.clear", "透明背景"), target: nil, action: nil)
    let addToBox = NSButton(checkboxWithTitle: L10n.t("collage.btn.saveToBox", "存入成品盒"), target: nil, action: nil)
    private let sourceState: CollageDocumentState
    private let selection: [CollageItem]?
    private var clearPage: Bool
    private var clearSelection = true
    private var generatedStem = ""
    private let stamp: String
    private var generation = 0
    private var widthDrivesSize = true
    private(set) var targetSize: CGSize?
    private(set) var validSize = true
    private let renderQueue = OperationQueue()

    var usesSelection: Bool { selection != nil && rangePicker.selectedSegment == 0 }
    var format: CollageRenderer.ExportFormat {
        CollageRenderer.ExportFormat(rawValue: formatPopup.indexOfSelectedItem) ?? .jpeg
    }
    var scope: CollageRenderer.OutputScope {
        let clear = format == .png && transparent.state == .on
        if usesSelection, let selection { return .selection(selection, white: !clear) }
        return clear ? .transparentCanvas : .canvas
    }
    var scale: CGFloat { scalePopup.indexOfSelectedItem == 1 ? 1.5 : 1 }
    var output: (size: CGSize, scaleFactor: CGFloat, wasCapped: Bool) {
        CollageRenderer.outputSize(for: sourceState, scope: scope, highResScale: scale, targetSize: targetSize)
    }

    init(selection: [CollageItem]?, source: URL?, last: URL?, controller: CollageWindowController) {
        self.selection = selection
        sourceState = controller.state
        clearPage = sourceState.prefersClearPNG
        let page = L10n.t("collage.flow.page", "整张画布")
        let labels = selection.map { [L10n.f("collage.flow.selection", "选区 (%d)", $0.count), page] } ?? [page]
        rangePicker = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: nil, action: nil)
        let date = DateFormatter()
        date.dateFormat = "yyyyMMdd-HHmmss"
        stamp = date.string(from: Date())
        super.init()
        renderQueue.maxConcurrentOperationCount = 1
        renderQueue.qualityOfService = .userInitiated
        panel.delegate = self
        panel.title = L10n.t("collage.export.title", "导出拼图成品")
        panel.directoryURL = source ?? last
        panel.canCreateDirectories = true
        panel.allowsOtherFileTypes = false
        panel.isExtensionHidden = false

        rangePicker.selectedSegment = 0
        rangePicker.target = self
        rangePicker.action = #selector(rangeChanged)
        formatPopup.addItems(withTitles: CollageRenderer.ExportFormat.allCases.map(\.title))
        formatPopup.selectItem(at: selection != nil ? CollageRenderer.ExportFormat.png.rawValue : 0)
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged)
        scalePopup.addItems(withTitles: ["1×", "1.5×", L10n.t("collage.flow.custom", "自定义")])
        scalePopup.item(at: 0)?.toolTip = L10n.t("collage.export.res1x", "高清 1×（社媒/朋友圈推荐）")
        scalePopup.item(at: 1)?.toolTip = L10n.t("collage.export.res15x", "超清 1.5×（印刷/大屏推荐）")
        scalePopup.target = self
        scalePopup.action = #selector(scaleChanged)
        transparent.target = self
        transparent.action = #selector(clearChanged)
        addToBox.state = selection == nil && CollageProGate.isUnlocked ? .on : .off
        addToBox.isEnabled = CollageProGate.isUnlocked
        let jump = controller.makeDestinationPicker(panel, source: source, last: last)
        let units = NSTextField(labelWithString: "px")
        units.textColor = .secondaryLabelColor
        let lock = NSImageView()
        lock.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
        lock.contentTintColor = .secondaryLabelColor
        lock.toolTip = L10n.t("collage.flow.lock", "宽高等比联动")
        lock.setAccessibilityLabel(lock.toolTip)
        for field in [widthField, heightField] {
            field.delegate = self
            field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            field.alignment = .right
            field.widthAnchor.constraint(equalToConstant: 63).isActive = true
            field.toolTip = lock.toolTip
        }
        widthField.setAccessibilityLabel(L10n.t("collage.flow.width", "宽度 (px)"))
        heightField.setAccessibilityLabel(L10n.t("collage.flow.height", "高度 (px)"))
        formatPopup.setAccessibilityLabel(L10n.t("collage.export.format", "格式："))
        scalePopup.setAccessibilityLabel(L10n.t("collage.export.res", "清晰度："))
        func row(_ views: [NSView]) -> NSStackView {
            let row = NSStackView(views: views)
            row.orientation = .horizontal
            row.spacing = 6
            return row
        }
        let first: NSView = selection == nil ? NSTextField(labelWithString: page) : rangePicker
        let sizeRow = row([widthField, lock, heightField, units])
        let options = NSStackView(views: [first, row([formatPopup, scalePopup]), sizeRow, transparent, addToBox, jump])
        for button in [transparent, addToBox] {
            button.controlSize = .small
            button.font = .systemFont(ofSize: 12)
        }
        options.orientation = .vertical
        options.spacing = 6
        options.alignment = .leading
        dimensions.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        dimensions.alignment = .center
        let sample = NSStackView(views: [preview, dimensions])
        sample.orientation = .vertical
        sample.spacing = 5
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 425, height: 184))
        for view in [sample, options] {
            view.translatesAutoresizingMaskIntoConstraints = false
            accessory.addSubview(view)
        }
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: 144),
            preview.heightAnchor.constraint(equalToConstant: 136),
            dimensions.widthAnchor.constraint(equalToConstant: 144),
            sample.centerYAnchor.constraint(equalTo: accessory.centerYAnchor),
            sample.leadingAnchor.constraint(equalTo: accessory.leadingAnchor, constant: 8),
            options.centerYAnchor.constraint(equalTo: accessory.centerYAnchor),
            options.leadingAnchor.constraint(equalTo: sample.trailingAnchor, constant: 14),
            options.trailingAnchor.constraint(lessThanOrEqualTo: accessory.trailingAnchor, constant: -6)
        ])
        panel.accessoryView = accessory
        rangeChanged()
    }

    @objc private func rangeChanged() {
        transparent.state = (usesSelection ? clearSelection : clearPage) ? .on : .off
        transparent.toolTip = usesSelection ? L10n.t("collage.flow.clear", "透明背景")
                                             : L10n.t("collage.png.clear", "透明背景（去掉画布底色和底图）")
        formatChanged()
    }

    @objc private func formatChanged() {
        // 系统保存面板显示后会忽略程序对文件名主干的改动（实测 panel.url 仍是旧名），
        // 所以主干不随范围变化：选区和整张画布共用同一个不会说谎的名字，只让面板自己按类型改后缀。
        var stem = (panel.nameFieldStringValue as NSString).deletingPathExtension
        if generatedStem.isEmpty { generatedStem = "Flipic-Collage-" + stamp; stem = generatedStem }
        panel.nameFieldStringValue = stem + "." + format.fileExtension
        switch format {
        case .jpeg: panel.allowedContentTypes = [.jpeg]
        case .png:  panel.allowedContentTypes = [.png]
        case .heic: panel.allowedContentTypes = [.heic]
        }
        transparent.isHidden = format != .png
        updateSize()
    }

    @objc private func clearChanged() {
        if usesSelection { clearSelection = transparent.state == .on }
        else { clearPage = transparent.state == .on }
        updateSize()
    }

    @objc private func scaleChanged() {
        updateSize()
        if scalePopup.indexOfSelectedItem == 2 { widthField.selectText(nil) }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        widthDrivesSize = field === widthField
        scalePopup.selectItem(at: 2)
        updateSize()
    }

    func panel(_ sender: Any, validate url: URL) throws {
        if !validSize {
            throw NSError(domain: "Flipic.Collage", code: 1, userInfo: [
                NSLocalizedDescriptionKey: L10n.t("collage.flow.sizeError", "请输入有效的像素尺寸")
            ])
        }
        let missing = CollageRenderer.missingSourceURLs(in: sourceState, scope: scope)
        if let first = missing.first {
            throw NSError(domain: "Flipic.Collage", code: 2, userInfo: [
                NSLocalizedDescriptionKey: L10n.f("collage.toast.missingSource", "导出已取消：%d 张素材原文件缺失（%@）",
                                                  missing.count, first.lastPathComponent)
            ])
        }
    }

    private func updateSize() {
        generation += 1
        renderQueue.cancelAllOperations()
        targetSize = nil
        let base = output.size
        let custom = scalePopup.indexOfSelectedItem == 2
        let driver = widthDrivesSize ? widthField : heightField
        validSize = base.width > 0 && base.height > 0
        if custom {
            let text = driver.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let n = Int(text), n > 0, n <= 99999, validSize {
                let ratio = base.width / base.height
                let value = CGFloat(n)
                let target = widthDrivesSize ? CGSize(width: value, height: max(1, (value / ratio).rounded()))
                                            : CGSize(width: max(1, (value * ratio).rounded()), height: value)
                targetSize = target
                validSize = !output.wasCapped
            } else { validSize = false }
        }
        let result = output
        let size = result.size
        if !custom || !widthDrivesSize { widthField.stringValue = String(Int((targetSize ?? size).width)) }
        if !custom || widthDrivesSize { heightField.stringValue = String(Int((targetSize ?? size).height)) }
        dimensions.textColor = validSize ? .secondaryLabelColor : .systemRed
        guard validSize else {
            dimensions.stringValue = result.wasCapped
                ? "≤ \(Int(size.width)) × \(Int(size.height)) px"
                : L10n.t("collage.flow.sizeError", "请输入有效的像素尺寸")
            preview.image = nil
            return
        }
        dimensions.stringValue = "\(Int(size.width)) × \(Int(size.height)) px"
        let version = generation
        let state = sourceState, scope = scope, scale = scale, target = targetSize
        preview.image = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            guard let self, self.generation == version else { return }
            self.renderQueue.addOperation { [weak self] in
                let image = CollageRenderer.renderFinalCGImage(state: state, highResScale: scale, thumbnail: true,
                                                               scope: scope, targetSize: target)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == version else { return }
                    self.preview.image = image
                    if image == nil {
                        self.dimensions.stringValue = L10n.t("collage.flow.noPreview", "无法预览")
                    }
                }
            }
        }
    }
}
