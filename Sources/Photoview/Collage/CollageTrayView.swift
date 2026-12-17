import AppKit
import Foundation

/// 捕获入口处的列表快照，直到显式选择追加时才在后台遍历。
struct CollageTraySource {
    let filtered: () -> [URL]
    let folder: () -> [URL]
}

/// 底部「照片盒 / 成品盒」共享素材坞里的可拖拽缩略图卡片
final class CollageTrayItemView: NSView, NSDraggingSource {
    let url: URL
    let subtitle: String
    let isOutput: Bool
    let outputEntryID: UUID?
    let isReusableGroup: Bool
    var onDoubleClick: (() -> Void)?
    var onDelete: (() -> Void)?
    var onSelect: ((NSEvent.ModifierFlags) -> Void)?
    var onUseAsBackground: (() -> Void)?
    var dragURLs: (() -> [URL])?
    private var pendingSingleClick = false
    private(set) var selected = false
    private let usedBadge = NSImageView()
    private static let thumbQueue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 3
        return q
    }()
    private var thumbOp: Operation?

    private let imageView = NSImageView()
    private let badgeLabel = NSTextField(labelWithString: "")
    private let groupTagLabel = NSTextField(labelWithString: "")
    private let deleteBtn = NSButton()
    private var mouseDownPt: NSPoint = .zero
    private var didStartDrag = false
    private var trackingArea: NSTrackingArea?

    init(
        url: URL,
        subtitle: String,
        isOutput: Bool,
        outputEntryID: UUID? = nil,
        isReusableGroup: Bool = false
    ) {
        self.url = url
        self.subtitle = subtitle
        self.isOutput = isOutput
        self.outputEntryID = outputEntryID
        self.isReusableGroup = isReusableGroup
        super.init(frame: NSRect(x: 0, y: 0, width: 78, height: 74))
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        layer?.borderWidth = isOutput ? 1.4 : 1.0
        layer?.borderColor = defaultBorderColor().cgColor

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        badgeLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
        badgeLabel.textColor = .white
        badgeLabel.alignment = .center
        badgeLabel.lineBreakMode = .byTruncatingMiddle
        badgeLabel.drawsBackground = true
        badgeLabel.backgroundColor = NSColor(white: 0, alpha: 0.58)
        badgeLabel.stringValue = subtitle
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badgeLabel)

        if isReusableGroup {
            groupTagLabel.font = .systemFont(ofSize: 8.5, weight: .bold)
            groupTagLabel.textColor = .white
            groupTagLabel.alignment = .center
            groupTagLabel.wantsLayer = true
            groupTagLabel.layer?.cornerRadius = 4
            groupTagLabel.layer?.backgroundColor = NSColor(srgbRed: 0.08, green: 0.62, blue: 0.60, alpha: 0.92).cgColor
            groupTagLabel.stringValue = " \(L10n.t("collage.badge.group", "组合")) "
            groupTagLabel.translatesAutoresizingMaskIntoConstraints = false
            addSubview(groupTagLabel)
        }

        deleteBtn.bezelStyle = .regularSquare
        deleteBtn.isBordered = false
        deleteBtn.wantsLayer = true
        deleteBtn.layer?.cornerRadius = 8
        deleteBtn.layer?.backgroundColor = NSColor(white: 0, alpha: 0.72).cgColor
        deleteBtn.title = "×"
        deleteBtn.font = .systemFont(ofSize: 11, weight: .bold)
        deleteBtn.contentTintColor = .white
        deleteBtn.target = self
        deleteBtn.action = #selector(clickedDelete)
        deleteBtn.isHidden = true
        deleteBtn.translatesAutoresizingMaskIntoConstraints = false
        addSubview(deleteBtn)

        usedBadge.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
        usedBadge.contentTintColor = .systemGreen
        usedBadge.translatesAutoresizingMaskIntoConstraints = false
        usedBadge.isHidden = true
        addSubview(usedBadge)
        var constraints: [NSLayoutConstraint] = [
            usedBadge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            usedBadge.centerYAnchor.constraint(equalTo: badgeLabel.centerYAnchor),
            usedBadge.widthAnchor.constraint(equalToConstant: 12),
            usedBadge.heightAnchor.constraint(equalToConstant: 12),

            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: badgeLabel.topAnchor),

            badgeLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: isOutput ? 0 : 14),
            badgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            badgeLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
            badgeLabel.heightAnchor.constraint(equalToConstant: 16),

            deleteBtn.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            deleteBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            deleteBtn.widthAnchor.constraint(equalToConstant: 16),
            deleteBtn.heightAnchor.constraint(equalToConstant: 16),
        ]
        if isReusableGroup {
            constraints += [
                groupTagLabel.topAnchor.constraint(equalTo: topAnchor, constant: 3),
                groupTagLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
                groupTagLabel.heightAnchor.constraint(equalToConstant: 14),
            ]
        }
        NSLayoutConstraint.activate(constraints)

        toolTip = isReusableGroup
            ? "\(subtitle) — \(L10n.t("collage.tip.reusableGroup", "拖回自由画布可直接还原为可编辑组合，也可拖进长图拼接"))"
            : url.lastPathComponent
        loadThumbAsync()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func defaultBorderColor() -> NSColor {
        if isReusableGroup {
            return NSColor(srgbRed: 0.16, green: 0.80, blue: 0.76, alpha: 0.86)
        }
        if isOutput {
            return NSColor.systemOrange.withAlphaComponent(0.75)
        }
        return NSColor(white: 1, alpha: 0.12)
    }

    private func loadThumbAsync() {
        let u = url
        if let cg = CollageRenderer.cachedThumbnail(for: u) {
            imageView.image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            return
        }
        let op = BlockOperation()
        op.addExecutionBlock { [weak self, weak op] in
            guard op?.isCancelled == false,
                  let cg = CollageRenderer.loadCGImage(url: u, maxPixel: 200, useCache: true) else { return }
            DispatchQueue.main.async { [weak self] in
                self?.imageView.image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        thumbOp = op
        Self.thumbQueue.addOperation(op)
    }

    deinit { thumbOp?.cancel() }

    func setState(selected: Bool, used: Bool) {
        let wasUsed = !usedBadge.isHidden
        guard self.selected != selected || wasUsed != used else { return }
        self.selected = selected
        usedBadge.isHidden = !used
        layer?.borderWidth = selected ? 2.5 : (isOutput ? 1.4 : 1)
        layer?.borderColor = (selected || !deleteBtn.isHidden ? NSColor.controlAccentColor : defaultBorderColor()).cgColor
        badgeLabel.backgroundColor = selected ? NSColor.controlAccentColor : NSColor(white: 0, alpha: 0.58)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit == deleteBtn ? hit : self
    }

    // 从工作台切回拼图时，第一次点击即可选图或开始拖动。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func menu(for event: NSEvent) -> NSMenu? {
        if event.type == .leftMouseDown && event.modifierFlags.contains(.control) { return nil }
        guard !isOutput, onUseAsBackground != nil else { return nil }
        let menu = NSMenu()
        let action = menu.addItem(withTitle: L10n.t("collage.trayFix.backdrop", "设为底图"), action: #selector(useAsBackdrop), keyEquivalent: "")
        action.target = self
        return menu
    }

    @objc private func useAsBackdrop() { onUseAsBackground?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        deleteBtn.isHidden = false
        layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    override func mouseExited(with event: NSEvent) {
        deleteBtn.isHidden = true
        layer?.borderColor = (selected ? NSColor.controlAccentColor : defaultBorderColor()).cgColor
    }

    @objc private func clickedDelete() {
        onDelete?()
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPt = convert(event.locationInWindow, from: nil)
        didStartDrag = false
        let modifiers = event.modifierFlags.intersection([.shift, .command, .control])
        pendingSingleClick = selected && modifiers.isEmpty && event.clickCount == 1
        if !pendingSingleClick { onSelect?(modifiers) }
        if event.clickCount == 2 && modifiers.isEmpty {
            onDoubleClick?()
        }
    }

    override func mouseUp(with event: NSEvent) {
        if pendingSingleClick && !didStartDrag { onSelect?([]) }
        pendingSingleClick = false
    }

    func pasteboardItem() -> NSPasteboardItem {
        let pbItem = NSPasteboardItem()
        let urls = dragURLs?() ?? [url]
        // 保留旧的单图和成品盒类型。多张通过属性列表传递，以支持路径中有换行符。
        if urls.count > 1 {
            pbItem.setPropertyList(urls.map(\.path), forType: CollageDragType.trayURLs)
        } else {
            pbItem.setString(url.path, forType: CollageDragType.internalURL)
            pbItem.setString(url.absoluteString, forType: .fileURL)
        }
        if let oid = outputEntryID {
            pbItem.setString(oid.uuidString, forType: CollageDragType.outputEntryID)
        }
        return pbItem
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag else { return }
        let pt = convert(event.locationInWindow, from: nil)
        guard hypot(pt.x - mouseDownPt.x, pt.y - mouseDownPt.y) >= 4 else { return }
        didStartDrag = true
        let dragItem = NSDraggingItem(pasteboardWriter: pasteboardItem())
        let preview = imageView.image ?? NSImage(size: bounds.size)
        dragItem.setDraggingFrame(bounds, contents: preview)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

private final class CollageTrayScrollView: NSScrollView {
    let inset: CGFloat = 12
    let cardWidth: CGFloat = 78
    let spacing: CGFloat = 8
    var pitch: CGFloat { cardWidth + spacing }

    override func scrollWheel(with event: NSEvent) {
        if !scrollThumbnailStrip(with: event, pitch: pitch) { super.scrollWheel(with: event) }
    }
}

/// 底部共享双标签素材坞：左侧「照片盒 / 成品盒」切换，右侧支持拖拽进画布与访达直接拖入
final class CollageTrayDockView: NSView {
    enum Tab: Int {
        case photoBox = 0
        case outputBox = 1
    }

    var onImportPhotos: (() -> Void)?
    var onAddAllToCanvas: (() -> Void)?
    var onAddSelected: (([URL]) -> Void)?
    var onUseAsBackground: ((URL) -> Void)?
    var onAddSource: (([URL]) -> Void)?
    var onClearCurrentTab: (() -> Void)?
    var onRevealOutputs: (() -> Void)?
    /// (文件 URL, 成品盒条目 ID — nil 表示来自照片盒)
    var onDoubleClickItem: ((URL, UUID?) -> Void)?
    var onDeletePhotoBoxURL: ((URL) -> Void)?
    var onDeleteOutputID: ((UUID) -> Void)?
    var onDropExternalToPhotoBox: (([URL]) -> Void)?
    var onSelectTab: ((Tab) -> Void)?

    private(set) var activeTab: Tab = .photoBox
    private var photoURLs: [URL] = []
    private var outputs: [CollageOutputEntry] = []

    private let tabSeg = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: nil, action: nil)
    private let importBtn = NSButton()
    private let addAllBtn = NSButton()
    private let revealBtn = NSButton()
    private let clearBtn = NSButton()

    private let scrollView = CollageTrayScrollView()
    private let content = NSView()
    private let counts = NSTextField(labelWithString: "")
    private let sourceBtn = NSPopUpButton(frame: .zero, pullsDown: true)
    private var source: CollageTraySource?
    private var sourceRequest = UUID()
    private(set) var selectedIndices = IndexSet()
    private var anchor: Int?
    private var usedURLs = Set<URL>()
    private(set) var canvasCount = 0
    private(set) var canvasSelectionCount = 0
    private(set) var visibleCards = [Int: CollageTrayItemView]()
    private var adjustingStrip = false
    private var strideWidth: CGFloat { scrollView.pitch }
    var selectedURLs: [URL] { selectedIndices.map { photoURLs[$0] } }
    override var acceptsFirstResponder: Bool { activeTab == .photoBox }
    var hasPhotoFocus: Bool { activeTab == .photoBox && window?.firstResponder === self }
    private let emptyLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        registerForDraggedTypes([.fileURL])
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        let topLine = NSView()
        topLine.wantsLayer = true
        topLine.layer?.backgroundColor = NSColor(white: 1, alpha: 0.08).cgColor
        topLine.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topLine)

        tabSeg.segmentStyle = .texturedRounded
        tabSeg.selectedSegment = 0
        tabSeg.target = self
        tabSeg.action = #selector(tabChanged)
        tabSeg.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabSeg)

        func styleMiniBtn(_ b: NSButton, title: String, action: Selector) {
            b.title = title
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.font = .systemFont(ofSize: 11.5, weight: .medium)
            b.target = self
            b.action = action
            b.translatesAutoresizingMaskIntoConstraints = false
            addSubview(b)
        }
        styleMiniBtn(importBtn, title: L10n.t("collage.tray.import", "+ 导入照片…"), action: #selector(clickedImport))
        styleMiniBtn(addAllBtn, title: L10n.t("collage.tray.addAll", "全部放入画布"), action: #selector(clickedAddAll))
        styleMiniBtn(revealBtn, title: L10n.t("collage.tray.revealOutputs", "在 Finder 中显示"), action: #selector(clickedReveal))
        styleMiniBtn(clearBtn, title: L10n.t("collage.tray.clear", "清空"), action: #selector(clickedClear))

        counts.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        counts.textColor = .secondaryLabelColor
        counts.lineBreakMode = .byTruncatingTail
        counts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        counts.translatesAutoresizingMaskIntoConstraints = false
        addSubview(counts)

        sourceBtn.controlSize = .small
        sourceBtn.font = .systemFont(ofSize: 11.5, weight: .medium)
        sourceBtn.addItems(withTitles: [
            L10n.t("collage.trayFix.source", "从来源添加"),
            L10n.t("collage.trayFix.filtered", "添加当前筛选结果"),
            L10n.t("collage.trayFix.folder", "添加整个文件夹")
        ])
        for index in 1...2 {
            let item = sourceBtn.item(at: index)
            item?.tag = index
            item?.target = self
            item?.action = #selector(clickedSource(_:))
        }
        sourceBtn.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sourceBtn)

        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.documentView = content
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        let clip = scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(updateVisibleCards), name: name, object: clip)
        }

        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            topLine.topAnchor.constraint(equalTo: topAnchor),
            topLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            topLine.heightAnchor.constraint(equalToConstant: 1),

            tabSeg.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            tabSeg.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),

            clearBtn.centerYAnchor.constraint(equalTo: tabSeg.centerYAnchor),
            clearBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            revealBtn.centerYAnchor.constraint(equalTo: tabSeg.centerYAnchor),
            revealBtn.trailingAnchor.constraint(equalTo: clearBtn.leadingAnchor, constant: -6),

            addAllBtn.centerYAnchor.constraint(equalTo: tabSeg.centerYAnchor),
            addAllBtn.trailingAnchor.constraint(equalTo: clearBtn.leadingAnchor, constant: -6),

            importBtn.centerYAnchor.constraint(equalTo: tabSeg.centerYAnchor),
            importBtn.trailingAnchor.constraint(equalTo: addAllBtn.leadingAnchor, constant: -6),

            scrollView.topAnchor.constraint(equalTo: tabSeg.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            sourceBtn.centerYAnchor.constraint(equalTo: tabSeg.centerYAnchor),
            sourceBtn.trailingAnchor.constraint(equalTo: importBtn.leadingAnchor, constant: -6),
            counts.leadingAnchor.constraint(equalTo: tabSeg.trailingAnchor, constant: 12),
            counts.centerYAnchor.constraint(equalTo: tabSeg.centerYAnchor),
            counts.trailingAnchor.constraint(lessThanOrEqualTo: sourceBtn.leadingAnchor, constant: -6),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])

        refreshUI()
    }

    func beginSession(source: CollageTraySource?) {
        self.source = source
        cancelSourceImport()
        if window?.firstResponder === self { window?.makeFirstResponder(nil) }
        selectedIndices.removeAll()
        anchor = nil
        activeTab = .photoBox
        tabSeg.selectedSegment = 0
        scrollView.contentView.scroll(to: .zero)
    }

    func cancelSourceImport() {
        sourceRequest = UUID()
        sourceBtn.isEnabled = true
    }

    func update(photoURLs: [URL], outputs: [CollageOutputEntry], canvas: [URL], selectionCount: Int) {
        let changed = activeTab == .photoBox ? photoURLs != self.photoURLs : outputs != self.outputs
        if photoURLs != self.photoURLs, !selectedIndices.isEmpty {
            let prior = Set(selectedURLs)
            let anchorURL = anchor.map { self.photoURLs[$0] }
            selectedIndices = IndexSet(photoURLs.indices.filter { prior.contains(photoURLs[$0]) })
            anchor = anchorURL.flatMap { photoURLs.firstIndex(of: $0) }
        } else if selectedIndices.isEmpty {
            anchor = nil
        }
        self.photoURLs = photoURLs
        self.outputs = outputs
        usedURLs = Set(canvas)
        canvasCount = canvas.count
        canvasSelectionCount = selectionCount
        refreshUI(reset: changed || visibleCards.values.first.map { $0.isOutput != (activeTab == .outputBox) } == true)
    }

    func updateSelectionCount(_ n: Int) {
        canvasSelectionCount = n
        updateHeader()
    }

    func switchTab(_ tab: Tab) {
        let changed = activeTab != tab
        if changed && hasPhotoFocus { window?.makeFirstResponder(nil) }
        activeTab = tab
        tabSeg.selectedSegment = tab.rawValue
        if changed { scrollView.contentView.scroll(to: .zero) }
        refreshUI(reset: changed)
    }

    private func refreshUI(reset: Bool = false) {
        tabSeg.setLabel(L10n.f("collage.tray.photoBoxCount", "照片盒 (%d)", photoURLs.count), forSegment: 0)
        tabSeg.setLabel(L10n.f("collage.tray.outputBoxCount", "成品盒 (%d)", outputs.count), forSegment: 1)
        sourceBtn.isHidden = activeTab != .photoBox || source == nil
        importBtn.isHidden = activeTab != .photoBox
        addAllBtn.isHidden = activeTab != .photoBox
        revealBtn.isHidden = activeTab != .outputBox || outputs.isEmpty
        counts.isHidden = activeTab != .photoBox
        emptyLabel.isHidden = activeTab == .photoBox ? !photoURLs.isEmpty : !outputs.isEmpty
        emptyLabel.stringValue = activeTab == .photoBox
            ? L10n.t("collage.tray.emptyPhotos", "把照片从访达拖到这里，或点右上角「+ 导入照片…」")
            : L10n.t("collage.tray.emptyOutputs", "存入成品盒后可拖回画布复用")
        if reset {
            visibleCards.values.forEach { $0.removeFromSuperview() }
            visibleCards.removeAll()
        }
        updateHeader()
        updateVisibleCards()
    }

    private func updateHeader() {
        counts.stringValue = L10n.f("collage.trayFix.counts", "画布 %d · 选中 %d", canvasCount, canvasSelectionCount)
        counts.toolTip = counts.stringValue
        addAllBtn.title = selectedIndices.isEmpty
            ? L10n.t("collage.tray.addAll", "全部放入画布")
            : L10n.f("collage.trayFix.place", "放入选中 %d 张", selectedIndices.count)
        addAllBtn.isEnabled = !photoURLs.isEmpty
    }

    override func layout() {
        super.layout()
        updateVisibleCards()
    }

    /// 以可见区高度扣除常驻滚动条，只创建可见范围及两侧少量预加载卡片。
    @objc private func updateVisibleCards() {
        let clip = scrollView.contentView
        guard !adjustingStrip, clip.bounds.width > 0, clip.bounds.height > 0 else { return }
        adjustingStrip = true
        defer { adjustingStrip = false }
        let n = activeTab == .photoBox ? photoURLs.count : outputs.count
        let edge = scrollView.inset
        let width = CGFloat(n) * strideWidth - scrollView.spacing + 2 * edge
        let size = NSSize(width: max(clip.bounds.width, width), height: clip.bounds.height)
        if content.frame.size != size { content.setFrameSize(size) }
        let lo = max(0, min(n, Int((clip.bounds.minX - edge) / strideWidth) - 2))
        let hi = max(lo, min(n, Int(clip.bounds.maxX / strideWidth) + 3))
        let range = lo..<hi
        for i in visibleCards.keys where !range.contains(i) {
            visibleCards.removeValue(forKey: i)?.removeFromSuperview()
        }
        let height = min(74, max(1, size.height - 4))
        for i in range {
            let card: CollageTrayItemView
            if let existing = visibleCards[i] { card = existing }
            else {
                card = makeCard(at: i)
                visibleCards[i] = card
                content.addSubview(card)
            }
            let frame = NSRect(x: edge + CGFloat(i) * strideWidth, y: floor((size.height - height) / 2),
                               width: scrollView.cardWidth, height: height)
            if card.frame != frame { card.frame = frame }
            card.setState(selected: activeTab == .photoBox && selectedIndices.contains(i),
                          used: activeTab == .photoBox && usedURLs.contains(card.url))
        }
    }

    private func makeCard(at index: Int) -> CollageTrayItemView {
        if activeTab == .outputBox {
            let e = outputs[index]
            let card = CollageTrayItemView(url: e.url, subtitle: e.name, isOutput: true,
                                           outputEntryID: e.id, isReusableGroup: e.reusableGroup != nil)
            card.onDoubleClick = { [weak self] in self?.onDoubleClickItem?(e.url, e.id) }
            card.onDelete = { [weak self] in self?.onDeleteOutputID?(e.id) }
            return card
        }
        let url = photoURLs[index]
        let card = CollageTrayItemView(url: url, subtitle: url.deletingPathExtension().lastPathComponent, isOutput: false)
        card.onDoubleClick = { [weak self] in self?.onDoubleClickItem?(url, nil) }
        card.onDelete = { [weak self] in self?.onDeletePhotoBoxURL?(url) }
        card.onUseAsBackground = { [weak self] in self?.onUseAsBackground?(url) }
        card.onSelect = { [weak self] modifiers in self?.selectPhoto(index, modifiers: modifiers) }
        card.dragURLs = { [weak self] in
            guard let self, self.selectedIndices.contains(index) else { return [url] }
            return self.selectedURLs
        }
        return card
    }

    private func selectPhoto(_ index: Int, modifiers: NSEvent.ModifierFlags) {
        guard activeTab == .photoBox, photoURLs.indices.contains(index) else { return }
        window?.makeFirstResponder(self)
        let additive = modifiers.contains(.command) || modifiers.contains(.control)
        if modifiers.contains(.shift), let anchor {
            if !additive { selectedIndices.removeAll() }
            selectedIndices.insert(integersIn: min(index,anchor)...max(index,anchor))
        } else {
            if !additive { selectedIndices.removeAll() }
            if additive && selectedIndices.contains(index) { selectedIndices.remove(index) }
            else { selectedIndices.insert(index) }
            anchor = index
        }
        updateHeader()
        updateVisibleCards()
    }

    func selectAllPhotos() {
        selectedIndices = IndexSet(integersIn: photoURLs.indices)
        anchor = selectedIndices.first
        updateHeader()
        updateVisibleCards()
    }

    private func movePhotoSelection(right: Bool) {
        guard !photoURLs.isEmpty else { return }
        let index: Int
        if let current = right ? selectedIndices.last : selectedIndices.first {
            index = current + (right ? 1 : -1)
        } else {
            // Esc 清空选区后，从当前可见的照片开始，不跳回列表开头。
            let visible = scrollView.contentView.bounds
            let edge = right ? visible.minX : visible.maxX - scrollView.cardWidth
            let position = (edge - scrollView.inset) / strideWidth
            index = Int(right ? ceil(position) : floor(position))
        }
        let target = min(photoURLs.count - 1, max(0, index))
        selectPhoto(target, modifiers: [])
        // 目标可能在虚拟化范围外，用文档坐标滚动并给选中框留出间距。
        let x = scrollView.inset + CGFloat(target) * strideWidth - scrollView.spacing / 2
        content.scrollToVisible(NSRect(x: x, y: 0,
                                       width: strideWidth, height: content.bounds.height))
    }

    override func keyDown(with event: NSEvent) {
        if hasPhotoFocus, event.keyCode == 123 || event.keyCode == 124,
           event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty {
            movePhotoSelection(right: event.keyCode == 124)
        } else if event.keyCode == 53 {
            selectedIndices.removeAll()
            anchor = nil
            updateHeader()
            updateVisibleCards()
        } else if event.keyCode == 36 && !selectedIndices.isEmpty { clickedAddAll() }
        else { super.keyDown(with: event) }
    }

    @objc private func tabChanged() {
        let tab = Tab(rawValue: tabSeg.selectedSegment) ?? .photoBox
        switchTab(tab)
        onSelectTab?(tab)
    }

    @objc private func clickedSource(_ item: NSMenuItem) {
        guard let source, sourceBtn.isEnabled else { return }
        let filtered = item.tag == 1
        sourceBtn.isEnabled = false
        let request = UUID()
        sourceRequest = request
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let list = (filtered ? source.filtered() : source.folder()).filter { !Video.isVideo($0) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.sourceRequest == request else { return }
                self.sourceBtn.isEnabled = true
                self.onAddSource?(list)
            }
        }
    }

    @objc private func clickedImport() { onImportPhotos?() }
    @objc private func clickedAddAll() {
        if selectedIndices.isEmpty { onAddAllToCanvas?() }
        else { onAddSelected?(selectedURLs) }
    }
    @objc private func clickedReveal() { onRevealOutputs?() }
    @objc private func clickedClear() { onClearCurrentTab?() }

    // MARK: - 访达直接拖图进照片盒

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = droppedFileURLs(from: sender)
        guard !urls.isEmpty else { return [] }
        layer?.borderWidth = 2
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        layer?.borderWidth = 0
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        layer?.borderWidth = 0
        let urls = droppedFileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onDropExternalToPhotoBox?(urls)
        return true
    }

    private func droppedFileURLs(from info: NSDraggingInfo) -> [URL] {
        guard let objs = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                             options: [.urlReadingFileURLsOnly: true]) as? [URL] else {
            return []
        }
        return objs.filter { u in
            var isDir: ObjCBool = false
            return !Video.isVideo(u) && FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir) && !isDir.boolValue
        }
    }
}
