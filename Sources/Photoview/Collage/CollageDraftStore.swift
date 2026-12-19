import AppKit
import ImageIO

/// One atomic document per draft. The list can read the header without decoding the layers.
struct CollageDraftInfo: Codable, Equatable {
    let id: UUID
    var name: String
    var edited: Date
    var mode: CollageMode
    var revision = UUID()
    /// 多页项目的页数。单页草稿没有这一项。
    var pageCount: Int? = nil
}

struct CollageDraft: Codable, Equatable {
    var info: CollageDraftInfo
    var state: CollageDocumentState
    var photos: [URL]
    var bookmarks: [String: Data]? = nil
    /// 多页项目（所有页面与模板页）。旧草稿和只有一页的草稿没有这一项，打开就是一页。
    /// state 始终是正在编辑的那一页，旧版本也能读出一页，不会丢稿。
    var project: CollageProject? = nil
    let format: Int

    init(info: CollageDraftInfo, state: CollageDocumentState, photos: [URL]) {
        self.info = info
        self.state = state
        self.photos = photos
        format = 1
    }

    /// Keep every reference to the same file in sync, including hidden template slots.
    mutating func mapFiles(_ transform: (URL) throws -> URL) rethrows {
        try Self.mapFiles(in: &state, transform)
        if var project {
            for i in project.pages.indices { try Self.mapFiles(in: &project.pages[i].state, transform) }
            for i in project.masters.indices { try Self.mapFiles(in: &project.masters[i].state, transform) }
            self.project = project
        }
        for i in photos.indices { photos[i] = try transform(photos[i]) }
    }

    static func mapFiles(in state: inout CollageDocumentState, _ transform: (URL) throws -> URL) rethrows {
        if case .image(let url) = state.background { state.background = .image(try transform(url)) }
        for i in state.photoSlots.indices { state.photoSlots[i].url = try transform(state.photoSlots[i].url) }
        for i in state.templateItems.indices {
            if let item = state.templateItems[i], !item.isPlaceholder { state.templateItems[i]?.url = try transform(item.url) }
        }
        for i in state.freeformItems.indices where state.freeformItems[i].textLayer == nil && !state.freeformItems[i].isPlaceholder {
            state.freeformItems[i].url = try transform(state.freeformItems[i].url)
        }
        for i in state.stripItems.indices where !state.stripItems[i].isPlaceholder {
            state.stripItems[i].url = try transform(state.stripItems[i].url)
        }
    }

    /// 草稿里第一页的状态（草稿列表缩略图用）。
    var firstPageState: CollageDocumentState {
        guard let project, let first = project.pages.first else { return state }
        var page = first.state
        page.masterLayer = first.masterID.flatMap { id in project.masters.first { $0.id == id } }.map { CollageMasterLayer($0.state) }
        return page
    }
}

final class CollageDraftStore {
    static let thumbnailsChanged = Notification.Name("FlipicCollageDraftPreview")
    static var shared: CollageDraftStore? = {
        // Regular automated tests must never create drafts in the user's library.
        guard !QuietTest.on, !CommandLine.arguments.contains("--collagetest"),
              let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let store = CollageDraftStore(root: base.appendingPathComponent(AppInfo.dataFolderName + "/Collage Drafts", isDirectory: true))
        store.purgeExpiredTrash()
        return store
    }()

    struct Row {
        let info: CollageDraftInfo
        let interrupted: Bool
        let damaged: Bool
        var thumbnail: URL?
    }

    private struct Header: Decodable { let info: CollageDraftInfo; let format: Int }
    private let root: URL
    private let imports: URL
    private let io = DispatchQueue(label: "flipic.collage.drafts", qos: .userInitiated)
    private let render = DispatchQueue(label: "flipic.collage.draft-preview", qos: .utility)
    private let fm = FileManager.default
    /// 最近删除的草稿。测试可以换时钟。
    var now: () -> Date = Date.init
    private var bin: CollageFolderTrash { CollageFolderTrash(root: root) }
    // Accessed only on io. A slow RAW preview must never hold up a checkpoint or a quit.
    private var rendering: [UUID: UUID] = [:]
    private var failure: Error?
    private var lastWrite: UUID?
    // Only the main thread submits snapshots. Coalesce queued edits, but never cancel
    // the first save of a new document or work which is already running.
    private var pending: DispatchWorkItem?
    private var submitted: UUID?

    init(root: URL, imports: URL = CollagePaste.directory) {
        self.root = root
        self.imports = imports
    }

    func manages(_ url: URL) -> Bool {
        url.path.hasPrefix(root.path + "/") || url.path.hasPrefix(imports.path + "/")
    }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func marker(_ id: UUID) -> URL { root.appendingPathComponent(".open-" + id.uuidString) }
    private func exists(_ file: URL) -> Bool { fm.fileExists(atPath: file.path) }

    var hasInterruptedDraft: Bool {
        io.sync {
            let files = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
            return files.contains { name in
                guard name.hasPrefix(".open-"), let id = UUID(uuidString: String(name.dropFirst(6))) else { return false }
                return exists(folder(id).appendingPathComponent("draft.plist"))
            }
        }
    }

    private func header(_ file: URL, id: UUID) throws -> CollageDraftInfo {
        let h = try PropertyListDecoder().decode(Header.self, from: Data(contentsOf: file, options: .mappedIfSafe))
        guard h.info.id == id, h.format == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return h.info
    }

    func rows(active: UUID?) throws -> [Row] {
        try io.sync {
            guard exists(root) else { return [] }
            let ids = try fm.contentsOfDirectory(atPath: root.path).compactMap(UUID.init(uuidString:))
            return ids.compactMap { id -> Row? in
                let dir = folder(id)
                let file = dir.appendingPathComponent("draft.plist")
                let backup = dir.appendingPathComponent("previous.plist")
                guard exists(file) || exists(backup) else { return nil }
                let current = try? header(file, id: id)
                let info = current ?? (try? header(backup, id: id))
                let thumbnail = dir.appendingPathComponent("preview.jpg")
                if let info, rendering[id] == nil,
                   !exists(thumbnail) || (try? String(contentsOf: dir.appendingPathComponent("preview.id"), encoding: .utf8)) != info.revision.uuidString {
                    schedulePreview(info)
                }
                let fallback = CollageDraftInfo(id: id, name: L10n.t("draft.unreadable", "无法读取草稿"),
                                                edited: .distantPast, mode: .template)
                return Row(info: info ?? fallback, interrupted: active != id && exists(marker(id)),
                           damaged: info == nil, thumbnail: exists(thumbnail) ? thumbnail : nil)
            }.sorted {
                if $0.interrupted != $1.interrupted { return $0.interrupted }
                return $0.info.edited > $1.info.edited
            }
        }
    }

    private func decode(_ file: URL, id: UUID) throws -> CollageDraft {
        let draft = try PropertyListDecoder().decode(CollageDraft.self, from: Data(contentsOf: file))
        guard draft.format == 1, draft.info.id == id, draft.info.mode == draft.state.mode,
              draft.photos.allSatisfy(\.isFileURL), draft.state.photoSlots.allSatisfy({ $0.url.isFileURL }),
              draft.state.freeformItems.allSatisfy({ $0.textLayer != nil || $0.url.isFileURL }),
              draft.state.stripItems.allSatisfy({ $0.url.isFileURL }),
              draft.state.templateItems.allSatisfy({ $0?.url.isFileURL != false }),
              (1...6).contains(draft.state.customCols), (1...6).contains(draft.state.customRows)
        else { throw CocoaError(.fileReadCorruptFile) }
        if case let .image(url) = draft.state.background, !url.isFileURL { throw CocoaError(.fileReadCorruptFile) }
        for page in draft.project?.allStates ?? [] {
            guard page.photoSlots.allSatisfy({ $0.url.isFileURL }),
                  page.freeformItems.allSatisfy({ $0.textLayer != nil || $0.url.isFileURL }),
                  page.stripItems.allSatisfy({ $0.url.isFileURL }),
                  page.templateItems.allSatisfy({ $0?.url.isFileURL != false }),
                  (1...6).contains(page.customCols), (1...6).contains(page.customRows)
            else { throw CocoaError(.fileReadCorruptFile) }
            if case let .image(url) = page.background, !url.isFileURL { throw CocoaError(.fileReadCorruptFile) }
        }
        return draft
    }

    private func read(_ id: UUID) throws -> (draft: CollageDraft, backup: Bool) {
        let dir = folder(id)
        do { return (try decode(dir.appendingPathComponent("draft.plist"), id: id), false) }
        catch {
            lastWrite = nil
            guard let previous = try? decode(dir.appendingPathComponent("previous.plist"), id: id) else { throw error }
            return (previous, true)
        }
    }

    func load(_ id: UUID) throws -> (draft: CollageDraft, backup: Bool) {
        try io.sync {
            return try read(id)
        }
    }

    /// Cache entries can be evicted or explicitly cleared. Keep private copies of generated
    /// images, not the user's RAWs. A duplicate gets its own links, even after deleting the original.
    private func protectAssets(_ draft: inout CollageDraft, dir: URL) throws {
        let cache = CollageOutputStore.directory.standardizedFileURL.path + "/"
        let imports = self.imports.standardizedFileURL.path + "/"
        let drafts = root.standardizedFileURL.path + "/"
        let assets = dir.appendingPathComponent("Assets", isDirectory: true)
        var mapped = [URL: URL]()
        try draft.mapFiles { url in
            if let result = mapped[url] { return result }
            guard url.isFileURL else { throw CocoaError(.fileReadCorruptFile) }
            let path = url.path
            if path.hasPrefix(cache) || path.hasPrefix(imports) || path.hasPrefix(drafts) {
                let dest = assets.appendingPathComponent(url.lastPathComponent)
                if url != dest && !exists(dest) {
                    try fm.createDirectory(at: assets, withIntermediateDirectories: true)
                    do { try fm.linkItem(at: url, to: dest) }
                    catch { try fm.copyItem(at: url, to: dest) }
                }
                mapped[url] = dest
                return dest
            }
            return url
        }
    }

    private func write(_ snapshot: CollageDraft, editing: Bool) throws {
        let id = snapshot.info.id
        let dir = folder(id)
        // 已经移进最近删除的草稿不再被自动保存写回草稿列表。
        if bin.contains(id) && !exists(dir) { return }
        let current = dir.appendingPathComponent("draft.plist")
        let previous = dir.appendingPathComponent("previous.plist")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var draft = snapshot
        try protectAssets(&draft, dir: dir)
        let data = try PropertyListEncoder().encode(draft)
        if editing && !exists(marker(id)) { try Data().write(to: marker(id), options: .atomic) }
        // Never replace the last good backup with an unreadable record.
        if exists(current), lastWrite == id || (try? decode(current, id: id)) != nil {
            try? fm.removeItem(at: previous)
            do { try fm.linkItem(at: current, to: previous) }
            catch { try fm.copyItem(at: current, to: previous) }
        }
        CollageDiag.autosave()
        try data.write(to: current, options: .atomic)
        lastWrite = id
        schedulePreview(draft.info)
    }

    func save(_ draft: CollageDraft, completion: @escaping (Error?) -> Void) {
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do { try self.write(draft, editing: true); self.failure = nil }
            catch { self.failure = error }
            let result = self.failure
            DispatchQueue.main.async { completion(result) }
        }
        pending?.cancel()
        pending = submitted == draft.info.id ? task : nil
        submitted = draft.info.id
        io.async(execute: task)
    }

    /// Wait only for the document writes (never preview rendering). A failed save blocks a switch.
    func flush() throws {
        try io.sync { if let failure { throw failure } }
    }

    func finish(_ id: UUID) {
        pending = nil
        submitted = nil
        io.sync {
            if failure == nil { try? fm.removeItem(at: marker(id)) }
            failure = nil
            lastWrite = nil
        }
    }

    func rename(_ id: UUID, to name: String) throws -> CollageDraftInfo {
        try io.sync {
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
            var draft = try read(id).draft
            draft.info.name = title
            try write(draft, editing: false)
            return draft.info
        }
    }

    func duplicate(_ id: UUID) throws -> CollageDraftInfo {
        try io.sync {
            var copy = try read(id).draft
            copy.info = CollageDraftInfo(id: UUID(), name: L10n.f("draft.copyName", "%@ 副本", copy.info.name),
                                         edited: Date(), mode: copy.state.mode, pageCount: copy.info.pageCount)
            try write(copy, editing: false)
            return copy.info
        }
    }

    func delete(_ id: UUID) throws {
        try io.sync {
            try fm.removeItem(at: folder(id))
            rendering[id] = nil
            try? fm.removeItem(at: marker(id))
            if lastWrite == id { lastWrite = nil }
        }
    }

    // MARK: 最近删除

    struct TrashRow {
        let row: Row
        let deletedAt: Date
        let daysLeft: Int
    }

    /// 删除草稿：整个文件夹（含素材副本）移进 `.Trash`，30 天内可恢复。原照片不动。
    func trash(_ id: UUID) throws {
        try io.sync {
            try bin.move(id, from: folder(id), now: now())
            rendering[id] = nil
            try? fm.removeItem(at: marker(id))
            if lastWrite == id { lastWrite = nil }
        }
    }

    func restore(_ id: UUID) throws {
        try io.sync { try bin.restore(id, to: folder(id)) }
    }

    func purgeTrashed(_ id: UUID) {
        io.sync { bin.remove(id) }
    }

    func clearTrash() {
        io.sync { for id in bin.ids { bin.remove(id) } }
    }

    @discardableResult
    func purgeExpiredTrash() -> [UUID] {
        io.sync { bin.purgeExpired(now: now()) }
    }

    var trashedCount: Int { io.sync { bin.ids.count } }

    func trashedRows() -> [TrashRow] {
        io.sync {
            let t = bin
            return t.ids.compactMap { id -> TrashRow? in
                let dir = t.folder(id)
                let file = dir.appendingPathComponent("draft.plist")
                let backup = dir.appendingPathComponent("previous.plist")
                let info = (try? header(file, id: id)) ?? (try? header(backup, id: id))
                let thumb = dir.appendingPathComponent("preview.jpg")
                let fallback = CollageDraftInfo(id: id, name: L10n.t("draft.unreadable", "无法读取草稿"), edited: .distantPast, mode: .template)
                let row = Row(info: info ?? fallback, interrupted: false, damaged: info == nil, thumbnail: exists(thumb) ? thumb : nil)
                return TrashRow(row: row, deletedAt: t.deletedAt(id), daysLeft: t.daysLeft(id, now: now()))
            }.sorted { $0.deletedAt > $1.deletedAt }
        }
    }

    private func schedulePreview(_ info: CollageDraftInfo) {
        let id = info.id
        rendering[id] = info.revision
        render.asyncAfter(deadline: .now() + 0.35) {
            let draft = self.io.sync { () -> CollageDraft? in
                guard self.rendering[id] == info.revision else { return nil }
                guard let doc = try? self.read(id).draft else { self.rendering[id] = nil; return nil }
                return doc
            }
            guard let draft else { return }
            let data = autoreleasepool { () -> Data? in
                guard let image = CollageRenderer.renderFinalCGImage(state: draft.firstPageState, allowMissingFallback: true, thumbnail: true, showPlaceholders: true) else { return nil }
                let bytes = NSMutableData()
                guard let dest = CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil) else { return nil }
                CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
                return CGImageDestinationFinalize(dest) ? bytes as Data : nil
            }
            self.io.async {
                guard self.rendering[id] == info.revision else { return }
                self.rendering[id] = nil
                let dir = self.folder(id)
                guard let data, self.exists(dir) else { return }
                do {
                    try data.write(to: dir.appendingPathComponent("preview.jpg"), options: .atomic)
                    try info.revision.uuidString.write(to: dir.appendingPathComponent("preview.id"), atomically: true, encoding: .utf8)
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: Self.thumbnailsChanged, object: info,
                                                        userInfo: ["file": dir.appendingPathComponent("preview.jpg")])
                    }
                } catch { /* A missing preview is regenerated the next time the list opens. */ }
            }
        }
    }
}
