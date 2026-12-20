import AppKit

/// 仅限隔离自测，正常使用时不记录图片路径和历史统计。
enum CollageDiag {
    private static let lock = NSLock()
    private static var _draws = 0
    private static var _decodes: [String: Int] = [:]
    private static var _misses: [String: Int] = [:]
    private static var _sharpSeen = Set<String>()
    private static var _degradedAfterSharp: [String: Int] = [:]
    private static var _thumbRenders = 0
    private static var _autosaves = 0
    private static var _stateSets = 0

    /// 缓存淘汰回调拿不到键，只能数总次数。
    private static var _evictTotal = 0
    final class Observer: NSObject, NSCacheDelegate {
        func cache(_ cache: NSCache<AnyObject, AnyObject>, willEvictObject obj: Any) {
            CollageDiag.lock.lock(); CollageDiag._evictTotal += 1; CollageDiag.lock.unlock()
        }
    }
    static let evictionObserver = Observer()

    static func draw() { guard QuietTest.on else { return }; lock.lock(); _draws += 1; lock.unlock() }
    static func decode(_ key: String) { guard QuietTest.on else { return }; lock.lock(); _decodes[key, default: 0] += 1; lock.unlock() }
    static func sharp(_ key: String) { guard QuietTest.on else { return }; lock.lock(); _sharpSeen.insert(key); lock.unlock() }
    static func miss(_ key: String) {
        guard QuietTest.on else { return }
        lock.lock()
        _misses[key, default: 0] += 1
        if _sharpSeen.contains(key) { _degradedAfterSharp[key, default: 0] += 1 }
        lock.unlock()
    }
    static func thumbRender() { guard QuietTest.on else { return }; lock.lock(); _thumbRenders += 1; lock.unlock() }
    static func autosave() { guard QuietTest.on else { return }; lock.lock(); _autosaves += 1; lock.unlock() }
    static func stateSet() { guard QuietTest.on else { return }; lock.lock(); _stateSets += 1; lock.unlock() }

    struct Snapshot {
        var draws = 0, decodes = 0, maxDecodesPerKey = 0, evictions = 0, misses = 0
        var degradedAfterSharp = 0, thumbRenders = 0, autosaves = 0, stateSets = 0
        var line: String {
            "draws=\(draws) decodes=\(decodes) maxDecodePerKey=\(maxDecodesPerKey) evictions=\(evictions) misses=\(misses) degradedAfterSharp=\(degradedAfterSharp) thumbRenders=\(thumbRenders) autosaves=\(autosaves) stateSets=\(stateSets)"
        }
    }

    static func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(draws: _draws, decodes: _decodes.values.reduce(0, +), maxDecodesPerKey: _decodes.values.max() ?? 0,
                        evictions: _evictTotal, misses: _misses.values.reduce(0, +),
                        degradedAfterSharp: _degradedAfterSharp.values.reduce(0, +),
                        thumbRenders: _thumbRenders, autosaves: _autosaves, stateSets: _stateSets)
    }

    /// 仅统计重置后画布真正命中的档位，包括固定图和共享缓存。
    static func sharpHits(_ items: [CollageItem], pixels: Int) -> Int {
        lock.withLock {
            items.filter { _sharpSeen.contains("\($0.url.path)#\(pixels)" + ($0.monochrome == true ? "#gray" : "")) }.count
        }
    }

    static func reset() {
        lock.lock()
        _draws = 0; _decodes = [:]; _evictTotal = 0; _misses = [:]; _sharpSeen = []; _degradedAfterSharp = [:]
        _thumbRenders = 0; _autosaves = 0; _stateSets = 0
        lock.unlock()
    }
}
