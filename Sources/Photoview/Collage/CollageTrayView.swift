import AppKit
import Foundation

/// 底部「照片盒 / 成品盒」共享素材坞里的可拖拽缩略图卡片
final class CollageTrayItemView: NSView, NSDraggingSource {
    let url: URL
    let subtitle: String
    let isOutput: Bool
    let outputEntryID: UUID?
    let isReusableGroup: Bool
    var onDoubleClick: (() -> Void)?
    var onDelete: (() -> Void)?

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

        var constraints: [NSLayoutConstraint] = [
            widthAnchor.constraint(equalToConstant: 78),
            heightAnchor.constraint(equalToConstant: 74),

            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),

            badgeLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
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
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let cg = CollageRenderer.loadCGImage(url: u, maxPixel: 200, useCache: true) else { return }
            let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            DispatchQueue.main.async {
                self?.imageView.image = img
            }
        }
    }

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
        layer?.borderColor = defaultBorderColor().cgColor
    }

    @objc private func clickedDelete() {
        onDelete?()
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPt = convert(event.locationInWindow, from: nil)
        didStartDrag = false
        if event.clickCount == 2 {
            onDoubleClick?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag else { return }
        let pt = convert(event.locationInWindow, from: nil)
        guard hypot(pt.x - mouseDownPt.x, pt.y - mouseDownPt.y) >= 4 else { return }
        didStartDrag = true

        let pbItem = NSPasteboardItem()
        pbItem.setString(url.path, forType: CollageDragType.internalURL)
        pbItem.setString(url.absoluteString, forType: .fileURL)
        if let oid = outputEntryID {
            pbItem.setString(oid.uuidString, forType: CollageDragType.outputEntryID)
        }
        let dragItem = NSDraggingItem(pasteboardWriter: pbItem)
        let preview = imageView.image ?? NSImage(size: bounds.size)
        dragItem.setDraggingFrame(bounds, contents: preview)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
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

    private let scrollView = NSScrollView()
    private let stripStack = NSStackView()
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

        stripStack.orientation = .horizontal
        stripStack.alignment = .centerY
        stripStack.spacing = 8
        stripStack.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
        stripStack.translatesAutoresizingMaskIntoConstraints = false

        let docContainer = NSView()
        docContainer.translatesAutoresizingMaskIntoConstraints = false
        docContainer.addSubview(stripStack)

        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.documentView = docContainer
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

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

            stripStack.topAnchor.constraint(equalTo: docContainer.topAnchor),
            stripStack.bottomAnchor.constraint(equalTo: docContainer.bottomAnchor),
            stripStack.leadingAnchor.constraint(equalTo: docContainer.leadingAnchor),
            stripStack.trailingAnchor.constraint(equalTo: docContainer.trailingAnchor),
            docContainer.heightAnchor.constraint(equalTo: scrollView.heightAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])

        refreshUI()
    }

    func update(photoURLs: [URL], outputs: [CollageOutputEntry]) {
        self.photoURLs = photoURLs
        self.outputs = outputs
        refreshUI()
    }

    func switchTab(_ tab: Tab) {
        activeTab = tab
        tabSeg.selectedSegment = tab.rawValue
        refreshUI()
    }

    private func refreshUI() {
        tabSeg.setLabel(L10n.f("collage.tray.photoBoxCount", "照片盒 (%d)", photoURLs.count), forSegment: 0)
        tabSeg.setLabel(L10n.f("collage.tray.outputBoxCount", "成品盒 (%d)", outputs.count), forSegment: 1)

        importBtn.isHidden = (activeTab != .photoBox)
        addAllBtn.isHidden = (activeTab != .photoBox)
        revealBtn.isHidden = (activeTab != .outputBox || outputs.isEmpty)

        for v in stripStack.arrangedSubviews {
            stripStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        if activeTab == .photoBox {
            emptyLabel.isHidden = !photoURLs.isEmpty
            emptyLabel.stringValue = L10n.t("collage.tray.emptyPhotos", "把照片从访达拖到这里，或点右上角「+ 导入照片…」；拖拽缩略图到画布即可拼图或替换")
            for u in photoURLs {
                let card = CollageTrayItemView(url: u, subtitle: u.deletingPathExtension().lastPathComponent, isOutput: false)
                card.onDoubleClick = { [weak self] in self?.onDoubleClickItem?(u, nil) }
                card.onDelete = { [weak self] in self?.onDeletePhotoBoxURL?(u) }
                stripStack.addArrangedSubview(card)
            }
        } else {
            emptyLabel.isHidden = !outputs.isEmpty
            emptyLabel.stringValue = L10n.t("collage.tray.emptyOutputs", "点顶部「存入成品盒」或右侧「将选中存入成品盒」后，成品与可编辑组合都会留在这里，拖回画布或长图即可二次复用")
            for e in outputs {
                let card = CollageTrayItemView(
                    url: e.url,
                    subtitle: e.name,
                    isOutput: true,
                    outputEntryID: e.id,
                    isReusableGroup: e.reusableGroup != nil
                )
                card.onDoubleClick = { [weak self] in self?.onDoubleClickItem?(e.url, e.id) }
                card.onDelete = { [weak self] in self?.onDeleteOutputID?(e.id) }
                stripStack.addArrangedSubview(card)
            }
        }
    }

    @objc private func tabChanged() {
        let tab = Tab(rawValue: tabSeg.selectedSegment) ?? .photoBox
        activeTab = tab
        refreshUI()
        onSelectTab?(tab)
    }

    @objc private func clickedImport() { onImportPhotos?() }
    @objc private func clickedAddAll() { onAddAllToCanvas?() }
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
