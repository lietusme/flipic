import Foundation

extension CollageTemplates {
    /// Work in export pixels. A square cell on a portrait canvas is not square
    /// in normalised coordinates.
    private static func fitFrame(_ rect: CGRect, to ratio: CGFloat) -> CGRect {
        let height = min(rect.height, rect.width / ratio)
        let width = height * ratio
        return CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    }

    /// Shrink the grid as a whole around its centre, not each cell separately.
    /// Independent insets would widen the gaps every time the aspect changes.
    static func lockCellAspects(_ slots: [CGRect], spec: CollageTemplateSpec,
                                aspect: CollageFrameAspect, members: [CollageItem]) -> [CGRect] {
        guard aspect != .free, let first = slots.first else { return Array(slots.prefix(members.count)) }
        let ratios = members.map { aspect.ratio(imageAspect: $0.imageAspect) ?? 1 }
        guard let grid = spec.regularGrid else {
            return zip(slots, ratios).map { fitFrame($0, to: $1) }
        }
        let cols = grid.cols
        let rows = grid.rows
        let bounds = slots.reduce(CGRect.null) { $0.union($1) }
        let gapX = cols > 1 ? slots[1].minX - first.maxX : 0
        let gapY = rows > 1 ? slots[cols].minY - first.maxY : 0
        // A row of mixed original ratios shares one height. Reserve unused
        // cells too, so choosing a larger grid doesn't enlarge the last row.
        let padded = ratios + Array(repeating: ratios.last ?? 1, count: slots.count - ratios.count)
        let rowWidths = stride(from: 0, to: padded.count, by: cols).map {
            padded[$0..<($0 + cols)].reduce(0, +)
        }
        let height = min(first.height, first.width * CGFloat(cols) / (rowWidths.max() ?? 1))
        let y = bounds.midY - (height * CGFloat(rows) + gapY * CGFloat(rows - 1)) / 2
        var cells = [CGRect]()
        for row in 0..<rows {
            var x = bounds.midX - (height * rowWidths[row] + gapX * CGFloat(cols - 1)) / 2
            for col in 0..<cols {
                let index = row * cols + col
                guard index < members.count else { return cells }
                let width = height * ratios[index]
                cells.append(CGRect(x: x, y: y + CGFloat(row) * (height + gapY), width: width, height: height))
                x += width + gapX
            }
        }
        return cells
    }

    /// Preserve a complete layout group across edits. If the user explicitly
    /// picks only a subset, keep the group, but stop auto-positioning its peers.
    static func editSelectionGeometry(in state: CollageDocumentState, ids: Set<UUID>,
                                      canvas: CGSize, aspect: CollageFrameAspect? = nil,
                                      frameBounds: [UUID: CGRect] = [:],
                                      scale: CGFloat = 1, fromPage: Bool = false) -> CollageDocumentState {
        let selected = state.freeformItems.filter { ids.contains($0.id) }
        guard !selected.isEmpty, canvas.width > 0, canvas.height > 0 else { return state }
        let union = selected.reduce(CGRect.null) { $0.union($1.frame) }
        let anchor = fromPage ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: union.midX, y: union.midY)
        func scaled(_ r: CGRect) -> CGRect {
            CGRect(x: anchor.x + (r.minX - anchor.x) * scale, y: anchor.y + (r.minY - anchor.y) * scale,
                   width: r.width * scale, height: r.height * scale)
        }
        var next = state
        let affected = Set(selected.compactMap(\.groupID))
        var reflowed = Set<UUID>()
        for index in next.freeformGroups.indices {
            let group = next.freeformGroups[index]
            guard affected.contains(group.id), let meta = group.layoutMeta else { continue }
            let members = next.freeformItems.filter { $0.groupID == group.id }.map(\.id)
            guard members.allSatisfy(ids.contains) else {
                next.freeformGroups[index].layoutMeta = nil
                continue
            }
            next = applyLocalTemplate(kind: meta.kind, to: members, in: next, canvasSize: canvas,
                                      spacingH: meta.spacingH, spacingV: meta.spacingV,
                                      explicitBounds: scaled(meta.bounds), existingGroupID: group.id,
                                      cellAspect: aspect).newState
            reflowed.formUnion(members)
        }
        for i in next.freeformItems.indices {
            let item = next.freeformItems[i]
            guard ids.contains(item.id), !reflowed.contains(item.id) else { continue }
            if let aspect {
                next.freeformItems[i].aspectLock = aspect
                if let ratio = aspect.ratio(imageAspect: item.imageAspect) {
                    let normalised = ratio * canvas.height / canvas.width
                    let frame = frameBounds[item.id] ?? item.frame
                    next.freeformItems[i].frame = fitFrame(frame, to: normalised)
                }
            } else {
                next.freeformItems[i].frame = scaled(item.frame)
            }
        }
        return next
    }
}
