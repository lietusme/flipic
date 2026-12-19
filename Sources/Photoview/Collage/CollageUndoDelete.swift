import AppKit

/// 照片盒、成品盒里的一次删除。进入撤销时间线，⌘Z、工具栏「撤销」和「编辑」菜单都能还原。
/// 照片盒只引用照片的位置，这里记的是引用列表，不碰原文件。成品盒的文件移进 `.Trash`，不抹掉。
struct CollageTrayStep {
    enum Kind {
        /// before / after 是整个照片盒的顺序，撤销后位置和次序和删除前完全一样。
        case photoBox(before: [URL], after: [URL])
        /// 移进最近删除的成品条目。撤销放回原位，重做再移出去。
        case outputs(ids: Set<UUID>)
        /// 用模板或排版新建：撤销时整个文档换回旧的，重做时换回新的。
        case document(CollageDocumentSwap)
        /// 导入模板到库里：撤销移进最近删除，重做放回来。
        case templateAdd(id: UUID, store: CollageTemplateStore)
        /// 更新模板：撤销换回更新前的内容，重做再换回来。
        case templateUpdate(id: UUID, store: CollageTemplateStore)
    }

    let id = UUID()
    let name: String
    let kind: Kind

    var referencedPaths: Set<String> {
        switch kind {
        case .photoBox(let before, let after): return Set((before + after).map(\.path))
        case .outputs, .templateAdd, .templateUpdate: return []
        case .document(let swap): return swap.referencedPaths
        }
    }

    func undo(in c: CollageWindowController) -> Bool {
        switch kind {
        case .photoBox(let before, _):
            c.setPhotoBox(before)
            return true
        case .outputs(let ids):
            let back = CollageOutputStore.shared.restoreFromTrash(ids: ids)
            c.refreshTrayAfterOutputChange()
            return !back.isEmpty
        case .document(let swap):
            return c.undoDocumentSwap(swap)
        case .templateAdd(let id, let store):
            return (try? store.trash(id)) != nil
        case .templateUpdate(let id, let store):
            return (try? store.swapWithPrevious(id)) != nil
        }
    }

    func redo(in c: CollageWindowController) -> Bool {
        switch kind {
        case .photoBox(_, let after):
            c.setPhotoBox(after)
            return true
        case .outputs(let ids):
            let moved = CollageOutputStore.shared.moveToTrash(ids: ids, keepingInUsePaths: c.allProtectedFilePaths())
            c.refreshTrayAfterOutputChange()
            return moved?.isEmpty == false
        case .document(let swap):
            return c.redoDocumentSwap(swap)
        case .templateAdd(let id, let store):
            return (try? store.restore(id)) != nil
        case .templateUpdate(let id, let store):
            return (try? store.swapWithPrevious(id)) != nil
        }
    }
}

/// 窗口底部的提示条，带一个「撤销」按钮，默认停留 6 秒。
final class CollageUndoToastView: NSView {
    static let duration: TimeInterval = 6
    private let label = NSTextField(labelWithString: "")
    let button = NSButton()
    private var action: (() -> Void)?
    private var timer: Timer?
    private(set) var text = ""

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.backgroundColor = NSColor(srgbRed: 0.12, green: 0.52, blue: 0.96, alpha: 0.94).cgColor
        isHidden = true
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        button.isBordered = false
        button.setButtonType(.momentaryChange)
        button.target = self
        button.action = #selector(clicked)
        button.setAccessibilityIdentifier("collage.toast.undo")
        let stack = NSStackView(views: [label, button])
        stack.orientation = .horizontal
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 28)
        ])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// action 为 nil 时只显示文字，没有「撤销」按钮。
    func show(_ text: String, duration: TimeInterval = CollageUndoToastView.duration, action: (() -> Void)?) {
        timer?.invalidate()
        self.text = text
        self.action = action
        label.stringValue = text
        button.isHidden = action == nil
        button.attributedTitle = NSAttributedString(string: L10n.t("collage.btn.undo", "撤销"), attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .bold),
            .foregroundColor: NSColor.white,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ])
        isHidden = false
        timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in self?.hide() }
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        action = nil
        isHidden = true
    }

    @objc private func clicked() {
        let run = action
        hide()
        run?()
    }

    /// 自测用：等同于点一下「撤销」。
    func debugClickUndo() { if !isHidden { clicked() } }
}

/// 草稿和模板的「最近删除」：每个存储目录里的 `.Trash` 子文件夹，一项一个文件夹，
/// 删除的时间写在文件夹里的 `.trashed-at`。保留 30 天，启动时清掉过期的。
struct CollageFolderTrash {
    static let retentionDays = 30
    let root: URL
    private let fm = FileManager.default

    init(root: URL) { self.root = root }

    var directory: URL { root.appendingPathComponent(".Trash", isDirectory: true) }
    func folder(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func stamp(_ id: UUID) -> URL { folder(id).appendingPathComponent(".trashed-at") }

    func contains(_ id: UUID) -> Bool { fm.fileExists(atPath: folder(id).path) }

    var ids: [UUID] {
        ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap(UUID.init(uuidString:))
    }

    func deletedAt(_ id: UUID) -> Date {
        if let text = try? String(contentsOf: stamp(id), encoding: .utf8), let t = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return Date(timeIntervalSince1970: t)
        }
        return (try? folder(id).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    func daysLeft(_ id: UUID, now: Date = Date()) -> Int {
        let used = now.timeIntervalSince(deletedAt(id)) / 86_400
        return max(0, Int((Double(Self.retentionDays) - used).rounded(.up)))
    }

    /// 把 live 文件夹移进最近删除。
    func move(_ id: UUID, from live: URL, now: Date) throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if contains(id) { try fm.removeItem(at: folder(id)) }
        try fm.moveItem(at: live, to: folder(id))
        try? String(now.timeIntervalSince1970).write(to: stamp(id), atomically: true, encoding: .utf8)
    }

    /// 放回 live 位置。那里已经有同名文件夹时不覆盖。
    func restore(_ id: UUID, to live: URL) throws {
        guard contains(id) else { throw CocoaError(.fileNoSuchFile) }
        guard !fm.fileExists(atPath: live.path) else { throw CocoaError(.fileWriteFileExists) }
        try fm.moveItem(at: folder(id), to: live)
        try? fm.removeItem(at: live.appendingPathComponent(".trashed-at"))
    }

    func remove(_ id: UUID) {
        try? fm.removeItem(at: folder(id))
    }

    @discardableResult
    func purgeExpired(now: Date) -> [UUID] {
        let limit = TimeInterval(Self.retentionDays) * 86_400
        let expired = ids.filter { now.timeIntervalSince(deletedAt($0)) > limit }
        for id in expired { remove(id) }
        return expired
    }
}


/// 某一刻的整个文档：时间线、照片盒、草稿身份、选中项。
struct CollageDocumentSnapshot {
    var timeline: CollagePageManager.Timeline
    var photoBox: [URL]
    var draft: CollageDraftInfo?
    var selectedIDs: Set<UUID>
    var selectedIndex: Int?

    var referencedPaths: Set<String> {
        var paths = timeline.referencedPaths
        paths.formUnion(photoBox.map(\.path))
        return paths
    }
}

/// 用模板新建这一步的两端。after 在撤销时才有。
final class CollageDocumentSwap {
    let before: CollageDocumentSnapshot
    var after: CollageDocumentSnapshot?
    init(before: CollageDocumentSnapshot) { self.before = before }
    var referencedPaths: Set<String> { before.referencedPaths.union(after?.referencedPaths ?? []) }
}
