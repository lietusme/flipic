import Foundation
import ImageIO

/// 照片盒排序：文件名按自然顺序（IMG_2 在 IMG_10 前），拍摄时间读 EXIF，加入顺序保持导入次序。
enum CollageTraySort: Int, CaseIterable {
    case name = 0
    case captureDate = 1
    case added = 2

    static let sortKey = "collage.tray.sort"
    static let ascendingKey = "collage.tray.sortAscending"
    static let heightKey = "collage.tray.height"

    var title: String {
        switch self {
        case .name: return L10n.t("collage.tray.sort.name", "文件名")
        case .captureDate: return L10n.t("collage.tray.sort.date", "拍摄时间")
        case .added: return L10n.t("collage.tray.sort.added", "加入顺序")
        }
    }

    static var saved: (sort: CollageTraySort, ascending: Bool) {
        let defaults = UserDefaults.standard
        let sort = CollageTraySort(rawValue: defaults.integer(forKey: sortKey)) ?? .name
        let ascending = defaults.object(forKey: ascendingKey) == nil ? true : defaults.bool(forKey: ascendingKey)
        return (sort, ascending)
    }

    static func save(_ sort: CollageTraySort, ascending: Bool) {
        UserDefaults.standard.set(sort.rawValue, forKey: sortKey)
        UserDefaults.standard.set(ascending, forKey: ascendingKey)
    }

    /// 返回排序后的列表。dates 缺失的照片按文件名接在有时间的照片之后。
    static func sorted(_ urls: [URL], by sort: CollageTraySort, ascending: Bool, dates: [URL: Date]) -> [URL] {
        func byName(_ a: URL, _ b: URL) -> ComparisonResult {
            let r = a.lastPathComponent.localizedStandardCompare(b.lastPathComponent)
            return r == .orderedSame ? a.path.compare(b.path) : r
        }
        switch sort {
        case .added:
            return ascending ? urls : urls.reversed()
        case .name:
            let list = urls.sorted { byName($0, $1) == .orderedAscending }
            return ascending ? list : list.reversed()
        case .captureDate:
            let list = urls.sorted { a, b in
                switch (dates[a], dates[b]) {
                case let (x?, y?): return x == y ? byName(a, b) == .orderedAscending : x < y
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return byName(a, b) == .orderedAscending
                }
            }
            return ascending ? list : list.reversed()
        }
    }

    /// EXIF 拍摄时间，没有就用文件日期。只在后台线程调用。
    static func captureDate(of url: URL) -> Date? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let text = (exif[kCGImagePropertyExifDateTimeOriginal] ?? exif[kCGImagePropertyExifDateTimeDigitized]) as? String,
           let date = exifFormatter.date(from: text) {
            return date
        }
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return values?.creationDate ?? values?.contentModificationDate
    }

    // DateFormatter 在多线程下不可靠，每次读取在自己的线程里用一个。
    private static var exifFormatter: DateFormatter {
        let key = "Flipic.exifDateFormatter"
        if let existing = Thread.current.threadDictionary[key] as? DateFormatter { return existing }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        Thread.current.threadDictionary[key] = f
        return f
    }
}
