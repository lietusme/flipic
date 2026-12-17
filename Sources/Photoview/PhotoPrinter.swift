import AppKit
import ImageIO

/// 原生打印引擎（支持单张与多选批量打印、每页多图拼版、适应/铺满、自动旋转、文件名标注与原生 PDF 导出）。
/// 兼容 macOS 12.0+，免费版与 Pro 版均可用。
enum PhotoPrinter {
    struct Item {
        let url: URL
        /// 尚未写盘的临时 90° 顺时针旋转次数（0–3）
        let rotationTurns: Int

        init(url: URL, rotationTurns: Int = 0) {
            self.url = url
            self.rotationTurns = ((rotationTurns % 4) + 4) % 4
        }
    }

    enum MarginStyle: Int, CaseIterable {
        case standard = 0
        case narrow = 1
        case borderless = 2

        var points: CGFloat {
            switch self {
            case .standard: return 36
            case .narrow: return 16
            case .borderless: return 0
            }
        }

        var title: String {
            switch self {
            case .standard: return L10n.t("print.margin.standard", "标准边距")
            case .narrow: return L10n.t("print.margin.narrow", "窄边距")
            case .borderless: return L10n.t("print.margin.borderless", "无边距")
            }
        }
    }

    static let perPageChoices = [1, 2, 4, 6, 9, 16]

    /// 持久化用户上次的打印排版偏好
    enum Prefs {
        private static let perPageKey = "print.perPage"
        private static let fillKey = "print.fillCell"
        private static let autoRotateKey = "print.autoRotate"
        private static let filenameKey = "print.showFilename"
        private static let marginKey = "print.marginStyle"

        static var perPage: Int {
            get {
                let v = UserDefaults.standard.integer(forKey: perPageKey)
                return perPageChoices.contains(v) ? v : 1
            }
            set { UserDefaults.standard.set(newValue, forKey: perPageKey) }
        }

        static var fillCell: Bool {
            get { UserDefaults.standard.bool(forKey: fillKey) }
            set { UserDefaults.standard.set(newValue, forKey: fillKey) }
        }

        static var autoRotate: Bool {
            get { UserDefaults.standard.object(forKey: autoRotateKey) as? Bool ?? true }
            set { UserDefaults.standard.set(newValue, forKey: autoRotateKey) }
        }

        static var showFilename: Bool {
            get { UserDefaults.standard.bool(forKey: filenameKey) }
            set { UserDefaults.standard.set(newValue, forKey: filenameKey) }
        }

        static var marginStyle: MarginStyle {
            get { MarginStyle(rawValue: UserDefaults.standard.integer(forKey: marginKey)) ?? .standard }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: marginKey) }
        }
    }

    /// 打开系统打印对话框（单张或多选均可）
    static func run(items: [Item], from window: NSWindow?) {
        let valid = items.filter { !Video.isVideo($0.url) }
        guard !valid.isEmpty else { return }

        let printInfo = makePrintInfo(for: valid)
        // 多选时若上次记忆的是 1，保持 1；单张时界面默认按每页 1 张，避免用户误打成 1/9 缩略格
        let initialPerPage = valid.count == 1 ? 1 : Prefs.perPage
        let initialAutoRotate = initialPerPage == 1 ? Prefs.autoRotate : false
        let view = PhotoPrintView(
            items: valid,
            printInfo: printInfo,
            perPage: initialPerPage,
            fillCell: Prefs.fillCell,
            autoRotate: initialAutoRotate,
            showFilename: Prefs.showFilename,
            marginStyle: Prefs.marginStyle
        )

        let op = NSPrintOperation(view: view, printInfo: printInfo)
        op.jobTitle = valid.count == 1
            ? valid[0].url.deletingPathExtension().lastPathComponent
            : L10n.f("print.jobTitleMany", "Flipic 照片（%d 张）", valid.count)
        op.showsPrintPanel = true
        op.showsProgressPanel = true

        let accessory = PhotoPrintAccessoryController(printView: view, isMulti: valid.count > 1)
        let panel = op.printPanel
        panel.options.insert([.showsCopies, .showsPageRange, .showsPaperSize, .showsOrientation, .showsPreview])
        panel.addAccessoryController(accessory)

        if let window {
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            op.run()
        }
    }

    static func makePrintInfo(for items: [Item]) -> NSPrintInfo {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        // 边距由 PhotoPrintView 自己按用户选择的标准/窄/无边距绘制，保证无边距模式真正铺满纸张
        info.leftMargin = 0
        info.rightMargin = 0
        info.topMargin = 0
        info.bottomMargin = 0
        info.horizontalPagination = .clip
        info.verticalPagination = .clip
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true

        // 单张打印时按图片方向自动预设横/竖纸张，打开对话框即最佳构图
        if items.count == 1, let sz = naturalPixelSize(for: items[0]) {
            info.orientation = sz.width > sz.height ? .landscape : .portrait
        }
        return info
    }

    /// 读取图片（含 EXIF 方向 + 未保存临时旋转）的自然像素宽高，不解码整图
    static func naturalPixelSize(for item: Item) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(item.url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let pw = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let ph = props[kCGImagePropertyPixelHeight] as? CGFloat,
              pw > 0, ph > 0 else {
            if let img = NSImage(contentsOf: item.url), img.size.width > 0, img.size.height > 0 {
                let swapped = item.rotationTurns % 2 == 1
                return swapped ? CGSize(width: img.size.height, height: img.size.width) : img.size
            }
            return nil
        }
        let orient = (props[kCGImagePropertyOrientation] as? Int) ?? 1
        let exifSwap = orient >= 5 && orient <= 8
        let turnSwap = item.rotationTurns % 2 == 1
        return (exifSwap != turnSwap) ? CGSize(width: ph, height: pw) : CGSize(width: pw, height: ph)
    }

    /// 按需解码单张打印图片（自动处理 EXIF 方向 + 临时旋转；300 DPI 目标像素，避免多张 RAW 爆内存）
    static func loadPrintableImage(for item: Item, maxPixel: Int) -> CGImage? {
        var cg: CGImage?
        if let src = CGImageSourceCreateWithURL(item.url as CFURL, nil) {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(600, min(maxPixel, 4800)),
                kCGImageSourceShouldCacheImmediately: true,
            ]
            cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        if cg == nil, let img = NSImage(contentsOf: item.url) {
            var r = NSRect(origin: .zero, size: img.size)
            cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil)
        }
        guard let base = cg else { return nil }
        guard item.rotationTurns != 0 else { return base }
        return rotateCGImage(base, clockwiseTurns: item.rotationTurns) ?? base
    }

    private static func rotateCGImage(_ image: CGImage, clockwiseTurns: Int) -> CGImage? {
        let turns = ((clockwiseTurns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let w = image.width, h = image.height
        let outW = (turns % 2 == 1) ? h : w
        let outH = (turns % 2 == 1) ? w : h
        let cs = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.translateBy(x: CGFloat(outW) / 2, y: CGFloat(outH) / 2)
        // CGContext 逆时针为正，顺时针旋转 90° 即 -π/2
        ctx.rotate(by: -CGFloat(turns) * (.pi / 2))
        ctx.draw(image, in: CGRect(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }
}

// MARK: - 多页分页打印视图

final class PhotoPrintView: NSView {
    let items: [PhotoPrinter.Item]
    private weak var boundPrintInfo: NSPrintInfo?

    var perPage: Int
    var fillCell: Bool
    var autoRotate: Bool
    var showFilename: Bool
    var marginStyle: PhotoPrinter.MarginStyle

    /// 有界小缓存：实时切打印选项时避免重复解大图，同时把内存封顶在 16 张以内
    private var cache: [String: CGImage] = [:]
    private var cacheOrder: [String] = []
    private let maxCachedImages = 16

    init(items: [PhotoPrinter.Item], printInfo: NSPrintInfo, perPage: Int,
         fillCell: Bool, autoRotate: Bool, showFilename: Bool, marginStyle: PhotoPrinter.MarginStyle) {
        self.items = items
        self.boundPrintInfo = printInfo
        self.perPage = max(1, perPage)
        self.fillCell = fillCell
        self.autoRotate = autoRotate
        self.showFilename = showFilename
        self.marginStyle = marginStyle
        super.init(frame: NSRect(origin: .zero, size: printInfo.paperSize))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    private var activePrintInfo: NSPrintInfo {
        NSPrintOperation.current?.printInfo ?? boundPrintInfo ?? NSPrintInfo.shared
    }

    var pageCount: Int {
        max(1, Int(ceil(Double(items.count) / Double(max(1, perPage)))))
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        let paper = activePrintInfo.paperSize
        let total = pageCount
        let needed = NSSize(width: paper.width, height: paper.height * CGFloat(total))
        if frame.size != needed { frame = NSRect(origin: .zero, size: needed) }
        range.pointee = NSRange(location: 1, length: total)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        let paper = activePrintInfo.paperSize
        let idx = max(0, page - 1)
        return NSRect(x: 0, y: CGFloat(idx) * paper.height, width: paper.width, height: paper.height)
    }

    /// 按纸张横竖方向自动挑最合理的网格行列（如竖纸 2 张用 1×2，横纸 2 张用 2×1；6 张竖纸 2×3、横纸 3×2）
    static func gridDimensions(perPage: Int, landscape: Bool) -> (cols: Int, rows: Int) {
        switch perPage {
        case 1: return (1, 1)
        case 2: return landscape ? (2, 1) : (1, 2)
        case 4: return (2, 2)
        case 6: return landscape ? (3, 2) : (2, 3)
        case 9: return (3, 3)
        case 16: return (4, 4)
        default:
            let c = Int(ceil(sqrt(Double(max(1, perPage)))))
            let r = Int(ceil(Double(max(1, perPage)) / Double(c)))
            return landscape ? (max(c, r), min(c, r)) : (min(c, r), max(c, r))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let paper = activePrintInfo.paperSize
        guard paper.width > 1, paper.height > 1 else { return }

        let firstPage = max(0, Int(floor(dirtyRect.minY / paper.height)))
        let lastPage = min(pageCount - 1, Int(floor(max(0, dirtyRect.maxY - 0.5) / paper.height)))
        guard firstPage <= lastPage else { return }

        for pageIndex in firstPage...lastPage {
            let pageRect = NSRect(x: 0, y: CGFloat(pageIndex) * paper.height, width: paper.width, height: paper.height)
            drawPage(pageIndex, in: pageRect)
        }
    }

    private func drawPage(_ pageIndex: Int, in pageRect: NSRect) {
        guard let ctx = NSGraphicsContext.current else { return }
        ctx.imageInterpolation = .high

        NSColor.white.setFill()
        pageRect.fill()

        let start = pageIndex * perPage
        let end = min(items.count, start + perPage)
        guard start < end else { return }

        let margin = marginStyle.points
        let content = pageRect.insetBy(dx: margin, dy: margin)
        guard content.width > 4, content.height > 4 else { return }

        let (cols, rows) = Self.gridDimensions(perPage: perPage, landscape: content.width > content.height)
        let gap: CGFloat = perPage == 1 ? 0 : (marginStyle == .borderless ? 8 : 14)
        let cellW = (content.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let cellH = (content.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        let captionH: CGFloat = showFilename ? (perPage >= 9 ? 14 : 18) : 0
        let captionGap: CGFloat = showFilename ? 4 : 0

        // 目标像素：按 300 DPI 计算每个格子的实际需要尺寸
        let targetPx = Int(ceil(max(cellW, cellH) / 72.0 * 300.0))

        for offset in 0..<(end - start) {
            let item = items[start + offset]
            let col = offset % cols
            let row = offset / cols
            let cell = NSRect(
                x: content.minX + CGFloat(col) * (cellW + gap),
                y: content.minY + CGFloat(row) * (cellH + gap),
                width: cellW,
                height: cellH
            )
            let imgBox = NSRect(
                x: cell.minX,
                y: cell.minY,
                width: cell.width,
                height: max(10, cell.height - captionH - captionGap)
            )

            if let cg = cachedImage(for: item, maxPixel: targetPx) {
                drawImage(cg, in: imgBox, cgContext: ctx.cgContext)
            }

            if showFilename {
                let capRect = NSRect(x: cell.minX, y: imgBox.maxY + captionGap, width: cell.width, height: captionH)
                let para = NSMutableParagraphStyle()
                para.alignment = .center
                para.lineBreakMode = .byTruncatingMiddle
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: perPage >= 9 ? 8.5 : 10, weight: .regular),
                    .foregroundColor: NSColor(calibratedWhite: 0.28, alpha: 1),
                    .paragraphStyle: para,
                ]
                NSAttributedString(string: item.url.lastPathComponent, attributes: attrs).draw(in: capRect)
            }
        }
    }

    private func drawImage(_ cg: CGImage, in box: NSRect, cgContext: CGContext) {
        let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
        guard iw > 0, ih > 0, box.width > 0, box.height > 0 else { return }

        // 若开启自动旋转且图片横竖与格子横竖相反，旋转 90° 让画面更饱满
        let imgLandscape = iw > ih
        let boxLandscape = box.width > box.height
        let rotate90 = autoRotate && (imgLandscape != boxLandscape) && abs(iw - ih) > 1

        let effW = rotate90 ? ih : iw
        let effH = rotate90 ? iw : ih
        let scale = fillCell
            ? max(box.width / effW, box.height / effH)
            : min(box.width / effW, box.height / effH)
        let drawW = effW * scale
        let drawH = effH * scale

        cgContext.saveGState()
        cgContext.clip(to: box)
        // 当前 NSView 是 flipped (原点左上，Y 向下)，CGContext.draw 要求在局部恢复正向 Y 才不倒置
        cgContext.translateBy(x: box.midX, y: box.midY)
        if rotate90 {
            cgContext.rotate(by: .pi / 2)
        }
        cgContext.scaleBy(x: 1, y: -1)
        let rawW = rotate90 ? drawH : drawW
        let rawH = rotate90 ? drawW : drawH
        cgContext.interpolationQuality = .high
        cgContext.draw(cg, in: CGRect(x: -rawW / 2, y: -rawH / 2, width: rawW, height: rawH))
        cgContext.restoreGState()
    }

    private func cachedImage(for item: PhotoPrinter.Item, maxPixel: Int) -> CGImage? {
        // 像素桶按 400px 归档，避免窗口预览微调导致反复重解
        let bucket = max(800, ((maxPixel + 399) / 400) * 400)
        let key = "\(item.url.path)|\(item.rotationTurns)|\(bucket)"
        if let hit = cache[key] { return hit }
        guard let img = PhotoPrinter.loadPrintableImage(for: item, maxPixel: bucket) else { return nil }
        cache[key] = img
        cacheOrder.append(key)
        if cacheOrder.count > maxCachedImages {
            let old = cacheOrder.removeFirst()
            cache.removeValue(forKey: old)
        }
        return img
    }
}

// MARK: - 系统打印面板专属附件视图（NSPrintPanelAccessorizing）

final class PhotoPrintAccessoryController: NSViewController, NSPrintPanelAccessorizing {
    private let printView: PhotoPrintView
    private let isMulti: Bool

    @objc dynamic var perPage: Int {
        didSet {
            printView.perPage = perPage
            if isMulti { PhotoPrinter.Prefs.perPage = perPage }
        }
    }
    @objc dynamic var fillCell: Bool {
        didSet {
            printView.fillCell = fillCell
            PhotoPrinter.Prefs.fillCell = fillCell
        }
    }
    @objc dynamic var autoRotate: Bool {
        didSet {
            printView.autoRotate = autoRotate
            PhotoPrinter.Prefs.autoRotate = autoRotate
        }
    }
    @objc dynamic var showFilename: Bool {
        didSet {
            printView.showFilename = showFilename
            PhotoPrinter.Prefs.showFilename = showFilename
        }
    }
    @objc dynamic var marginRaw: Int {
        didSet {
            let style = PhotoPrinter.MarginStyle(rawValue: marginRaw) ?? .standard
            printView.marginStyle = style
            PhotoPrinter.Prefs.marginStyle = style
        }
    }

    private let layoutPopup = NSPopUpButton()
    private let scaleControl = NSSegmentedControl(labels: [
        L10n.t("print.scale.fit", "完整显示"),
        L10n.t("print.scale.fill", "铺满裁切"),
    ], trackingMode: .selectOne, target: nil, action: nil)
    private let marginPopup = NSPopUpButton()
    private let autoRotateCheck = NSButton(checkboxWithTitle: L10n.t("print.opt.autoRotate", "自动旋转照片以适配纸张方向"), target: nil, action: nil)
    private let filenameCheck = NSButton(checkboxWithTitle: L10n.t("print.opt.filename", "在照片下方打印文件名"), target: nil, action: nil)
    private let summaryLabel = NSTextField(labelWithString: "")

    init(printView: PhotoPrintView, isMulti: Bool) {
        self.printView = printView
        self.isMulti = isMulti
        self.perPage = printView.perPage
        self.fillCell = printView.fillCell
        self.autoRotate = printView.autoRotate
        self.showFilename = printView.showFilename
        self.marginRaw = printView.marginStyle.rawValue
        super.init(nibName: nil, bundle: nil)
        self.title = L10n.t("print.panelTitle", "Flipic 排版")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 184))
        root.translatesAutoresizingMaskIntoConstraints = false

        func rowLabel(_ text: String) -> NSTextField {
            let l = NSTextField(labelWithString: text)
            l.font = .systemFont(ofSize: 12.5)
            l.textColor = .labelColor
            l.alignment = .right
            l.translatesAutoresizingMaskIntoConstraints = false
            l.widthAnchor.constraint(equalToConstant: 96).isActive = true
            return l
        }

        layoutPopup.removeAllItems()
        for n in PhotoPrinter.perPageChoices {
            layoutPopup.addItem(withTitle: L10n.f("print.perPageFmt", "每页 %d 张", n))
            layoutPopup.lastItem?.tag = n
        }
        layoutPopup.selectItem(withTag: perPage)
        layoutPopup.target = self
        layoutPopup.action = #selector(layoutPicked(_:))
        layoutPopup.translatesAutoresizingMaskIntoConstraints = false

        scaleControl.selectedSegment = fillCell ? 1 : 0
        scaleControl.target = self
        scaleControl.action = #selector(scalePicked(_:))
        scaleControl.translatesAutoresizingMaskIntoConstraints = false

        marginPopup.removeAllItems()
        for m in PhotoPrinter.MarginStyle.allCases {
            marginPopup.addItem(withTitle: m.title)
            marginPopup.lastItem?.tag = m.rawValue
        }
        marginPopup.selectItem(withTag: marginRaw)
        marginPopup.target = self
        marginPopup.action = #selector(marginPicked(_:))
        marginPopup.translatesAutoresizingMaskIntoConstraints = false

        autoRotateCheck.state = autoRotate ? .on : .off
        autoRotateCheck.target = self
        autoRotateCheck.action = #selector(autoRotateToggled(_:))
        autoRotateCheck.font = .systemFont(ofSize: 12.5)

        filenameCheck.state = showFilename ? .on : .off
        filenameCheck.target = self
        filenameCheck.action = #selector(filenameToggled(_:))
        filenameCheck.font = .systemFont(ofSize: 12.5)

        summaryLabel.font = .systemFont(ofSize: 11.5)
        summaryLabel.textColor = .secondaryLabelColor
        updateSummaryLabel()

        func hRow(_ label: String, _ control: NSView) -> NSStackView {
            let s = NSStackView(views: [rowLabel(label), control])
            s.orientation = .horizontal
            s.alignment = .centerY
            s.spacing = 10
            return s
        }

        let checkCol = NSStackView(views: [autoRotateCheck, filenameCheck, summaryLabel])
        checkCol.orientation = .vertical
        checkCol.alignment = .leading
        checkCol.spacing = 6
        checkCol.setCustomSpacing(8, after: filenameCheck)

        let checkRow = NSStackView(views: [rowLabel(""), checkCol])
        checkRow.orientation = .horizontal
        checkRow.alignment = .top
        checkRow.spacing = 10

        let stack = NSStackView(views: [
            hRow(L10n.t("print.lbl.perPage", "每页张数："), layoutPopup),
            hRow(L10n.t("print.lbl.scale", "缩放方式："), scaleControl),
            hRow(L10n.t("print.lbl.margin", "页面边距："), marginPopup),
            checkRow,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            layoutPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
            marginPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
        ])
        self.view = root
    }

    private func updateSummaryLabel() {
        let total = printView.items.count
        let pages = printView.pageCount
        summaryLabel.stringValue = L10n.f("print.summaryInfo", "共 %1$d 张照片，预计打印 %2$d 页", total, pages)
    }

    @objc private func layoutPicked(_ sender: NSPopUpButton) {
        let next = sender.selectedTag()
        perPage = next
        // 切到多图拼版时默认保持照片正向不歪斜，切回单张整页时恢复自动旋转适配纸张；用户仍可手动勾选覆盖
        let suggestedRotate = next == 1 ? PhotoPrinter.Prefs.autoRotate : false
        autoRotate = suggestedRotate
        autoRotateCheck.state = suggestedRotate ? .on : .off
        updateSummaryLabel()
    }

    @objc private func scalePicked(_ sender: NSSegmentedControl) {
        fillCell = sender.selectedSegment == 1
    }

    @objc private func marginPicked(_ sender: NSPopUpButton) {
        marginRaw = sender.selectedTag()
    }

    @objc private func autoRotateToggled(_ sender: NSButton) {
        autoRotate = sender.state == .on
    }

    @objc private func filenameToggled(_ sender: NSButton) {
        showFilename = sender.state == .on
    }

    // MARK: - NSPrintPanelAccessorizing

    func keyPathsForValuesAffectingPreview() -> Set<String> {
        ["perPage", "fillCell", "autoRotate", "showFilename", "marginRaw"]
    }

    func localizedSummaryItems() -> [[NSPrintPanel.AccessorySummaryKey: String]] {
        let marginTitle = (PhotoPrinter.MarginStyle(rawValue: marginRaw) ?? .standard).title
        let scaleTitle = fillCell ? L10n.t("print.scale.fill", "铺满裁切") : L10n.t("print.scale.fit", "完整显示")
        return [
            [
                .itemName: L10n.t("print.sum.layout", "排版"),
                .itemDescription: L10n.f("print.perPageFmt", "每页 %d 张", perPage) + " · " + scaleTitle,
            ],
            [
                .itemName: L10n.t("print.sum.margin", "边距"),
                .itemDescription: marginTitle,
            ],
        ]
    }
}
