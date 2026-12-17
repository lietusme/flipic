import AppKit

extension CollageSelfTest {
    /// 复测长图越栏、超长预览、滚轮浏览、纸外暂放。所有事件仅发给当前自测窗口。
    static func verifyViewportFeedback(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        guard let window = ctrl.window, let first = urls.first else {
            check(false, "Viewport requires a window and at least one image")
            return
        }
        let canvas = ctrl.canvasView
        func capture(_ name: String) {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.16))
            snapshotWindow(window, to: out.appendingPathComponent("viewport-\(name).png"))
        }
        func wheel(_ y: Int32, _ x: Int32 = 0) {
            guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .line,
                                      wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0),
                  let converted = NSEvent(cgEvent: event) else {
                check(false, "Viewport wheel event")
                return
            }
            canvas.scrollWheel(with: converted)
        }
        ctrl.present(photoURLs: Array(urls.prefix(9)))
        ctrl.switchMode(to: .strip)
        window.layoutIfNeeded()
        let items: [CollageItem] = (0..<9).map { i in
            var item = CollageItem(url: urls[i % urls.count], frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            item.imageAspect = 2.0 / 3.0
            return item
        }
        for direction in [CollageStripDirection.horizontal, .vertical] {
            for count in [4, 5, 9] {
                var doc = ctrl.state
                doc.stripItems = Array(items.prefix(count))
                doc.stripDirection = direction
                ctrl.commitState(doc, actionName: "Test strip")
                canvas.fitCanvasToWindow()
                let pixels = CollageRenderer.effectiveExportSize(for: ctrl.state).size
                let preview = canvas.canvasRectInView
                let ratio = pixels.width / pixels.height
                check(abs(preview.width / preview.height - ratio) < 0.000001,
                      "Viewport \(direction) \(count) preview matches \(Int(pixels.width)) × \(Int(pixels.height)) export")
                if direction == .horizontal && count == 4 {
                    canvas.setCanvasZoom(1.25)
                    check(canvas.layer?.masksToBounds == true, "Viewport clips content to center pane")
                    capture("wide")
                }
                if direction == .vertical && count == 9 { capture("vertical") }
            }
            let prior = ctrl.state
            let vertical = direction == .vertical
            let fit = canvas.canvasRectInView
            let anchor = CGPoint(x: fit.midX + (vertical ? 0 : 35), y: fit.midY + (vertical ? 35 : 0))
            canvas.setCanvasZoom(4, anchorInView: anchor)
            let magnified = canvas.canvasRectInView
            let expected = CGPoint(x: magnified.minX + (anchor.x - fit.minX) * 4,
                                   y: magnified.minY + (anchor.y - fit.minY) * 4)
            check(abs(expected.x - anchor.x) <= 1 && abs(expected.y - anchor.y) <= 1 && canvas.canvasZoom == 4,
                  "Viewport \(direction) keeps pointer anchored at 400%")
            canvas.fitStripCrossAxis()
            window.layoutIfNeeded()
            let axis = canvas.canvasRectInView
            check(abs((vertical ? axis.width : axis.height) - (vertical ? canvas.bounds.width : canvas.bounds.height) + 60) < 1,
                  "Viewport \(direction) fit short edge")
            if let scroller = canvas.subviews.compactMap({ $0 as? NSScroller }).first(where: { !$0.isHidden }) {
                let enabled = scroller.isEnabled && scroller.knobProportion > 0 && scroller.knobProportion < 1
                scroller.doubleValue = 0.5
                scroller.sendAction(scroller.action, to: scroller.target)
                let middle = canvas.canvasRectInView
                check(enabled && abs(middle.midX - canvas.bounds.midX) < 1 && abs(middle.midY - canvas.bounds.midY) < 1,
                      "Viewport \(direction) active scrollbar reaches midpoint")
                canvas.fitStripCrossAxis()
            } else { check(false, "Viewport \(direction) shows an overflow scrollbar") }
            wheel(-2000)
            let end = canvas.canvasRectInView
            check(abs((vertical ? end.minY : canvas.bounds.maxX - end.maxX) - 30) < 1.1,
                  "Viewport \(direction) wheel reaches last image")
            if vertical { capture("scroll-end") }
            if vertical { wheel(2000) } else { wheel(0, 2000) }
            let start = canvas.canvasRectInView
            check(abs((vertical ? canvas.bounds.maxY - start.maxY : start.minX) - 30) < 1.1,
                  "Viewport \(direction) reverse scrolling reaches first image")
            canvas.fitCanvasToWindow()
            check(ctrl.state == prior && canvas.canvasPan == .zero && canvas.canvasZoom == 1,
                  "Viewport \(direction) navigation does not change image order or content")
        }

        ctrl.present(photoURLs: [first])
        ctrl.switchMode(to: .freeform)
        var page = ctrl.state
        guard !page.freeformItems.isEmpty else {
            check(false, "Viewport pasteboard requires one photo")
            return
        }
        page.freeformItems[0].frame = CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.3)
        ctrl.commitState(page, actionName: "Test page")
        canvas.setCanvasZoom(0.58)
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: 0.35, y: 0.35), toNorm: CGPoint(x: -0.10, y: 0.35))
        let partial = ctrl.state.freeformItems[0].frame
        check(partial.minX < 0 && partial.maxX > 0 && canvas.offPaperCount == 1,
              "Viewport partial off-page placement")
        capture("partial")
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: partial.midX, y: partial.midY),
                          toNorm: CGPoint(x: partial.midX - 0.32, y: partial.midY))
        let parked = ctrl.state
        let frame = parked.freeformItems[0].frame
        check(frame.maxX < 0, "Viewport can park photo fully off the page")
        var empty = parked
        empty.freeformItems = []
        let a = CollageRenderer.renderFinalCGImage(state: parked, highResScale: 0.125)?.dataProvider?.data
        let b = CollageRenderer.renderFinalCGImage(state: empty, highResScale: 0.125)?.dataProvider?.data
        check(a != nil && b != nil && (a as Data?) == (b as Data?), "Viewport parked photo absent from exported pixels")
        canvas.setCanvasZoom(4)
        canvas.revealOffPaperItems()
        let rect = canvas.canvasRectInView
        let center = CGPoint(x: rect.minX + rect.width * frame.midX, y: rect.maxY - rect.height * frame.midY)
        check(canvas.bounds.contains(center) && ctrl.state == parked, "Viewport find parked items without changing document")
        capture("recovered")
        dispatchMouseDrag(in: ctrl, fromNorm: CGPoint(x: frame.midX, y: frame.midY), toNorm: CGPoint(x: 0.5, y: 0.5))
        check(canvas.offPaperCount == 0 && abs(ctrl.state.freeformItems[0].frame.midX - 0.5) < 0.01,
              "Viewport drag parked photo back to page")
        ctrl.performUndo()
        check(ctrl.state == parked, "Viewport undo restores parked position")
        canvas.fitCanvasToWindow()
    }
}
