import AppKit

/// 仅缓存胶片条读到的星级。不能把「只读过星级」当成已经加载了大图的 XMP 颜色标签，
/// 也不能逐个把远离当前照片的结果写回 FolderModel（按 URL 查找可能扫完整个文件夹）。
final class FilmstripRatings {
    private let cache = NSCache<NSURL, NSNumber>()
    private let queue = OperationQueue()
    private var pending: [URL: BlockOperation] = [:]
    private var settled: DispatchWorkItem?
    #if DEBUG
    private(set) var requestCount = 0
    var pendingCount: Int { pending.count }
    #endif

    init(ratingQueue: DispatchQueue) {
        cache.countLimit = 1024
        queue.name = "flipic.filmstrip.ratings"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        // 与评分写入串行，重新打开同一目录时不会读到写入前的文件。
        queue.underlyingQueue = ratingQueue
    }

    deinit { queue.cancelAllOperations() }

    func cached(_ url: URL) -> Int? { cache.object(forKey: url as NSURL)?.intValue }

    func cancel(_ url: URL) {
        pending.removeValue(forKey: url)?.cancel()
    }

    func invalidate(_ url: URL) {
        cancel(url)
        cache.removeObject(forKey: url as NSURL)
    }

    func reset() {
        settled?.cancel()
        settled = nil
        queue.cancelAllOperations()
        pending.removeAll()
        cache.removeAllObjects()
        #if DEBUG
        requestCount = 0
        #endif
    }

    func schedule(visible: Bool, _ load: @escaping () -> Void) {
        settled?.cancel()
        settled = nil
        guard visible else {
            queue.cancelAllOperations()
            pending.removeAll()
            return
        }
        let work = DispatchWorkItem(block: load)
        settled = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    func request(_ url: URL, hasSidecar: Bool, ready: @escaping () -> Void) {
        guard pending[url] == nil, cached(url) == nil else { return }
        let op = BlockOperation()
        op.addExecutionBlock { [weak self, weak op] in
            guard let op, !op.isCancelled else { return }
            let stars = DiskIO.run(for: url, priority: .background, isCancelled: { op.isCancelled }) {
                Rating.read(url, hasSidecar: hasSidecar)
            }
            DispatchQueue.main.async {
                guard let self, self.pending[url] === op else { return }
                self.pending.removeValue(forKey: url)
                guard !op.isCancelled, let stars else { return }
                self.cache.setObject(NSNumber(value: stars), forKey: url as NSURL)
                ready()
            }
        }
        #if DEBUG
        requestCount += 1
        #endif
        pending[url] = op
        queue.addOperation(op)
    }
}

extension ViewerViewController {
    func knownRating(for url: URL) -> Int? {
        ratingCache[url] ?? filmstripRatings.cached(url)
    }

    /// 改星、撤销和重做只刷新屏幕内的角标，不重载缩略图或改变多选。
    func refreshFilmstripRatings() {
        for case let item as FilmstripItem in filmstrip.collectionView.visibleItems() {
            guard let url = item.itemURL else { continue }
            item.setRating(knownRating(for: url) ?? 0)
        }
    }

    /// 在布局和滚动稳定后再取可见集合。快速翻页、甩滚途中不为路过的照片排队。
    func scheduleFilmstripRatings() {
        filmstripRatings.schedule(visible: !filmstrip.isHiddenOrHasHiddenAncestor) { [weak self] in
            guard let self, !self.filmstrip.isHiddenOrHasHiddenAncestor, !self.filmstrip.isFastScrolling else { return }
            let cv = self.filmstrip.collectionView
            let visible = cv.visibleRect
            for case let item as FilmstripItem in cv.visibleItems() {
                guard let url = item.itemURL, item.view.frame.intersects(visible),
                      self.folder.items.indices.contains(item.itemIndex), self.folder.items[item.itemIndex].url == url else { continue }
                if let value = self.knownRating(for: url) {
                    item.setRating(value)
                } else {
                    self.filmstripRatings.request(url, hasSidecar: self.folder.hasSidecar(for: url)) { [weak self, weak item] in
                        guard let self else { return }
                        if let item, item.itemURL == url, item.view.superview != nil {
                            item.setRating(self.knownRating(for: url) ?? 0)
                        } else {
                            // 列表重排或重载期间，这个 URL 可能已经换到了新格子。
                            self.refreshFilmstripRatings()
                        }
                    }
                }
            }
        }
    }
}
