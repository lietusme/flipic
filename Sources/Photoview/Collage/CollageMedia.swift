import AppKit
import CryptoKit
import ImageIO

/// 位图需要真实文件作为源，才能在撤销、组合复用与后续导出时保持可用。
enum CollagePaste {
    static var directory: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return base.appendingPathComponent("Flipic/Collage Imports", isDirectory: true)
    }

    static func images(from board: NSPasteboard, directory dest: URL = directory) throws -> [URL] {
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let images = files.filter {
            $0.isFileURL && !Video.isVideo($0) && FileManager.default.fileExists(atPath: $0.path)
                && (CleanupUnit.isRaw($0) || CGImageSourceCreateWithURL($0 as CFURL, nil) != nil)
        }
        if !images.isEmpty { return images }
        // 浏览器可能同时提供图片、富文本和链接。优先使用原始位图，
        // 按 ImageIO 识别出的格式落盘，绝不根据网页扩展名猜格式或请求网址。
        let types: [NSPasteboard.PasteboardType] = [
            .png, .init("public.jpeg"), .tiff, .init("org.webmproject.webp"), .init("public.webp"),
            .init("public.heic"), .init("public.heif"), .init("public.avif"), .init("com.compuserve.gif"),
            .init("image/png"), .init("image/jpeg"), .init("image/webp"), .init("image/avif"),
            .init("image/gif"), .init("image/heic"), .init("image/tiff")
        ]
        let offered = Set(board.types ?? [])
        for type in types where offered.contains(type) {
            if let data = board.data(forType: type), let url = try store(data, in: dest) { return [url] }
        }
        if offered.contains(.html), let html = board.string(forType: .html),
           let data = inlineImage(in: html), let url = try store(data, in: dest) {
            return [url]
        }
        return []
    }

    // 富文本只接受 <img src="data:image/..."> 自带的图片，不加载外部内容。
    private static func inlineImage(in html: String) -> Data? {
        guard html.utf8.count <= 32 * 1024 * 1024,
              let match = html.range(of: #"<img\b[^>]*?\ssrc\s*=\s*["']data:image/[a-z0-9.+-]+;base64,"#,
                                     options: [.regularExpression, .caseInsensitive]),
              let end = html[match.upperBound...].firstIndex(where: { $0 == "\"" || $0 == "'" }) else { return nil }
        return Data(base64Encoded: String(html[match.upperBound..<end]))
    }

    private static func store(_ data: Data, in dest: URL) throws -> URL? {
        let formats = ["public.png": "png", "public.tiff": "tiff", "public.jpeg": "jpg",
                       "org.webmproject.webp": "webp", "public.webp": "webp", "com.compuserve.gif": "gif",
                       "public.avif": "avif", "public.heif": "heif", "public.heic": "heic"]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let uti = CGImageSourceGetType(source) as String?, let suffix = formats[uti],
              CGImageSourceGetCount(source) > 0, CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceCopyPropertiesAtIndex(source, 0, nil) != nil else { return nil }
        let key = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
        let file = dest.appendingPathComponent("Clip-\(key).\(suffix)")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) {
            try data.write(to: file, options: .withoutOverwriting)
        }
        return file
    }
}

enum CollagePalette {
    static let recentKey = "collage.recentColors"
    static let pinsKey = "collage.colorPins"

    static func normalized(_ raw: String) -> String? {
        var hex = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.utf8.count == 6, hex.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return "#" + hex.uppercased()
    }

    static func colors(_ key: String) -> [String] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(normalized)
    }

    static func remember(_ raw: String, pin: Bool = false) {
        guard let hex = normalized(raw) else { return }
        let key = pin ? pinsKey : recentKey
        var values = colors(key)
        let wasPinned = pin && values.contains(hex)
        values.removeAll { $0 == hex }
        if !wasPinned { values.insert(hex, at: 0) }
        UserDefaults.standard.set(pin ? values : Array(values.prefix(CollageColorLibrary.recentLimit)), forKey: key)
    }
}

enum CollageDestinations {
    static let lastKey = "collage.lastExportPath"

    static func source(_ files: [URL]) -> URL? {
        // Never default a user export to the private assets removed with a draft.
        let imports = CollagePaste.directory.standardizedFileURL
        let outputs = CollageOutputStore.directory.standardizedFileURL
        return files.first { file in
            guard file.isFileURL, CollageDraftStore.shared?.manages(file) != true else { return false }
            let folder = file.deletingLastPathComponent().standardizedFileURL
            return folder != imports && folder != outputs
        }?.deletingLastPathComponent()
    }

    static var last: URL? {
        UserDefaults.standard.string(forKey: lastKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func remember(_ file: URL) {
        UserDefaults.standard.set(file.deletingLastPathComponent().path, forKey: lastKey)
    }

    static func siblings(of source: URL) -> [URL] {
        let folder = source.standardizedFileURL
        let parent = folder.deletingLastPathComponent()
        guard parent.path != "/", parent.path != "/Volumes", parent.path != "/Users",
              parent.path != FileManager.default.homeDirectoryForCurrentUser.path else { return [] }
        return children(parent).filter { $0.standardizedFileURL.path != folder.path }
    }

    static func children(_ folder: URL) -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey]
        let contents = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                                     options: [.skipsHiddenFiles])
        return (contents ?? []).filter {
            guard let info = try? $0.resourceValues(forKeys: keys) else { return false }
            return info.isDirectory == true && info.isPackage != true
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}
