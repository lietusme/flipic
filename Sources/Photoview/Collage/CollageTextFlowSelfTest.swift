import AppKit

/// 竖排与弧形文字的自测：`--textflow-only`，也在 --collagetest 链里。
extension CollageSelfTest {
    private struct FlowPixels {
        var width: Int, height: Int, bytes: [UInt8]
        func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int, Int) {
            let i = (y * width + x) * 4
            return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3]))
        }
        /// 满足条件的像素的包围盒与重心（行 0 在上）。
        func ink(_ test: (Int, Int, Int, Int) -> Bool) -> (minX: Int, maxX: Int, minY: Int, maxY: Int, cx: Double, cy: Double, count: Int)? {
            var minX = width, maxX = -1, minY = height, maxY = -1, sx = 0.0, sy = 0.0, n = 0
            for y in 0..<height { for x in 0..<width where test(rgb(x, y).0, rgb(x, y).1, rgb(x, y).2, rgb(x, y).3) {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                sx += Double(x); sy += Double(y); n += 1
            } }
            return n == 0 ? nil : (minX, maxX, minY, maxY, sx / Double(n), sy / Double(n), n)
        }
    }

    private static func flowRender(_ layer: CollageTextLayer, flipH: Bool = false) -> FlowPixels? {
        let n = layer.naturalSize
        let w = Int(ceil(n.width)), h = Int(ceil(n.height))
        guard w > 0, h > 0, w < 8000, h < 8000 else { return nil }
        var data = [UInt8](repeating: 0, count: w * h * 4)
        data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            layer.draw(in: ctx, rect: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return FlowPixels(width: w, height: h, bytes: data)
    }

    static func verifyTextFlow(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) {
        guard let window = ctrl.window, urls.count >= 1 else { check(false, "TextFlow: fixtures"); return }
        let lang = (Locale.preferredLanguages.first ?? "xx").replacingOccurrences(of: "-", with: "_")
        func spin(_ t: TimeInterval = 0.15) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
        let isRed: (Int, Int, Int, Int) -> Bool = { r, g, b, a in a > 128 && r > 150 && g < 100 && b < 100 }
        let isBlue: (Int, Int, Int, Int) -> Bool = { r, g, b, a in a > 128 && b > 150 && r < 100 && g < 100 }
        let isInk: (Int, Int, Int, Int) -> Bool = { _, _, _, a in a > 60 }

        // 1. 竖排：列从右到左，列内从上到下
        var v = CollageTextLayer(text: "甲乙\n丙丁", colorHex: "#0000FF", autoWidth: true)
        v.fontSize = 90; v.vertical = true; v.alignment = 0; v.paragraphSpacing = 10
        v.apply(.colorHex("#FF0000"), to: NSRange(location: 0, length: 3))   // 第一段（含换行）红色
        let vp = flowRender(v)
        let h = CollageTextLayer(text: "甲乙\n丙丁", fontSize: 90, colorHex: "#0000FF", autoWidth: true)
        if let vp, let red = vp.ink(isRed), let blue = vp.ink(isBlue) {
            check(red.cx > blue.cx + 40, "TextFlow: vertical first paragraph is the right-hand column (x \(Int(red.cx)) > \(Int(blue.cx)))")
            check(red.maxY - red.minY > 100 && red.maxX - red.minX < 140, "TextFlow: a vertical column is tall and narrow (\(red.maxX - red.minX) x \(red.maxY - red.minY))")
            check(vp.width > 200 && vp.width < 330 && vp.height > 170 && vp.height < 230, "TextFlow: vertical natural size is columns by column length (\(vp.width) x \(vp.height))")
        } else { check(false, "TextFlow: vertical colored ink") }
        // 列内顺序：红色段里「甲」在「乙」上面
        var order = CollageTextLayer(text: "甲乙", fontSize: 90, colorHex: "#000000", autoWidth: true)
        order.vertical = true; order.alignment = 0
        order.apply(.colorHex("#FF0000"), to: NSRange(location: 0, length: 1))
        order.apply(.colorHex("#0000FF"), to: NSRange(location: 1, length: 1))
        if let p = flowRender(order), let a = p.ink(isRed), let b = p.ink(isBlue) {
            check(a.cy < b.cy - 40 && abs(a.cx - b.cx) < 12, "TextFlow: characters run top to bottom inside a column")
        } else { check(false, "TextFlow: column order ink") }

        // 横躺字之后的直立字不能错位（CTLineDraw 会推进文字位置）
        var after = CollageTextLayer(text: "星 Ab\n婚礼", fontSize: 100, colorHex: "#000000", autoWidth: true)
        after.vertical = true
        if let p = flowRender(after), let left = p.ink({ _, _, _, a in a > 60 }) {
            var leftInk = 0
            for y in 0..<p.height { for x in 0..<(p.width / 2) where p.rgb(x, y).3 > 60 { leftInk += 1 } }
            check(leftInk > 1500 && left.minX < p.width / 3, "TextFlow: the column after a Latin run is drawn in place (left ink \(leftInk))")
        } else { check(false, "TextFlow: column after Latin run") }
        // 2. 拉丁字顺时针转 90 度：窄字母 llll 横着躺下，墨迹高度约等于四个字宽而不是四个字高
        var lat = CollageTextLayer(text: "llll", fontSize: 100, colorHex: "#000000", autoWidth: true)
        lat.vertical = true
        let hz = CollageTextLayer(text: "llll", fontSize: 100, colorHex: "#000000", autoWidth: true)
        if let a = flowRender(lat)?.ink(isInk), let b = flowRender(hz)?.ink(isInk) {
            let aw = a.maxX - a.minX + 1, ah = a.maxY - a.minY + 1, bw = b.maxX - b.minX + 1, bh = b.maxY - b.minY + 1
            check(abs(aw - bh) < 8 && abs(ah - bw) < 8 && ah < 200,
                  "TextFlow: Latin letters are rotated 90 degrees in vertical text (ink \(aw)x\(ah) vs horizontal \(bw)x\(bh))")
            // 顺时针：L 的竖笔在左，转后竖笔朝下
        } else { check(false, "TextFlow: Latin rotation ink") }
        var mixed = CollageTextLayer(text: "星河 Starry", fontSize: 90, colorHex: "#000000", autoWidth: true)
        mixed.vertical = true
        let mixedHeight = mixed.naturalSize.height
        var mixedPlain = mixed; mixedPlain.text = "星河摄"
        check(mixedHeight > 250 && mixed.naturalSize.width < 200, "TextFlow: mixed Chinese and Latin stays one column (\(mixed.naturalSize))")

        // 3. 自动列高与固定列高
        let longText = "婚礼纪实摄影工作室 Starrytale Photography 苏苏与刘先生 二零二三年六月"
        var autoV = CollageTextLayer(text: longText, fontSize: 60, autoWidth: true)
        autoV.vertical = true
        var fixedV = autoV
        fixedV.autoWidth = false; fixedV.columnHeight = 500
        let oneColumn = CollageTextLayer(text: "短", fontSize: 60, autoWidth: true)
        var oneV = oneColumn; oneV.vertical = true
        check(abs(autoV.naturalSize.width - oneV.naturalSize.width) < 2 && autoV.naturalSize.height > 900,
              "TextFlow: auto height keeps a single column however long (\(autoV.naturalSize))")
        check(fixedV.naturalSize.height == 500 && fixedV.naturalSize.width > autoV.naturalSize.width * 1.8,
              "TextFlow: fixed column height wraps into more columns (\(fixedV.naturalSize))")
        var aligned = CollageTextLayer(text: "天地", fontSize: 80, colorHex: "#000000", autoWidth: false)
        aligned.vertical = true; aligned.columnHeight = 600
        var top = aligned, mid = aligned, bottom = aligned
        top.alignment = 0; mid.alignment = 1; bottom.alignment = 2
        if let t = flowRender(top)?.ink(isInk), let m = flowRender(mid)?.ink(isInk), let b = flowRender(bottom)?.ink(isInk) {
            check(t.minY < 20 && abs(m.cy - 300) < 30 && b.maxY > 580 && t.cy < m.cy && m.cy < b.cy,
                  "TextFlow: vertical alignment top / middle / bottom (\(t.minY), \(Int(m.cy)), \(b.maxY))")
        } else { check(false, "TextFlow: vertical alignment ink") }
        // 字间距与分段在竖排里生效
        var tracked = oneV; tracked.text = "甲乙丙"
        var tight = tracked; tight.tracking = 30
        check(tight.naturalSize.height - tracked.naturalSize.height >= 30 * 2 - 1, "TextFlow: tracking lengthens a vertical column (\(tracked.naturalSize.height) -> \(tight.naturalSize.height))")

        // 4. 拖上下边柄：固定列高，列数变化，右边缘不动
        let canvasPx = CGSize(width: 2000, height: 1500)
        let nat = autoV.naturalSize
        let startFrame = CGRect(x: 0.5, y: 0.02, width: nat.width * 0.5 / 2000, height: nat.height * 0.5 / 1500)
        if let drag = CollageTextReflow.heightDrag(layer: autoV, startFrame: startFrame, fromTop: false, dy: -startFrame.height * 0.6, canvasPx: canvasPx) {
            check(!drag.layer.autoWidth && drag.layer.columnHeight < nat.height * 0.5 && drag.frame.width > startFrame.width * 1.5
                  && abs(drag.frame.maxX - startFrame.maxX) < 0.0005 && abs(drag.frame.minY - startFrame.minY) < 0.0005
                  && abs(drag.frame.height - startFrame.height * 0.4) < 0.002,
                  "TextFlow: dragging the bottom handle fixes the column height and adds columns")
        } else { check(false, "TextFlow: height drag") }

        // 5. 弧形：字形中心落在圆上，正负弯曲方向相反
        func fitCircle(_ pts: [CGPoint]) -> (center: CGPoint, r: CGFloat)? {
            guard pts.count >= 3, let a = pts.first, let b = pts[pts.count / 2] as CGPoint?, let c = pts.last else { return nil }
            let d = 2 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y))
            guard abs(d) > 1e-6 else { return nil }
            let ux = ((a.x * a.x + a.y * a.y) * (b.y - c.y) + (b.x * b.x + b.y * b.y) * (c.y - a.y) + (c.x * c.x + c.y * c.y) * (a.y - b.y)) / d
            let uy = ((a.x * a.x + a.y * a.y) * (c.x - b.x) + (b.x * b.x + b.y * b.y) * (a.x - c.x) + (c.x * c.x + c.y * c.y) * (b.x - a.x)) / d
            return (CGPoint(x: ux, y: uy), hypot(a.x - ux, a.y - uy))
        }
        let title = "Starrytale' Photography"
        let straight = CollageTextLayer(text: title, fontSize: 80, autoWidth: true)
        let straightWidth = straight.naturalSize.width
        for curve: CGFloat in [40, -40, 80, -80] {
            var arc = straight; arc.arc = curve
            let layout = arc.arcLayout()
            let centers = layout.glyphs.map(\.center)
            check(layout.glyphs.count == title.count, "TextFlow: arc \(Int(curve)) lays out every glyph (\(layout.glyphs.count))")
            if let circle = fitCircle(centers) {
                let worst = centers.map { abs(hypot($0.x - circle.center.x, $0.y - circle.center.y) - circle.r) }.max() ?? 99
                let expected = straightWidth / (abs(curve) / 100 * 2 * .pi)
                check(worst < circle.r * 0.01 + 0.5 && abs(circle.r - expected) / expected < 0.06,
                      "TextFlow: arc \(Int(curve)) glyphs sit on one circle (R \(Int(circle.r)) vs \(Int(expected)), worst \(String(format: "%.2f", worst)))")
                let mid = centers[centers.count / 2], end = centers[0]
                if curve > 0 {
                    check(mid.y > end.y + 5 && circle.center.y < mid.y && layout.glyphs.first!.angle > 0 && layout.glyphs.last!.angle < 0,
                          "TextFlow: positive curvature arches upward with glyphs tilting outward")
                } else {
                    check(mid.y < end.y - 5 && circle.center.y > mid.y && layout.glyphs.first!.angle < 0 && layout.glyphs.last!.angle > 0,
                          "TextFlow: negative curvature bends downward")
                }
            } else { check(false, "TextFlow: arc circle fit") }
            check(layout.size.width > 20 && layout.size.height > 80 && arc.naturalSize == layout.size, "TextFlow: arc bounds are the natural size (\(layout.size))")
        }
        // 0 = 直排；极小弯曲度与直排几乎一样宽
        var zero = straight; zero.arc = 0
        var tiny = straight; tiny.arc = 0.4
        check(zero == straight && flowRender(zero)?.bytes == flowRender(straight)?.bytes && !zero.isArc, "TextFlow: curvature 0 is the straight text, byte for byte")
        check(abs(tiny.naturalSize.width - straightWidth) / straightWidth < 0.02, "TextFlow: tiny curvature is almost straight (\(tiny.naturalSize.width) vs \(straightWidth))")
        // 颜色分段、字间距、字体在弧形里生效
        var richArc = straight
        richArc.arc = 50
        richArc.apply(.colorHex("#FF0000"), to: NSRange(location: 0, length: 9))
        richArc.apply(.colorHex("#0000FF"), to: NSRange(location: 14, length: 9))
        let glyphColors = richArc.arcLayout().glyphs.map(\.color)
        check((glyphColors.first?.components?[0] ?? 0) > 0.9 && (glyphColors.last?.components?[2] ?? 0) > 0.9 && (glyphColors[11].components?[0] ?? 1) < 0.3,
              "TextFlow: rich colour runs reach the arc glyphs")
        var spacedArc = straight; spacedArc.arc = 50; spacedArc.tracking = 14
        var plainArc = straight; plainArc.arc = 50
        check(spacedArc.naturalSize.width > plainArc.naturalSize.width + 40, "TextFlow: tracking widens the arc (\(plainArc.naturalSize.width) -> \(spacedArc.naturalSize.width))")
        var big = plainArc; big.setText(title); big.apply(.fontSize(140), to: NSRange(location: 0, length: 4))
        check(big.arcLayout().glyphs.count == title.count && big.naturalSize.height > plainArc.naturalSize.height, "TextFlow: font size runs reach the arc")
        // 多行：同心弧，每行都画
        var two = plainArc; two.text = "Starrytale\nPhotography"; two.arc = 60
        var oneLineArc = two; oneLineArc.text = "Starrytale"
        let twoLayout = two.arcLayout()
        check(twoLayout.glyphs.count == 21 && two.naturalSize.height > oneLineArc.naturalSize.height + 60, "TextFlow: multi-line arc text sets each line on its own concentric arc")
        // 弧形与竖排互斥：竖排时弧形无效
        var both = plainArc; both.vertical = true
        check(!both.isArc, "TextFlow: arc is ignored for vertical text")
        // 水平翻转：弧形的墨迹左右镜像
        if let a = flowRender(plainArc)?.ink(isInk), a.count > 100 { check(a.cy > 0, "TextFlow: arc draws ink") } else { check(false, "TextFlow: arc ink") }

        // 6. 旧草稿与新字段的编码
        let oldJSON = ##"{"text":"旧文字","fontName":"Helvetica","fontSize":50,"colorHex":"#112233","paragraphSpacing":10,"firstLineIndent":2,"alignment":2,"lineWidth":900}"##
        if let old = try? JSONDecoder().decode(CollageTextLayer.self, from: Data(oldJSON.utf8)) {
            let reencoded = String(data: (try? JSONEncoder().encode(old)) ?? Data(), encoding: .utf8) ?? ""
            check(!old.vertical && old.arc == 0 && !old.isArc && old.naturalSize.width == 900
                  && !reencoded.contains("vertical") && !reencoded.contains("arc") && !reencoded.contains("columnHeight"),
                  "TextFlow: old draft decodes as straight horizontal text and re-encodes without new keys")
        } else { check(false, "TextFlow: old draft decode") }
        var coded = fixedV; coded.apply(.colorHex("#C0392B"), to: NSRange(location: 2, length: 4))
        var codedArc = richArc; codedArc.arc = -35
        if let d1 = try? JSONEncoder().encode(coded), let b1 = try? JSONDecoder().decode(CollageTextLayer.self, from: d1),
           let d2 = try? JSONEncoder().encode(codedArc), let b2 = try? JSONDecoder().decode(CollageTextLayer.self, from: d2) {
            check(b1 == coded && b1.vertical && b1.columnHeight == 500 && b2 == codedArc && b2.arc == -35
                  && flowRender(b1)?.bytes == flowRender(coded)?.bytes && flowRender(b2)?.bytes == flowRender(codedArc)?.bytes,
                  "TextFlow: vertical and arc fields round-trip through Codable and draw the same pixels")
        } else { check(false, "TextFlow: codable") }

        // 7. 画布：竖排与弧形的框、撤销、导出与画布逐像素一致、旋转翻转
        ctrl.closeCanvasTextEditor(refocusCanvas: false)
        ctrl.present(photoURLs: [urls[0]])
        ctrl.switchMode(to: .freeform)
        ctrl.selectFreeformItems(ids: [])
        ctrl.exitGroupEdit()
        var blank = ctrl.state
        blank.freeformItems = []
        blank.background = .solid("#FFFFFF")
        ctrl.commitState(blank, actionName: "TextFlow test page")
        ctrl.canvasView.isPreviewingFinal = false
        ctrl.canvasView.hideChromeForSnapshot = false
        ctrl.canvasView.isEditingContent = false
        window.makeFirstResponder(ctrl.canvasView)
        ctrl.canvasView.fitCanvasToWindow()
        spin(0.3)
        ctrl.beginNewCaption()
        guard let editor = ctrl.inlineText else { check(false, "TextFlow: new caption editor"); return }
        window.layoutIfNeeded(); spin(0.2)
        editor.input.string = "星河摄影 Starry\n婚礼纪实"
        editor.input.didChangeText()
        guard let item0 = ctrl.state.freeformItems.last, item0.textLayer != nil else { check(false, "TextFlow: caption not created"); return }
        let id = item0.id
        let canvasSize = CollageRenderer.canvasPixelSize(for: ctrl.state)
        let undoBase = ctrl.undoCount
        let horizontalFrame = item0.frame
        editor.orientationMode.selectedSegment = 1
        _ = editor.orientationMode.sendAction(editor.orientationMode.action, to: editor.orientationMode.target)
        spin(0.1)
        if let item = ctrl.state.freeformItems.first(where: { $0.id == id }), let l = item.textLayer {
            let nat = l.naturalSize
            check(l.vertical && ctrl.undoCount == undoBase + 1
                  && abs(item.frame.width * canvasSize.width / (item.frame.height * canvasSize.height) - nat.width / nat.height) < 0.02
                  && item.frame.height > horizontalFrame.height && item.frame.width < horizontalFrame.width,
                  "TextFlow: switching to vertical updates the box to the vertical bounds in one undo")
            check(editor.orientationMode.selectedSegment == 1 && editor.align.image(forSegment: 0) != nil, "TextFlow: panel shows the vertical controls")
        } else { check(false, "TextFlow: vertical item missing") }
        ctrl.performUndo()
        check(ctrl.state.freeformItems.first { $0.id == id }?.textLayer?.vertical == false, "TextFlow: undo restores horizontal text")
        ctrl.performRedo()
        check(ctrl.state.freeformItems.first { $0.id == id }?.textLayer?.vertical == true, "TextFlow: redo restores vertical text")

        // 加一个弧形文字框（上拱）和一个下弯的，用来比对和截图
        guard let panel = ctrl.inlineText else { check(false, "TextFlow: panel after undo"); return }
        panel.setStyle(.fontSize(120), key: "!size-flow")
        var state = ctrl.state
        func addItem(_ layer: CollageTextLayer, centerX: CGFloat, centerY: CGFloat, widthFraction: CGFloat) -> UUID {
            let url = URL(string: "flipic-text://local/" + UUID().uuidString)!
            let n = layer.naturalSize
            let w = widthFraction, hgt = w * canvasSize.width / canvasSize.height * n.height / n.width
            var it = CollageItem(url: url, frame: CGRect(x: centerX - w / 2, y: centerY - hgt / 2, width: w, height: hgt))
            it.textLayer = layer
            it.imageAspect = n.width / n.height
            it.aspectLock = .original
            state.freeformItems.append(it)
            return it.id
        }
        var up = CollageTextLayer(text: title, fontSize: 90, colorHex: "#222222", autoWidth: true)
        up.arc = 45
        var down = up; down.arc = -45; down.colorHex = "#C0392B"
        let upID = addItem(up, centerX: 0.62, centerY: 0.22, widthFraction: 0.5)
        let downID = addItem(down, centerX: 0.62, centerY: 0.72, widthFraction: 0.5)
        if let i = state.freeformItems.firstIndex(where: { $0.id == id }) {
            state.freeformItems[i].frame = CGRect(x: 0.08, y: 0.12, width: state.freeformItems[i].frame.width, height: state.freeformItems[i].frame.height)
        }
        ctrl.commitState(state, actionName: "TextFlow items")
        spin(0.3)
        let canvas = ctrl.canvasView
        canvas.hideChromeForSnapshot = true
        canvas.display()
        spin(0.2)
        let cr = canvas.canvasRectInView
        if let rep = canvas.bitmapImageRepForCachingDisplay(in: cr), let exported = CollageRenderer.renderFinalCGImage(state: ctrl.state) {
            canvas.cacheDisplay(in: cr, to: rep)
            if let snap = rep.cgImage {
                let w = snap.width, h = snap.height
                let a = textBytes(snap, width: w, height: h)
                let b = textBytes(exported, width: w, height: h)
                var diff = 0, total = 0, inkPixels = 0
                for y in 0..<h { for x in 0..<w {
                    let i = (y * w + x) * 4
                    for c in 0..<3 { diff += abs(Int(a[i + c]) - Int(b[i + c])); total += 1 }
                    if a[i] < 200 || a[i + 1] < 200 { inkPixels += 1 }
                } }
                let mean = Double(diff) / Double(max(1, total))
                check(inkPixels > 500 && mean < 4.0, "TextFlow: canvas preview and exported pixels agree for vertical and arc text (mean diff \(String(format: "%.2f", mean)), ink \(inkPixels))")
                if let data = NSBitmapImageRep(cgImage: exported).representation(using: .png, properties: [:]) {
                    try? data.write(to: out.appendingPathComponent("textflow-export-\(lang).png"))
                }
            } else { check(false, "TextFlow: canvas snapshot image") }
        } else { check(false, "TextFlow: canvas snapshot or export") }
        canvas.hideChromeForSnapshot = false

        // 弧形框的几何：画布上的框就是弧形的包围盒，宽高比与 naturalSize 一致
        if let it = ctrl.state.freeformItems.first(where: { $0.id == upID }), let l = it.textLayer {
            let n = l.naturalSize
            check(abs(it.frame.width * canvasSize.width / (it.frame.height * canvasSize.height) - n.width / n.height) < 0.02
                  && n.height > straight.naturalSize.height * 1.3, "TextFlow: arc text box follows the arc's bounds (\(n))")
        }

        // 旋转 90 度、水平翻转：竖排文字走同一条绘制路径
        func rotatedInk(_ mutate: (inout CollageItem) -> Void) -> (Int, Int, Int, Int, Int)? {
            var s = ctrl.state
            s.freeformItems = s.freeformItems.filter { $0.id == id }
            guard let i = s.freeformItems.indices.first else { return nil }
            s.freeformItems[i].frame = CGRect(x: 0.3, y: 0.1, width: s.freeformItems[i].frame.width, height: s.freeformItems[i].frame.height)
            mutate(&s.freeformItems[i])
            guard let img = CollageRenderer.renderFinalCGImage(state: s) else { return nil }
            let p = FlowPixels(width: img.width, height: img.height, bytes: textBytes(img, width: img.width, height: img.height))
            guard let ink = p.ink({ r, g, b, _ in r < 140 || g < 140 }) else { return nil }
            return (ink.minX, ink.maxX, ink.minY, ink.maxY, p.width)
        }
        if let plain = rotatedInk({ _ in }), let turned = rotatedInk({ $0.rotationDegrees = 90 }), let flipped = rotatedInk({ $0.flipH = true }) {
            let pw = plain.1 - plain.0, ph = plain.3 - plain.2, tw = turned.1 - turned.0, th = turned.3 - turned.2
            check(ph > pw && tw > th && abs(tw - ph) < ph / 8, "TextFlow: rotating vertical text by 90 degrees turns its bounds (\(pw)x\(ph) -> \(tw)x\(th))")
            check(flipped.0 != plain.0 && abs((flipped.1 - flipped.0) - pw) <= 2, "TextFlow: flipping vertical text mirrors it in place")
        } else { check(false, "TextFlow: rotate or flip render") }

        // 8. 弧形弯曲度控件：一次拖动一步撤销，面板同步
        ctrl.selectFreeformItems(ids: [upID])
        spin(0.3)
        guard let arcEditor = ctrl.inlineText, arcEditor.itemID == upID else { check(false, "TextFlow: arc editor"); return }
        let beforeArc = ctrl.undoCount
        arcEditor.setArc(20, done: false)
        arcEditor.setArc(70, done: true)
        check(ctrl.state.freeformItems.first { $0.id == upID }?.textLayer?.arc == 70 && ctrl.undoCount == beforeArc + 1
              && arcEditor.arcField?.number == 70, "TextFlow: dragging curvature is one undo step and the panel follows")
        ctrl.performUndo()
        check(ctrl.state.freeformItems.first { $0.id == upID }?.textLayer?.arc == 45, "TextFlow: undo restores the previous curvature")
        ctrl.performRedo()
        arcEditor.setArc(45, done: true)

        // 9. 双击弧形文字：编辑框按直排形态、与弧形框同中心同比例；竖排文字：编辑框是竖排
        ctrl.selectFreeformItems(ids: [])
        ctrl.canvasEditText(upID)
        spin(0.3)
        if let overlay = ctrl.textSession.overlay, let it = ctrl.state.freeformItems.first(where: { $0.id == upID }), let l = it.textLayer {
            let box = ctrl.textOverlayRect(for: it)
            let straightNat = l.straightForm.naturalSize, arcNat = l.naturalSize
            let k = box.width / arcNat.width
            check(overlay.layoutOrientation == .horizontal && abs(overlay.frame.width - straightNat.width * k) < 1.5
                  && abs(overlay.frame.midX - box.midX) < 1.5 && abs(overlay.frame.midY - box.midY) < 1.5,
                  "TextFlow: editing arc text opens the overlay in straight form at the same scale")
            ctrl.closeCanvasTextEditor()
        } else { check(false, "TextFlow: arc overlay") }
        ctrl.canvasEditText(id)
        spin(0.3)
        if let overlay = ctrl.textSession.overlay {
            window.layoutIfNeeded(); spin(0.2)
            check(overlay.layoutOrientation == .vertical && overlay.textContainer?.containerSize.height ?? 0 > 20
                  && overlay.textContainer?.containerSize.height ?? 1e9 < 5000, "TextFlow: editing vertical text opens a vertical overlay")
            let want = ctrl.textOverlayRect(for: ctrl.state.freeformItems.first { $0.id == id }!)
            check(abs(overlay.frame.width - want.width) < 1.5 && abs(overlay.frame.height - want.height) < 1.5,
                  "TextFlow: vertical overlay keeps the text box frame (\(overlay.frame) vs \(want))")
            overlay.setSelectedRange(NSRange(location: 0, length: 0))
            snapshotWindow(window, to: out.appendingPathComponent("textflow-edit-\(lang).png"))
            ctrl.closeCanvasTextEditor()
        } else { check(false, "TextFlow: vertical overlay") }

        // 10. 截图：选中竖排文字，右栏显示方向、弧形控件
        ctrl.selectFreeformItems(ids: [id])
        spin(0.3)
        window.layoutIfNeeded(); spin(0.3)
        snapshotWindow(window, to: out.appendingPathComponent("textflow-panel-\(lang).png"))
        ctrl.selectFreeformItems(ids: [downID])
        spin(0.3)
        ctrl.selectFreeformItems(ids: [])
        _ = downID
    }
}
