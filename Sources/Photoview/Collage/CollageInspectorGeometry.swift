import AppKit

enum CollagePositionField: Int, CaseIterable {
    case x, y, w, h
}

/// 右栏「位置与大小」使用的纯几何计算：所有数值都是 1x 输出像素，画布坐标归一化后写回。
enum CollageInspectorGeometry {
    static let minSide: CGFloat = 8

    /// 选区外框（输出像素，左上原点）。
    static func selectionBounds(in doc: CollageDocumentState, ids: Set<UUID>) -> CGRect? {
        let items = doc.freeformItems.filter { ids.contains($0.id) }
        guard let first = items.first else { return nil }
        let px = CollageRenderer.canvasPixelSize(for: doc)
        // 旋转过的照片按旋转后的轴对齐外框计。
        let union = items.dropFirst().reduce(first.visualFrame(canvasPx: px)) { $0.union($1.visualFrame(canvasPx: px)) }
        return CGRect(x: union.minX * px.width, y: union.minY * px.height,
                      width: union.width * px.width, height: union.height * px.height)
    }

    /// 选区当前是否按固定比例联动宽高（单张照片取自己的 aspectLock）。
    static func lockedRatio(in doc: CollageDocumentState, ids: Set<UUID>) -> CGFloat? {
        let items = doc.freeformItems.filter { ids.contains($0.id) }
        if items.count == 1, let ratio = items[0].aspectLock.ratio(imageAspect: items[0].imageAspect) { return ratio }
        guard let b = selectionBounds(in: doc, ids: ids), b.height > 0 else { return nil }
        return b.width / b.height
    }

    /// 把某个字段改成 value，返回新文档。宽高联动时按锁定比例同步另一边。
    static func apply(_ field: CollagePositionField, value: CGFloat, to doc: CollageDocumentState,
                      ids: Set<UUID>, lockRatio: Bool) -> CollageDocumentState {
        guard let b = selectionBounds(in: doc, ids: ids), b.width > 0, b.height > 0 else { return doc }
        let px = CollageRenderer.canvasPixelSize(for: doc)
        let ratio = lockedRatio(in: doc, ids: ids) ?? (b.width / b.height)
        var r = b
        switch field {
        case .x: r.origin.x = value
        case .y: r.origin.y = value
        case .w:
            r.size.width = min(px.width, max(minSide, value))
            if lockRatio { r.size.height = r.width / ratio }
        case .h:
            r.size.height = min(px.height, max(minSide, value))
            if lockRatio { r.size.width = r.height * ratio }
        }
        if r.width > px.width { r.size.width = px.width; if lockRatio { r.size.height = r.width / ratio } }
        if r.height > px.height { r.size.height = px.height; if lockRatio { r.size.width = r.height * ratio } }
        if field == .w || field == .h {
            r.origin.x = max(0, min(r.origin.x, px.width - r.width))
            r.origin.y = max(0, min(r.origin.y, px.height - r.height))
        }
        return place(doc, ids: ids, from: b, to: r, canvas: px)
    }

    /// 把选区外框从 old 变到 new（输出像素）。
    static func place(_ doc: CollageDocumentState, ids: Set<UUID>, from old: CGRect, to new: CGRect, canvas px: CGSize) -> CollageDocumentState {
        var next = doc
        let sx = new.width / old.width, sy = new.height / old.height
        let sizeChanged = abs(new.width - old.width) > 1e-6 || abs(new.height - old.height) > 1e-6
        let single = ids.count == 1
        for i in next.freeformItems.indices where ids.contains(next.freeformItems[i].id) {
            let f = next.freeformItems[i].frame
            if single && abs(next.freeformItems[i].rotationDegrees) > 0.05 {
                // 旋转过的单张照片：外框是旋转后的轴对齐框，相框本身绕新中心按同样比例缩放。
                let w = f.width * sx, h = f.height * sy
                let cx = new.midX / px.width, cy = new.midY / px.height
                next.freeformItems[i].frame = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
            } else if single {
                next.freeformItems[i].frame = CGRect(x: new.minX / px.width, y: new.minY / px.height,
                                                     width: new.width / px.width, height: new.height / px.height)
            } else {
                let x = new.minX + (f.minX * px.width - old.minX) * sx
                let y = new.minY + (f.minY * px.height - old.minY) * sy
                next.freeformItems[i].frame = CGRect(x: x / px.width, y: y / px.height,
                                                     width: f.width * px.width * sx / px.width,
                                                     height: f.height * px.height * sy / px.height)
            }
        }
        let touched = Set(next.freeformItems.filter { ids.contains($0.id) }.compactMap(\.groupID))
        for gid in touched {
            guard let gi = next.freeformGroups.firstIndex(where: { $0.id == gid }),
                  let meta = next.freeformGroups[gi].layoutMeta else { continue }
            let members = next.freeformItems.filter { $0.groupID == gid }.map(\.id)
            let whole = Set(members) == ids
            let bounds = CGRect(x: new.minX / px.width, y: new.minY / px.height,
                                width: new.width / px.width, height: new.height / px.height)
            if !sizeChanged && whole {
                next.freeformGroups[gi].layoutMeta?.bounds = bounds
            } else if sizeChanged && whole {
                let res = CollageTemplates.applyLocalTemplate(
                    kind: meta.kind, to: members, in: next, canvasSize: px,
                    spacingH: meta.spacingH, spacingV: meta.spacingV,
                    explicitBounds: bounds, existingGroupID: gid, bringToFront: false, cellAspect: meta.cellAspect)
                next = res.newState
            } else if members.allSatisfy(ids.contains) {
                // 嵌套组合里的一个网格子组合：随外层整体移动或缩放。
                let b = meta.bounds
                let mapped = CGRect(x: (new.minX + (b.minX * px.width - old.minX) * sx) / px.width,
                                    y: (new.minY + (b.minY * px.height - old.minY) * sy) / px.height,
                                    width: b.width * sx, height: b.height * sy)
                if sizeChanged {
                    next = CollageTemplates.applyLocalTemplate(
                        kind: meta.kind, to: members, in: next, canvasSize: px,
                        spacingH: meta.spacingH, spacingV: meta.spacingV,
                        explicitBounds: mapped, existingGroupID: gid, bringToFront: false, cellAspect: meta.cellAspect).newState
                } else {
                    next.freeformGroups[gi].layoutMeta?.bounds = mapped
                }
            } else {
                next.freeformGroups[gi].layoutMeta = nil
            }
        }
        return next
    }
}
