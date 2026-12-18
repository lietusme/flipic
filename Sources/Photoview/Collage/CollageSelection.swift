import AppKit

/// 只保留本进程最后一次复制的图层。系统剪贴板上没有原片路径、文字或可反序列化的草稿。
struct CollageSelection {
    let items: [CollageItem]
    private let groups: [CollageGroup]
    private let bounds: CGRect
    private let pixels: CGSize

    init?(_ items: [CollageItem], in state: CollageDocumentState) {
        guard state.mode == .freeform, !items.isEmpty else { return nil }
        self.items = items
        let ids = Set(items.map(\.id))
        // 组内只选一张时不能把未选的成员或原组的网格信息带入副本。
        let partial = Set(state.freeformItems.compactMap { ids.contains($0.id) ? nil : $0.groupID })
        let complete = Set(items.compactMap(\.groupID)).subtracting(partial)
        groups = state.freeformGroups.filter { complete.contains($0.id) }
        bounds = items.reduce(CGRect.null) { $0.union($1.frame) }
        pixels = CollageRenderer.canvasPixelSize(for: state)
        guard !bounds.isEmpty, bounds.width.isFinite, bounds.height.isFinite else { return nil }
    }

    /// 成品盒使用相对坐标，与原画布大小无关。
    func reusableGroup(named name: String? = nil) -> CollageReusableGroupPayload {
        let group = groups.count == 1 && items.allSatisfy({ $0.groupID == groups[0].id }) ? groups[0] : nil
        let normalized = items.map { item -> CollageItem in
            var copy = item
            copy.frame = CGRect(x: (item.frame.minX - bounds.minX) / bounds.width,
                                y: (item.frame.minY - bounds.minY) / bounds.height,
                                width: item.frame.width / bounds.width, height: item.frame.height / bounds.height)
            return copy
        }
        var meta = group?.layoutMeta
        meta?.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        return CollageReusableGroupPayload(
            groupName: name ?? group?.name ?? L10n.f("collage.group.savedFmt", "组合 %d图", items.count),
            items: normalized, aspectRatio: (bounds.width * pixels.width) / (bounds.height * pixels.height),
            layoutMeta: meta)
    }

    /// 原样保留层级、分组和网格，不执行会重排照片的「重新应用模板」。
    func paste(into state: inout CollageDocumentState, index: Int) -> Set<UUID> {
        let canvas = CollageRenderer.canvasPixelSize(for: state)
        let size = CGSize(width: bounds.width * pixels.width, height: bounds.height * pixels.height)
        let scale: CGFloat = pixels == canvas ? 1 : min(1, canvas.width / size.width, canvas.height / size.height)
        let sx = pixels.width * scale / canvas.width, sy = pixels.height * scale / canvas.height
        let offset = CGFloat(24 * (index % 8 + 1))
        func start(_ lo: CGFloat, _ hi: CGFloat, _ edge: CGFloat, _ mid: CGFloat) -> CGFloat {
            let length = hi - lo
            let origin = pixels == canvas ? lo : mid - length / 2
            guard length < 1 else { return pixels == canvas ? lo : (1 - length) / 2 }
            let delta = offset / edge
            return max(0, min(1 - length, origin + (origin + length + delta <= 1 ? delta : -delta)))
        }
        let x = start(bounds.minX * sx, bounds.maxX * sx, canvas.width, bounds.midX)
        let y = start(bounds.minY * sy, bounds.maxY * sy, canvas.height, bounds.midY)
        func place(_ r: CGRect) -> CGRect {
            CGRect(x: x + (r.minX - bounds.minX) * sx, y: y + (r.minY - bounds.minY) * sy,
                   width: r.width * sx, height: r.height * sy)
        }
        var groupsBySource = [UUID: UUID]()
        for original in groups {
            var copy = original
            copy.id = UUID()
            if var meta = original.layoutMeta {
                meta.bounds = place(meta.bounds)
                meta.spacingH *= scale
                meta.spacingV *= scale
                copy.layoutMeta = meta
            }
            groupsBySource[original.id] = copy.id
            state.freeformGroups.append(copy)
        }
        var ids = Set<UUID>()
        for original in items {
            var item = original
            item.id = UUID()
            item.sourceSlotID = UUID()
            item.groupID = original.groupID.flatMap { groupsBySource[$0] }
            item.frame = place(original.frame)
            if item.textLayer == nil {
                state.upsertPhotoSlot(slotID: item.sourceSlotID, url: item.url, imageAspect: item.imageAspect,
                                      contentScale: item.contentScale, contentOffset: item.contentOffset,
                                      fitMode: item.fitMode, opacity: item.opacity, monochrome: item.monochrome)
            } else {
                item.url = URL(string: "flipic-text://local/" + item.id.uuidString)!
            }
            state.freeformItems.append(item)
            ids.insert(item.id)
        }
        state.userClearedCanvas = false
        return ids
    }
}

struct CollageLocalCopy {
    let selection: CollageSelection
    let board: NSPasteboard
    let change: Int
    var pastes = 0

    func matches(_ other: NSPasteboard) -> Bool {
        board.name == other.name && change == other.changeCount
    }
}
