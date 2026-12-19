import AppKit

struct CollageTemplateInfo: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var created: Date
    var updated: Date
    var pageCount: Int
    var frameCount: Int
}

/// 每个模板一个文件夹：template.plist（版式项目，素材地址是虚拟的）、assets/（模板页图片、底图）、thumbnail.png。
final class CollageTemplateStore {
    static let didChange = Notification.Name("FlipicCollageTemplatesChanged")
    /// 自动化测试不碰用户的模板库；测试自己指定一个临时目录。
    static var shared: CollageTemplateStore? = {
        guard !QuietTest.on, !CommandLine.arguments.contains("--collagetest"),
              let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let store = CollageTemplateStore(root: base.appendingPathComponent(AppInfo.dataFolderName + "/Collage Templates", isDirectory: true))
        store.purgeExpiredTrash()
        return store
    }() {
        didSet { NotificationCenter.default.post(name: didChange, object: nil) }
    }

    struct Row: Equatable {
        let info: CollageTemplateInfo
        let thumbnail: URL?
    }

    private struct Record: Codable {
        var format = 1
        var info: CollageTemplateInfo
        var project: CollageProject
    }

    let root: URL
    private let fm = FileManager.default
    /// 测试可以换时钟来验证 30 天清除。
    var now: () -> Date = Date.init
    private var bin: CollageFolderTrash { CollageFolderTrash(root: root) }

    init(root: URL) { self.root = root }

    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func recordURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("template.plist") }
    private func assetsURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("assets", isDirectory: true) }
    private func thumbnailURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("thumbnail.png") }

    private func changed() { NotificationCenter.default.post(name: Self.didChange, object: nil) }

    // MARK: 读

    func rows() -> [Row] {
        let ids = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).compactMap(UUID.init(uuidString:))
        return ids.compactMap { id -> Row? in
            guard let record = try? readRecord(id) else { return nil }
            let thumb = thumbnailURL(id)
            return Row(info: record.info, thumbnail: fm.fileExists(atPath: thumb.path) ? thumb : nil)
        }.sorted { $0.info.updated > $1.info.updated }
    }

    private func readRecord(_ id: UUID, in dir: URL? = nil) throws -> Record {
        let file = dir.map { $0.appendingPathComponent("template.plist") } ?? recordURL(id)
        let record = try PropertyListDecoder().decode(Record.self, from: Data(contentsOf: file))
        guard record.format == 1, record.info.id == id, !record.project.pages.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return record
    }

    func info(_ id: UUID) -> CollageTemplateInfo? { try? readRecord(id).info }

    /// 版式项目（素材地址是虚拟的）。
    func project(_ id: UUID) throws -> CollageProject { try readRecord(id).project }

    /// 由模板生成新项目。模板页图片和底图复制到 assetsDirectory，之后删除模板也不会影响已建的拼图。
    func instantiate(_ id: UUID, assetsDirectory: URL = CollagePaste.directory) throws -> (name: String, project: CollageProject) {
        let record = try readRecord(id)
        let tag = String(UUID().uuidString.prefix(8)).lowercased()
        var copied: [String: URL] = [:]
        var failure: Error?
        let project = CollageTemplateMaker.instantiate(record.project) { name in
            if let done = copied[name] { return done }
            let source = assetsURL(id).appendingPathComponent(name)
            let dest = assetsDirectory.appendingPathComponent("tpl-\(tag)-\(name)")
            do {
                try fm.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
                try fm.copyItem(at: source, to: dest)
                copied[name] = dest
                return dest
            } catch { failure = error; return nil }
        }
        if let failure { throw failure }
        return (record.info.name, project)
    }

    // MARK: 写

    private func write(_ record: Record, build: CollageTemplateBuild) throws {
        let id = record.info.id
        let dir = folder(id)
        let assets = assetsURL(id)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        for (name, source) in build.assets {
            let dest = assets.appendingPathComponent(name)
            try? fm.removeItem(at: dest)
            try fm.copyItem(at: source, to: dest)
        }
        if let png = CollageTemplateMaker.thumbnailPNG(of: build.preview) {
            try png.write(to: thumbnailURL(id), options: .atomic)
        }
        try PropertyListEncoder().encode(record).write(to: recordURL(id), options: .atomic)
        // 新的记录写好以后再清掉不再用的素材。
        for name in (try? fm.contentsOfDirectory(atPath: assets.path)) ?? [] where build.assets[name] == nil {
            try? fm.removeItem(at: assets.appendingPathComponent(name))
        }
        _ = dir
    }

    @discardableResult
    func add(_ build: CollageTemplateBuild, name: String) throws -> CollageTemplateInfo {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        let now = Date()
        let info = CollageTemplateInfo(id: UUID(), name: title, created: now, updated: now,
                                       pageCount: build.project.pages.count, frameCount: build.frameCount)
        try write(Record(info: info, project: build.project), build: build)
        changed()
        return info
    }

    @discardableResult
    func update(_ id: UUID, with build: CollageTemplateBuild) throws -> CollageTemplateInfo {
        var info = try readRecord(id).info
        info.updated = Date()
        info.pageCount = build.project.pages.count
        info.frameCount = build.frameCount
        try write(Record(info: info, project: build.project), build: build)
        changed()
        return info
    }

    @discardableResult
    func rename(_ id: UUID, to name: String) throws -> CollageTemplateInfo {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        var record = try readRecord(id)
        record.info.name = title
        try PropertyListEncoder().encode(record).write(to: recordURL(id), options: .atomic)
        changed()
        return record.info
    }

    func delete(_ id: UUID) throws {
        try fm.removeItem(at: folder(id))
        changed()
    }

    // MARK: 更新前的备份（让「更新为当前拼图」可以撤销）

    private func previousURL(_ id: UUID) -> URL {
        root.appendingPathComponent(".Previous", isDirectory: true).appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// 更新之前把整个模板文件夹留一份。每个模板只留最近一次。
    func backupBeforeUpdate(_ id: UUID) throws {
        let dest = previousURL(id)
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: dest)
        try fm.copyItem(at: folder(id), to: dest)
    }

    /// 当前内容与更新前的备份对调。撤销和重做都是这一个动作。
    func swapWithPrevious(_ id: UUID) throws {
        let prev = previousURL(id)
        guard fm.fileExists(atPath: prev.path), fm.fileExists(atPath: folder(id).path) else { throw CocoaError(.fileNoSuchFile) }
        let tmp = prev.deletingLastPathComponent().appendingPathComponent(id.uuidString + ".swap", isDirectory: true)
        try? fm.removeItem(at: tmp)
        try fm.moveItem(at: folder(id), to: tmp)
        try fm.moveItem(at: prev, to: folder(id))
        try fm.moveItem(at: tmp, to: prev)
        changed()
    }

    // MARK: 最近删除

    struct TrashRow: Equatable {
        let info: CollageTemplateInfo
        let thumbnail: URL?
        let deletedAt: Date
        let daysLeft: Int
    }

    /// 删除模板：整个文件夹移进 `.Trash`，30 天内可恢复。
    func trash(_ id: UUID) throws {
        try bin.move(id, from: folder(id), now: now())
        changed()
    }

    func restore(_ id: UUID) throws {
        try bin.restore(id, to: folder(id))
        changed()
    }

    func purgeTrashed(_ id: UUID) {
        bin.remove(id)
        changed()
    }

    func clearTrash() {
        for id in bin.ids { bin.remove(id) }
        changed()
    }

    @discardableResult
    func purgeExpiredTrash() -> [UUID] { bin.purgeExpired(now: now()) }

    var trashedCount: Int { trashedRows().count }

    func trashedRows() -> [TrashRow] {
        let b = bin
        return b.ids.compactMap { id -> TrashRow? in
            let dir = b.folder(id)
            guard let record = try? readRecord(id, in: dir) else { return nil }
            let thumb = dir.appendingPathComponent("thumbnail.png")
            return TrashRow(info: record.info, thumbnail: fm.fileExists(atPath: thumb.path) ? thumb : nil,
                            deletedAt: b.deletedAt(id), daysLeft: b.daysLeft(id, now: now()))
        }.sorted { $0.deletedAt > $1.deletedAt }
    }

    // MARK: 文件

    /// 单文件模板的内容。
    func fileData(_ id: UUID) throws -> Data {
        let record = try readRecord(id)
        var assets: [String: Data] = [:]
        for name in (try? fm.contentsOfDirectory(atPath: assetsURL(id).path)) ?? [] {
            assets[name] = try Data(contentsOf: assetsURL(id).appendingPathComponent(name))
        }
        let file = CollageTemplateFile(name: record.info.name, created: record.info.created, project: record.project,
                                       assets: assets, thumbnail: try? Data(contentsOf: thumbnailURL(id)))
        return try file.encoded()
    }

    @discardableResult
    func importFile(_ data: Data) throws -> CollageTemplateInfo {
        let file = try CollageTemplateFile.decode(data)
        let now = Date()
        let info = CollageTemplateInfo(id: UUID(), name: file.name.isEmpty ? L10n.t("tpl.untitled", "未命名模板") : file.name,
                                       created: file.created, updated: now,
                                       pageCount: file.project.pages.count, frameCount: file.project.emptyFrameCount)
        let id = info.id
        do {
            try fm.createDirectory(at: assetsURL(id), withIntermediateDirectories: true)
            for (name, bytes) in file.assets { try bytes.write(to: assetsURL(id).appendingPathComponent(name), options: .atomic) }
            if let thumb = file.thumbnail { try thumb.write(to: thumbnailURL(id), options: .atomic) }
            try PropertyListEncoder().encode(Record(info: info, project: file.project)).write(to: recordURL(id), options: .atomic)
        } catch {
            try? fm.removeItem(at: folder(id))
            throw error
        }
        changed()
        return info
    }
}
