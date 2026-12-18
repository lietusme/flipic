import AppKit

/// 多选对齐、等距分布、同宽同高。组合整体算一个单元；一次操作只产生一步撤销。
enum CollageArrangeOp: CaseIterable {
    case alignLeft, alignCenterH, alignRight, alignTop, alignMiddle, alignBottom
    case distributeH, distributeV, sameWidth, sameHeight

    var key: String {
        switch self {
        case .alignLeft: return "alignLeft"
        case .alignCenterH: return "alignCenterH"
        case .alignRight: return "alignRight"
        case .alignTop: return "alignTop"
        case .alignMiddle: return "alignMiddle"
        case .alignBottom: return "alignBottom"
        case .distributeH: return "distributeH"
        case .distributeV: return "distributeV"
        case .sameWidth: return "sameWidth"
        case .sameHeight: return "sameHeight"
        }
    }

    var title: String {
        switch self {
        case .alignLeft: return L10n.t("collage.arrange.alignLeft", "左对齐")
        case .alignCenterH: return L10n.t("collage.arrange.alignCenterH", "水平居中对齐")
        case .alignRight: return L10n.t("collage.arrange.alignRight", "右对齐")
        case .alignTop: return L10n.t("collage.arrange.alignTop", "顶部对齐")
        case .alignMiddle: return L10n.t("collage.arrange.alignMiddle", "垂直居中对齐")
        case .alignBottom: return L10n.t("collage.arrange.alignBottom", "底部对齐")
        case .distributeH: return L10n.t("collage.arrange.distributeH", "水平等距分布")
        case .distributeV: return L10n.t("collage.arrange.distributeV", "垂直等距分布")
        case .sameWidth: return L10n.t("collage.arrange.sameWidth", "统一宽度")
        case .sameHeight: return L10n.t("collage.arrange.sameHeight", "统一高度")
        }
    }

    /// 至少需要几个单元才有意义。
    var minimumUnits: Int { (self == .distributeH || self == .distributeV) ? 3 : 2 }

    /// 窗口快捷键：⌥⌘ 方向键对齐边缘；⇧⌥⌘ 居中与分布；⌃⌥⌘ 统一尺寸。
    init?(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        let m = modifiers.intersection([.command, .shift, .option, .control])
        switch (m, keyCode) {
        case ([.command, .option], 123): self = .alignLeft
        case ([.command, .option], 124): self = .alignRight
        case ([.command, .option], 126): self = .alignTop
        case ([.command, .option], 125): self = .alignBottom
        case ([.command, .option, .shift], 123): self = .alignCenterH
        case ([.command, .option, .shift], 126): self = .alignMiddle
        case ([.command, .option, .shift], 124): self = .distributeH
        case ([.command, .option, .shift], 125): self = .distributeV
        case ([.command, .option, .control], 123): self = .sameWidth
        case ([.command, .option, .control], 126): self = .sameHeight
        default: return nil
        }
    }

    /// 菜单上显示的快捷键（与 init(keyCode:modifiers:) 对应）。
    var menuShortcut: (key: Int, mods: NSEvent.ModifierFlags) {
        switch self {
        case .alignLeft: return (NSLeftArrowFunctionKey, [.command, .option])
        case .alignRight: return (NSRightArrowFunctionKey, [.command, .option])
        case .alignTop: return (NSUpArrowFunctionKey, [.command, .option])
        case .alignBottom: return (NSDownArrowFunctionKey, [.command, .option])
        case .alignCenterH: return (NSLeftArrowFunctionKey, [.command, .option, .shift])
        case .alignMiddle: return (NSUpArrowFunctionKey, [.command, .option, .shift])
        case .distributeH: return (NSRightArrowFunctionKey, [.command, .option, .shift])
        case .distributeV: return (NSDownArrowFunctionKey, [.command, .option, .shift])
        case .sameWidth: return (NSLeftArrowFunctionKey, [.command, .option, .control])
        case .sameHeight: return (NSUpArrowFunctionKey, [.command, .option, .control])
        }
    }
}

struct CollageArrangeUnit {
    var ids: [UUID]
    var groupID: UUID?
    /// 组合的全部成员都在选区内，整体当作一张。
    var wholeGroup: Bool
    var rect: CGRect
    var isText: Bool
    var keepsAspect: Bool
}

extension CollageDocumentState {
    /// 选区折成可对齐的单元。已锁定的照片不参与。
    func arrangeUnits(for ids: Set<UUID>) -> [CollageArrangeUnit] {
        guard mode == .freeform else { return [] }
        var units: [CollageArrangeUnit] = []
        var covered = Set<UUID>()
        // 旋转过的照片按旋转后的轴对齐外框参与对齐与分布。
        let px = CollageRenderer.canvasPixelSize(for: self)
        for item in freeformItems where ids.contains(item.id) && !item.isLocked && !covered.contains(item.id) {
            // 从最外层往里找第一个「成员全在选区内」的组合，当作一张。嵌套组合因此整体对齐。
            let whole = groupChain(of: item).first { gid in
                itemIndices(inGroup: gid).allSatisfy { ids.contains(freeformItems[$0].id) && !freeformItems[$0].isLocked }
            }
            if let gid = whole {
                let members = itemIndices(inGroup: gid).map { freeformItems[$0] }
                covered.formUnion(members.map(\.id))
                let rect = members.dropFirst().reduce(members[0].visualFrame(canvasPx: px)) { $0.union($1.visualFrame(canvasPx: px)) }
                units.append(CollageArrangeUnit(ids: members.map(\.id), groupID: gid, wholeGroup: true,
                                                rect: rect, isText: false, keepsAspect: true))
                continue
            }
            units.append(CollageArrangeUnit(ids: [item.id], groupID: item.groupID, wholeGroup: false,
                                            rect: item.visualFrame(canvasPx: px), isText: item.textLayer != nil,
                                            keepsAspect: item.aspectLock != .free || abs(item.rotationDegrees) > 0.05))
        }
        return units
    }

    /// 返回执行后的新状态；条件不满足或没有任何变化时返回 nil。
    func arranged(_ op: CollageArrangeOp, ids: Set<UUID>) -> CollageDocumentState? {
        let units = arrangeUnits(for: ids)
        guard units.count >= op.minimumUnits else { return nil }
        var next = self
        var detached = Set<UUID>()

        func shift(_ u: CollageArrangeUnit, dx: CGFloat, dy: CGFloat) {
            guard abs(dx) > 1e-9 || abs(dy) > 1e-9 else { return }
            for id in u.ids {
                guard let i = next.freeformItems.firstIndex(where: { $0.id == id }) else { continue }
                next.freeformItems[i].frame.origin.x += dx
                next.freeformItems[i].frame.origin.y += dy
            }
            if let gid = u.groupID {
                if u.wholeGroup {
                    next.shiftGroupBounds(in: gid, dx: dx, dy: dy)
                } else { detached.insert(gid) }
            }
        }

        let all = units.dropFirst().reduce(units[0].rect) { $0.union($1.rect) }
        switch op {
        case .alignLeft: units.forEach { shift($0, dx: all.minX - $0.rect.minX, dy: 0) }
        case .alignRight: units.forEach { shift($0, dx: all.maxX - $0.rect.maxX, dy: 0) }
        case .alignCenterH: units.forEach { shift($0, dx: all.midX - $0.rect.midX, dy: 0) }
        case .alignTop: units.forEach { shift($0, dx: 0, dy: all.minY - $0.rect.minY) }
        case .alignBottom: units.forEach { shift($0, dx: 0, dy: all.maxY - $0.rect.maxY) }
        case .alignMiddle: units.forEach { shift($0, dx: 0, dy: all.midY - $0.rect.midY) }
        case .distributeH:
            let sorted = units.sorted { $0.rect.minX < $1.rect.minX }
            let gap = (all.width - sorted.reduce(0) { $0 + $1.rect.width }) / CGFloat(sorted.count - 1)
            var cursor = all.minX
            for u in sorted { shift(u, dx: cursor - u.rect.minX, dy: 0); cursor += u.rect.width + gap }
        case .distributeV:
            let sorted = units.sorted { $0.rect.minY < $1.rect.minY }
            let gap = (all.height - sorted.reduce(0) { $0 + $1.rect.height }) / CGFloat(sorted.count - 1)
            var cursor = all.minY
            for u in sorted { shift(u, dx: 0, dy: cursor - u.rect.minY); cursor += u.rect.height + gap }
        case .sameWidth, .sameHeight:
            let byWidth = op == .sameWidth
            let resizable = units.filter { !$0.isText }
            guard resizable.count >= 2 else { return nil }
            let target = resizable.map { byWidth ? $0.rect.width : $0.rect.height }.max() ?? 0
            let canvasPx = CollageRenderer.canvasPixelSize(for: self)
            for u in resizable {
                let current = byWidth ? u.rect.width : u.rect.height
                guard current > 0.0001, abs(current - target) > 1e-9 else { continue }
                let s = target / current
                // 照片按比例锁定、组合整体：两个方向同比缩放；自由比例的照片只改被要求的那一边。
                let sx: CGFloat = (byWidth || u.keepsAspect) ? s : 1
                let sy: CGFloat = (!byWidth || u.keepsAspect) ? s : 1
                let origin = u.rect.origin
                func mapped(_ r: CGRect) -> CGRect {
                    CGRect(x: origin.x + (r.minX - origin.x) * sx, y: origin.y + (r.minY - origin.y) * sy,
                           width: r.width * sx, height: r.height * sy)
                }
                if u.wholeGroup, let gid = u.groupID,
                   let g = next.freeformGroups.firstIndex(where: { $0.id == gid }),
                   let meta = next.freeformGroups[g].layoutMeta {
                    let res = CollageTemplates.applyLocalTemplate(
                        kind: meta.kind, to: u.ids, in: next, canvasSize: canvasPx,
                        spacingH: meta.spacingH, spacingV: meta.spacingV,
                        explicitBounds: mapped(meta.bounds), existingGroupID: gid, bringToFront: false)
                    next = res.newState
                    continue
                }
                for id in u.ids {
                    guard let i = next.freeformItems.firstIndex(where: { $0.id == id }) else { continue }
                    next.freeformItems[i].frame = mapped(next.freeformItems[i].frame)
                }
                if let gid = u.groupID {
                    if u.wholeGroup {
                        let tree = next.groupSubtree(gid)
                        for g in next.freeformGroups.indices where tree.contains(next.freeformGroups[g].id) {
                            if let b = next.freeformGroups[g].layoutMeta?.bounds { next.freeformGroups[g].layoutMeta?.bounds = mapped(b) }
                        }
                    } else { detached.insert(gid) }
                }
            }
        }
        for gid in detached {
            if let g = next.freeformGroups.firstIndex(where: { $0.id == gid }) { next.freeformGroups[g].layoutMeta = nil }
        }
        return next == self ? nil : next
    }
}

// MARK: - 画布上的入口（检查器按钮、右键菜单、快捷键都走这里）

extension CollageCanvasView {
    /// 当前选区能不能做这项操作（至少 2 个单元，分布至少 3 个）。
    func canArrange(_ op: CollageArrangeOp) -> Bool {
        state.arrangeUnits(for: selectedIDs).count >= op.minimumUnits
            && (op != .sameWidth && op != .sameHeight || state.arrangeUnits(for: selectedIDs).filter { !$0.isText }.count >= 2)
    }

    /// 执行一项对齐或分布。返回 false 表示选区不满足条件。已经对齐时不产生撤销。
    @discardableResult
    func arrange(_ op: CollageArrangeOp) -> Bool {
        guard canArrange(op) else { return false }
        let before = state
        guard let next = before.arranged(op, ids: selectedIDs) else { return true }
        state = next
        delegate?.canvasDidCommitState(from: before, to: next, actionName: op.title)
        needsDisplay = true
        return true
    }

    @objc func arrangeAlignLeft(_ sender: Any?) { arrange(.alignLeft) }
    @objc func arrangeAlignCenterH(_ sender: Any?) { arrange(.alignCenterH) }
    @objc func arrangeAlignRight(_ sender: Any?) { arrange(.alignRight) }
    @objc func arrangeAlignTop(_ sender: Any?) { arrange(.alignTop) }
    @objc func arrangeAlignMiddle(_ sender: Any?) { arrange(.alignMiddle) }
    @objc func arrangeAlignBottom(_ sender: Any?) { arrange(.alignBottom) }
    @objc func arrangeDistributeH(_ sender: Any?) { arrange(.distributeH) }
    @objc func arrangeDistributeV(_ sender: Any?) { arrange(.distributeV) }
    @objc func arrangeSameWidth(_ sender: Any?) { arrange(.sameWidth) }
    @objc func arrangeSameHeight(_ sender: Any?) { arrange(.sameHeight) }

    func arrangeSelector(for op: CollageArrangeOp) -> Selector {
        switch op {
        case .alignLeft: return #selector(arrangeAlignLeft(_:))
        case .alignCenterH: return #selector(arrangeAlignCenterH(_:))
        case .alignRight: return #selector(arrangeAlignRight(_:))
        case .alignTop: return #selector(arrangeAlignTop(_:))
        case .alignMiddle: return #selector(arrangeAlignMiddle(_:))
        case .alignBottom: return #selector(arrangeAlignBottom(_:))
        case .distributeH: return #selector(arrangeDistributeH(_:))
        case .distributeV: return #selector(arrangeDistributeV(_:))
        case .sameWidth: return #selector(arrangeSameWidth(_:))
        case .sameHeight: return #selector(arrangeSameHeight(_:))
        }
    }

    /// 右键菜单里的「对齐与分布」子菜单；选区不够时返回 nil。
    func arrangeSubmenuItem() -> NSMenuItem? {
        let ops = CollageArrangeOp.allCases.filter { canArrange($0) }
        guard !ops.isEmpty else { return nil }
        let sub = NSMenu()
        func category(_ op: CollageArrangeOp) -> Int {
            switch op {
            case .distributeH, .distributeV: return 1
            case .sameWidth, .sameHeight: return 2
            default: return 0
            }
        }
        for (n, op) in ops.enumerated() {
            if n > 0 && category(op) != category(ops[n - 1]) { sub.addItem(.separator()) }
            let it = NSMenuItem(title: op.title, action: arrangeSelector(for: op), keyEquivalent: "")
            it.target = self
            let sc = op.menuShortcut
            it.keyEquivalent = String(Character(UnicodeScalar(UInt32(sc.key))!))
            it.keyEquivalentModifierMask = sc.mods
            sub.addItem(it)
        }
        let head = NSMenuItem(title: L10n.t("collage.arrange.menu", "对齐与分布"), action: nil, keyEquivalent: "")
        head.submenu = sub
        return head
    }
}
