import AppKit
import CoreGraphics
import Foundation

/// 底部照片盒 / 成品盒拖放使用的自定义粘贴板类型
enum CollageDragType {
    static let trayURLs      = NSPasteboard.PasteboardType("com.flipic.collage.trayURLs")
    static let internalURL   = NSPasteboard.PasteboardType("app.flipic.collage.item-url")
    static let outputEntryID = NSPasteboard.PasteboardType("app.flipic.collage.output-id")
}

/// 间距辅助线描述（归一化画布坐标 + 真实导出像素值）
struct CollageSpacingGuide {
    let isHorizontal: Bool
    /// 水平线：x1..x2 在 fixedPos(y) 处；垂直线：y1..y2 在 fixedPos(x) 处（均为归一化画布坐标，左上原点）
    let start: CGFloat
    let end: CGFloat
    let cross: CGFloat
    let exportPixels: Int
    let isEqualMatch: Bool
}

/// 拼图画布代理
protocol CollageCanvasViewDelegate: AnyObject {
    func canvasDidChangeSelection(selectedIDs: Set<UUID>, singleIndex: Int?, editingGroupID: UUID?)
    /// 修复 Bug 4：同时传递拖拽前的 before 与拖拽后的 after，确保每次独立操作精准记录 1 步撤销！
    func canvasDidCommitState(from before: CollageDocumentState, to after: CollageDocumentState, actionName: String)
    func canvasDidPreviewState(_ transientState: CollageDocumentState)
    func canvasDidDropFiles(_ urls: [URL], outputEntryID: UUID?, at targetIndex: Int?, insertIndex: Int?, canvasNormalizedPoint: CGPoint?)
    func canvasDidRequestReplacePhoto(at index: Int)
    func canvasEditText(_ itemID: UUID)
    func canvasDidRequestAddPhoto(forCell index: Int)
    func canvasDidToggleContentEditMode(_ editing: Bool)
    func canvasDidRequestGroup()
    func canvasDidRequestUngroup()
    func canvasDidRequestSaveSelectionToOutputBox()
    func canvasDidChangeZoom(_ zoom: CGFloat)
    func canvasDidRequestToast(_ message: String)
}

/// 原生 60fps 交互画布（Figma + InDesign 融合交互）：
/// - 空白处拖拽默认框选多张照片；⇧/⌘/⌃ 追加/取消多选；⌘A 全选；整体移动、等比缩放、批量删除
/// - ⌘G 编组 / ⇧⌘G 取消编组；单击选整组、双击进入组合内部编辑、Esc 逐层退出
/// - InDesign「框是框、图是图」：中心圆环/双击/⌥ 拖框内图 + 滚轮缩放 + 数学防脱框 + 贴合时提示先放大
/// - 磁吸参考线 + 实时像素间距标注 + 两边等距自动吸附
/// - 空格+拖动平移画布、触控板双指捏合缩放画布、⌘0 一键恢复适合窗口
final class CollageCanvasView: NSView {
    weak var delegate: CollageCanvasViewDelegate?

    var state: CollageDocumentState = CollageDocumentState() {
        didSet {
            if state.mode == .strip || oldValue.mode == .strip {
                stripExportSize = nil
                if state.mode != oldValue.mode || state.stripDirection != oldValue.stripDirection {
                    // 适合宽度时长图可能有极大的倍率，不能带入其他编辑模式。
                    canvasZoom = 1
                    canvasPan = .zero
                }
                needsLayout = true
            }
            needsDisplay = true
        }
    }

    /// 自由拼模式下的多选集合（以 UUID 为键，重排/编组/删除不漂移）
    var selectedIDs: Set<UUID> = [] {
        didSet {
            if selectedIDs != oldValue {
                if selectedIDs.count != 1 { isEditingContent = false }
                needsDisplay = true
            }
        }
    }

    /// 模板/长图模式下的单选索引（自由拼单选时同步映射）
    var selectedIndex: Int? = nil {
        didSet {
            if selectedIndex != oldValue {
                isEditingContent = false
                needsDisplay = true
            }
        }
    }

    /// 双击组合后进入的内部编辑组合 ID（nil 表示处于画布顶层）
    var editingGroupID: UUID? = nil {
        didSet {
            if editingGroupID != oldValue {
                needsDisplay = true
            }
        }
    }

    /// 双击照片进入的「框内构图态」
    var isEditingContent: Bool = false {
        didSet {
            if isEditingContent != oldValue {
                tightFitWarningUntil = .distantPast
                delegate?.canvasDidToggleContentEditMode(isEditingContent)
                needsDisplay = true
            }
        }
    }

    /// 1.0 = 适合窗口。长图另允许放大到短边适合视口。
    private(set) var canvasZoom: CGFloat = 1.0
    private(set) var canvasPan: CGPoint = .zero
    private var stripExportSize: CGSize?
    private let horizontalScroller = NSScroller(frame: NSRect(x: 0, y: 0, width: 100, height: 12))
    private let verticalScroller = NSScroller(frame: NSRect(x: 0, y: 0, width: 12, height: 100))

    /// 导出自测/截图时隐藏选中边框与控制柄
    var hideChromeForSnapshot: Bool = false {
        didSet { needsLayout = true; needsDisplay = true }
    }

    // MARK: - 交互状态

    private enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private enum DragOperation {
        case none
        case panCanvas(startViewPt: NSPoint, startPan: CGPoint)
        case marquee(startViewPt: NSPoint, currentViewPt: NSPoint, baseSelection: Set<UUID>)
        case moveSelection(itemIDs: Set<UUID>, wholeGroupIDs: Set<UUID>, startCanvasPt: CGPoint, startFrames: [UUID: CGRect], startGroupBounds: [UUID: CGRect], startUnion: CGRect)
        case resizeSingle(itemID: UUID, handle: Handle, startCanvasPt: CGPoint, startFrame: CGRect, lockedRatio: CGFloat?)
        case resizeMulti(itemIDs: Set<UUID>, wholeGroupIDs: Set<UUID>, handle: Handle, startCanvasPt: CGPoint, startUnion: CGRect, startFrames: [UUID: CGRect], startGroupBounds: [UUID: CGRect])
        case panContent(index: Int, startCanvasPt: CGPoint, startOffset: CGPoint, frameRect: CGRect, imageSize: CGSize)
        case swapTemplateCell(fromIndex: Int, currentCanvasPt: CGPoint)
        case reorderStrip(fromIndex: Int, currentCanvasPt: CGPoint)
    }

    private var dragOp: DragOperation = .none
    private var stateBeforeDrag: CollageDocumentState?
    private var isSpaceHeld = false
    private var hoveredIndex: Int? = nil
    private var hoverSwapTarget: Int? = nil
    private var hoverStripInsert: Int? = nil

    // 磁吸对齐参考线 & 间距标注线
    private var snapLinesX: [CGFloat] = []
    private var snapLinesY: [CGFloat] = []
    private var spacingGuides: [CollageSpacingGuide] = []

    // 外部/托盘拖放悬停反馈
    private var dropHighlightIndex: Int? = nil
    private var dropHighlightCanvas: Bool = false
    private var dropInsertIndex: Int? = nil

    // 框内照片贴合无法平移时的即时提示
    private var tightFitWarningUntil: Date = .distantPast

    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        registerForDraggedTypes([CollageDragType.outputEntryID, CollageDragType.trayURLs, CollageDragType.internalURL, .fileURL])
        for scroller in [horizontalScroller, verticalScroller] {
            scroller.controlSize = .small
            scroller.scrollerStyle = .legacy
            scroller.isEnabled = true
            scroller.isHidden = true
            scroller.target = self
            scroller.action = #selector(stripScrollerMoved(_:))
            addSubview(scroller)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingArea = ta
    }

    // MARK: - 画布视口缩放与平移 API（P1 #5）

    func setCanvasZoom(_ zoom: CGFloat, anchorInView: NSPoint? = nil) {
        let maximum = state.mode == .strip ? max(4, stripCrossAxisZoom) : 4
        let clamped = max(0.35, min(maximum, zoom))
        guard abs(clamped - canvasZoom) > 0.001 else { return }
        if let anchor = anchorInView {
            let oldRect = canvasRectInView
            let relX = (anchor.x - oldRect.midX) / max(1, oldRect.width)
            let relY = (anchor.y - oldRect.midY) / max(1, oldRect.height)
            canvasZoom = clamped
            let newRect = canvasRectInView
            canvasPan.x += anchor.x - (newRect.midX + relX * newRect.width)
            canvasPan.y += anchor.y - (newRect.midY + relY * newRect.height)
        } else {
            canvasZoom = clamped
            if clamped <= 1.01 { canvasPan = .zero }
        }
        constrainStripPan()
        needsLayout = true
        delegate?.canvasDidChangeZoom(canvasZoom)
        needsDisplay = true
    }

    func fitCanvasToWindow() {
        canvasZoom = 1.0
        canvasPan = .zero
        needsLayout = true
        delegate?.canvasDidChangeZoom(1.0)
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        setCanvasZoom(canvasZoom * (1.0 + event.magnification), anchorInView: pt)
    }

    // MARK: - 长图浏览。只移动视口，不修改照片、顺序或撤销栈。

    private var stripCrossAxisZoom: CGFloat {
        let fit = fitCanvasSize
        return state.stripDirection == .vertical
            ? max(1, (bounds.width - 60) / max(1, fit.width))
            : max(1, (bounds.height - 60) / max(1, fit.height))
    }

    func fitStripCrossAxis() {
        guard state.mode == .strip else { return }
        setCanvasZoom(stripCrossAxisZoom)
        let limit = stripPanLimit
        canvasPan = CGPoint(x: limit.x, y: -limit.y)
        needsLayout = true
        needsDisplay = true
    }

    private var stripPanLimit: CGPoint {
        let size = canvasRectInView.size
        // 在首尾都保留和「适合窗口」一样的边距。
        return CGPoint(x: max(0, (size.width - bounds.width + 60) / 2),
                       y: max(0, (size.height - bounds.height + 60) / 2))
    }

    private func constrainStripPan() {
        guard state.mode == .strip else { return }
        let limit = stripPanLimit
        canvasPan.x = max(-limit.x, min(limit.x, canvasPan.x))
        canvasPan.y = max(-limit.y, min(limit.y, canvasPan.y))
    }

    override func layout() {
        super.layout()
        guard state.mode == .strip, !hideChromeForSnapshot, bounds.width > 60, bounds.height > 60 else {
            horizontalScroller.isHidden = true
            verticalScroller.isHidden = true
            return
        }
        constrainStripPan()
        let limit = stripPanLimit
        let thickness = NSScroller.scrollerWidth(for: .small, scrollerStyle: .legacy)
        horizontalScroller.isHidden = limit.x < 1
        verticalScroller.isHidden = limit.y < 1
        if !horizontalScroller.isHidden {
            horizontalScroller.frame = CGRect(x: 0, y: 22, width: bounds.width - thickness, height: thickness)
            horizontalScroller.knobProportion = bounds.width / (bounds.width + 2 * limit.x)
            horizontalScroller.doubleValue = (limit.x - canvasPan.x) / (2 * limit.x)
        }
        if !verticalScroller.isHidden {
            verticalScroller.frame = CGRect(x: bounds.width - thickness, y: 22 + thickness,
                                            width: thickness, height: bounds.height - 22 - thickness)
            verticalScroller.knobProportion = bounds.height / (bounds.height + 2 * limit.y)
            verticalScroller.doubleValue = (limit.y + canvasPan.y) / (2 * limit.y)
        }
    }

    @objc private func stripScrollerMoved(_ sender: NSScroller) {
        let horizontal = sender === horizontalScroller
        let range = horizontal ? stripPanLimit.x : stripPanLimit.y
        let sign: CGFloat = horizontal ? -1 : 1
        let current = horizontal ? canvasPan.x : canvasPan.y
        let page = (horizontal ? bounds.width : bounds.height) * 0.85
        let proposed: CGFloat
        switch sender.hitPart {
        case .decrementPage: proposed = current - sign * page
        case .incrementPage: proposed = current + sign * page
        default: proposed = sign * (2 * sender.doubleValue - 1) * range
        }
        if horizontal { canvasPan.x = proposed } else { canvasPan.y = proposed }
        constrainStripPan()
        needsLayout = true
        needsDisplay = true
    }

    // MARK: - 画布几何换算（1:1 真实导出像素缩放）

    /// 1.0 倍（适合窗口）时的基础画布矩形
    private var fitCanvasSize: CGSize {
        let px: CGSize
        if state.mode == .strip {
            // 长边触顶后导出会取整。直接使用成品尺寸，避免预览单独压缩长边。
            let effective = stripExportSize ?? CollageRenderer.effectiveExportSize(for: state).size
            stripExportSize = effective
            px = effective
        } else {
            px = CollageRenderer.canvasPixelSize(for: state)
        }
        let aspect = px.width / max(1, px.height)
        let pad: CGFloat = 30
        let availW = max(120, bounds.width - pad * 2)
        let availH = max(120, bounds.height - pad * 2)
        var w = availW
        var h = w / aspect
        if h > availH {
            h = availH
            w = h * aspect
        }
        return CGSize(width: w, height: h)
    }

    /// 当前画布在视图中的展示矩形（含 canvasZoom & canvasPan，左下原点视图坐标）
    var canvasRectInView: CGRect {
        let base = fitCanvasSize
        let w = base.width * canvasZoom
        let h = base.height * canvasZoom
        let x = ((bounds.width - w) * 0.5 + canvasPan.x).rounded()
        let y = ((bounds.height - h) * 0.5 + canvasPan.y).rounded()
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// 预览像素缩放比 = 视图画布宽 / 1× 导出画布宽（保证 14px 预览与导出 1:1 完全一致！）
    private var previewPxScale: CGFloat {
        let px = CollageRenderer.canvasPixelSize(for: state)
        let cr = canvasRectInView
        let sx = cr.width / max(1, px.width)
        return state.mode == .strip ? min(sx, cr.height / max(1, px.height)) : sx
    }

    private func viewToCanvasTopLeft(_ pt: NSPoint) -> CGPoint {
        let cr = canvasRectInView
        return CGPoint(x: pt.x - cr.minX, y: cr.maxY - pt.y)
    }

    private func canvasTopLeftToView(_ rect: CGRect) -> CGRect {
        let cr = canvasRectInView
        return CGRect(x: cr.minX + rect.minX,
                      y: cr.maxY - rect.maxY,
                      width: rect.width,
                      height: rect.height)
    }

    private func currentItemRectsInCanvas() -> [CGRect] {
        let cr = canvasRectInView
        let pScale = previewPxScale
        switch state.mode {
        case .template:
            return CollageTemplates.resolvedCellRects(
                for: state.activeTemplateSpec,
                in: CGRect(origin: .zero, size: cr.size),
                marginH: state.templateMarginH * pScale,
                marginV: state.templateMarginV * pScale,
                spacingH: state.templateSpacingH * pScale,
                spacingV: state.templateSpacingV * pScale
            )
        case .freeform:
            return state.freeformItems.map { item in
                CGRect(x: item.frame.minX * cr.width,
                       y: item.frame.minY * cr.height,
                       width: item.frame.width * cr.width,
                       height: item.frame.height * cr.height)
            }
        case .strip:
            let layout = CollageRenderer.stripLayout(for: state)
            let sx = cr.width / max(1, layout.canvasSize.width)
            let sy = cr.height / max(1, layout.canvasSize.height)
            return layout.itemRects.map { r in
                CGRect(x: r.minX * sx, y: r.minY * sy, width: r.width * sx, height: r.height * sy)
            }
        }
    }

    /// 自由拼模式下选中项的索引列表（按当前 z 序）
    private var freeformSelectedIndices: [Int] {
        guard state.mode == .freeform else { return [] }
        return state.freeformItems.indices.filter { selectedIDs.contains(state.freeformItems[$0].id) }
    }

    /// 自由拼选中项的归一化联合外包围盒
    private func selectedUnionNormRect() -> CGRect? {
        let idxs = freeformSelectedIndices
        guard !idxs.isEmpty else { return nil }
        var u = state.freeformItems[idxs[0]].frame
        for i in idxs.dropFirst() { u = u.union(state.freeformItems[i].frame) }
        return u
    }

    /// 纸外素材仍保留原坐标与组结构。找回只改变视口，不会改动导出构图。
    var offPaperCount: Int {
        guard state.mode == .freeform else { return 0 }
        return state.freeformItems.reduce(0) { $0 + (isOnPaper($1) ? 0 : 1) }
    }

    private func isOnPaper(_ item: CollageItem) -> Bool {
        CGRect(x: 0, y: 0, width: 1, height: 1).insetBy(dx: -0.0001, dy: -0.0001).contains(item.frame)
    }

    func revealOffPaperItems() {
        guard offPaperCount > 0 else { return }
        let area = state.freeformItems.reduce(CGRect(x: 0, y: 0, width: 1, height: 1)) { $0.union($1.frame) }
        let base = fitCanvasSize
        canvasZoom = min(1, max(1, bounds.width - 60) / (area.width * base.width),
                         max(1, bounds.height - 60) / (area.height * base.height))
        canvasPan = CGPoint(x: (0.5 - area.midX) * base.width * canvasZoom,
                            y: (area.midY - 0.5) * base.height * canvasZoom)
        isEditingContent = false
        selectedIDs = []
        editingGroupID = nil
        notifySelection()
        window?.makeFirstResponder(self)
        delegate?.canvasDidChangeZoom(canvasZoom)
        needsDisplay = true
    }

    private func selectedUnionCanvasRect() -> CGRect? {
        guard let u = selectedUnionNormRect() else { return nil }
        let cr = canvasRectInView
        return CGRect(x: u.minX * cr.width, y: u.minY * cr.height,
                      width: u.width * cr.width, height: u.height * cr.height)
    }

    /// 返回当前选中项共同所属的单个组合 ID（若所有选中项刚好属于同一个组合且当前未在内部编辑）
    private func singleSelectedGroupID() -> UUID? {
        guard state.mode == .freeform, editingGroupID == nil else { return nil }
        let idxs = freeformSelectedIndices
        guard !idxs.isEmpty, let firstGid = state.freeformItems[idxs[0]].groupID else { return nil }
        let allSame = idxs.allSatisfy { state.freeformItems[$0].groupID == firstGid }
        guard allSame else { return nil }
        let totalInGroup = state.freeformItems.filter { $0.groupID == firstGid }.count
        return totalInGroup == idxs.count ? firstGid : nil
    }

    /// 返回「组内全部成员均已被选中」的完整组合 ID（无论当前处于组外还是组内全选 ⌘A！）；
    /// 组内仅部分选中成员时不在返回集合内，绝不把整组纳入整体重排。
    private func fullySelectedGroupIDs(for itemIDs: Set<UUID>) -> Set<UUID> {
        var candidates = Set<UUID>()
        for it in state.freeformItems where itemIDs.contains(it.id) {
            if let gid = it.groupID {
                candidates.insert(gid)
            }
        }
        var whole = Set<UUID>()
        for gid in candidates {
            let members = state.freeformItems.filter { $0.groupID == gid }
            if !members.isEmpty && members.allSatisfy({ itemIDs.contains($0.id) }) {
                whole.insert(gid)
            }
        }
        return whole
    }

    private func hitTestItemIndex(atCanvasPt pt: CGPoint, includeLocked: Bool = false) -> Int? {
        let rects = currentItemRectsInCanvas()
        if state.mode == .freeform {
            // 若在组合编辑态内，优先命中该组合内部成员
            if let egid = editingGroupID {
                for i in stride(from: rects.count - 1, through: 0, by: -1) {
                    if state.freeformItems[i].groupID == egid && (includeLocked || !state.freeformItems[i].isLocked) && rects[i].contains(pt) {
                        return i
                    }
                }
            }
            for i in stride(from: rects.count - 1, through: 0, by: -1) {
                if (includeLocked || !state.freeformItems[i].isLocked) && rects[i].contains(pt) { return i }
            }
            return nil
        }
        for (i, r) in rects.enumerated() where r.contains(pt) { return i }
        return nil
    }

    private func expandedSelectionIDs(forIndex idx: Int) -> Set<UUID> {
        guard state.mode == .freeform, idx < state.freeformItems.count else { return [] }
        let item = state.freeformItems[idx]
        guard !item.isLocked else { return [] }
        if let gid = item.groupID, editingGroupID != gid {
            return Set(state.freeformItems.filter { $0.groupID == gid && !$0.isLocked }.map(\.id))
        }
        return [item.id]
    }

    private func notifySelection() {
        let singleIdx: Int?
        if state.mode == .freeform {
            let idxs = freeformSelectedIndices
            singleIdx = idxs.count == 1 ? idxs[0] : nil
            selectedIndex = singleIdx
        } else {
            singleIdx = selectedIndex
        }
        delegate?.canvasDidChangeSelection(selectedIDs: selectedIDs, singleIndex: singleIdx, editingGroupID: editingGroupID)
    }

    private func isInsideContentGrabber(canvasPt pt: CGPoint, frameRect r: CGRect) -> Bool {
        guard r.width >= 52, r.height >= 52 else { return false }
        return hypot(pt.x - r.midX, pt.y - r.midY) <= 18
    }

    private func handlePoints(forCanvasRect r: CGRect) -> [(Handle, CGPoint)] {
        [
            (.topLeft,     CGPoint(x: r.minX, y: r.minY)),
            (.top,         CGPoint(x: r.midX, y: r.minY)),
            (.topRight,    CGPoint(x: r.maxX, y: r.minY)),
            (.right,       CGPoint(x: r.maxX, y: r.midY)),
            (.bottomRight, CGPoint(x: r.maxX, y: r.maxY)),
            (.bottom,      CGPoint(x: r.midX, y: r.maxY)),
            (.bottomLeft,  CGPoint(x: r.minX, y: r.maxY)),
            (.left,        CGPoint(x: r.minX, y: r.midY)),
        ]
    }

    private func hitTestHandle(atCanvasPt pt: CGPoint, frameRect r: CGRect) -> Handle? {
        for (h, hp) in handlePoints(forCanvasRect: r) {
            if hypot(pt.x - hp.x, pt.y - hp.y) <= 9.5 { return h }
        }
        return nil
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // 中央视口是图像、阴影和编辑控件共同的硬边界。纸张范围可以比它更大。
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: bounds)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!

        // 暗房工作台背景
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.095, 0.098, 0.106, 1.0])!)
        ctx.fill(bounds)

        let cr = canvasRectInView
        let pScale = previewPxScale

        // 画布柔和立体投影
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 28,
                      color: CGColor(colorSpace: cs, components: [0, 0, 0, 0.55])!)
        ctx.setFillColor(CGColor(colorSpace: cs, components: [0.15, 0.15, 0.16, 1.0])!)
        ctx.fill(cr)
        ctx.restoreGState()

        // 仅自由拼编辑时显示纸外素材，成品、导出和无控件快照仍按纸边裁切。
        let showPasteboard = state.mode == .freeform && !hideChromeForSnapshot
        ctx.saveGState()
        if !showPasteboard { ctx.clip(to: cr) }
        ctx.translateBy(x: cr.minX, y: cr.minY)

        let localBounds = CGRect(origin: .zero, size: cr.size)
        CollageRenderer.drawBackground(state.background, in: ctx, rect: localBounds, forExport: false)

        let itemRects = currentItemRectsInCanvas()
        switch state.mode {
        case .template:
            for (idx, cellRect) in itemRects.enumerated() {
                if idx < state.templateItems.count, let item = state.templateItems[idx] {
                    CollageRenderer.drawItem(
                        item, inFrame: cellRect, canvasHeight: cr.height,
                        pxScale: pScale, in: ctx, forExport: false,
                        overrideStroke: state.templateStroke,
                        overrideStrokeHex: state.templateStrokeColorHex,
                        overrideCornerRadius: state.templateCornerRadius
                    )
                } else if !hideChromeForSnapshot {
                    drawEmptyCellPlaceholder(in: ctx, topLeftRect: cellRect, canvasHeight: cr.height,
                                             index: idx, cornerRadius: state.templateCornerRadius * pScale)
                }
            }

        case .freeform:
            for (idx, item) in state.freeformItems.enumerated() {
                guard idx < itemRects.count else { continue }
                CollageRenderer.drawItem(
                    item, inFrame: itemRects[idx], canvasHeight: cr.height,
                    pxScale: pScale, in: ctx, forExport: false
                )
            }
            if state.freeformItems.isEmpty && !hideChromeForSnapshot {
                drawEmptyCanvasHint(in: ctx, rect: localBounds,
                                    text: L10n.t("collage.hint.freeformEmpty", "从下方照片盒或访达拖入照片，或点左侧「一键自动排版」"))
            }

        case .strip:
            let visibleRect = CGRect(x: -cr.minX, y: cr.maxY - bounds.height,
                                     width: bounds.width, height: bounds.height)
            for (idx, item) in state.stripItems.enumerated() {
                guard idx < itemRects.count, visibleRect.intersects(itemRects[idx]) else { continue }
                CollageRenderer.drawItem(
                    item, inFrame: itemRects[idx], canvasHeight: cr.height,
                    pxScale: pScale, in: ctx, forExport: false,
                    overrideStroke: state.stripStroke,
                    overrideStrokeHex: state.stripStrokeColorHex,
                    overrideCornerRadius: state.stripCornerRadius
                )
            }
            if state.stripItems.isEmpty && !hideChromeForSnapshot {
                drawEmptyCanvasHint(in: ctx, rect: localBounds,
                                    text: L10n.t("collage.hint.stripEmpty", "从下方照片盒、成品盒或访达直接拖入照片拼接长图"))
            }
        }
        ctx.restoreGState()

        if showPasteboard {
            // 只在纸外叠一层暗幕。跨过纸边的素材仍然只解码和绘制一次。
            ctx.addRect(bounds)
            ctx.addRect(cr)
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.095, 0.098, 0.106, 0.55])!)
            ctx.fillPath(using: .evenOdd)
        }

        // 画布细边线
        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [1, 1, 1, 0.14])!)
        ctx.setLineWidth(1.0)
        ctx.stroke(cr.insetBy(dx: 0.5, dy: 0.5))

        guard !hideChromeForSnapshot else { return }

        // 框内构图态时，对画布上目标相框之外的区域加轻柔暗幕，彻底区分当前编辑状态（P1 #6）
        if isEditingContent, let sel = selectedIndex, sel < itemRects.count {
            let activeVR = canvasTopLeftToView(itemRects[sel])
            ctx.saveGState()
            let maskPath = CGMutablePath()
            maskPath.addRect(cr)
            maskPath.addRect(activeVR)
            ctx.addPath(maskPath)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.38).cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }

        // 组合内部编辑态外框（青色虚线 + 顶部提示胶囊）
        if state.mode == .freeform, let egid = editingGroupID {
            let members = state.freeformItems.indices.filter { state.freeformItems[$0].groupID == egid }
            if !members.isEmpty {
                var u = itemRects[members[0]]
                for m in members.dropFirst() where m < itemRects.count { u = u.union(itemRects[m]) }
                let gvr = canvasTopLeftToView(u).insetBy(dx: -4, dy: -4)
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.systemTeal.withAlphaComponent(0.95).cgColor)
                ctx.setLineWidth(1.6)
                ctx.setLineDash(phase: 0, lengths: [6, 4])
                ctx.stroke(gvr)
                ctx.restoreGState()
                drawTopPill(in: ctx, anchorRect: gvr,
                            text: L10n.t("collage.groupEditHint", "组合编辑中 · 单击选图 / 拖入替换 / 双击调构图 · Esc 退出"),
                            color: NSColor.systemTeal)
            }
        }

        if state.mode == .freeform {
            for i in state.freeformItems.indices where state.freeformItems[i].isLocked {
                let vr = canvasTopLeftToView(itemRects[i])
                let badge = CGRect(x: vr.minX+4, y: vr.maxY-22, width: 18, height: 18)
                ctx.setFillColor(NSColor.black.withAlphaComponent(0.65).cgColor)
                ctx.fillEllipse(in: badge)
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.setLineWidth(1.4)
                ctx.strokeEllipse(in: CGRect(x: badge.midX-2.6, y: badge.midY-1.2, width: 5.2, height: 6.8))
                ctx.setFillColor(NSColor.white.cgColor)
                let body = CGRect(x: badge.midX-4.5, y: badge.midY-5, width: 9, height: 6.6)
                ctx.addPath(CGPath(roundedRect: body, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        // 绘制磁吸对齐参考线 + 间距数值标注线
        drawSnapGuides(in: ctx, canvasRect: cr)
        drawSpacingGuides(in: ctx, canvasRect: cr)

        // 绘制选中覆盖层（单选 / 多选整体框 / 组合框 / InDesign 甜甜圈）
        if state.mode == .freeform {
            let selIndices = freeformSelectedIndices
            if selIndices.count == 1, let sel = selIndices.first, sel < itemRects.count {
                let vr = canvasTopLeftToView(itemRects[sel])
                let canCrop = state.freeformItems[sel].textLayer == nil && isOnPaper(state.freeformItems[sel])
                drawSelectionOverlay(in: ctx, viewRect: vr, hasPhoto: canCrop, isGroup: false, badge: nil)
            } else if selIndices.count > 1, let unionCanvas = selectedUnionCanvasRect() {
                // 组内/多选成员淡蓝细轮廓
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.45).cgColor)
                ctx.setLineWidth(1.0)
                for i in selIndices where i < itemRects.count {
                    ctx.stroke(canvasTopLeftToView(itemRects[i]))
                }
                ctx.restoreGState()

                let isSingleGroup = singleSelectedGroupID() != nil
                let badge: String? = isSingleGroup
                    ? L10n.f("collage.badge.groupCount", "组合 · %d 张（双击进入编辑）", selIndices.count)
                    : L10n.f("collage.badge.multi", "已选 %d 张", selIndices.count)
                let uvr = canvasTopLeftToView(unionCanvas)
                drawSelectionOverlay(in: ctx, viewRect: uvr, hasPhoto: false, isGroup: isSingleGroup, badge: badge)
            } else if let hov = hoveredIndex, hov < itemRects.count {
                drawHoverOutline(in: ctx, index: hov, itemRects: itemRects)
            }
        } else if let sel = selectedIndex, sel >= 0, sel < itemRects.count {
            let hasPhoto: Bool = (state.mode == .template)
                ? (sel < state.templateItems.count && state.templateItems[sel] != nil)
                : (sel < state.stripItems.count)
            let vr = canvasTopLeftToView(itemRects[sel])
            drawSelectionOverlay(in: ctx, viewRect: vr, hasPhoto: hasPhoto, isGroup: false, badge: nil)
        } else if let hov = hoveredIndex, hov >= 0, hov < itemRects.count {
            drawHoverOutline(in: ctx, index: hov, itemRects: itemRects)
        }

        // 框选矩形（Marquee）
        if case .marquee(let sPt, let cPt, _) = dragOp {
            let mr = CGRect(x: min(sPt.x, cPt.x), y: min(sPt.y, cPt.y),
                            width: abs(cPt.x - sPt.x), height: abs(cPt.y - sPt.y))
            ctx.saveGState()
            ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor)
            ctx.fill(mr)
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1.2)
            ctx.stroke(mr)
            ctx.restoreGState()
        }

        // 模板互换目标高亮
        if let swapIdx = hoverSwapTarget, swapIdx < itemRects.count {
            let vr = canvasTopLeftToView(itemRects[swapIdx])
            drawDropBadgeOverlay(in: ctx, viewRect: vr,
                                 label: L10n.t("collage.drop.swap", "松开互换位置"),
                                 color: NSColor.systemTeal)
        }

        // 外部/托盘拖放替换高亮
        if let dropIdx = dropHighlightIndex, dropIdx < itemRects.count {
            let vr = canvasTopLeftToView(itemRects[dropIdx])
            drawDropBadgeOverlay(in: ctx, viewRect: vr,
                                 label: L10n.t("collage.drop.replace", "松开替换照片"),
                                 color: NSColor.controlAccentColor)
        } else if let insIdx = dropInsertIndex ?? hoverStripInsert, state.mode == .strip {
            drawStripInsertLine(in: ctx, insertIndex: insIdx, itemRects: itemRects, canvasRect: cr)
        } else if dropHighlightCanvas {
            drawDropBadgeOverlay(in: ctx, viewRect: cr.insetBy(dx: 6, dy: 6),
                                 label: L10n.t("collage.drop.add", "松开添加到画布"),
                                 color: NSColor.controlAccentColor)
        }
        // 系统在空闲时可能淡出滚动条，始终保留一条与原生滑块同位置的浏览进度。
        if state.mode == .strip {
            for bar in [horizontalScroller, verticalScroller] where !bar.isHidden {
                let knob = bar.convert(bar.rect(for: .knob), to: self)
                let vertical = bar === verticalScroller
                let inset = max(0, ((vertical ? knob.width : knob.height) - 5) / 2)
                let indicator = knob.insetBy(dx: vertical ? inset : 0, dy: vertical ? 0 : inset)
                guard indicator.width > 0 && indicator.height > 0 else { continue }
                ctx.setFillColor(NSColor(white: 0.8, alpha: 0.7).cgColor)
                ctx.addPath(CGPath(roundedRect: indicator, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
                ctx.fillPath()
            }
        }
    }

    private func drawHoverOutline(in ctx: CGContext, index hov: Int, itemRects: [CGRect]) {
        guard hov < itemRects.count else { return }
        ctx.saveGState()
        if state.mode == .freeform, let gid = state.freeformItems[hov].groupID, editingGroupID != gid {
            let members = state.freeformItems.indices.filter { state.freeformItems[$0].groupID == gid }
            var u = itemRects[members[0]]
            for m in members.dropFirst() where m < itemRects.count { u = u.union(itemRects[m]) }
            ctx.setStrokeColor(NSColor.systemTeal.withAlphaComponent(0.65).cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(canvasTopLeftToView(u))
        } else {
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(canvasTopLeftToView(itemRects[hov]))
        }
        ctx.restoreGState()
    }

    private func drawEmptyCellPlaceholder(in ctx: CGContext, topLeftRect r: CGRect, canvasHeight: CGFloat, index: Int, cornerRadius: CGFloat) {
        let cgR = CGRect(x: r.minX, y: canvasHeight - r.maxY, width: r.width, height: r.height)
        let cr = max(0, min(min(cgR.width, cgR.height) * 0.45, cornerRadius))
        let path = CGPath(roundedRect: cgR, cornerWidth: cr, cornerHeight: cr, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(NSColor(white: 0.5, alpha: 0.14).cgColor)
        ctx.addPath(path); ctx.fillPath()
        ctx.setStrokeColor(NSColor(white: 0.5, alpha: 0.35).cgColor)
        ctx.setLineDash(phase: 0, lengths: [5, 4])
        ctx.setLineWidth(1.2)
        ctx.addPath(path); ctx.strokePath()
        ctx.restoreGState()

        let title = "+ \(index + 1)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor(white: 0.52, alpha: 0.9),
        ]
        let sz = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: cgR.midX - sz.width * 0.5, y: cgR.midY - sz.height * 0.5), withAttributes: attrs)
    }

    private func drawEmptyCanvasHint(in ctx: CGContext, rect: CGRect, text: String) {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let isDarkBg: Bool = {
            let hex: String
            switch state.background {
            case .solid(let color): hex = color
            case .paper(let style): hex = style.baseHex
            default: return false
            }
            let c = CollageColorHex.color(hex)
            return (c.redComponent * 0.3 + c.greenComponent * 0.59 + c.blueComponent * 0.11) < 0.45
        }()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: isDarkBg ? NSColor(white: 0.78, alpha: 0.85) : NSColor(white: 0.36, alpha: 0.85),
            .paragraphStyle: para,
        ]
        let box = CGRect(x: rect.minX + 24, y: rect.midY - 24, width: rect.width - 48, height: 48)
        (text as NSString).draw(in: box, withAttributes: attrs)
    }

    private func drawSelectionOverlay(in ctx: CGContext, viewRect vr: CGRect, hasPhoto: Bool, isGroup: Bool, badge: String?) {
        ctx.saveGState()
        let borderColor: NSColor = isEditingContent
            ? NSColor.systemOrange
            : (isGroup ? NSColor.systemTeal : NSColor.controlAccentColor)
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(isEditingContent ? 2.2 : 1.75)
        if isEditingContent {
            ctx.setLineDash(phase: 0, lengths: [6, 4])
        }
        ctx.stroke(vr)
        ctx.restoreGState()

        // 自由拼模式下画 8 个精准控制柄（单选 / 组合 / 多选整体缩放统一支持！）
        if state.mode == .freeform && !isEditingContent {
            let topLeftRect = CGRect(x: vr.minX - canvasRectInView.minX,
                                     y: canvasRectInView.maxY - vr.maxY,
                                     width: vr.width, height: vr.height)
            for (_, hp) in handlePoints(forCanvasRect: topLeftRect) {
                let vp = CGPoint(x: canvasRectInView.minX + hp.x, y: canvasRectInView.maxY - hp.y)
                let hr = CGRect(x: vp.x - 4.5, y: vp.y - 4.5, width: 9, height: 9)
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: hr)
                ctx.setStrokeColor(borderColor.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokeEllipse(in: hr)
            }
        }

        // InDesign 中心「甜甜圈」内容抓手
        if hasPhoto && (state.mode == .freeform || state.mode == .template) && vr.width >= 52 && vr.height >= 52 {
            let r: CGFloat = 15
            let ring = CGRect(x: vr.midX - r, y: vr.midY - r, width: r * 2, height: r * 2)
            ctx.saveGState()
            let fillCol = isEditingContent
                ? NSColor.systemOrange.withAlphaComponent(0.36)
                : NSColor.black.withAlphaComponent(0.34)
            ctx.setFillColor(fillCol.cgColor)
            ctx.fillEllipse(in: ring)
            ctx.setStrokeColor((isEditingContent ? NSColor.systemOrange : NSColor.white).withAlphaComponent(0.94).cgColor)
            ctx.setLineWidth(1.8)
            ctx.strokeEllipse(in: ring.insetBy(dx: 1, dy: 1))

            let arm: CGFloat = 5.5
            ctx.setLineWidth(1.4)
            ctx.move(to: CGPoint(x: vr.midX - arm, y: vr.midY))
            ctx.addLine(to: CGPoint(x: vr.midX + arm, y: vr.midY))
            ctx.move(to: CGPoint(x: vr.midX, y: vr.midY - arm))
            ctx.addLine(to: CGPoint(x: vr.midX, y: vr.midY + arm))
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 顶部状态胶囊（组合 / 多选 / 框内构图态 / 贴合提示）
        if isEditingContent {
            let tightWarn = Date() < tightFitWarningUntil
            let text = tightWarn
                ? L10n.t("collage.crop.zoomFirst", "照片已贴合相框，请先滚轮放大照片再调整位置")
                : L10n.t("collage.contentModeHint", "框内构图 · 拖动平移 / 滚轮缩放 · Esc 退出")
            drawTopPill(in: ctx, anchorRect: vr, text: text,
                        color: tightWarn ? NSColor.systemRed : NSColor.systemOrange)
        } else if let b = badge {
            drawTopPill(in: ctx, anchorRect: vr, text: b, color: borderColor)
        }
    }

    private func drawTopPill(in ctx: CGContext, anchorRect vr: CGRect, text: String, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let sz = (text as NSString).size(withAttributes: attrs)
        let pw = sz.width + 18, ph: CGFloat = 22
        let pr = CGRect(x: max(8, min(bounds.width - pw - 8, vr.midX - pw * 0.5)),
                        y: min(bounds.height - ph - 6, vr.maxY + 8),
                        width: pw, height: ph)
        let path = CGPath(roundedRect: pr, cornerWidth: 11, cornerHeight: 11, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(color.withAlphaComponent(0.94).cgColor)
        ctx.addPath(path); ctx.fillPath()
        ctx.restoreGState()
        (text as NSString).draw(at: NSPoint(x: pr.minX + 9, y: pr.minY + (ph - sz.height) * 0.5), withAttributes: attrs)
    }

    private func drawSnapGuides(in ctx: CGContext, canvasRect cr: CGRect) {
        guard !snapLinesX.isEmpty || !snapLinesY.isEmpty else { return }
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.systemTeal.withAlphaComponent(0.92).cgColor)
        ctx.setLineWidth(1.1)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        for nx in snapLinesX {
            let x = cr.minX + nx * cr.width
            ctx.move(to: CGPoint(x: x, y: cr.minY))
            ctx.addLine(to: CGPoint(x: x, y: cr.maxY))
        }
        for ny in snapLinesY {
            let y = cr.maxY - ny * cr.height
            ctx.move(to: CGPoint(x: cr.minX, y: y))
            ctx.addLine(to: CGPoint(x: cr.maxX, y: y))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 绘制 Figma 风格间距标注线与真实像素胶囊（等距吸附时亮粉红双线提示）
    private func drawSpacingGuides(in ctx: CGContext, canvasRect cr: CGRect) {
        guard !spacingGuides.isEmpty else { return }
        let lineColor = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.52, alpha: 0.96)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold),
            .foregroundColor: NSColor.white,
        ]

        for g in spacingGuides {
            ctx.saveGState()
            ctx.setStrokeColor(lineColor.cgColor)
            ctx.setLineWidth(g.isEqualMatch ? 1.5 : 1.1)
            let p1: CGPoint
            let p2: CGPoint
            if g.isHorizontal {
                let y = cr.maxY - g.cross * cr.height
                p1 = CGPoint(x: cr.minX + g.start * cr.width, y: y)
                p2 = CGPoint(x: cr.minX + g.end * cr.width, y: y)
                ctx.move(to: p1); ctx.addLine(to: p2)
                // 两端短标尺
                ctx.move(to: CGPoint(x: p1.x, y: y - 4)); ctx.addLine(to: CGPoint(x: p1.x, y: y + 4))
                ctx.move(to: CGPoint(x: p2.x, y: y - 4)); ctx.addLine(to: CGPoint(x: p2.x, y: y + 4))
            } else {
                let x = cr.minX + g.cross * cr.width
                p1 = CGPoint(x: x, y: cr.maxY - g.start * cr.height)
                p2 = CGPoint(x: x, y: cr.maxY - g.end * cr.height)
                ctx.move(to: p1); ctx.addLine(to: p2)
                ctx.move(to: CGPoint(x: x - 4, y: p1.y)); ctx.addLine(to: CGPoint(x: x + 4, y: p1.y))
                ctx.move(to: CGPoint(x: x - 4, y: p2.y)); ctx.addLine(to: CGPoint(x: x + 4, y: p2.y))
            }
            ctx.strokePath()
            ctx.restoreGState()

            let label = "\(g.exportPixels) px"
            let sz = (label as NSString).size(withAttributes: attrs)
            let pw = sz.width + 10, ph: CGFloat = 16
            let mx = (p1.x + p2.x) * 0.5
            let my = (p1.y + p2.y) * 0.5
            let pr = CGRect(x: mx - pw * 0.5, y: my - ph * 0.5, width: pw, height: ph)
            let path = CGPath(roundedRect: pr, cornerWidth: 8, cornerHeight: 8, transform: nil)
            ctx.saveGState()
            ctx.setFillColor(lineColor.cgColor)
            ctx.addPath(path); ctx.fillPath()
            ctx.restoreGState()
            (label as NSString).draw(at: NSPoint(x: pr.minX + 5, y: pr.minY + (ph - sz.height) * 0.5), withAttributes: attrs)
        }
    }

    private func drawDropBadgeOverlay(in ctx: CGContext, viewRect vr: CGRect, label: String, color: NSColor) {
        ctx.saveGState()
        ctx.setFillColor(color.withAlphaComponent(0.18).cgColor)
        ctx.fill(vr)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(2.5)
        ctx.stroke(vr)
        ctx.restoreGState()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let sz = (label as NSString).size(withAttributes: attrs)
        let pw = sz.width + 20, ph: CGFloat = 26
        let pr = CGRect(x: vr.midX - pw * 0.5, y: vr.midY - ph * 0.5, width: pw, height: ph)
        let path = CGPath(roundedRect: pr, cornerWidth: 13, cornerHeight: 13, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(color.withAlphaComponent(0.94).cgColor)
        ctx.addPath(path); ctx.fillPath()
        ctx.restoreGState()
        (label as NSString).draw(at: NSPoint(x: pr.minX + 10, y: pr.minY + (ph - sz.height) * 0.5), withAttributes: attrs)
    }

    private func drawStripInsertLine(in ctx: CGContext, insertIndex: Int, itemRects: [CGRect], canvasRect cr: CGRect) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(3.0)
        if state.stripDirection == .vertical {
            let yTop: CGFloat
            if itemRects.isEmpty { yTop = cr.height * 0.5 }
            else if insertIndex <= 0 { yTop = max(4, itemRects[0].minY - 2) }
            else if insertIndex >= itemRects.count { yTop = min(cr.height - 4, itemRects.last!.maxY + 2) }
            else { yTop = (itemRects[insertIndex - 1].maxY + itemRects[insertIndex].minY) * 0.5 }
            let vy = cr.maxY - yTop
            ctx.move(to: CGPoint(x: cr.minX + 8, y: vy))
            ctx.addLine(to: CGPoint(x: cr.maxX - 8, y: vy))
        } else {
            let xLeft: CGFloat
            if itemRects.isEmpty { xLeft = cr.width * 0.5 }
            else if insertIndex <= 0 { xLeft = max(4, itemRects[0].minX - 2) }
            else if insertIndex >= itemRects.count { xLeft = min(cr.width - 4, itemRects.last!.maxX + 2) }
            else { xLeft = (itemRects[insertIndex - 1].maxX + itemRects[insertIndex].minX) * 0.5 }
            let vx = cr.minX + xLeft
            ctx.move(to: CGPoint(x: vx, y: cr.minY + 8))
            ctx.addLine(to: CGPoint(x: vx, y: cr.maxY - 8))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - 鼠标交互（框选 / 多选 / 组合 / InDesign 框图分离 / 空格拖画布）

    override func mouseMoved(with event: NSEvent) {
        if isSpaceHeld {
            NSCursor.openHand.set()
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        let cpt = viewToCanvasTopLeft(pt)
        let newHover = hitTestItemIndex(atCanvasPt: cpt)
        if newHover != hoveredIndex {
            hoveredIndex = newHover
            needsDisplay = true
        }
        updateCursor(atCanvasPt: cpt)
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil { hoveredIndex = nil; needsDisplay = true }
        if !isSpaceHeld { NSCursor.arrow.set() }
    }

    private func updateCursor(atCanvasPt cpt: CGPoint) {
        if isSpaceHeld { NSCursor.openHand.set(); return }
        if state.mode == .freeform && !isEditingContent, let unionR = selectedUnionCanvasRect(),
           let h = hitTestHandle(atCanvasPt: cpt, frameRect: unionR) {
            switch h {
            case .left, .right: NSCursor.resizeLeftRight.set()
            case .top, .bottom: NSCursor.resizeUpDown.set()
            default: NSCursor.crosshair.set()
            }
            return
        }
        let rects = currentItemRectsInCanvas()
        if let sel = selectedIndex, sel < rects.count {
            let r = rects[sel]
            let canCrop = state.mode == .template || (state.mode == .strip && isEditingContent) || (state.mode == .freeform && state.freeformItems[sel].textLayer == nil &&
                (isEditingContent || isOnPaper(state.freeformItems[sel])))
            if canCrop, isEditingContent || isInsideContentGrabber(canvasPt: cpt, frameRect: r) {
                NSCursor.openHand.set()
                return
            }
        }
        NSCursor.arrow.set()
    }

    // 切回窗口的第一次 Ctrl 点选也要立即生效。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        if let event, event.type == .leftMouseDown, event.modifierFlags.contains(.control) { return true }
        return super.acceptsFirstMouse(for: event)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let pt = convert(event.locationInWindow, from: nil)
        let cpt = viewToCanvasTopLeft(pt)

        snapLinesX = []
        snapLinesY = []
        spacingGuides = []
        hoverSwapTarget = nil
        hoverStripInsert = nil

        // 0. 按住空格拖动 = 平移整个画布（P1 #5）
        if isSpaceHeld {
            dragOp = .panCanvas(startViewPt: pt, startPan: canvasPan)
            NSCursor.closedHand.set()
            return
        }

        let rects = currentItemRectsInCanvas()
        let toggleSelection = !event.modifierFlags.intersection([.shift, .command, .control]).isEmpty
        let optDown = event.modifierFlags.contains(.option)

        // 1. 自由拼模式下先命中选中框（单选 / 组合 / 多选整体框）的 8 方向缩放手柄（全部以 UUID 定位，绝不因 z 序变化写错相框！）
        if state.mode == .freeform, !isEditingContent, let unionR = selectedUnionCanvasRect(),
           let handle = hitTestHandle(atCanvasPt: cpt, frameRect: unionR) {
            stateBeforeDrag = state
            let selItems = state.freeformItems.filter { selectedIDs.contains($0.id) }
            if selItems.count == 1, let item = selItems.first {
                let locked = item.aspectLock.ratio(imageAspect: item.imageAspect)
                dragOp = .resizeSingle(itemID: item.id, handle: handle, startCanvasPt: cpt, startFrame: item.frame, lockedRatio: locked)
            } else if selItems.count > 1, let startUnion = selectedUnionNormRect() {
                let ids = Set(selItems.map(\.id))
                var startFrames: [UUID: CGRect] = [:]
                for it in selItems { startFrames[it.id] = it.frame }
                let wholeGids = fullySelectedGroupIDs(for: ids)
                var startGBounds: [UUID: CGRect] = [:]
                for g in state.freeformGroups where wholeGids.contains(g.id) {
                    if let b = g.layoutMeta?.bounds { startGBounds[g.id] = b }
                }
                dragOp = .resizeMulti(itemIDs: ids, wholeGroupIDs: wholeGids, handle: handle,
                                      startCanvasPt: cpt, startUnion: startUnion,
                                      startFrames: startFrames, startGroupBounds: startGBounds)
            }
            return
        }

        let hit = hitTestItemIndex(atCanvasPt: cpt)

        // 2. 点在空白区域：自由拼模式下默认启动「框选（Marquee）」；其他模式取消选中
        guard let hit else {
            if state.mode == .freeform {
                isEditingContent = false
                if editingGroupID != nil { editingGroupID = nil }
                let baseSel = toggleSelection ? selectedIDs : Set<UUID>()
                if !toggleSelection {
                    selectedIDs = []
                    notifySelection()
                }
                dragOp = .marquee(startViewPt: pt, currentViewPt: pt, baseSelection: baseSel)
            } else {
                selectedIndex = nil
                isEditingContent = false
                notifySelection()
                dragOp = .none
            }
            return
        }

        // 3. 自由拼下若在组合编辑态内但点击了组合外部的另一张图，自动退出组合编辑态
        if state.mode == .freeform, let egid = editingGroupID, state.freeformItems[hit].groupID != egid {
            editingGroupID = nil
        }

        // 4. 双击逻辑（Figma / InDesign 逐层穿透）：
        //    - 组合外双击组合 → 进入组合内部编辑（选中点击的那张成员照片）
        //    - 单图或组合内部双击成员 → 进入/退出「框内构图态」
        //    - 空模板格双击 → 弹出选图面板
        if event.clickCount == 2 && !(state.mode == .freeform && toggleSelection) {
            if state.mode == .template {
                selectedIndex = hit
                notifySelection()
                if hit >= state.templateItems.count || state.templateItems[hit] == nil {
                    delegate?.canvasDidRequestAddPhoto(forCell: hit)
                } else {
                    isEditingContent.toggle()
                }
            } else if state.mode == .strip {
                selectedIndex = hit
                isEditingContent.toggle()
                notifySelection()
            } else if state.mode == .freeform {
                let item = state.freeformItems[hit]
                if let gid = item.groupID, editingGroupID != gid {
                    editingGroupID = gid
                    selectedIDs = [item.id]
                    isEditingContent = false
                    notifySelection()
                } else {
                    selectedIDs = [item.id]
                    notifySelection()
                    if item.textLayer != nil {
                        isEditingContent = false
                        delegate?.canvasEditText(item.id)
                    } else {
                        isEditingContent.toggle()
                    }
                }
            }
            dragOp = .none
            return
        }

        // 5. 单击选中逻辑（含 ⇧/⌘/⌃ 追加/取消多选）
        stateBeforeDrag = state
        switch state.mode {
        case .template:
            if selectedIndex != hit {
                selectedIndex = hit
                isEditingContent = false
                notifySelection()
            }
            guard hit < state.templateItems.count, let item = state.templateItems[hit] else {
                dragOp = .none; return
            }
            if event.modifierFlags.contains(.command) {
                dragOp = .swapTemplateCell(fromIndex: hit, currentCanvasPt: cpt)
            } else {
                let r = rects[hit]
                let imgSize = CGSize(width: max(1, item.imageAspect * 1000), height: 1000)
                checkTightFitHintIfNeeded(imageSize: imgSize, in: r, item: item)
                dragOp = .panContent(index: hit, startCanvasPt: cpt, startOffset: item.contentOffset, frameRect: r, imageSize: imgSize)
                NSCursor.closedHand.set()
            }

        case .freeform:
            let item = state.freeformItems[hit]
            let groupOrItemIDs = expandedSelectionIDs(forIndex: hit)

            if toggleSelection {
                // ⇧ / ⌘ / ⌃ 追加或取消选择
                isEditingContent = false
                if groupOrItemIDs.isSubset(of: selectedIDs) {
                    selectedIDs.subtract(groupOrItemIDs)
                } else {
                    selectedIDs.formUnion(groupOrItemIDs)
                }
                notifySelection()
                dragOp = .none
                return
            }

            // 如果点击的不是已选集合中的一项，则替换为选中该项/整组
            if !selectedIDs.contains(item.id) {
                selectedIDs = groupOrItemIDs
                isEditingContent = false
                notifySelection()
            }

            let selIndices = freeformSelectedIndices
            let r = rects[hit]

            // 单选且处于框内构图态 / ⌥ 按下 / 点击中心甜甜圈 → 平移框内照片！
            // 拖纸外照片时中心也能抓住，⌥ 或双击仍可调整框内构图。
            if item.textLayer == nil, selIndices.count == 1, let only = selIndices.first,
               (isEditingContent || optDown || (isOnPaper(item) && isInsideContentGrabber(canvasPt: cpt, frameRect: r))) {
                let targetItem = state.freeformItems[only]
                let imgSize = CGSize(width: max(1, targetItem.imageAspect * 1000), height: 1000)
                checkTightFitHintIfNeeded(imageSize: imgSize, in: r, item: targetItem)
                dragOp = .panContent(index: only, startCanvasPt: cpt, startOffset: targetItem.contentOffset,
                                     frameRect: r, imageSize: imgSize)
                NSCursor.closedHand.set()
            } else if let startUnion = selectedUnionNormRect() {
                // 整体移动单个相框 / 整个组合 / 多个选中相框（全部按 UUID 索引，免疫 z 序变化）
                let selItems = state.freeformItems.filter { selectedIDs.contains($0.id) }
                let ids = Set(selItems.map(\.id))
                var startFrames: [UUID: CGRect] = [:]
                for it in selItems { startFrames[it.id] = it.frame }
                let wholeGids = fullySelectedGroupIDs(for: ids)
                var startGBounds: [UUID: CGRect] = [:]
                for g in state.freeformGroups where wholeGids.contains(g.id) {
                    if let b = g.layoutMeta?.bounds { startGBounds[g.id] = b }
                }
                dragOp = .moveSelection(itemIDs: ids, wholeGroupIDs: wholeGids, startCanvasPt: cpt,
                                        startFrames: startFrames, startGroupBounds: startGBounds, startUnion: startUnion)
                NSCursor.closedHand.set()
            }

        case .strip:
            selectedIndex = hit
            notifySelection()
            if isEditingContent || optDown {
                let item = state.stripItems[hit]
                let size = CGSize(width: max(1, item.imageAspect * 1000), height: 1000)
                checkTightFitHintIfNeeded(imageSize: size, in: rects[hit], item: item)
                dragOp = .panContent(index: hit, startCanvasPt: cpt, startOffset: item.contentOffset, frameRect: rects[hit], imageSize: size)
            } else {
                dragOp = .reorderStrip(fromIndex: hit, currentCanvasPt: cpt)
            }
            NSCursor.closedHand.set()
        }
    }

    private func checkTightFitHintIfNeeded(imageSize: CGSize, in frameRect: CGRect, item: CollageItem) {
        let pl = CollageCropMath.placement(imageSize: imageSize, in: frameRect, fitMode: item.fitMode,
                                           contentScale: item.contentScale, contentOffset: item.contentOffset)
        if !pl.canPan {
            tightFitWarningUntil = Date().addingTimeInterval(2.4)
            delegate?.canvasDidRequestToast(L10n.t("collage.crop.zoomFirst", "照片已贴合相框，请先放大照片再调整位置"))
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let cpt = viewToCanvasTopLeft(pt)
        let cr = canvasRectInView

        switch dragOp {
        case .none:
            return

        case .panCanvas(let startPt, let startPan):
            canvasPan = CGPoint(x: startPan.x + (pt.x - startPt.x),
                                y: startPan.y + (pt.y - startPt.y))
            constrainStripPan()
            needsLayout = true
            needsDisplay = true

        case .marquee(let startPt, _, let baseSel):
            dragOp = .marquee(startViewPt: startPt, currentViewPt: pt, baseSelection: baseSel)
            let mr = CGRect(x: min(startPt.x, pt.x), y: min(startPt.y, pt.y),
                            width: abs(pt.x - startPt.x), height: abs(pt.y - startPt.y))
            let rects = currentItemRectsInCanvas()
            var hitIDs = baseSel
            for (i, r) in rects.enumerated() where i < state.freeformItems.count {
                if canvasTopLeftToView(r).intersects(mr) {
                    hitIDs.formUnion(expandedSelectionIDs(forIndex: i))
                }
            }
            if hitIDs != selectedIDs {
                selectedIDs = hitIDs
                notifySelection()
            }
            needsDisplay = true

        case .moveSelection(let itemIDs, let wholeGids, let startPt, let startFrames, let startGBounds, let startUnion):
            var dxNorm = (cpt.x - startPt.x) / max(1, cr.width)
            var dyNorm = (cpt.y - startPt.y) / max(1, cr.height)

            var movedUnion = CGRect(x: startUnion.minX + dxNorm, y: startUnion.minY + dyNorm,
                                    width: startUnion.width, height: startUnion.height)
            // 允许暂放在纸外，只要视口中还能抓住一角。
            let gripX = min(24 / cr.width, movedUnion.width / 2)
            let gripY = min(24 / cr.height, movedUnion.height / 2)
            let clampedX = max(-cr.minX / cr.width - movedUnion.width + gripX,
                               min((bounds.width - cr.minX) / cr.width - gripX, movedUnion.origin.x))
            let clampedY = max((cr.maxY - bounds.height) / cr.height - movedUnion.height + gripY,
                               min(cr.maxY / cr.height - gripY, movedUnion.origin.y))
            dxNorm += (clampedX - movedUnion.origin.x)
            dyNorm += (clampedY - movedUnion.origin.y)
            movedUnion.origin = CGPoint(x: clampedX, y: clampedY)

            if !event.modifierFlags.contains(.command) {
                let snapped = applyMagneticAndEqualSpacingSnap(
                    unionRect: movedUnion,
                    excludingIDs: itemIDs,
                    canvasSize: cr.size
                )
                dxNorm += (snapped.origin.x - movedUnion.origin.x)
                dyNorm += (snapped.origin.y - movedUnion.origin.y)
            } else {
                snapLinesX = []
                snapLinesY = []
                spacingGuides = []
            }

            var next = state
            for i in next.freeformItems.indices {
                let id = next.freeformItems[i].id
                guard itemIDs.contains(id), let sf = startFrames[id] else { continue }
                next.freeformItems[i].frame = CGRect(x: sf.minX + dxNorm, y: sf.minY + dyNorm,
                                                     width: sf.width, height: sf.height)
            }
            for gid in wholeGids {
                if let gIdx = next.freeformGroups.firstIndex(where: { $0.id == gid }), let sb = startGBounds[gid] {
                    next.freeformGroups[gIdx].layoutMeta?.bounds = CGRect(x: sb.minX + dxNorm, y: sb.minY + dyNorm,
                                                                          width: sb.width, height: sb.height)
                }
            }
            // 仅当在组合内部移动「部分」成员时才解除固定网格锁定；若已全选组内全部成员（wholeGids 包含 egid），视为整体移动并保留固定间距！
            if let egid = editingGroupID, !wholeGids.contains(egid),
               let gIdx = next.freeformGroups.firstIndex(where: { $0.id == egid }) {
                next.freeformGroups[gIdx].layoutMeta = nil
            }
            state = next
            delegate?.canvasDidPreviewState(next)

        case .resizeSingle(let itemID, let handle, let startPt, let startFrame, let lockedRatio):
            guard let idx = state.freeformItems.firstIndex(where: { $0.id == itemID }) else { return }
            let dxNorm = (cpt.x - startPt.x) / max(1, cr.width)
            let dyNorm = (cpt.y - startPt.y) / max(1, cr.height)
            let canvasAR = cr.width / max(1, cr.height)
            var next = stateBeforeDrag ?? state
            let stretch = next.freeformItems[idx].textLayer == nil && !event.modifierFlags.intersection([.shift, .control]).isEmpty
            let centered = event.modifierFlags.contains(.option)
            let lock = centered ? startFrame.width * canvasAR / max(0.001, startFrame.height) : lockedRatio
            let nf = resizeToPaper(start: startFrame, handle: handle, event: event, rect: computeResizedFrame(start: startFrame, handle: handle, dx: dxNorm, dy: dyNorm,
                                         lockedRatio: stretch ? nil : lock, canvasAspect: canvasAR, centered: centered), proportional: !stretch && lock != nil)
            next.freeformItems[idx].frame = nf
            if stretch && nf != startFrame { next.freeformItems[idx].aspectLock = .free }
            if let egid = editingGroupID, let gIdx = next.freeformGroups.firstIndex(where: { $0.id == egid }) {
                next.freeformGroups[gIdx].layoutMeta = nil
            }
            state = next
            delegate?.canvasDidPreviewState(next)

        case .resizeMulti(let itemIDs, let wholeGids, let handle, let startPt, let startUnion, let startFrames, let startGBounds):
            let dxNorm = (cpt.x - startPt.x) / max(1, cr.width)
            let dyNorm = (cpt.y - startPt.y) / max(1, cr.height)
            let canvasAR = cr.width / max(1, cr.height)
            // 多选/组合默认等比，按住 ⇧ 或 Ctrl 自由拉伸，⌥ 以选区中心为锚点。
            let unionAR = (startUnion.width * canvasAR) / max(0.001, startUnion.height)
            let stretch = !event.modifierFlags.intersection([.shift, .control]).isEmpty
            let lock: CGFloat? = stretch ? nil : unionAR
            let newUnion = resizeToPaper(start: startUnion, handle: handle, event: event, rect: computeResizedFrame(start: startUnion, handle: handle, dx: dxNorm, dy: dyNorm,
                                               lockedRatio: lock, canvasAspect: canvasAR,
                                               centered: event.modifierFlags.contains(.option)), proportional: !stretch)
            let sx = newUnion.width / max(0.001, startUnion.width)
            let sy = newUnion.height / max(0.001, startUnion.height)

            // Shift can be pressed and released during one gesture. Always
            // start from the original lock and the geometry at mouse-down.
            var next = stateBeforeDrag ?? state
            let exportPx = CollageRenderer.canvasPixelSize(for: next)
            var reflowedGroups = Set<UUID>()
            // 仅对「完整选中且未处于内部编辑态」的参数化组合按原真实像素间距重排（bringToFront=false 绝不改 z 序！）
            for gid in wholeGids {
                if let gIdx = next.freeformGroups.firstIndex(where: { $0.id == gid }),
                   var sb = startGBounds[gid],
                   let meta = next.freeformGroups[gIdx].layoutMeta {
                    let memberIDs = next.freeformItems.filter { $0.groupID == gid }.map(\.id)
                    if stretch, meta.cellAspect != nil, meta.kind.spec.count == memberIDs.count {
                        // Release from the visible grid, not its letterboxed
                        // layout area. Otherwise the untouched axis jumps.
                        sb = memberIDs.compactMap { startFrames[$0] }.reduce(CGRect.null) { $0.union($1) }
                    }
                    let rx = (sb.minX - startUnion.minX) * sx + newUnion.minX
                    let ry = (sb.minY - startUnion.minY) * sy + newUnion.minY
                    let newBounds = CGRect(x: rx, y: ry, width: sb.width * sx, height: sb.height * sy)
                    let res = CollageTemplates.applyLocalTemplate(
                        kind: meta.kind,
                        to: memberIDs,
                        in: next,
                        canvasSize: exportPx,
                        spacingH: meta.spacingH,
                        spacingV: meta.spacingV,
                        explicitBounds: newBounds,
                        existingGroupID: gid,
                        bringToFront: false,
                        cellAspect: stretch ? .free : nil
                    )
                    next = res.newState
                    reflowedGroups.insert(gid)
                }
            }
            // 其余选中项严格按 UUID 查找写回（组内部分选中时只缩放被选中的成员，未选成员与未选组合 100% 纹丝不动！）
            for i in next.freeformItems.indices {
                let id = next.freeformItems[i].id
                guard itemIDs.contains(id), let sf = startFrames[id] else { continue }
                if let g = next.freeformItems[i].groupID, reflowedGroups.contains(g) { continue }
                let rx = (sf.minX - startUnion.minX) * sx + newUnion.minX
                let ry = (sf.minY - startUnion.minY) * sy + newUnion.minY
                next.freeformItems[i].frame = CGRect(x: rx, y: ry, width: sf.width * sx, height: sf.height * sy)
                if stretch && abs(sx - sy) > 0.000001 && next.freeformItems[i].textLayer == nil {
                    next.freeformItems[i].aspectLock = .free
                }
            }
            // 仅当在组合内部只选中「部分」成员并缩放时才清除固定网格锁定；组内全选整组缩放已按原真实像素间距重排并完整保留 layoutMeta！
            if let egid = editingGroupID, !wholeGids.contains(egid),
               let gIdx = next.freeformGroups.firstIndex(where: { $0.id == egid }) {
                next.freeformGroups[gIdx].layoutMeta = nil
            }
            state = next
            delegate?.canvasDidPreviewState(next)

        case .panContent(let idx, let startPt, let startOffset, let frameRect, let imgSize):
            if state.mode == .template && !isEditingContent && !frameRect.insetBy(dx: -18, dy: -18).contains(cpt),
               let other = hitTestItemIndex(atCanvasPt: cpt), other != idx {
                if let orig = stateBeforeDrag { state = orig }
                dragOp = .swapTemplateCell(fromIndex: idx, currentCanvasPt: cpt)
                hoverSwapTarget = other
                needsDisplay = true
                return
            }

            let delta = CGPoint(x: cpt.x - startPt.x, y: cpt.y - startPt.y)
            var next = state
            if state.mode == .template, idx < next.templateItems.count, var item = next.templateItems[idx] {
                item.contentOffset = CollageCropMath.pannedOffset(
                    current: startOffset, delta: delta, imageSize: imgSize,
                    in: frameRect, fitMode: item.fitMode, contentScale: item.contentScale
                )
                next.templateItems[idx] = item
            } else if state.mode == .strip, next.stripItems.indices.contains(idx) {
                let item = next.stripItems[idx]
                next.stripItems[idx].contentOffset = CollageCropMath.pannedOffset(
                    current: startOffset, delta: delta, imageSize: imgSize, in: frameRect, fitMode: item.fitMode, contentScale: item.contentScale)
            } else if state.mode == .freeform, idx < next.freeformItems.count {
                let item = next.freeformItems[idx]
                next.freeformItems[idx].contentOffset = CollageCropMath.pannedOffset(
                    current: startOffset, delta: delta, imageSize: imgSize,
                    in: frameRect, fitMode: item.fitMode, contentScale: item.contentScale
                )
            }
            state = next
            delegate?.canvasDidPreviewState(next)

        case .swapTemplateCell(let fromIdx, _):
            dragOp = .swapTemplateCell(fromIndex: fromIdx, currentCanvasPt: cpt)
            if let hit = hitTestItemIndex(atCanvasPt: cpt), hit != fromIdx {
                hoverSwapTarget = hit
            } else {
                hoverSwapTarget = nil
            }
            needsDisplay = true

        case .reorderStrip(let fromIdx, _):
            dragOp = .reorderStrip(fromIndex: fromIdx, currentCanvasPt: cpt)
            hoverStripInsert = stripInsertIndex(forCanvasPt: cpt)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.arrow.set()
        let before = stateBeforeDrag
        defer {
            dragOp = .none
            stateBeforeDrag = nil
            snapLinesX = []
            snapLinesY = []
            spacingGuides = []
            hoverSwapTarget = nil
            hoverStripInsert = nil
            needsDisplay = true
        }

        switch dragOp {
        case .none, .panCanvas, .marquee:
            return
        case .moveSelection:
            if let b = before, b != state {
                delegate?.canvasDidCommitState(from: b, to: state, actionName: L10n.t("collage.undo.move", "移动相框"))
            }
        case .resizeSingle, .resizeMulti:
            if let b = before, b != state {
                delegate?.canvasDidCommitState(from: b, to: state, actionName: L10n.t("collage.undo.resize", "调整相框大小"))
            }
        case .panContent:
            if let b = before, b != state {
                delegate?.canvasDidCommitState(from: b, to: state, actionName: L10n.t("collage.undo.pan", "调整框内构图"))
            }
        case .swapTemplateCell(let fromIdx, _):
            if let toIdx = hoverSwapTarget, toIdx != fromIdx, let b = before {
                var next = b
                let need = max(fromIdx, toIdx) + 1
                while next.templateItems.count < need { next.templateItems.append(nil) }
                next.templateItems.swapAt(fromIdx, toIdx)
                selectedIndex = toIdx
                state = next
                notifySelection()
                delegate?.canvasDidCommitState(from: b, to: next, actionName: L10n.t("collage.undo.swap", "互换照片位置"))
            }
        case .reorderStrip(let fromIdx, _):
            if let ins = hoverStripInsert, let b = before, fromIdx < b.stripItems.count {
                var dest = ins
                if dest > fromIdx { dest -= 1 }
                dest = max(0, min(b.stripItems.count - 1, dest))
                if dest != fromIdx {
                    var next = b
                    let moved = next.stripItems.remove(at: fromIdx)
                    next.stripItems.insert(moved, at: dest)
                    selectedIndex = dest
                    state = next
                    notifySelection()
                    delegate?.canvasDidCommitState(from: b, to: next, actionName: L10n.t("collage.undo.reorder", "调整拼接顺序"))
                }
            }
        }
    }

    // MARK: - ⌘+滚轮缩放画布。普通滚轮浏览长图，其他模式调整框内缩放。

    override func scrollWheel(with event: NSEvent) {
        let dy = event.scrollingDeltaY
        let dx = event.scrollingDeltaX
        let pt = convert(event.locationInWindow, from: nil)

        if event.modifierFlags.contains(.command) {
            guard abs(dy) > 0.05 else { return }
            let factor = 1.0 + (event.hasPreciseScrollingDeltas ? dy * 0.008 : dy * 0.05)
            setCanvasZoom(canvasZoom * factor, anchorInView: pt)
            return
        }

        if state.mode == .strip && !(isEditingContent && selectedIndex != nil) {
            let step: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 32
            let useHorizontal = event.modifierFlags.contains(.shift)
                || (state.stripDirection == .horizontal && (!event.hasPreciseScrollingDeltas || stripPanLimit.y < 1))
            // 部分鼠标在 ⇧+滚轮时系统已将 dy 映射到 dx。
            if useHorizontal && abs(dx) < 0.05 {
                canvasPan.x += dy * step
            } else {
                canvasPan.x += dx * step
                canvasPan.y -= dy * step
            }
            constrainStripPan()
            needsLayout = true
            needsDisplay = true
            return
        }
        guard abs(dy) > 0.05 else { return }
        let cpt = viewToCanvasTopLeft(pt)
        let targetIdx: Int?
        if state.mode == .freeform {
            let sels = freeformSelectedIndices
            targetIdx = sels.count == 1 ? sels[0] : hitTestItemIndex(atCanvasPt: cpt)
        } else {
            targetIdx = selectedIndex ?? hitTestItemIndex(atCanvasPt: cpt)
        }
        guard let idx = targetIdx else {
            super.scrollWheel(with: event)
            return
        }
        let factor = 1.0 + (event.hasPreciseScrollingDeltas ? dy * 0.008 : dy * 0.04)

        let before = state
        var next = state
        if state.mode == .template, idx < next.templateItems.count, var item = next.templateItems[idx] {
            item.contentScale = CollageCropMath.clampScale(item.contentScale * factor)
            next.templateItems[idx] = item
        } else if state.mode == .strip, next.stripItems.indices.contains(idx) {
            next.stripItems[idx].contentScale = CollageCropMath.clampScale(next.stripItems[idx].contentScale * factor)
        } else if state.mode == .freeform, idx < next.freeformItems.count, next.freeformItems[idx].textLayer == nil {
            next.freeformItems[idx].contentScale = CollageCropMath.clampScale(next.freeformItems[idx].contentScale * factor)
        } else {
            super.scrollWheel(with: event)
            return
        }
        guard next != before else { return }
        state = next
        delegate?.canvasDidCommitState(from: before, to: next, actionName: L10n.t("collage.undo.zoom", "缩放框内照片"))
    }

    // MARK: - 键盘快捷键（空格平移、⌘A 全选、⌘G/⇧⌘G 编组、⌘0 适合窗口、Delete 删除、Esc 逐层退出）

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Spacebar：开启画布平移手型
        if event.keyCode == 49 && mods.isEmpty {
            if !isSpaceHeld {
                isSpaceHeld = true
                NSCursor.openHand.set()
            }
            return
        }

        // ⌘A：全选画布照片（或组合内全部照片）
        if mods == .command && chars == "a" && state.mode == .freeform {
            selectAllFreeformItems()
            return
        }

        // ⌘G：编组
        if mods == .command && chars == "g" && state.mode == .freeform {
            delegate?.canvasDidRequestGroup()
            return
        }

        // ⇧⌘G：取消编组
        if mods == [.command, .shift] && chars == "g" && state.mode == .freeform {
            delegate?.canvasDidRequestUngroup()
            return
        }

        // ⌘0：快速恢复适合窗口大小
        if mods == .command && chars == "0" {
            fitCanvasToWindow()
            return
        }

        // ⌘+ / ⌘-：缩放画布
        if mods == .command && (chars == "=" || chars == "+") {
            setCanvasZoom(canvasZoom * 1.2)
            return
        }
        if mods == .command && chars == "-" {
            setCanvasZoom(canvasZoom / 1.2)
            return
        }

        // Esc：逐层退出（框内构图态 → 组合编辑态 → 取消选中）
        if event.keyCode == 53 {
            if isEditingContent {
                isEditingContent = false
            } else if let egid = editingGroupID {
                editingGroupID = nil
                selectedIDs = Set(state.freeformItems.filter { $0.groupID == egid && !$0.isLocked }.map(\.id))
                notifySelection()
            } else if !selectedIDs.isEmpty || selectedIndex != nil {
                selectedIDs = []
                selectedIndex = nil
                notifySelection()
            }
            return
        }

        // Return / Enter：退出框内构图态
        if event.keyCode == 36 || event.keyCode == 76 {
            if isEditingContent { isEditingContent = false; return }
        }

        // Delete / Forward Delete：批量删除
        if event.keyCode == 51 || event.keyCode == 117 {
            deleteSelectedItems()
            return
        }

        // 方向键微调
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10.0 : 1.5
        var delta: CGPoint? = nil
        switch event.keyCode {
        case 123: delta = CGPoint(x: -step, y: 0)
        case 124: delta = CGPoint(x: step, y: 0)
        case 125: delta = CGPoint(x: 0, y: step)
        case 126: delta = CGPoint(x: 0, y: -step)
        default: break
        }
        if let d = delta {
            nudgeSelected(deltaPt: d)
            return
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            isSpaceHeld = false
            NSCursor.arrow.set()
            return
        }
        super.keyUp(with: event)
    }

    override func selectAll(_ sender: Any?) {
        if state.mode == .freeform {
            selectAllFreeformItems()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods == .command && chars == "a" && state.mode == .freeform {
            selectAllFreeformItems()
            return true
        }
        if mods == .command && chars == "0" {
            fitCanvasToWindow()
            return true
        }
        if mods == .command && (chars == "=" || chars == "+") {
            setCanvasZoom(canvasZoom * 1.2)
            return true
        }
        if mods == .command && chars == "-" {
            setCanvasZoom(canvasZoom / 1.2)
            return true
        }
        if mods == .command && chars == "g" && state.mode == .freeform {
            delegate?.canvasDidRequestGroup()
            return true
        }
        if mods == [.command, .shift] && chars == "g" && state.mode == .freeform {
            delegate?.canvasDidRequestUngroup()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    func selectAllFreeformItems() {
        guard state.mode == .freeform else { return }
        if let egid = editingGroupID {
            selectedIDs = Set(state.freeformItems.filter { $0.groupID == egid && !$0.isLocked }.map(\.id))
        } else {
            selectedIDs = Set(state.freeformItems.filter { !$0.isLocked }.map(\.id))
        }
        isEditingContent = false
        notifySelection()
    }

    func deleteSelectedItems() {
        let before = state
        var next = state
        switch state.mode {
        case .template:
            guard let sel = selectedIndex, sel < next.templateItems.count, let removed = next.templateItems[sel] else { return }
            next.templateItems[sel] = nil
            next.removePhotoSlots([removed.sourceSlotID])
        case .freeform:
            guard !selectedIDs.isEmpty else { return }
            let removedItems = next.freeformItems.filter { selectedIDs.contains($0.id) }
            let removedSlots = Set(removedItems.map(\.sourceSlotID))
            let affectedGroupIDs = Set(removedItems.compactMap(\.groupID))
            next.freeformItems.removeAll { selectedIDs.contains($0.id) }
            next.removePhotoSlots(removedSlots)
            for gid in affectedGroupIDs {
                if let gi = next.freeformGroups.firstIndex(where: { $0.id == gid }) {
                    next.freeformGroups[gi].layoutMeta = nil
                }
            }
            next.pruneEmptyGroups()
            if let egid = editingGroupID, !next.freeformGroups.contains(where: { $0.id == egid }) {
                editingGroupID = nil
            }
            selectedIDs = []
            selectedIndex = nil
        case .strip:
            guard let sel = selectedIndex, sel < next.stripItems.count else { return }
            let removed = next.stripItems.remove(at: sel)
            next.removePhotoSlots([removed.sourceSlotID])
            selectedIndex = next.stripItems.isEmpty ? nil : min(sel, next.stripItems.count - 1)
        }
        isEditingContent = false
        state = next
        notifySelection()
        delegate?.canvasDidCommitState(from: before, to: next, actionName: L10n.t("collage.undo.delete", "删除照片"))
    }

    private func nudgeSelected(deltaPt: CGPoint) {
        let before = state
        let cr = canvasRectInView
        let rects = currentItemRectsInCanvas()
        var next = state

        if state.mode == .template, let sel = selectedIndex, sel < next.templateItems.count, var item = next.templateItems[sel], sel < rects.count {
            let imgSize = CGSize(width: max(1, item.imageAspect * 1000), height: 1000)
            item.contentOffset = CollageCropMath.pannedOffset(
                current: item.contentOffset, delta: deltaPt, imageSize: imgSize,
                in: rects[sel], fitMode: item.fitMode, contentScale: item.contentScale
            )
            next.templateItems[sel] = item
        } else if state.mode == .freeform {
            let selIndices = freeformSelectedIndices
            guard !selIndices.isEmpty else { return }
            if isEditingContent, selIndices.count == 1, let only = selIndices.first, only < rects.count {
                let item = next.freeformItems[only]
                let imgSize = CGSize(width: max(1, item.imageAspect * 1000), height: 1000)
                next.freeformItems[only].contentOffset = CollageCropMath.pannedOffset(
                    current: item.contentOffset, delta: deltaPt, imageSize: imgSize,
                    in: rects[only], fitMode: item.fitMode, contentScale: item.contentScale
                )
            } else {
                let dx = deltaPt.x / max(1, cr.width)
                let dy = deltaPt.y / max(1, cr.height)
                let wholeGids = fullySelectedGroupIDs(for: selectedIDs)
                for i in selIndices {
                    next.freeformItems[i].frame.origin.x += dx
                    next.freeformItems[i].frame.origin.y += dy
                }
                for gid in wholeGids {
                    if let gi = next.freeformGroups.firstIndex(where: { $0.id == gid }) {
                        next.freeformGroups[gi].layoutMeta?.bounds.origin.x += dx
                        next.freeformGroups[gi].layoutMeta?.bounds.origin.y += dy
                    }
                }
                if let egid = editingGroupID, !wholeGids.contains(egid),
                   let gi = next.freeformGroups.firstIndex(where: { $0.id == egid }) {
                    next.freeformGroups[gi].layoutMeta = nil
                }
            }
        } else {
            return
        }
        guard next != before else { return }
        state = next
        delegate?.canvasDidCommitState(from: before, to: next, actionName: L10n.t("collage.undo.nudge", "微调位置"))
    }

    // MARK: - 右键菜单

    override func menu(for event: NSEvent) -> NSMenu? {
        if state.mode == .freeform && event.type == .leftMouseDown && event.modifierFlags.contains(.control) { return nil }
        let pt = convert(event.locationInWindow, from: nil)
        let cpt = viewToCanvasTopLeft(pt)
        let m = NSMenu()
        func add(_ title: String, _ action: Selector, id: UUID? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = id
            m.addItem(item)
        }
        let locked = state.mode == .freeform && state.freeformItems.contains(where: { $0.isLocked })
        func addUnlockAll() {
            guard locked else { return }
            add(L10n.t("collage.layers.unlockAll", "全部解锁"), #selector(unlockAll))
            m.items.last?.keyEquivalent = "l"
            m.items.last?.keyEquivalentModifierMask = [.command, .option]
        }
        guard let hit = hitTestItemIndex(atCanvasPt: cpt, includeLocked: true) else {
            addUnlockAll()
            return locked ? m : nil
        }
        if state.mode == .freeform {
            let target = state.freeformItems[hit]
            if target.isLocked {
                add(L10n.t("collage.layers.unlock", "解锁"), #selector(unlockItem(_:)), id: target.id)
                addUnlockAll()
                return m
            }
            if target.groupID != editingGroupID { editingGroupID = nil }
            if !selectedIDs.contains(target.id) { isEditingContent = false }

            let item = state.freeformItems[hit]
            if !selectedIDs.contains(item.id) {
                selectedIDs = expandedSelectionIDs(forIndex: hit)
                notifySelection()
            }
        } else {
            selectedIndex = hit
            notifySelection()
        }

        if state.mode == .freeform {
            let sels = freeformSelectedIndices
            add(L10n.t("collage.layers.front", "置于顶层"), #selector(bringToFront))
            add(L10n.t("collage.layers.back", "置于底层"), #selector(sendToBack))
            if sels.count == 1, state.freeformItems[hit].groupID == nil, state.freeformItems[hit].textLayer == nil {
                add(L10n.t("collage.layers.fill", "铺满画布并置底"), #selector(fillAndSendToBack))
            }
            add(L10n.t("collage.layers.lock", "锁定"), #selector(lockSelection))
            m.items.last?.keyEquivalent = "l"
            m.items.last?.keyEquivalentModifierMask = .command
            addUnlockAll()
            m.addItem(.separator())
            if sels.count == 1, state.freeformItems[hit].textLayer != nil {
                let edit = NSMenuItem(title: L10n.t("collage.edit.textEdit", "编辑文字…"), action: #selector(ctxEditText), keyEquivalent: "")
                edit.target = self; m.addItem(edit)
                let delete = NSMenuItem(title: L10n.t("collage.btn.del", "删除"), action: #selector(ctxDelete), keyEquivalent: "")
                delete.target = self; m.addItem(delete)
                return m
            }
            if sels.count > 1 {
                if singleSelectedGroupID() != nil {
                    let enter = NSMenuItem(title: L10n.t("collage.ctx.enterGroup", "进入组合编辑"), action: #selector(ctxEnterGroup), keyEquivalent: "")
                    enter.target = self; m.addItem(enter)
                    let ungrp = NSMenuItem(title: L10n.t("collage.ctx.ungroup", "取消编组"), action: #selector(ctxUngroup), keyEquivalent: "G")
                    ungrp.keyEquivalentModifierMask = [.command, .shift]
                    ungrp.target = self; m.addItem(ungrp)
                } else {
                    let grp = NSMenuItem(title: L10n.t("collage.ctx.group", "编组"), action: #selector(ctxGroup), keyEquivalent: "g")
                    grp.keyEquivalentModifierMask = [.command]
                    grp.target = self; m.addItem(grp)
                }
                let saveSel = NSMenuItem(title: L10n.t("collage.ctx.saveSelToBox", "将选中存入成品盒"), action: #selector(ctxSaveSelToBox), keyEquivalent: "")
                saveSel.target = self; m.addItem(saveSel)
                m.addItem(.separator())
                let del = NSMenuItem(title: L10n.f("collage.ctx.deleteN", "删除选中的 %d 张照片", sels.count), action: #selector(ctxDelete), keyEquivalent: "")
                del.target = self; m.addItem(del)
                return m
            }
        }

        let hasPhoto: Bool = {
            switch state.mode {
            case .template: return hit < state.templateItems.count && state.templateItems[hit] != nil
            case .freeform: return hit < state.freeformItems.count
            case .strip:    return hit < state.stripItems.count
            }
        }()

        if hasPhoto {
            let rep = NSMenuItem(title: L10n.t("collage.ctx.replace", "更换照片…"), action: #selector(ctxReplace), keyEquivalent: "")
            rep.target = self; m.addItem(rep)
            let pan = NSMenuItem(
                title: isEditingContent
                    ? L10n.t("collage.ctx.exitContent", "退出框内构图")
                    : L10n.t("collage.ctx.editContent", "调整框内构图"),
                action: #selector(ctxToggleContent), keyEquivalent: ""
            )
            pan.target = self; m.addItem(pan)
            let rst = NSMenuItem(title: L10n.t("collage.ctx.resetCrop", "重置框内构图"), action: #selector(ctxResetCrop), keyEquivalent: "")
            rst.target = self; m.addItem(rst)
            m.addItem(.separator())
            let del = NSMenuItem(title: L10n.t("collage.ctx.delete", "删除照片"), action: #selector(ctxDelete), keyEquivalent: "")
            del.target = self; m.addItem(del)
        } else {
            let add = NSMenuItem(title: L10n.t("collage.ctx.addPhoto", "放入照片…"), action: #selector(ctxAddForCell), keyEquivalent: "")
            add.target = self; m.addItem(add)
        }
        return m
    }

    // 锁定按整组生效，避免选区变动或网格重排把已锁定的成员带走。
    @objc func lockSelection() { changeLocks(selectedIDs, locked: true) }
    @objc func unlockAll() { changeLocks(Set(state.freeformItems.filter(\.isLocked).map(\.id)), locked: false) }
    @objc private func unlockItem(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { changeLocks([id], locked: false) }
    }

    private func changeLocks(_ ids: Set<UUID>, locked: Bool) {
        guard state.mode == .freeform, !ids.isEmpty else { return }
        let before = state
        let groups = Set(before.freeformItems.filter { ids.contains($0.id) }.compactMap(\.groupID))
        var next = before
        for i in next.freeformItems.indices {
            let it = next.freeformItems[i]
            if ids.contains(it.id) || it.groupID.map(groups.contains) == true {
                next.freeformItems[i].locked = locked ? true : nil
            }
        }
        guard next != before else { return }
        if locked {
            isEditingContent = false
            editingGroupID = nil
            selectedIDs = []
            selectedIndex = nil
            notifySelection()
        }
        state = next
        delegate?.canvasDidCommitState(from: before, to: next, actionName: locked
            ? L10n.t("collage.layers.lock", "锁定") : L10n.t("collage.layers.unlock", "解锁"))
    }

    @objc func bringToFront() { orderLayers(front: true) }
    @objc func sendToBack() { orderLayers(front: false) }
    @objc func fillAndSendToBack() { orderLayers(front: false, fill: true) }

    private func orderLayers(front: Bool, fill: Bool = false) {
        guard state.mode == .freeform, !selectedIDs.isEmpty else { return }
        let before = state
        var next = before
        var moved = before.freeformItems.filter { selectedIDs.contains($0.id) && !$0.isLocked }
        guard !moved.isEmpty else { return }
        if fill {
            guard moved.count == 1, moved[0].groupID == nil, moved[0].textLayer == nil else { return }
            moved[0].frame = CGRect(x: 0, y: 0, width: 1, height: 1)
            moved[0].aspectLock = .free
            moved[0].fitMode = .fill
            moved[0].rotationDegrees = 0
            moved[0].cornerRadius = 0
            moved[0].strokePreset = .none
        }
        let ids = Set(moved.map(\.id))
        next.freeformItems.removeAll { ids.contains($0.id) }
        next.freeformItems.insert(contentsOf: moved, at: front ? next.freeformItems.count : 0)
        guard next != before else { return }
        state = next
        delegate?.canvasDidCommitState(from: before, to: next, actionName: L10n.t("collage.sec.alignLayer", "调整图层"))
    }

    @objc private func ctxEditText() {
        if let index = freeformSelectedIndices.first { delegate?.canvasEditText(state.freeformItems[index].id) }
    }
    @objc private func ctxReplace() { if let s = selectedIndex { delegate?.canvasDidRequestReplacePhoto(at: s) } }
    @objc private func ctxAddForCell() { if let s = selectedIndex { delegate?.canvasDidRequestAddPhoto(forCell: s) } }
    @objc private func ctxToggleContent() { isEditingContent.toggle() }
    @objc private func ctxDelete() { deleteSelectedItems() }
    @objc private func ctxGroup() { delegate?.canvasDidRequestGroup() }
    @objc private func ctxUngroup() { delegate?.canvasDidRequestUngroup() }
    @objc private func ctxSaveSelToBox() { delegate?.canvasDidRequestSaveSelectionToOutputBox() }
    @objc private func ctxEnterGroup() {
        if let gid = singleSelectedGroupID(), let first = state.freeformItems.first(where: { $0.groupID == gid }) {
            editingGroupID = gid
            selectedIDs = [first.id]
            notifySelection()
        }
    }

    @objc private func ctxResetCrop() {
        let before = state
        var next = state
        if state.mode == .template, let sel = selectedIndex, sel < next.templateItems.count, var it = next.templateItems[sel] {
            it.contentScale = 1.0; it.contentOffset = .zero; next.templateItems[sel] = it
        } else if state.mode == .strip, let sel = selectedIndex, next.stripItems.indices.contains(sel) {
            next.stripItems[sel].contentScale = 1; next.stripItems[sel].contentOffset = .zero
        } else if state.mode == .freeform, let sel = selectedIndex, sel < next.freeformItems.count {
            next.freeformItems[sel].contentScale = 1.0; next.freeformItems[sel].contentOffset = .zero
        } else { return }
        state = next
        delegate?.canvasDidCommitState(from: before, to: next, actionName: L10n.t("collage.ctx.resetCrop", "重置框内构图"))
    }

    // MARK: - 磁吸参考线 + 实时像素间距 + 两边等距自动吸附（P0 #4）

    private func applyMagneticAndEqualSpacingSnap(
        unionRect frame: CGRect,
        excludingIDs: Set<UUID>,
        canvasSize: CGSize
    ) -> CGRect {
        let exportSize = CollageRenderer.canvasPixelSize(for: state)
        let threshX = 7.5 / max(1, canvasSize.width)
        let threshY = 7.5 / max(1, canvasSize.height)
        var out = frame
        var linesX: [CGFloat] = []
        var linesY: [CGFloat] = []
        var guides: [CollageSpacingGuide] = []

        let others = state.freeformItems.compactMap { it -> CGRect? in
            excludingIDs.contains(it.id) ? nil : it.frame
        }

        // 1. 先检查「两边等距自动吸附」（X 轴：落在左邻 L 与右邻 R 中间，且纵向上有交叠）
        let horizNeighbors = others.filter { min($0.maxY, out.maxY) - max($0.minY, out.minY) > 0.01 }
        let leftN = horizNeighbors.filter { $0.maxX <= out.minX + threshX }.max(by: { $0.maxX < $1.maxX })
        let rightN = horizNeighbors.filter { $0.minX >= out.maxX - threshX }.min(by: { $0.minX < $1.minX })
        var snappedEqualX = false
        if let delta = [out.minX, out.maxX-1].min(by: { abs($0) < abs($1) }), abs(delta) <= threshX {
            out.origin.x -= delta
            linesX.append(abs(out.minX) < 0.000001 ? 0 : 1)
            snappedEqualX = true
        } else if let l = leftN, let r = rightN, r.minX - l.maxX > out.width {
            let targetX = (l.maxX + r.minX - out.width) * 0.5
            if abs(targetX - out.origin.x) <= threshX * 1.4 {
                out.origin.x = targetX
                snappedEqualX = true
                let gapPx = Int(((out.minX - l.maxX) * exportSize.width).rounded())
                let cy = out.midY
                guides.append(CollageSpacingGuide(isHorizontal: true, start: l.maxX, end: out.minX, cross: cy, exportPixels: gapPx, isEqualMatch: true))
                guides.append(CollageSpacingGuide(isHorizontal: true, start: out.maxX, end: r.minX, cross: cy, exportPixels: gapPx, isEqualMatch: true))
            }
        }

        // 2. 常规 X 轴边缘/中心磁吸
        if !snappedEqualX {
            var xTargets: [CGFloat] = [0.05, 0.5, 0.95]
            for o in others { xTargets += [o.minX, o.midX, o.maxX] }
            var bestDX = threshX + 1
            var snappedX: CGFloat? = nil
            for t in xTargets {
                for edge in [out.minX, out.midX, out.maxX] {
                    let d = t - edge
                    if abs(d) < abs(bestDX) && abs(d) <= threshX {
                        bestDX = d; snappedX = t
                    }
                }
            }
            if let sx = snappedX {
                out.origin.x += bestDX
                linesX.append(sx)
            }
            // 显示到最近水平邻框的实时像素间距
            if let l = leftN, out.minX > l.maxX + 0.002 {
                let px = Int(((out.minX - l.maxX) * exportSize.width).rounded())
                guides.append(CollageSpacingGuide(isHorizontal: true, start: l.maxX, end: out.minX, cross: out.midY, exportPixels: px, isEqualMatch: false))
            }
            if let r = rightN, r.minX > out.maxX + 0.002 {
                let px = Int(((r.minX - out.maxX) * exportSize.width).rounded())
                guides.append(CollageSpacingGuide(isHorizontal: true, start: out.maxX, end: r.minX, cross: out.midY, exportPixels: px, isEqualMatch: false))
            }
        }

        // 3. Y 轴「上下等距自动吸附」
        let vertNeighbors = others.filter { min($0.maxX, out.maxX) - max($0.minX, out.minX) > 0.01 }
        let topN = vertNeighbors.filter { $0.maxY <= out.minY + threshY }.max(by: { $0.maxY < $1.maxY })
        let botN = vertNeighbors.filter { $0.minY >= out.maxY - threshY }.min(by: { $0.minY < $1.minY })
        var snappedEqualY = false
        if let delta = [out.minY, out.maxY-1].min(by: { abs($0) < abs($1) }), abs(delta) <= threshY {
            out.origin.y -= delta
            linesY.append(abs(out.minY) < 0.000001 ? 0 : 1)
            snappedEqualY = true
        } else if let t = topN, let b = botN, b.minY - t.maxY > out.height {
            let targetY = (t.maxY + b.minY - out.height) * 0.5
            if abs(targetY - out.origin.y) <= threshY * 1.4 {
                out.origin.y = targetY
                snappedEqualY = true
                let gapPx = Int(((out.minY - t.maxY) * exportSize.height).rounded())
                let cx = out.midX
                guides.append(CollageSpacingGuide(isHorizontal: false, start: t.maxY, end: out.minY, cross: cx, exportPixels: gapPx, isEqualMatch: true))
                guides.append(CollageSpacingGuide(isHorizontal: false, start: out.maxY, end: b.minY, cross: cx, exportPixels: gapPx, isEqualMatch: true))
            }
        }

        // 4. 常规 Y 轴边缘/中心磁吸
        if !snappedEqualY {
            var yTargets: [CGFloat] = [0.05, 0.5, 0.95]
            for o in others { yTargets += [o.minY, o.midY, o.maxY] }
            var bestDY = threshY + 1
            var snappedY: CGFloat? = nil
            for t in yTargets {
                for edge in [out.minY, out.midY, out.maxY] {
                    let d = t - edge
                    if abs(d) < abs(bestDY) && abs(d) <= threshY {
                        bestDY = d; snappedY = t
                    }
                }
            }
            if let sy = snappedY {
                out.origin.y += bestDY
                linesY.append(sy)
            }
            if let t = topN, out.minY > t.maxY + 0.002 {
                let px = Int(((out.minY - t.maxY) * exportSize.height).rounded())
                guides.append(CollageSpacingGuide(isHorizontal: false, start: t.maxY, end: out.minY, cross: out.midX, exportPixels: px, isEqualMatch: false))
            }
            if let b = botN, b.minY > out.maxY + 0.002 {
                let px = Int(((b.minY - out.maxY) * exportSize.height).rounded())
                guides.append(CollageSpacingGuide(isHorizontal: false, start: out.maxY, end: b.minY, cross: out.midX, exportPixels: px, isEqualMatch: false))
            }
        }

        snapLinesX = linesX
        snapLinesY = linesY
        spacingGuides = guides
        return out
    }

    /// 对实际拖动的边做屏幕点吸附。等比拖角时只取最近的一轴，以对角为锚点。
    private func resizeToPaper(start: CGRect, handle: Handle, event: NSEvent, rect: CGRect, proportional: Bool) -> CGRect {
        snapLinesX = []
        snapLinesY = []
        guard event.modifierFlags.intersection([.option, .command]).isEmpty else { return rect }
        let left = [.left, .topLeft, .bottomLeft].contains(handle)
        let top = [.top, .topLeft, .topRight].contains(handle)
        let changeX = handle != .top && handle != .bottom
        let changeY = handle != .left && handle != .right
        let view = canvasRectInView
        let dx = left ? rect.minX : 1-rect.maxX
        let dy = top ? rect.minY : 1-rect.maxY
        let distanceX = changeX ? abs(dx)*view.width : .infinity
        let distanceY = changeY ? abs(dy)*view.height : .infinity
        let snapX = distanceX <= 7.5 && (!proportional || distanceX <= distanceY)
        let snapY = distanceY <= 7.5 && (!proportional || distanceY < distanceX)
        guard snapX || snapY else { return rect }
        var w = rect.width + (snapX ? dx : 0)
        var h = rect.height + (snapY ? dy : 0)
        if proportional {
            if snapX { h = w * rect.height / rect.width }
            else { w = h * rect.width / rect.height }
        }
        guard w >= min(start.width, 0.06), h >= min(start.height, 0.06) else { return rect }
        if snapX { snapLinesX = [left ? 0 : 1] }
        if snapY { snapLinesY = [top ? 0 : 1] }
        let x = !changeX ? rect.midX-w/2 : (left ? rect.maxX-w : rect.minX)
        let y = !changeY ? rect.midY-h/2 : (top ? rect.maxY-h : rect.minY)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func computeResizedFrame(
        start: CGRect,
        handle: Handle,
        dx: CGFloat,
        dy: CGFloat,
        lockedRatio: CGFloat?,
        canvasAspect: CGFloat,
        centered: Bool
    ) -> CGRect {
        let minSide: CGFloat = 0.06
        var minX = start.minX, maxX = start.maxX
        var minY = start.minY, maxY = start.maxY

        switch handle {
        case .topLeft:     minX += dx; minY += dy
        case .top:         minY += dy
        case .topRight:    maxX += dx; minY += dy
        case .right:       maxX += dx
        case .bottomRight: maxX += dx; maxY += dy
        case .bottom:      maxY += dy
        case .bottomLeft:  minX += dx; maxY += dy
        case .left:        minX += dx
        }

        // ⌥ 拖手柄时以按下瞬间的外框中心为锚点。边柄只跟随对应轴，
        // 角柄按对角线投影，横向或纵向拖动都能放大。框内构图保持不变。
        if centered, start.width > 0, start.height > 0 {
            let dw = 2 * (maxX - minX - start.width)
            let dh = 2 * (maxY - minY - start.height)
            var w = max(min(start.width, minSide), start.width + dw)
            var h = max(min(start.height, minSide), start.height + dh)
            if lockedRatio != nil {
                let delta: CGFloat
                switch handle {
                case .left, .right: delta = dw / start.width
                case .top, .bottom: delta = dh / start.height
                default:
                    let x = start.width * canvasAspect, y = start.height
                    delta = (dw * canvasAspect * x + dh * y) / (x * x + y * y)
                }
                let scale = max(1 + delta, min(1, minSide / min(start.width, start.height)))
                w = start.width * scale
                h = start.height * scale
            }
            return CGRect(x: start.midX - w / 2, y: start.midY - h / 2, width: w, height: h)
        }

        if maxX - minX < minSide {
            if handle == .left || handle == .topLeft || handle == .bottomLeft { minX = maxX - minSide }
            else { maxX = minX + minSide }
        }
        if maxY - minY < minSide {
            if handle == .top || handle == .topLeft || handle == .topRight { minY = maxY - minSide }
            else { maxY = minY + minSide }
        }

        var rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        if let ar = lockedRatio {
            let normAR = ar / max(0.1, canvasAspect)
            let useHeightDriver = (handle == .top || handle == .bottom)
            var w = rect.width
            var h = rect.height
            if useHeightDriver {
                w = max(minSide, h * normAR)
            } else {
                h = max(minSide, w / normAR)
            }
            let nx: CGFloat
            switch handle {
            case .topLeft, .left, .bottomLeft: nx = start.maxX - w
            case .top, .bottom:                nx = start.midX - w * 0.5
            default:                           nx = start.minX
            }
            let ny: CGFloat
            switch handle {
            case .topLeft, .top, .topRight:    ny = start.maxY - h
            case .left, .right:                ny = start.midY - h * 0.5
            default:                           ny = start.minY
            }
            rect = CGRect(x: nx, y: ny, width: w, height: h)
        }
        return rect
    }

    // MARK: - 全模式统一拖放（支持外部文件 / 照片盒 / 成品盒可复用组合！）

    private typealias DropPayload = (urls: [URL], outputEntryID: UUID?)
    private var dragPayloadCache: (sequence: Int, changeCount: Int, payload: DropPayload)?

    private func extractDragPayload(from info: NSDraggingInfo) -> DropPayload {
        let pb = info.draggingPasteboard
        // 同一次拖动有大量移动事件，在内容不变时只解析一次路径与文件状态。
        if let cached = dragPayloadCache, cached.sequence == info.draggingSequenceNumber,
           cached.changeCount == pb.changeCount { return cached.payload }
        let payload = readDropPayload(pb)
        dragPayloadCache = (info.draggingSequenceNumber, pb.changeCount, payload)
        return payload
    }

    private func readDropPayload(_ pb: NSPasteboard) -> DropPayload {
        let outID = pb.string(forType: CollageDragType.outputEntryID).flatMap { UUID(uuidString: $0) }
        if let paths = pb.propertyList(forType: CollageDragType.trayURLs) as? [String] {
            // 显式指定 isDirectory，避免跨盘悬停时 URL 初始化隐式查询文件系统。
            return (paths.compactMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: false) : nil }, outID)
        }
        var urls: [URL] = []
        if let str = pb.string(forType: CollageDragType.internalURL) {
            for line in str.components(separatedBy: "\n") where !line.isEmpty {
                let u = URL(fileURLWithPath: line)
                if FileManager.default.fileExists(atPath: u.path) { urls.append(u) }
            }
        }
        if urls.isEmpty, let objs = pb.readObjects(forClasses: [NSURL.self],
                                                   options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            for u in objs where !Video.isVideo(u) && FileManager.default.fileExists(atPath: u.path) {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), !isDir.boolValue {
                    urls.append(u)
                }
            }
        }
        return (urls, outID)
    }

    private func stripInsertIndex(forCanvasPt cpt: CGPoint) -> Int {
        let rects = currentItemRectsInCanvas()
        guard !rects.isEmpty else { return 0 }
        if state.stripDirection == .vertical {
            for (i, r) in rects.enumerated() { if cpt.y < r.midY { return i } }
            return rects.count
        } else {
            for (i, r) in rects.enumerated() { if cpt.x < r.midX { return i } }
            return rects.count
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let payload = extractDragPayload(from: sender)
        guard !payload.urls.isEmpty || payload.outputEntryID != nil else { return [] }
        let pt = convert(sender.draggingLocation, from: nil)
        let cpt = viewToCanvasTopLeft(pt)
        let isReusableGroup: Bool = {
            if let oid = payload.outputEntryID,
               let entry = CollageOutputStore.shared.entry(forID: oid),
               entry.reusableGroup != nil { return true }
            return false
        }()

        dropHighlightIndex = nil
        dropHighlightCanvas = false
        dropInsertIndex = nil

        if state.mode == .strip {
            let rects = currentItemRectsInCanvas()
            if payload.urls.count == 1, let hit = hitTestItemIndex(atCanvasPt: cpt), hit < rects.count {
                let core = rects[hit].insetBy(dx: rects[hit].width * 0.16, dy: rects[hit].height * 0.22)
                if core.contains(cpt) { dropHighlightIndex = hit }
                else { dropInsertIndex = stripInsertIndex(forCanvasPt: cpt) }
            } else {
                dropInsertIndex = stripInsertIndex(forCanvasPt: cpt)
            }
        } else if !isReusableGroup && payload.urls.count == 1, let hit = hitTestItemIndex(atCanvasPt: cpt),
                  state.mode != .freeform || state.freeformItems[hit].textLayer == nil {
            dropHighlightIndex = hit
        } else {
            dropHighlightCanvas = true
        }
        needsDisplay = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dragPayloadCache = nil
        dropHighlightIndex = nil
        dropHighlightCanvas = false
        dropInsertIndex = nil
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let payload = extractDragPayload(from: sender)
        dragPayloadCache = nil
        let pt = convert(sender.draggingLocation, from: nil)
        let cpt = viewToCanvasTopLeft(pt)
        let cr = canvasRectInView
        let normPt = CGPoint(x: cpt.x / max(1, cr.width), y: cpt.y / max(1, cr.height))
        let targetIdx = dropHighlightIndex
        let insertIdx = dropInsertIndex
        dropHighlightIndex = nil
        dropHighlightCanvas = false
        dropInsertIndex = nil
        needsDisplay = true
        guard !payload.urls.isEmpty || payload.outputEntryID != nil else { return false }
        window?.makeFirstResponder(self)
        delegate?.canvasDidDropFiles(payload.urls, outputEntryID: payload.outputEntryID,
                                     at: targetIdx, insertIndex: insertIdx, canvasNormalizedPoint: normPt)
        return true
    }
}
