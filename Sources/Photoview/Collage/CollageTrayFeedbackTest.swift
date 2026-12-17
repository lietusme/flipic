import AppKit

extension CollageSelfTest {
    static func verifyTrayFeedback(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL,
                                   completion: @escaping () -> Void) {
        guard urls.count >= 9, let window = ctrl.window else {
            check(false, "Tray: need nine photos and a collage window")
            completion()
            return
        }
        let dock = ctrl.trayDock
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("collage-tray-" + UUID().uuidString)
        var files: [URL] = []
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            for i in 0..<63 {
                let source = urls[i % urls.count]
                let file = directory.appendingPathComponent("photo-\(i).\(source.pathExtension)")
                try fm.createSymbolicLink(at: file, withDestinationURL: source)
                files.append(file)
            }
        } catch {
            check(false, "Tray: temporary fixture creation")
            try? fm.removeItem(at: directory)
            completion()
            return
        }
        func finish() {
            ctrl.present(photoURLs: urls)
            try? fm.removeItem(at: directory)
            completion()
        }
        let list = files
        let source = CollageTraySource(filtered: { Array(list.prefix(9)) }, folder: { list })
        ctrl.present(photoURLs: Array(list.prefix(3)), source: source)
        check(ctrl.photoBoxURLs.count == 3 && ctrl.state.photoSlots.count == 3,
              "Tray: only selected photos enter the box and document")
        guard let popup = dock.subviews.compactMap({ $0 as? NSPopUpButton }).first,
              !popup.isHidden, popup.isEnabled, let menu = popup.menu, menu.numberOfItems == 3 else {
            check(false, "Tray: source actions missing")
            finish()
            return
        }

        // 后台生成的来源列表异步回到主队列。释放当前队列，等待真实菜单动作完成。
        func choose(_ index: Int, then next: @escaping () -> Void) {
            menu.performActionForItem(at: index)
            let deadline = Date(timeIntervalSinceNow: 3)
            func poll() {
                if popup.isEnabled || Date() >= deadline { next() }
                else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: poll) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: poll)
        }
        choose(1) {
            check(ctrl.photoBoxURLs == Array(list.prefix(9)) && ctrl.state.photoSlots.count == 3,
                  "Tray: add filtered results, no auto-placement")
            choose(2) {
                check(ctrl.photoBoxURLs == list, "Tray: add folder, deduplicated in order")
                guard ctrl.photoBoxURLs == list else { finish(); return }
                verifyTrayNavigation(ctrl, list, out, window) {
                    verifyTrayCards(ctrl, list, out, window)
                    verifyTrayOpening(ctrl, list, out, completion: finish)
                }
            }
        }
    }

    private static func verifyTrayOpening(_ ctrl: CollageWindowController, _ list: [URL], _ out: URL,
                                          completion: @escaping () -> Void) {
        var sizes = [1, 9, 10, 63]
        func openNext() {
            guard !sizes.isEmpty else { completion(); return }
            let count = sizes.removeFirst()
            let urls = Array(list.prefix(count))
            CollageWindowController.open(photoURLs: urls)
            let deadline = Date(timeIntervalSinceNow: 10)
            func inspect() {
                let state = ctrl.state
                let items: [CollageItem]
                switch state.mode {
                case .template: items = state.templateItems.compactMap { $0 }
                case .strip: items = state.stripItems
                case .freeform: items = state.freeformItems
                }
                ctrl.canvasView.displayIfNeeded()
                let waiting = ctrl.isOpening || (count == 63 && items.contains { CollageRenderer.cachedPreview(for: $0) == nil })
                if waiting && Date() < deadline {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: inspect)
                    return
                }
                check(!ctrl.isOpening && ctrl.photoBoxURLs == urls && ctrl.trayDock.canvasCount == count &&
                      items.map(\.url) == urls, "Tray: opening selection preserves every photo (count=\(count))")
                if count == 1 {
                    check(state.mode == .template && state.activeTemplateSpec.count == 1 &&
                          !ctrl.trayDock.hasPhotoFocus, "Tray: single photo opens in 1×1 with no stale tray focus")
                }
                if count == 63 {
                    let page = CGRect(x: 0, y: 0, width: 1, height: 1)
                    check(state.mode == .freeform && items.allSatisfy { !$0.frame.isEmpty && page.contains($0.frame) } &&
                          !waiting, "Tray: 63 previews ready inside page bounds")
                    if let window = ctrl.window {
                        snapshotWindow(window, to: out.appendingPathComponent("tray-open-63.png"))
                    }
                }
                openNext()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: inspect)
        }
        openNext()
    }

    private static func trayEvent(_ dock: CollageTrayDockView, _ window: NSWindow, _ index: Int,
                                  _ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
        guard let card = dock.visibleCards[index] else { return nil }
        let point = card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
        return NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags,
                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                  context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
    }

    private static func verifyTrayNavigation(_ ctrl: CollageWindowController, _ list: [URL], _ out: URL,
                                             _ window: NSWindow, completion: @escaping () -> Void) {
        ctrl.switchMode(to: .freeform)
        let before = ctrl.state
        let dock = ctrl.trayDock
        if let scroll = dock.subviews.compactMap({ $0 as? NSScrollView }).first {
            func wheel(_ dy: Int32, _ dx: Int32 = 0, unit: CGScrollEventUnit = .line) {
                guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: unit, wheelCount: 2,
                                       wheel1: dy, wheel2: dx, wheel3: 0) else { check(false, "Tray: wheel"); return }
                if unit == .pixel { cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1) }
                guard let event = NSEvent(cgEvent: cg) else { check(false, "Tray: create wheel event"); return }
                // 事件从鼠标下方的缩略图开始传递，检验完整的响应链。
                let point = NSPoint(x: scroll.frame.midX, y: scroll.frame.midY)
                scroll.hitTest(point)?.scrollWheel(with: event)
            }
            func arrow(right: Bool) {
                let key = String(UnicodeScalar(right ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey)!)
                if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, characters: key, charactersIgnoringModifiers: key,
                                                isARepeat: false, keyCode: right ? 124 : 123) {
                    window.sendEvent(event)
                }
            }
            window.layoutIfNeeded()
            if let down = trayEvent(dock, window, 0, .leftMouseDown), let up = trayEvent(dock, window, 0, .leftMouseUp) {
                window.sendEvent(down)
                window.sendEvent(up)
            }
            let zoom = ctrl.canvasView.canvasZoom
            let undo = ctrl.undoCount
            wheel(-2)
            let offset = scroll.contentView.bounds.minX
            check(offset > 50 && dock.selectedURLs == [list[0]], "Tray: mouse wheel scrolls without changing selection")
            wheel(-40, unit: .pixel)
            check(abs(scroll.contentView.bounds.minX - offset - 40) < 1, "Tray: vertical trackpad motion scrolls horizontally 1:1")
            wheel(0, 100)
            check(scroll.contentView.bounds.minX == 0 && ctrl.canvasView.canvasZoom == zoom, "Tray: reverse wheel stops at start without zoom")
            arrow(right: false)
            check(dock.selectedIndices == IndexSet(integer: 0), "Tray: left edge stays selected")
            for _ in 0..<list.count { arrow(right: true) }
            window.layoutIfNeeded()
            let last = dock.visibleCards[list.count - 1]
            check(dock.selectedURLs == [list.last!] && last?.selected == true && last?.visibleRect == last?.bounds &&
                  dock.visibleCards[0] == nil && scroll.contentView.bounds.minX > 0,
                  "Tray: right arrow follows selection through virtualized cards to last photo")
            let deadline = Date().addingTimeInterval(4)
            func afterLoading() {
                // 让出主队列，缩略图的异步回调才有机会真正显示图像。
                let ready = dock.visibleCards.values.allSatisfy { card in
                    card.subviews.compactMap { $0 as? NSImageView }.first?.image != nil
                }
                if !ready && Date() < deadline {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: afterLoading)
                    return
                }
                check(ready && last?.selected == true, "Tray: thumbnails finish loading after rapid navigation")
                snapshotWindow(window, to: out.appendingPathComponent("tray-arrows.png"))
                arrow(right: false)
                check(dock.selectedURLs == [list[list.count - 2]] && ctrl.state == before && ctrl.undoCount == undo,
                      "Tray: left arrow changes selection only, no canvas or undo edits")
                wheel(500)
                if let photo = before.freeformItems.first {
                    ctrl.selectFreeformItems(ids: [photo.id])
                    window.makeFirstResponder(ctrl.canvasView)
                    arrow(right: true)
                    check(ctrl.state.freeformItems.first?.frame != photo.frame && dock.selectedURLs == [list[list.count - 2]],
                          "Tray: canvas focus returns arrow keys to nudge")
                    if ctrl.state != before { ctrl.performUndo() }
                    ctrl.selectFreeformItems(ids: [])
                }
                completion()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: afterLoading)
        } else { check(false, "Tray: missing strip for navigation"); completion() }
    }

    private static func verifyTrayCards(_ ctrl: CollageWindowController, _ list: [URL], _ out: URL, _ window: NSWindow) {
        let dock = ctrl.trayDock
        func event(_ index: Int, _ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
            trayEvent(dock, window, index, type, flags)
        }
        func click(_ index: Int, _ flags: NSEvent.ModifierFlags = []) {
            guard let down = event(index, .leftMouseDown, flags),
                  let up = event(index, .leftMouseUp, flags) else { return }
            window.sendEvent(down)
            window.sendEvent(up)
        }
        func placeSelected() {
            let title = L10n.f("collage.trayFix.place", "放入选中 %d 张", dock.selectedIndices.count)
            guard let button = dock.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == title }),
                  button.isEnabled, !button.isHidden else {
                check(false, "Tray: place selected button missing")
                return
            }
            button.performClick(nil)
        }
        if let scroll = dock.subviews.compactMap({ $0 as? NSScrollView }).first {
            let original = scroll.scrollerStyle
            for style: NSScroller.Style in [.legacy, .overlay] {
                scroll.scrollerStyle = style
                scroll.tile()
                window.layoutIfNeeded()
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.16))
                let visible = dock.visibleCards[0]
                check(visible != nil && dock.visibleCards.count < 63, "Tray: only visible thumbnails created")
                if let card = visible, let image = card.subviews.compactMap({ $0 as? NSImageView }).first,
                   let label = card.subviews.compactMap({ $0 as? NSTextField }).first {
                    check(card.visibleRect.height >= card.bounds.height - 0.5 && !image.frame.intersects(label.frame),
                          "Tray: fully visible with separate caption (style \(style.rawValue), \(card.visibleRect.height)/\(card.bounds.height))")
                } else { check(false, "Tray: no first card") }
                snapshotWindow(window, to: out.appendingPathComponent("tray-\(style == .legacy ? "legacy" : "overlay").png"))
            }
            scroll.scrollerStyle = original
        } else { check(false, "Tray: no scroll view") }

        let before = ctrl.state
        click(3, [])
        click(6, [.shift])
        check(dock.selectedURLs == Array(list[3...6]), "Tray: Shift range")
        click(7, [])
        click(3, [.control])
        check(dock.selectedURLs == [list[3], list[7]], "Tray: Ctrl-click adds a nonadjacent card")
        click(3, [.control])
        check(dock.selectedURLs == [list[7]], "Tray: Ctrl-click removes a card")
        if let down = event(3, .leftMouseDown, [.control]), let right = event(3, .rightMouseDown), let card = dock.visibleCards[3] {
            check(card.menu(for: down) == nil && card.menu(for: right)?.items.count == 1,
                  "Tray: Ctrl-click selects while right-click still opens background actions")
        } else { check(false, "Tray: missing card to test context menu") }
        click(3, [.command])
        click(5, [.command])
        let selection = [list[3], list[5], list[7]]
        check(dock.selectedURLs == selection, "Tray: disjoint selection uses display order")
        guard let dragged = dock.visibleCards[7] else {
            check(false, "Tray: missing drag source")
            return
        }
        let drag = TrayDrag()
        drag.draggingSource = dragged
        drag.draggingDestinationWindow = window
        drag.draggingPasteboard.writeObjects([dragged.pasteboardItem()])
        let payload = drag.draggingPasteboard.propertyList(forType: CollageDragType.trayURLs) as? [String]
        check(payload == selection.map(\.path), "Tray: drag payload contains all selected paths")
        let canvas = ctrl.canvasView
        let area = canvas.canvasRectInView
        guard let first = before.freeformItems.first?.frame else {
            check(false, "Tray: no frame for drop test")
            return
        }
        let drop = NSPoint(x: area.minX + area.width * first.midX, y: area.maxY - area.height * first.midY)
        drag.draggingLocation = canvas.convert(drop, to: nil)
        check(canvas.draggingEntered(drag) == .copy && canvas.performDragOperation(drag),
              "Tray: canvas accepts actual tray payload over occupied frame")
        check(ctrl.state.freeformItems.map(\.url) == Array(list.prefix(3)) + selection &&
              dock.canvasCount == 6 && dock.canvasSelectionCount == 3, "Tray: batch drop appends, respects count and selection")
        snapshotWindow(window, to: out.appendingPathComponent("tray-multiselect.png"))
        ctrl.performUndo()
        check(ctrl.state == before && dock.canvasCount == 3, "Tray: one undo restores document and count")
        placeSelected()
        check(ctrl.state.freeformItems.count == 6, "Tray: place selected button only adds three photos")
        ctrl.performUndo()
        if CollageProGate.isUnlocked {
            if let rightClick = event(5, .rightMouseDown) {
                dock.visibleCards[5]?.menu(for: rightClick)?.performActionForItem(at: 0)
            }
            check(ctrl.state.background == .image(list[5]) && ctrl.state.freeformItems == before.freeformItems,
                  "Tray: set as background preserves frames")
            ctrl.performUndo()
        }
        click(1, [])
        placeSelected()
        check(ctrl.photoBoxURLs.count == 63 && dock.canvasCount == 4 &&
              ctrl.state.freeformItems.filter { $0.url == list[1] }.count == 2,
              "Tray: reused photo is one file and two canvas instances")
        ctrl.performUndo()
        click(1)
        let canvasSelection = ctrl.selectedIDs
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
                                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                        context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0) {
            _ = window.performKeyEquivalent(with: event)
        }
        check(dock.selectedIndices.count == 63 && ctrl.selectedIDs == canvasSelection, "Tray: focused select-all does not alter canvas")
        ctrl.switchMode(to: .template)
        let unchanged = ctrl.state
        placeSelected()
        check(ctrl.state == unchanged, "Tray: insufficient cells refuse whole batch without overwriting another photo")
        if let scroll = dock.subviews.compactMap({ $0 as? NSScrollView }).first, let doc = scroll.documentView {
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: max(0, doc.frame.width - clip.bounds.width), y: 0))
            window.layoutIfNeeded()
            guard let last = dock.visibleCards[62], let hover = event(62, .mouseMoved) else {
                check(false, "Tray: missing last thumbnail")
                return
            }
            last.mouseEntered(with: hover)
            let button = last.subviews.compactMap { $0 as? NSButton }.first
            check(last.visibleRect == last.bounds && button?.isHidden == false && dock.visibleCards[0] == nil,
                  "Tray: last thumbnail fully visible along with remove button")
            button?.performClick(nil)
            check(ctrl.photoBoxURLs.count == 62 && dock.selectedIndices.count == 62 && ctrl.state == unchanged &&
                  FileManager.default.fileExists(atPath: list[62].path),
                  "Tray: removing a photo updates selection without deleting file or changing canvas")
        }
    }
}

/// 模拟系统拖动会话，走原生 NSDraggingInfo 和独立粘贴板，不读写用户的粘贴板。
private final class TrayDrag: NSObject, NSDraggingInfo {
    weak var draggingDestinationWindow: NSWindow?
    let draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation = NSPoint.zero
    var draggedImageLocation = NSPoint.zero
    var draggedImage: NSImage?
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any?
    var draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight = .none
    func slideDraggedImage(to point: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?,
                                classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    deinit { draggingPasteboard.releaseGlobally() }
}
