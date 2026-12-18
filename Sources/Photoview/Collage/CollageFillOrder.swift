import AppKit

/// 按顺序填入：把照片依次放进空相框（按编号，跨页）。
enum CollageFillOrder {
    static let matchKey = "collage.fill.matchOrientation"
    /// 「横竖匹配」开关，默认开。
    static var matchOrientation: Bool {
        get { UserDefaults.standard.object(forKey: matchKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: matchKey) }
    }

    struct Result: Equatable {
        var filled = 0
        var leftoverPhotos = 0
        var leftoverFrames = 0
    }

    private enum Shape { case landscape, portrait, square }

    private static func shape(_ aspect: CGFloat) -> Shape {
        aspect > 1.1 ? .landscape : (aspect < 0.9 ? .portrait : .square)
    }

    private static func compatible(_ a: Shape, _ b: Shape) -> Bool { a == b || a == .square || b == .square }

    /// 一个空相框的位置和它的版面比例（相框自己的宽高比，不含旋转：照片随相框一起转）。
    struct Slot {
        var page: Int
        var index: Int
        var number: Int
        var aspect: CGFloat
    }

    static func emptySlots(in project: CollageProject) -> [Slot] {
        var slots: [Slot] = []
        for (p, page) in project.pages.enumerated() {
            let s = page.state
            let canvas = CollageRenderer.canvasPixelSize(for: s)
            func turned(_ item: CollageItem, _ a: CGFloat) -> CGFloat { item.turnsNormalized % 2 == 1 ? 1 / max(0.01, a) : a }
            switch s.mode {
            case .template:
                let spec = s.activeTemplateSpec
                let rects = CollageTemplates.resolvedCellRects(
                    for: spec, in: CGRect(origin: .zero, size: canvas),
                    marginH: s.templateMarginH, marginV: s.templateMarginV,
                    spacingH: s.templateSpacingH, spacingV: s.templateSpacingV)
                for (i, item) in s.templateItems.enumerated() {
                    guard let item, item.isPlaceholder else { continue }
                    let r = i < rects.count ? rects[i] : CGRect(x: 0, y: 0, width: 1, height: 1)
                    slots.append(Slot(page: p, index: i, number: item.placeholderNumber ?? Int.max,
                                      aspect: turned(item, r.width / max(1, r.height))))
                }
            case .freeform:
                for (i, item) in s.freeformItems.enumerated() where item.isPlaceholder {
                    let a = (item.frame.width * canvas.width) / max(1, item.frame.height * canvas.height)
                    slots.append(Slot(page: p, index: i, number: item.placeholderNumber ?? Int.max, aspect: turned(item, a)))
                }
            case .strip:
                for (i, item) in s.stripItems.enumerated() where item.isPlaceholder {
                    slots.append(Slot(page: p, index: i, number: item.placeholderNumber ?? Int.max,
                                      aspect: turned(item, max(0.2, item.imageAspect))))
                }
            }
        }
        return slots.sorted {
            if $0.number != $1.number { return $0.number < $1.number }
            return ($0.page, $0.index) < ($1.page, $1.index)
        }
    }

    /// 为每个空相框挑一张照片：返回 (空相框序号, 照片序号)。
    /// 不横竖匹配时就是一一对应。匹配时，每个空相框取第一张还没用的同向照片（方形与谁都合得来）；
    /// 没有同向的就取第一张还没用的，所以填入的张数始终是两边较少的那个数。
    static func assign(slotAspects: [CGFloat], photoAspects: [CGFloat], match: Bool) -> [(slot: Int, photo: Int)] {
        let count = min(slotAspects.count, photoAspects.count)
        guard match else { return (0..<count).map { ($0, $0) } }
        var used = Array(repeating: false, count: photoAspects.count)
        var pairs: [(slot: Int, photo: Int)] = []
        for s in slotAspects.indices where pairs.count < count {
            let want = shape(slotAspects[s])
            let pick = photoAspects.indices.first { !used[$0] && compatible(want, shape(photoAspects[$0])) }
                ?? photoAspects.indices.first { !used[$0] }
            guard let p = pick else { break }
            used[p] = true
            pairs.append((s, p))
        }
        return pairs
    }

    /// 在项目上就地填入。没有变化时返回 filled == 0，项目不动。
    @discardableResult
    static func fill(_ project: inout CollageProject, photos: [URL], match: Bool,
                     aspect: (URL) -> CGFloat = { CollageRenderer.imageAspect(for: $0) }) -> Result {
        let slots = emptySlots(in: project)
        var result = Result()
        guard !slots.isEmpty, !photos.isEmpty else {
            result.leftoverFrames = slots.count
            result.leftoverPhotos = photos.count
            return result
        }
        let aspects = photos.map(aspect)
        let pairs = assign(slotAspects: slots.map(\.aspect), photoAspects: aspects, match: match)
        for (s, p) in pairs {
            let slot = slots[s]
            let url = photos[p], ar = aspects[p]
            func put(_ item: inout CollageItem) {
                item.url = url
                item.imageAspect = ar
                item.contentScale = 1
                item.contentOffset = .zero
            }
            var state = project.pages[slot.page].state
            switch state.mode {
            case .template: if state.templateItems[slot.index] != nil { put(&state.templateItems[slot.index]!) }
            case .freeform: put(&state.freeformItems[slot.index])
            case .strip:    put(&state.stripItems[slot.index])
            }
            let item: CollageItem?
            switch state.mode {
            case .template: item = state.templateItems[slot.index]
            case .freeform: item = state.freeformItems[slot.index]
            case .strip:    item = state.stripItems[slot.index]
            }
            if let item { state.upsertPhotoSlot(slotID: item.sourceSlotID, url: url, imageAspect: ar, fitMode: item.fitMode) }
            project.pages[slot.page].state = state
            result.filled += 1
        }
        result.leftoverPhotos = photos.count - result.filled
        result.leftoverFrames = slots.count - result.filled
        return result
    }
}
