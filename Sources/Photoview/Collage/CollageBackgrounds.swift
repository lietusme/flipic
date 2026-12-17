import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// 精选纯色与渐变画布预设 + 程序化高清艺术纸纹 + 自动取莫兰迪底色 + 本地底图库
enum CollageBackgrounds {
    struct SolidPreset {
        let name: String
        let hex: String
    }

    struct GradientPreset {
        let name: String
        let startHex: String
        let endHex: String
        let angleDeg: CGFloat
    }

    static var solidPresets: [SolidPreset] {
        [
            SolidPreset(name: L10n.t("collage.bg.white", "纯白"), hex: "#FFFFFF"),
            SolidPreset(name: L10n.t("collage.bg.ivory", "暖宣白"), hex: "#F6F1E7"),
            SolidPreset(name: L10n.t("collage.bg.linen", "浅米灰"), hex: "#EAE6DF"),
            SolidPreset(name: L10n.t("collage.bg.dark", "暗房黑"), hex: "#141416"),
            SolidPreset(name: L10n.t("collage.bg.sage", "莫兰迪绿"), hex: "#647260"),
            SolidPreset(name: L10n.t("collage.bg.burgundy", "复古酒红"), hex: "#5E1F24"),
            SolidPreset(name: L10n.t("collage.bg.champagne", "香槟暖砂"), hex: "#E2D5BE"),
            SolidPreset(name: L10n.t("collage.bg.slate", "冷静灰蓝"), hex: "#3B444E"),
        ]
    }

    static var gradientPresets: [GradientPreset] {
        [
            GradientPreset(name: L10n.t("collage.grad.dawn", "暖光晨曦"), startHex: "#FAF5EC", endHex: "#E8DAC5", angleDeg: 135),
            GradientPreset(name: L10n.t("collage.grad.mist", "柔雾浅灰"), startHex: "#F5F6F8", endHex: "#DDE1E7", angleDeg: 180),
            GradientPreset(name: L10n.t("collage.grad.rose", "香槟微醺"), startHex: "#F7ECE8", endHex: "#DFC8BF", angleDeg: 135),
            GradientPreset(name: L10n.t("collage.grad.sage", "林雾莫兰迪"), startHex: "#E5EAE3", endHex: "#BFCAC0", angleDeg: 150),
            GradientPreset(name: L10n.t("collage.grad.crimson", "中式绛红"), startHex: "#7A2229", endHex: "#421116", angleDeg: 160),
            GradientPreset(name: L10n.t("collage.grad.noir", "暗房深灰"), startHex: "#26282D", endHex: "#111214", angleDeg: 160),
        ]
    }

    // MARK: - 自动从当前照片提取和谐低饱和莫兰迪底色

    static func extractMorandiHex(from urls: [URL]) -> String {
        guard let first = urls.first,
              let src = CGImageSourceCreateWithURL(first as CFURL, nil) else {
            return "#EAE4D9"
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 48,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            return "#EAE4D9"
        }
        let w = 24, h = 24
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let ptr = ctx.data else {
            return "#EAE4D9"
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let buf = ptr.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var sr: CGFloat = 0, sg: CGFloat = 0, sb: CGFloat = 0
        let total = CGFloat(w * h)
        for i in 0..<(w * h) {
            sr += CGFloat(buf[i * 4]) / 255.0
            sg += CGFloat(buf[i * 4 + 1]) / 255.0
            sb += CGFloat(buf[i * 4 + 2]) / 255.0
        }
        let avg = NSColor(srgbRed: sr / total, green: sg / total, blue: sb / total, alpha: 1.0)
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 1
        avg.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
        // 调制为柔和、低饱和、高明度的画册衬底色，不抢照片主体
        let muted = NSColor(hue: hue, saturation: min(0.16, max(0.05, sat * 0.35)),
                            brightness: bri < 0.35 ? 0.20 : 0.92, alpha: 1.0)
        return CollageColorHex.hex(of: muted)
    }

    // MARK: - 0 体积程序化高清纸纹 / 亚麻 / 暗房肌理合成

    private final class ImageBox { let image: CGImage; init(_ img: CGImage) { image = img } }
    private static let paperCache: NSCache<NSString, ImageBox> = {
        let c = NSCache<NSString, ImageBox>()
        c.countLimit = 16
        return c
    }()

    /// 原有四款纸纹保留旧的尺寸、种子与采样规则，保证已有草稿重新导出的纹理不变。
    static func legacyPaperTexture(style: CollagePaperStyle, size: CGSize) -> CGImage? {
        let tw = max(64, min(2400, Int(size.width.rounded())))
        let th = max(64, min(2400, Int(size.height.rounded())))
        // 量化缓存键（避免微调尺寸反复重算）
        let qw = ((tw + 63) / 64) * 64
        let qh = ((th + 63) / 64) * 64
        let key = "\(style.rawValue)-\(qw)x\(qh)" as NSString
        if let hit = paperCache.object(forKey: key) { return hit.image }

        // 先在 512 级别高频纹理上绘制平滑颗粒与植物纤维，再按需要渲染
        let pw = min(qw, 1280)
        let ph = min(qh, 1280)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8,
                                  bytesPerRow: pw * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { return nil }

        let base = CollageColorHex.color(style.baseHex)
        let br = base.redComponent * 255.0
        let bg = base.greenComponent * 255.0
        let bb = base.blueComponent * 255.0

        let buf = raw.bindMemory(to: UInt8.self, capacity: pw * ph * 4)
        var state: UInt64 = style.rawValue.utf8.reduce(0x9E3779B97F4A7C15) { ($0 &* 1315423911) ^ UInt64($1) }
        @inline(__always) func nextRand() -> UInt32 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return UInt32(truncatingIfNeeded: state)
        }

        let grainAmp: CGFloat
        switch style {
        case .xuanWarm:    grainAmp = 9.0
        case .cottonWhite: grainAmp = 5.0
        case .linenSand:   grainAmp = 7.5
        case .darkroom:    grainAmp = 7.0
        default: return nil
        }

        for y in 0..<ph {
            let rowWave: CGFloat = (style == .linenSand)
                ? (sin(CGFloat(y) * 0.55) * 3.5)
                : (sin(CGFloat(y) * 0.045) * 1.5)
            for x in 0..<pw {
                let r1 = CGFloat(nextRand() & 0xFF) / 255.0 - 0.5
                let colWave: CGFloat = (style == .linenSand)
                    ? (cos(CGFloat(x) * 0.55) * 3.0)
                    : 0
                // 柔和云雾起伏（宣纸自然明暗）
                let cloud: CGFloat = (style == .xuanWarm || style == .linenSand)
                    ? (sin(CGFloat(x) * 0.012 + cos(CGFloat(y) * 0.015)) * 3.2)
                    : 0
                let delta = r1 * grainAmp + rowWave + colWave + cloud
                let idx = (y * pw + x) * 4
                buf[idx]     = UInt8(max(0, min(255, Int((br + delta).rounded()))))
                buf[idx + 1] = UInt8(max(0, min(255, Int((bg + delta * 0.96).rounded()))))
                buf[idx + 2] = UInt8(max(0, min(255, Int((bb + delta * 0.88).rounded()))))
                buf[idx + 3] = 255
            }
        }

        // 宣纸专属：叠加细腻手工植物纤维短丝与微米茶色斑点
        if style == .xuanWarm {
            ctx.saveGState()
            let fleckCount = max(160, (pw * ph) / 3600)
            for _ in 0..<fleckCount {
                let fx = CGFloat(nextRand() % UInt32(pw))
                let fy = CGFloat(nextRand() % UInt32(ph))
                let len = CGFloat(2 + (nextRand() % 9))
                let ang = CGFloat(nextRand() % 360) * .pi / 180.0
                let alpha = CGFloat(4 + (nextRand() % 11)) / 100.0
                ctx.setStrokeColor(CGColor(colorSpace: cs, components: [0.52, 0.43, 0.31, alpha])!)
                ctx.setLineWidth(0.7 + CGFloat(nextRand() % 10) / 15.0)
                ctx.move(to: CGPoint(x: fx, y: fy))
                ctx.addLine(to: CGPoint(x: fx + cos(ang) * len, y: fy + sin(ang) * len))
                ctx.strokePath()
            }
            ctx.restoreGState()
        } else if style == .darkroom {
            // 暗房柔和暗角（极克制）
            if let grad = CGGradient(
                colorsSpace: cs,
                colors: [
                    CGColor(colorSpace: cs, components: [1, 1, 1, 0.025])!,
                    CGColor(colorSpace: cs, components: [0, 0, 0, 0.16])!,
                ] as CFArray,
                locations: [0, 1]
            ) {
                let c = CGPoint(x: CGFloat(pw) * 0.5, y: CGFloat(ph) * 0.5)
                ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0,
                                       endCenter: c, endRadius: hypot(CGFloat(pw), CGFloat(ph)) * 0.62,
                                       options: [.drawsAfterEndLocation])
            }
        }

        guard let img = ctx.makeImage() else { return nil }
        paperCache.setObject(ImageBox(img), forKey: key)
        return img
    }
}

/// 用户本地底图库管理（支持挂载本地底图文件夹 + 单图导入，持久化存储不重复弹授权）
final class CollageBackgroundLibrary {
    static let shared = CollageBackgroundLibrary()
    static let didChangeNotification = Notification.Name("FlipicCollageBackgroundLibraryDidChange")

    private let folderBookmarksKey = "collage.bgFolderBookmarks"
    private let folderPathsKey = "collage.bgFolderPaths"
    private let singlePathsKey = "collage.bgSinglePaths"
    private let excludedKey = "collage.bgHiddenPaths"
    private var excluded: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: excludedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: excludedKey) }
    }

    private var activeScopedURLs: [URL] = []
    private(set) var folderURLs: [URL] = []
    private(set) var imageURLs: [URL] = []

    private init() {
        restore()
    }

    private func restore() {
        stopScopedAccess()
        var folders: [URL] = []
        if let bookmarks = UserDefaults.standard.array(forKey: folderBookmarksKey) as? [Data] {
            for data in bookmarks {
                var stale = false
                if let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope],
                                      relativeTo: nil, bookmarkDataIsStale: &stale) {
                    if url.startAccessingSecurityScopedResource() {
                        activeScopedURLs.append(url)
                    }
                    if FileManager.default.fileExists(atPath: url.path) {
                        folders.append(url)
                    }
                }
            }
        }
        if let paths = UserDefaults.standard.stringArray(forKey: folderPathsKey) {
            for p in paths {
                let u = URL(fileURLWithPath: p)
                if FileManager.default.fileExists(atPath: u.path), !folders.contains(u) {
                    folders.append(u)
                }
            }
        }
        folderURLs = folders
        // 首次点开底图库时 shared 仍在初始化。此时通知侧栏刷新会递归读取 shared。
        imageURLs = scanImages()
    }

    func addFolder(_ url: URL) {
        excluded = excluded.filter { !$0.hasPrefix(url.path + "/") }
        guard !folderURLs.contains(url) else {
            rescan()
            return
        }
        if !activeScopedURLs.contains(url), url.startAccessingSecurityScopedResource() {
            activeScopedURLs.append(url)
        }
        folderURLs.append(url)
        persistFolders()
        rescan()
    }

    func addImages(_ urls: [URL]) {
        let valid = urls.filter { Self.isBackgroundImage($0) }
        guard !valid.isEmpty else { return }
        excluded.subtract(valid.map(\.path))
        var singles = savedSinglePaths()
        for u in valid where !singles.contains(u.path) {
            singles.append(u.path)
        }
        UserDefaults.standard.set(singles, forKey: singlePathsKey)
        rescan()
    }

    /// 移除的是图库引用。目录内的文件须记住排除项，重扫时才不会再次出现。
    func removeImage(_ url: URL) {
        UserDefaults.standard.set(savedSinglePaths().filter { $0 != url.path }, forKey: singlePathsKey)
        if folderURLs.contains(where: { url.path.hasPrefix($0.path + "/") }) { excluded.insert(url.path) }
        rescan()
    }

    func removeFolder(_ url: URL) {
        folderURLs.removeAll { $0 == url }
        excluded = excluded.filter { path in folderURLs.contains { path.hasPrefix($0.path + "/") } }
        persistFolders()
        // 正在使用的底图和撤销历史仍可能引用目录中的文件，本次会话保留授权。
        rescan()
    }

    func removeAllCustom() {
        UserDefaults.standard.removeObject(forKey: excludedKey)
        folderURLs = []
        UserDefaults.standard.removeObject(forKey: folderBookmarksKey)
        UserDefaults.standard.removeObject(forKey: folderPathsKey)
        UserDefaults.standard.removeObject(forKey: singlePathsKey)
        rescan()
    }

    func rescan() {
        imageURLs = scanImages()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    private func scanImages() -> [URL] {
        var found: [URL] = []
        var seen = Set<String>()
        let fm = FileManager.default

        for path in savedSinglePaths() {
            let u = URL(fileURLWithPath: path)
            if fm.fileExists(atPath: u.path), seen.insert(u.path).inserted {
                found.append(u)
            }
        }

        let hidden = excluded
        for dir in folderURLs {
            guard let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let fileURL as URL in enumerator {
                if Self.isBackgroundImage(fileURL), !hidden.contains(fileURL.path), seen.insert(fileURL.path).inserted {
                    found.append(fileURL)
                    if found.count >= 400 { break }
                }
            }
            if found.count >= 400 { break }
        }

        return found
    }

    private func savedSinglePaths() -> [String] {
        UserDefaults.standard.stringArray(forKey: singlePathsKey) ?? []
    }

    private func persistFolders() {
        var bookmarks: [Data] = []
        var paths: [String] = []
        for u in folderURLs {
            paths.append(u.path)
            if let data = try? u.bookmarkData(options: [.withSecurityScope],
                                              includingResourceValuesForKeys: nil,
                                              relativeTo: nil) {
                bookmarks.append(data)
            }
        }
        UserDefaults.standard.set(bookmarks, forKey: folderBookmarksKey)
        UserDefaults.standard.set(paths, forKey: folderPathsKey)
    }

    private func stopScopedAccess() {
        for u in activeScopedURLs { u.stopAccessingSecurityScopedResource() }
        activeScopedURLs.removeAll()
    }

    private static let bgExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif", "tif", "tiff", "bmp", "avif"]

    static func isBackgroundImage(_ url: URL) -> Bool {
        bgExts.contains(url.pathExtension.lowercased())
    }
}

/// 成品盒存储（站内闭环：存为成品或组合后直接进入成品盒，且保护正在画布/撤销栈中引用的文件，清空成品盒绝不灰块！）
final class CollageOutputStore {
    static let shared = CollageOutputStore(directory: directory, legacy: isTest ? nil : legacyDirectory)
    static let didChangeNotification = Notification.Name("FlipicCollageOutputStoreDidChange")

    private(set) var entries: [CollageOutputEntry] = []
    /// 已被用户从成品盒移除、但当前画布或撤销栈仍在引用的文件，延后清理，确保预览与导出 100% 不变灰块！
    private var deferredDeleteURLs: [URL] = []
    private let dirURL: URL

    private static let isTest = QuietTest.on || CommandLine.arguments.contains("--collagetest")
    // 固定目录不依赖版本、包名或应用展示名。测试进程绝不读写真实成品盒或迁移真实缓存。
    static let directory: URL = {
        let fm = FileManager.default
        if isTest {
            return fm.temporaryDirectory.appendingPathComponent("FlipicTestOutputs-" + UUID().uuidString, isDirectory: true)
        }
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("FlipicCollageOutputs", isDirectory: true)
    }()
    static func finishTesting() {
        guard isTest, directory.lastPathComponent.hasPrefix("FlipicTestOutputs-") else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    static let legacyDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("FlipicCollageOutputs", isDirectory: true)

    private struct Index: Codable {
        var entries: [CollageOutputEntry]
        var imported: Set<String>
        var deferred: [String]
    }
    private var imported = Set<String>()
    private var indexURL: URL { dirURL.appendingPathComponent("index.plist") }

    private func persist() throws {
        let snapshot = Index(entries: entries, imported: imported, deferred: deferredDeleteURLs.map(\.lastPathComponent))
        try PropertyListEncoder().encode(snapshot).write(to: indexURL, options: .atomic)
    }

    // 只接受成品盒命名的 PNG。即使索引里路径损坏也不能访问或清理目录外的文件。
    private func localFile(_ name: String) -> URL? {
        guard name.range(of: #"^collage-([A-Fa-f0-9]{8}|[A-Fa-f0-9-]{36})\.png$"#, options: .regularExpression) != nil else { return nil }
        return dirURL.appendingPathComponent(name)
    }

    init(directory: URL, legacy: URL? = nil) {
        dirURL = directory
        let fm = FileManager.default
        guard (try? fm.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return }
        let index = (try? Data(contentsOf: indexURL)).flatMap { try? PropertyListDecoder().decode(Index.self, from: $0) }
        if let index {
            imported = index.imported
            deferredDeleteURLs = index.deferred.compactMap(localFile)
            var seen = Set<String>()
            for entry in index.entries {
                guard let file = localFile(entry.url.lastPathComponent),
                      let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      info.isRegularFile == true, info.isSymbolicLink != true,
                      seen.insert(file.path).inserted else { continue }
                entries.append(CollageOutputEntry(id: entry.id, url: file, name: entry.name, pixelSize: entry.pixelSize,
                                                   createdAt: entry.createdAt, reusableGroup: entry.reusableGroup))
            }
        }
        var changed = false
        // 旧版只有图片没有索引。原文件保留在原处，记录已接收的文件，清空后不重复导入。
        // 写完图片但提交索引前退出时，补回没有记录的图片。待清理的文件不能重新进入成品盒。
        let sources = [directory, legacy].compactMap { $0 }
        var known = Set(entries.map { $0.url.lastPathComponent })
        known.formUnion(deferredDeleteURLs.map(\.lastPathComponent))
        for source in sources {
            let files = (try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: [.creationDateKey, .isRegularFileKey])) ?? []
            for url in files {
                let name = url.lastPathComponent
                guard let local = localFile(name), !known.contains(name),
                      source == directory || !imported.contains(name),
                      let values = try? url.resourceValues(forKeys: [.creationDateKey, .isRegularFileKey, .isSymbolicLinkKey]),
                      values.isRegularFile == true, values.isSymbolicLink != true,
                      let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                      let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
                      w > 0, h > 0 else { continue }
                if source != directory {
                    do { try fm.copyItem(at: url, to: local) } catch { continue }
                }
                imported.insert(name)
                known.insert(name)
                entries.append(CollageOutputEntry(id: UUID(), url: local, name: url.deletingPathExtension().lastPathComponent,
                                                   pixelSize: CGSize(width: w, height: h), createdAt: values.creationDate ?? .distantPast,
                                                   reusableGroup: nil))
                changed = true
            }
        }
        if changed {
            entries.sort { $0.createdAt > $1.createdAt }
            try? persist()
        }
    }

    @discardableResult
    func save(
        cgImage: CGImage,
        preferredName: String? = nil,
        reusableGroup: CollageReusableGroupPayload? = nil
    ) -> CollageOutputEntry? {
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let id = UUID()
        let idx = entries.count + 1
        let display = preferredName ?? (reusableGroup?.groupName ?? String(format: L10n.t("collage.outputNameFmt", "成品 %02d"), idx))
        let fileURL = dirURL.appendingPathComponent("collage-\(id.uuidString).png")
        guard let dest = CGImageDestinationCreateWithURL(fileURL as CFURL, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { try? FileManager.default.removeItem(at: fileURL); return nil }

        let entry = CollageOutputEntry(
            id: id,
            url: fileURL,
            name: display,
            pixelSize: CGSize(width: cgImage.width, height: cgImage.height),
            createdAt: Date(),
            reusableGroup: reusableGroup
        )
        entries.insert(entry, at: 0)
        // 不再静默淘汰第 41 张。索引写入成功后，才能向用户报告存入成功。
        do { try persist() } catch {
            entries.removeFirst()
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        return entry
    }

    func entry(forURL url: URL) -> CollageOutputEntry? {
        entries.first { $0.url.path == url.path }
    }

    func entry(forID id: UUID) -> CollageOutputEntry? {
        entries.first { $0.id == id }
    }

    /// 收集当前成品盒中所有「可复用组合」内部引用的素材磁盘路径（防止删除前置成品 A 时把组合 B 依赖的缓存图删成灰块！）
    func allReusableGroupDependencyPaths() -> Set<String> {
        var paths = Set<String>()
        for entry in entries {
            guard let group = entry.reusableGroup else { continue }
            for item in group.items {
                paths.insert(item.url.path)
            }
        }
        return paths
    }

    @discardableResult
    func remove(id: UUID, keepingInUsePaths: Set<String> = []) -> Bool {
        removeEntries(matching: { $0.id == id }, keeping: keepingInUsePaths)
    }

    @discardableResult
    func clearAll(keepingInUsePaths: Set<String> = []) -> Bool {
        removeEntries(matching: { _ in true }, keeping: keepingInUsePaths)
    }

    private func removeEntries(matching predicate: (CollageOutputEntry) -> Bool, keeping paths: Set<String>) -> Bool {
        let old = entries
        let deferred = deferredDeleteURLs
        deferredDeleteURLs += entries.filter(predicate).map(\.url)
        entries.removeAll(where: predicate)
        do { try persist() } catch {
            entries = old
            deferredDeleteURLs = deferred
            return false
        }
        purgeUnreferencedDeferred(keepingInUsePaths: paths)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        return true
    }

    func purgeUnreferencedDeferred(keepingInUsePaths: Set<String>) {
        guard !deferredDeleteURLs.isEmpty else { return }
        let count = deferredDeleteURLs.count
        let activeEntryPaths = Set(entries.map { $0.url.path })
        let protected = keepingInUsePaths
            .union(activeEntryPaths)
            .union(allReusableGroupDependencyPaths())
        deferredDeleteURLs.removeAll { url in
            if protected.contains(url.path) {
                return false
            }
            if FileManager.default.fileExists(atPath: url.path) {
                guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      values.isRegularFile == true, values.isSymbolicLink != true else { return false }
                do { try FileManager.default.removeItem(at: url) } catch { return false }
            }
            return true
        }
        if count != deferredDeleteURLs.count { try? persist() }
    }
}
