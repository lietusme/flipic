import AppKit

/// 旋转角度的归一化与吸附。顺时针为正，范围 -180...180。
enum CollageRotation {
    /// 任意角度折到 -180...180：270 -> -90，360 -> 0，540 -> 180。
    static func normalized(_ degrees: CGFloat) -> CGFloat {
        guard degrees.isFinite else { return 0 }
        var r = degrees.truncatingRemainder(dividingBy: 360)
        if r > 180 { r -= 360 } else if r < -180 { r += 360 }
        return abs(r) < 0.0001 ? 0 : r
    }

    /// 滑块与手柄的轻吸附：靠近 0、±90、±180 时落到整点。
    static func detent(_ degrees: CGFloat, tolerance: CGFloat = 3) -> CGFloat {
        let v = normalized(degrees)
        for stop: CGFloat in [-180, -90, 0, 90, 180] where abs(v - stop) <= tolerance { return stop }
        return v
    }

    /// 按住 Shift：以 15° 为步长。
    static func snap15(_ degrees: CGFloat) -> CGFloat {
        normalized((degrees / 15).rounded() * 15)
    }
}

enum CollageFlipAxis { case horizontal, vertical }

extension CollageItem {
    var isFlippedH: Bool { flipH == true }
    var isFlippedV: Bool { flipV == true }
    var turnsNormalized: Int { ((contentTurns ?? 0) % 4 + 4) % 4 }

    /// 框内照片的显示宽高比：模板格里转了 90° 或 270° 之后宽高对调。
    var displayImageAspect: CGFloat {
        turnsNormalized % 2 == 1 ? 1 / max(0.0001, imageAspect) : imageAspect
    }

    /// 旋转后的轴对齐外框（归一化画布坐标）。吸附、对齐、选框、导出范围都用它。
    func visualFrame(canvasPx: CGSize) -> CGRect {
        guard abs(rotationDegrees) > 0.05, canvasPx.width > 0, canvasPx.height > 0 else { return frame }
        let w = frame.width * canvasPx.width, h = frame.height * canvasPx.height
        let r = rotationDegrees * .pi / 180
        let c = abs(cos(r)), s = abs(sin(r))
        let vw = (w * c + h * s) / canvasPx.width
        let vh = (w * s + h * c) / canvasPx.height
        return CGRect(x: frame.midX - vw / 2, y: frame.midY - vh / 2, width: vw, height: vh)
    }

    /// 把一个点（与 rect 同坐标系）按相框的反向旋转映回未旋转的相框，用于精确命中。
    static func unrotated(_ pt: CGPoint, aroundCenterOf rect: CGRect, degrees: CGFloat) -> CGPoint {
        guard abs(degrees) > 0.05 else { return pt }
        let r = degrees * .pi / 180
        let dx = pt.x - rect.midX, dy = pt.y - rect.midY
        return CGPoint(x: rect.midX + dx * cos(r) + dy * sin(r),
                       y: rect.midY - dx * sin(r) + dy * cos(r))
    }
}

extension CollageDocumentState {
    func visualFrame(of item: CollageItem) -> CGRect {
        item.visualFrame(canvasPx: CollageRenderer.canvasPixelSize(for: self))
    }

    /// 选中的、未锁定的自由拼项，按 z 序。
    private func rotatableIndices(_ ids: Set<UUID>) -> [Int] {
        freeformItems.indices.filter { ids.contains(freeformItems[$0].id) && !freeformItems[$0].isLocked }
    }

    /// 选区旋转后的轴对齐联合外框。
    func visualUnion(of ids: Set<UUID>) -> CGRect? {
        let px = CollageRenderer.canvasPixelSize(for: self)
        let rects = rotatableIndices(ids).map { freeformItems[$0].visualFrame(canvasPx: px) }
        guard var u = rects.first else { return nil }
        for r in rects.dropFirst() { u = u.union(r) }
        return u
    }

    /// 旋转后组合的网格元数据不再描述真实排布；清掉，避免之后缩放时被重排回去。
    private mutating func dropGridMeta(forItemsAt idxs: [Int]) {
        var gids = Set<UUID>()
        for i in idxs { for g in groupChain(of: freeformItems[i]) { gids.insert(g) } }
        for g in freeformGroups.indices where gids.contains(freeformGroups[g].id) { freeformGroups[g].layoutMeta = nil }
    }

    /// 绕选区外框中心旋转 delta 度（顺时针为正）。单个相框就是绕自己中心；多选与组合时，
    /// 成员的中心绕整体中心转动，每个成员各自再转同样的角度（模型里没有组合本身的角度）。
    func rotatingFreeform(ids: Set<UUID>, by delta: CGFloat) -> CollageDocumentState {
        let idxs = rotatableIndices(ids)
        guard mode == .freeform, !idxs.isEmpty, let union = visualUnion(of: ids), abs(delta) > 0.0001 else { return self }
        var next = self
        let px = CollageRenderer.canvasPixelSize(for: self)
        let cx = union.midX * px.width, cy = union.midY * px.height
        let a = delta * .pi / 180
        let ca = cos(a), sa = sin(a)
        for i in idxs {
            var it = next.freeformItems[i]
            let ix = it.frame.midX * px.width - cx, iy = it.frame.midY * px.height - cy
            let nx = (cx + ix * ca - iy * sa) / px.width
            let ny = (cy + ix * sa + iy * ca) / px.height
            it.frame.origin = CGPoint(x: nx - it.frame.width / 2, y: ny - it.frame.height / 2)
            it.rotationDegrees = CollageRotation.normalized(it.rotationDegrees + delta)
            next.freeformItems[i] = it
        }
        if idxs.count > 1 || next.freeformItems[idxs[0]].groupID != nil { next.dropGridMeta(forItemsAt: idxs) }
        return next
    }

    /// 单个相框直接设为某个角度（数值框、滑块）。
    func settingRotation(id: UUID, to degrees: CGFloat) -> CollageDocumentState {
        guard let it = freeformItems.first(where: { $0.id == id }) else { return self }
        return rotatingFreeform(ids: [id], by: CollageRotation.normalized(degrees) - it.rotationDegrees)
    }

    /// 镜像。单个相框：框内内容与文字在自身坐标里翻转，旋转角取反，看上去就是整体照镜子。
    /// 多选与组合：成员位置也绕整体中心镜像。
    func flippingFreeform(ids: Set<UUID>, axis: CollageFlipAxis) -> CollageDocumentState {
        let idxs = rotatableIndices(ids)
        guard mode == .freeform, !idxs.isEmpty, let union = visualUnion(of: ids) else { return self }
        var next = self
        for i in idxs {
            var it = next.freeformItems[i]
            switch axis {
            case .horizontal:
                it.flipH = !it.isFlippedH
                it.contentOffset.x = -it.contentOffset.x
                it.frame.origin.x = 2 * union.midX - it.frame.midX - it.frame.width / 2
            case .vertical:
                it.flipV = !it.isFlippedV
                it.contentOffset.y = -it.contentOffset.y
                it.frame.origin.y = 2 * union.midY - it.frame.midY - it.frame.height / 2
            }
            it.rotationDegrees = CollageRotation.normalized(-it.rotationDegrees)
            next.freeformItems[i] = it
        }
        if idxs.count > 1 || next.freeformItems[idxs[0]].groupID != nil { next.dropGridMeta(forItemsAt: idxs) }
        return next
    }

    /// 模板格与长图条目：框内内容旋转 90° 的倍数（顺时针为正）。
    func rotatingContent(modeIndex idx: Int, turns: Int) -> CollageDocumentState {
        var next = self
        func apply(_ it: inout CollageItem) {
            it.contentTurns = ((it.turnsNormalized + turns) % 4 + 4) % 4
            it.contentOffset = .zero
        }
        switch mode {
        case .template:
            guard templateItems.indices.contains(idx), var it = templateItems[idx] else { return self }
            apply(&it); next.templateItems[idx] = it
        case .strip:
            guard stripItems.indices.contains(idx) else { return self }
            apply(&next.stripItems[idx])
        case .freeform: return self
        }
        return next
    }

    func flippingContent(modeIndex idx: Int, axis: CollageFlipAxis) -> CollageDocumentState {
        var next = self
        func apply(_ it: inout CollageItem) {
            switch axis {
            case .horizontal: it.flipH = !it.isFlippedH; it.contentOffset.x = -it.contentOffset.x
            case .vertical: it.flipV = !it.isFlippedV; it.contentOffset.y = -it.contentOffset.y
            }
        }
        switch mode {
        case .template:
            guard templateItems.indices.contains(idx), var it = templateItems[idx] else { return self }
            apply(&it); next.templateItems[idx] = it
        case .strip:
            guard stripItems.indices.contains(idx) else { return self }
            apply(&next.stripItems[idx])
        case .freeform: return self
        }
        return next
    }
}

// MARK: - 画布入口（检查器按钮、右键菜单、快捷键都走这里）

extension CollageCanvasView {
    /// 当前选区能不能旋转或翻转。
    var canRotateFlip: Bool {
        switch state.mode {
        case .freeform:
            return state.freeformItems.contains { selectedIDs.contains($0.id) && !$0.isLocked }
        case .template:
            guard let i = selectedIndex, state.templateItems.indices.contains(i) else { return false }
            return state.templateItems[i] != nil
        case .strip:
            guard let i = selectedIndex else { return false }
            return state.stripItems.indices.contains(i)
        }
    }

    static func rotateTitle(turns: Int) -> String {
        turns < 0 ? L10n.t("collage.rotate.left90", "向左旋转 90°") : L10n.t("collage.rotate.right90", "向右旋转 90°")
    }

    static func flipTitle(_ axis: CollageFlipAxis) -> String {
        axis == .horizontal ? L10n.t("collage.flip.h", "水平翻转") : L10n.t("collage.flip.v", "垂直翻转")
    }

    private func commit(_ next: CollageDocumentState, name: String) {
        let before = state
        guard next != before else { return }
        state = next
        delegate?.canvasDidCommitState(from: before, to: next, actionName: name)
        needsDisplay = true
    }

    /// 向右（turns = 1）或向左（turns = -1）转 90°。一次一步撤销。
    @discardableResult
    func rotateSelection(quarterTurns turns: Int) -> Bool {
        guard canRotateFlip else { return false }
        let name = Self.rotateTitle(turns: turns)
        if state.mode == .freeform {
            commit(state.rotatingFreeform(ids: selectedIDs, by: CGFloat(turns) * 90), name: name)
        } else if let i = selectedIndex {
            commit(state.rotatingContent(modeIndex: i, turns: turns), name: name)
        }
        return true
    }

    @discardableResult
    func flipSelection(_ axis: CollageFlipAxis) -> Bool {
        guard canRotateFlip else { return false }
        let name = Self.flipTitle(axis)
        if state.mode == .freeform {
            commit(state.flippingFreeform(ids: selectedIDs, axis: axis), name: name)
        } else if let i = selectedIndex {
            commit(state.flippingContent(modeIndex: i, axis: axis), name: name)
        }
        return true
    }

    @objc func ctxRotateLeft() { rotateSelection(quarterTurns: -1) }
    @objc func ctxRotateRight() { rotateSelection(quarterTurns: 1) }
    @objc func ctxFlipH() { flipSelection(.horizontal) }
    @objc func ctxFlipV() { flipSelection(.vertical) }

    /// 右键菜单里的「旋转与翻转」子菜单。
    func rotateFlipSubmenuItem() -> NSMenuItem? {
        guard canRotateFlip else { return nil }
        let sub = NSMenu()
        func add(_ title: String, _ action: Selector, key: String, mods: NSEvent.ModifierFlags) {
            let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
            it.keyEquivalentModifierMask = mods
            it.target = self
            sub.addItem(it)
        }
        add(Self.rotateTitle(turns: -1), #selector(ctxRotateLeft), key: "[", mods: .command)
        add(Self.rotateTitle(turns: 1), #selector(ctxRotateRight), key: "]", mods: .command)
        sub.addItem(.separator())
        add(Self.flipTitle(.horizontal), #selector(ctxFlipH), key: "h", mods: [.command, .shift])
        add(Self.flipTitle(.vertical), #selector(ctxFlipV), key: "v", mods: [.command, .shift])
        let head = NSMenuItem(title: L10n.t("collage.rotateFlip.menu", "旋转与翻转"), action: nil, keyEquivalent: "")
        head.submenu = sub
        return head
    }

    /// 窗口级快捷键：⌘[ 向左转 90°，⌘] 向右转 90°，⇧⌘H 水平翻转，⇧⌘V 垂直翻转。
    func handleRotateFlipKey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods == .command && chars == "[" { return rotateSelection(quarterTurns: -1) }
        if mods == .command && chars == "]" { return rotateSelection(quarterTurns: 1) }
        if mods == [.command, .shift] && chars == "h" { return flipSelection(.horizontal) }
        if mods == [.command, .shift] && chars == "v" { return flipSelection(.vertical) }
        return false
    }
}
