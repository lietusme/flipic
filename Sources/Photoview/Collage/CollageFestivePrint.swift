import AppKit
import CoreText

/// 喜庆纸的压花、字印及边饰。字印独立于纸面，使用短边作为尺寸基准，横竖版都保持字形比例。
struct CollageFestivePrint {
    private let style: CollagePaperStyle
    private let seal: CGImage
    private let ornament: CGImage
    var cost: Int { seal.bytesPerRow * seal.height + ornament.bytesPerRow * ornament.height }

    init?(style: CollagePaperStyle) {
        guard let seal = Self.plate(pixels: 512, extent: 100, draw: { ctx in
            Self.drawSeal(style, in: ctx)
        }) else { return nil }
        // 梅枝的笔触和花瓣渗色只绘制一次，拖动照片时只需要合成图层。
        let isPlum = style == .plumXi
        guard let ornament = Self.plate(pixels: isPlum ? 1280 : 384, extent: isPlum ? 320 : 200, draw: { ctx in
            if isPlum {
                ctx.translateBy(x: -160, y: 160)
                Self.plumBranch(in: ctx)
            } else {
                Self.drawDamask(style, in: ctx)
            }
        }) else { return nil }
        self.style = style
        self.seal = seal
        self.ornament = ornament
    }

    private static func plate(pixels: Int, extent: CGFloat, draw: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                  bytesPerRow: 4 * pixels, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let scale = CGFloat(pixels) / extent
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: extent / 2, y: extent / 2)
        draw(ctx)
        return ctx.makeImage()
    }

    private static func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func circle(_ radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> CGRect {
        CGRect(x: x-radius, y: y-radius, width: radius*2, height: radius*2)
    }

    /// 福、喜取系统中文字体的矢量轮廓。即使没装楷体，也能沿用系统的中文回退字形。
    private static func character(_ text: String, size: CGFloat, song: Bool = false) -> CGPath? {
        var u = text.utf16.first!
        let base = CTFontCreateWithName((song ? "STSongti-SC-Black" : "STKaitiSC-Black") as CFString, 100, nil)
        let font = CTFontCreateForString(base, text as CFString, CFRange(location: 0, length: 1))
        var glyph: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(font, &u, &glyph, 1),
              let path = CTFontCreatePathForGlyph(font, glyph, nil) else { return nil }
        let b = path.boundingBoxOfPath
        let scale = size / max(1, max(b.width, b.height))
        var transform = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -b.midX, y: -b.midY)
        return path.copy(using: &transform)
    }

    /// 双喜用对称的剪纸笔画，中横连贯，不依赖字体里是否有「囍」。
    private static func doubleHappiness() -> CGPath {
        let path = CGMutablePath()
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            path.addRect(CGRect(x: x-width/2, y: y-height/2, width: width, height: height))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            for sign: CGFloat in [-1, 1] {
                bar(x, y + sign * (height/2-1.25), width, 2.5)
                bar(x + sign * (width/2-1.5), y, 3, height)
            }
        }
        for x: CGFloat in [-15, 15] {
            bar(x, 23, 3.4, 12)
            bar(x, 25.5, 28, 2.7)
            bar(x, 19, 23, 2.5)
            box(x, 10, 23, 10.5)
            for side: CGFloat in [-1, 1] {
                let t = CGAffineTransform(translationX: x+side*6, y: 1).rotated(by: -side*0.39)
                path.addRect(CGRect(x: -1.7, y: -3.2, width: 3.4, height: 6.4), transform: t)
            }
            box(x, -13, 24, 13)
        }
        bar(0, -2, 60, 2.8)
        var center = CGAffineTransform(translationX: 0, y: -4.75)
        return path.copy(using: &center) ?? path
    }

    private static func coat(_ path: CGPath, in ctx: CGContext, palette: [Int]) {
        // 纸上凸起的亮边和背光面，再覆以斜向反光及不均匀的箔屑。
        for (bias, tone) in [(CGFloat(-0.55), color(0x4F160F, 0.62)), (0.37, color(0xFFF3CF, 0.84))] {
            ctx.saveGState()
            ctx.translateBy(x: -bias*0.7, y: bias)
            ctx.setFillColor(tone)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                     colors: palette.map { color($0) } as CFArray, locations: nil) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: -42, y: 21), end: CGPoint(x: 42, y: -26),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        var random = Ink(seed: 0x1F20C5A1)
        for c in [color(0x4E2206, 0.19), color(0xFFFFCF, 0.35)] {
            ctx.setFillColor(c)
            for _ in 0..<6000 {
                ctx.fill(CGRect(x: random()*100-50, y: random()*100-50, width: random()*0.96+0.12, height: random()*0.35+0.08))
            }
        }
        ctx.restoreGState()
    }

    private struct Ink {
        var seed: UInt32
        mutating func callAsFunction() -> CGFloat {
            seed = seed &* 1664525 &+ 1013904223
            return CGFloat(seed >> 8) / 16777216
        }
    }

    private static func drawSeal(_ style: CollagePaperStyle, in ctx: CGContext) {
        let gold = [0xC28A37, 0xFFE89B, 0xE9AE4E, 0xFFF2BD, 0xD89B39, 0xF9D77E, 0xBC7028]
        let lines = CGMutablePath()
        func ring(_ r: CGFloat, _ width: CGFloat) {
            lines.addPath(CGPath(ellipseIn: circle(r), transform: nil)
                .copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
        func border(_ side: CGFloat, width: CGFloat, corner: CGFloat, diamond: Bool = false) {
            let square = CGPath(roundedRect: circle(side/2), cornerWidth: corner, cornerHeight: corner, transform: nil)
            let ink = square.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
            lines.addPath(ink, transform: CGAffineTransform(rotationAngle: diamond ? .pi/4 : 0))
        }
        func beads(_ r: CGFloat, _ count: Int, _ size: CGFloat) {
            for i in 0..<count {
                let a = CGFloat(i) * .pi*2 / CGFloat(count)
                lines.addEllipse(in: circle(size, x: cos(a)*r, y: sin(a)*r))
            }
        }
        switch style {
        case .goldFu:
            border(68, width: 1.5, corner: 1, diamond: true)
            border(62, width: 0.6, corner: 1, diamond: true)
            if let fu = character("福", size: 48) { lines.addPath(fu) }
            for s: CGFloat in [-1, 1] {
                lines.addEllipse(in: circle(1.55, x: s*34))
                lines.addEllipse(in: circle(1.55, y: s*34))
            }
            coat(lines, in: ctx, palette: gold)
        case .brocadeXi:
            ring(46, 1.1)
            ring(41, 0.6)
            beads(43.5, 56, 0.86)
            lines.addPath(doubleHappiness())
            coat(lines, in: ctx, palette: gold)
        case .plumXi:
            let stamp = CGPath(roundedRect: CGRect(x: -34, y: -42, width: 68, height: 84),
                               cornerWidth: 5, cornerHeight: 5, transform: nil)
            coat(stamp, in: ctx, palette: [0x93191A, 0xD5482A, 0xA51E14])
            ctx.setStrokeColor(color(0xF9D99C))
            ctx.setLineWidth(1.1)
            ctx.addPath(CGPath(roundedRect: CGRect(x: -30, y: -38, width: 60, height: 76),
                               cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.strokePath()
            if let xi = character("喜", size: 54) {
                ctx.setFillColor(color(0xFFF3D4))
                ctx.addPath(xi)
                ctx.fillPath()
            }
        case .jadeFu:
            ring(45, 1.5)
            ring(37, 0.9)
            for i in 0..<16 {
                let arc = CGMutablePath()
                arc.addArc(center: CGPoint(x: 0, y: 36), radius: 6.4, startAngle: 0.22, endAngle: .pi-0.22, clockwise: false)
                lines.addPath(arc.copy(strokingWithWidth: 1.4, lineCap: .round, lineJoin: .round, miterLimit: 1),
                              transform: CGAffineTransform(rotationAngle: CGFloat(i) * .pi/8))
            }
            if let fu = character("福", size: 52, song: true) { lines.addPath(fu) }
            coat(lines, in: ctx, palette: gold)
        case .roseXi:
            border(65, width: 1.25, corner: 6, diamond: true)
            border(60, width: 0.65, corner: 6, diamond: true)
            if let xi = character("喜", size: 46, song: true) { lines.addPath(xi) }
            coat(lines, in: ctx, palette: [0x974736, 0xDA856A, 0x9D4738, 0xDB8967, 0xA55139])
        case .pearlXi:
            ring(46, 0.75)
            ring(43, 1.4)
            lines.addPath(doubleHappiness())
            coat(lines, in: ctx, palette: [0x966536, 0xEFC785, 0xB78341, 0xEBD097, 0x956131])
        default: break
        }
    }

    /// 暗花版只生成一个可平铺的单元，邻接圆弧越界后从另一侧接续。
    private static func drawDamask(_ style: CollagePaperStyle, in ctx: CGContext) {
        let paths = CGMutablePath()
        for j in -1...1 {
            for i in -1...1 {
                let x = CGFloat(i*100), y = CGFloat(j*100)
                switch style {
                case .goldFu, .jadeFu:
                    paths.addEllipse(in: circle(70.71, x: x, y: y))
                    paths.addEllipse(in: circle(67, x: x, y: y))
                    paths.addEllipse(in: circle(5, x: x, y: y))
                case .roseXi:
                    // 喜笺的双道斜压线在菱形字印之间交织。
                    if !(i+j).isMultiple(of: 2) { continue }
                    for r: CGFloat in [93, 99] {
                        paths.move(to: CGPoint(x: x-r, y: y))
                        paths.addLine(to: CGPoint(x: x, y: y+r))
                        paths.addLine(to: CGPoint(x: x+r, y: y))
                        paths.addLine(to: CGPoint(x: x, y: y-r))
                        paths.closeSubpath()
                    }
                case .pearlXi:
                    guard i == 0 && j == 0 else { continue }
                    // 团花随双喜印等比绘制，横竖版改变行距也不会把外圈拉成椭圆。
                    for k in 0..<16 {
                        let t = CGAffineTransform(translationX: x, y: y).rotated(by: CGFloat(k) * .pi/8)
                        let petal = CGMutablePath()
                        petal.move(to: CGPoint(x: 0, y: 63))
                        petal.addCurve(to: CGPoint(x: 0, y: 95), control1: CGPoint(x: -13, y: 65), control2: CGPoint(x: -11, y: 84))
                        petal.addCurve(to: CGPoint(x: 0, y: 63), control1: CGPoint(x: 11, y: 84), control2: CGPoint(x: 13, y: 65))
                        paths.addPath(petal, transform: t)
                        paths.addEllipse(in: circle(3.1, y: 76), transform: t)
                    }
                    paths.addEllipse(in: circle(59))
                case .brocadeXi:
                    if (i+j) % 2 != 0 { continue }
                    for k in 0..<8 {
                        let t = CGAffineTransform(translationX: x, y: y).rotated(by: CGFloat(k)*(.pi/4))
                        for inset: CGFloat in [0, 4] {
                            let petal = CGMutablePath()
                            petal.move(to: CGPoint(x: 0, y: 11 + inset))
                            petal.addCurve(to: CGPoint(x: 0, y: 67-inset), control1: CGPoint(x: -13+inset, y: 25),
                                           control2: CGPoint(x: -19+inset, y: 50))
                            petal.addCurve(to: CGPoint(x: 0, y: 11+inset), control1: CGPoint(x: 19-inset, y: 50),
                                           control2: CGPoint(x: 13-inset, y: 25))
                            paths.addPath(petal, transform: t)
                        }
                    }
                    paths.addEllipse(in: circle(6, x: x, y: y))
                default: break
                }
            }
        }
        ctx.setLineWidth(1.4)
        ctx.setStrokeColor(color(0x410D13, 0.42))
        ctx.addPath(paths)
        ctx.strokePath()
        ctx.translateBy(x: -0.7, y: 1.4)
        ctx.setStrokeColor(color(0xFFF5CA, 0.36))
        ctx.addPath(paths)
        ctx.strokePath()
    }

    func draw(in ctx: CGContext, rect: CGRect, swatch: Bool) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: rect)
        ctx.interpolationQuality = .high
        // 超长图限制单位数量。一般横竖版按短边作图，保证每枚字印正向、正方。
        let short = max(min(rect.width, rect.height), max(rect.width, rect.height)/8)
        let scale = swatch ? rect.width / 332 : short / 1000
        ctx.translateBy(x: rect.midX, y: rect.midY + (swatch ? 9 : 0))
        ctx.scaleBy(x: scale, y: scale)
        let w = rect.width / scale, h = rect.height / scale
        let bounds = CGRect(x: -w/2, y: -h/2, width: w, height: h)
        if style == .goldFu || style == .brocadeXi || style == .jadeFu {
            ctx.saveGState()
            if style == .brocadeXi && !swatch {
                ctx.addRect(bounds)
                for sign: CGFloat in [-1, 1] { ctx.addEllipse(in: Self.circle(42, y: sign*(h/2-51))) }
                ctx.clip(using: .evenOdd)
            }
            ctx.setAlpha(style == .brocadeXi ? 0.33 : 0.18)
            ctx.draw(ornament, in: Self.circle(67), byTiling: true)
            ctx.restoreGState()
        }
        if swatch {
            if style == .plumXi {
                ctx.draw(ornament, in: CGRect(x: -170, y: -118, width: 176, height: 176))
                ctx.draw(ornament, in: CGRect(x: 64, y: -52, width: 120, height: 120))
            } else if style == .goldFu || style == .brocadeXi {
                drawWings(in: ctx, x: 0, y: 0)
            } else if style == .pearlXi || style == .roseXi {
                ctx.saveGState()
                ctx.setAlpha(0.24)
                ctx.draw(ornament, in: Self.circle(style == .pearlXi ? 84 : 144))
                ctx.restoreGState()
            }
            ctx.draw(seal, in: Self.circle(51))
            return
        }

        switch style {
        case .goldFu, .brocadeXi:
            drawFrame(in: ctx, bounds: bounds)
        case .plumXi:
            for sign: CGFloat in [-1, 1] {
                ctx.saveGState()
                ctx.scaleBy(x: sign, y: sign)
                ctx.translateBy(x: -w/2, y: h/2)
                ctx.draw(ornament, in: CGRect(x: 0, y: -320, width: 320, height: 320))
                ctx.restoreGState()
                ctx.draw(seal, in: Self.circle(42, x: sign*(w/2-62), y: sign*(h/2-55)))
            }
        case .jadeFu, .roseXi, .pearlXi:
            // 错落排列，四周留下完整的一枚字印。控制反差，给照片及标题留出视觉空间。
            let cols = max(1, Int(((w-106)/209).rounded()))
            let rows = max(1, Int(((h-106)/125).rounded()))
            let dx = (w-106)/CGFloat(cols), dy = (h-106)/CGFloat(rows)
            let radius: CGFloat = style == .roseXi ? 36 : 40
            if style == .roseXi {
                ctx.setAlpha(0.15)
                ctx.draw(ornament, in: CGRect(x: bounds.minX+53, y: bounds.minY+53, width: dx, height: dy*2), byTiling: true)
            }
            ctx.setAlpha(style == .jadeFu ? 0.54 : 0.51)
            for row in 0...rows {
                let y = bounds.minY + 53 + CGFloat(row)*dy
                for col in 0...cols {
                    let x = bounds.minX + 53 + CGFloat(col)*dx
                    let offset = row.isMultiple(of: 2) ? 0 : dx/2
                    if x + offset < bounds.maxX - radius {
                        if style == .pearlXi {
                            ctx.setAlpha(0.32)
                            ctx.draw(ornament, in: Self.circle(70, x: x+offset, y: y))
                            ctx.setAlpha(0.51)
                        }
                        ctx.draw(seal, in: Self.circle(radius, x: x+offset, y: y))
                    }
                    if col < cols || offset > 0 {
                        Self.floret(in: ctx, x: x+dx/2-offset, y: y, size: 11,
                                    ink: Self.color(style == .jadeFu ? 0xE9C775 : 0xB37849))
                    }
                }
            }
        default: break
        }
    }

    private static func floret(in ctx: CGContext, x: CGFloat, y: CGFloat, size: CGFloat, ink: CGColor) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        ctx.setFillColor(ink)
        for _ in 0..<6 {
            ctx.fillEllipse(in: CGRect(x: -size*0.14, y: size*0.30, width: size*0.28, height: size*0.66))
            ctx.rotate(by: .pi/3)
        }
        ctx.fillEllipse(in: circle(size*0.18))
        ctx.restoreGState()
    }

    // 回纹角花与两条金线在字印两侧收笔，边饰只占画布边沿的窄带。
    private func drawFrame(in ctx: CGContext, bounds: CGRect) {
        let x = bounds.width / 2, y = bounds.height / 2
        let gold = Self.color(0xF3C369, 0.86)
        for side: CGFloat in [-1, 1] {
            for top: CGFloat in [-1, 1] {
                ctx.saveGState()
                ctx.translateBy(x: -side*x, y: -top*y)
                ctx.scaleBy(x: side, y: top)
                ctx.setStrokeColor(gold)
                ctx.setLineWidth(1.7)
                ctx.move(to: CGPoint(x: x-44, y: 16))
                ctx.addLine(to: CGPoint(x: 16, y: 16))
                ctx.addLine(to: CGPoint(x: 16, y: y-16))
                ctx.strokePath()
                ctx.setLineWidth(0.9)
                ctx.move(to: CGPoint(x: x-55, y: 22))
                let key: [(CGFloat, CGFloat)] = [(76,22),(76,38),(60,38),(60,22),(22,22),(22,60),
                    (38,60),(38,76),(22,76),(22,y-26)]
                for (u,v) in key { ctx.addLine(to: CGPoint(x: u, y: v)) }
                ctx.strokePath()
                ctx.stroke(CGRect(x: 28, y: 28, width: 25, height: 25))
                Self.floret(in: ctx, x: 40.5, y: 40.5, size: 10, ink: gold)
                ctx.restoreGState()
            }
            Self.floret(in: ctx, x: side*(x-19), y: 0, size: 14, ink: gold)
            let cy = side*(y-51)
            drawWings(in: ctx, x: 0, y: cy)
            ctx.draw(seal, in: Self.circle(46, y: cy))
        }
    }

    private func drawWings(in ctx: CGContext, x: CGFloat, y: CGFloat) {
        for sign: CGFloat in [-1, 1] {
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: sign, y: 1)
            let ink = Self.color(0xF7CE77, 0.94)
            ctx.setStrokeColor(ink)
            ctx.setFillColor(ink)
            ctx.setLineCap(.round)
            ctx.setLineWidth(1.55)
            if style == .goldFu {
                // 如意云头与回卷的云尾。
                ctx.move(to: CGPoint(x: 52, y: -7))
                ctx.addCurve(to: CGPoint(x: 95, y: 9), control1: CGPoint(x: 72, y: -9), control2: CGPoint(x: 67, y: 9))
                ctx.addCurve(to: CGPoint(x: 85, y: -5), control1: CGPoint(x: 110, y: 14), control2: CGPoint(x: 106, y: -10))
                ctx.addCurve(to: CGPoint(x: 93, y: 1), control1: CGPoint(x: 74, y: -4), control2: CGPoint(x: 85, y: 7))
                ctx.strokePath()
                ctx.move(to: CGPoint(x: 52, y: -12))
                ctx.addCurve(to: CGPoint(x: 90, y: -11), control1: CGPoint(x: 66, y: -12), control2: CGPoint(x: 72, y: -8))
                ctx.addCurve(to: CGPoint(x: 112, y: 5), control1: CGPoint(x: 115, y: -17), control2: CGPoint(x: 116, y: -2))
                ctx.addCurve(to: CGPoint(x: 80, y: 12), control1: CGPoint(x: 114, y: 24), control2: CGPoint(x: 92, y: 26))
                ctx.addCurve(to: CGPoint(x: 51, y: 3), control1: CGPoint(x: 67, y: 18), control2: CGPoint(x: 68, y: 4))
                ctx.strokePath()
                ctx.move(to: CGPoint(x: 105, y: -12))
                ctx.addCurve(to: CGPoint(x: 192, y: -7), control1: CGPoint(x: 132, y: 10), control2: CGPoint(x: 159, y: -14))
                ctx.strokePath()
                Self.floret(in: ctx, x: 143, y: 10, size: 7, ink: ink)
            } else {
                // 双喜两侧各一条金枝，叶片沿枝梗向外生长。
                ctx.move(to: CGPoint(x: 52, y: -2))
                ctx.addCurve(to: CGPoint(x: 200, y: 1), control1: CGPoint(x: 97, y: -21), control2: CGPoint(x: 130, y: 11))
                ctx.strokePath()
                for k in 0..<6 {
                    let u = CGFloat(k)
                    let v: CGFloat = [-5, -7, -3, 1, 3, 3][k]
                    for d: CGFloat in [-1,1] {
                        ctx.saveGState()
                        ctx.translateBy(x: 61+u*18, y: v)
                        ctx.scaleBy(x: 1-0.085*u, y: d*(1-0.08*u))
                        ctx.move(to: .zero)
                        ctx.addQuadCurve(to: CGPoint(x: 18, y: 16), control: CGPoint(x: 3, y: 14))
                        ctx.addQuadCurve(to: .zero, control: CGPoint(x: 15, y: 4))
                        ctx.fillPath()
                        ctx.setFillColor(Self.color(0xFFF5BA, 0.78))
                        ctx.move(to: .zero)
                        ctx.addQuadCurve(to: CGPoint(x: 18, y: 16), control: CGPoint(x: 3, y: 14))
                        ctx.addLine(to: .zero)
                        ctx.fillPath()
                        ctx.setStrokeColor(Self.color(0xB57925, 0.91))
                        ctx.setLineWidth(0.65)
                        ctx.move(to: CGPoint(x: 2, y: 1))
                        ctx.addLine(to: CGPoint(x: 15, y: 13.4))
                        ctx.strokePath()
                        ctx.restoreGState()
                    }
                }
                Self.floret(in: ctx, x: 180, y: 13, size: 8, ink: ink)
            }
            ctx.restoreGState()
        }
    }

    private static func plumBranch(in ctx: CGContext) {
        ctx.saveGState()
        ctx.setLineCap(.round)
        let twigs: [[(CGFloat, CGFloat)]] = [
            [(-6,-155),(19,-103),(34,-94),(62,-60),(113,-48),(136,-30),(194,-33),(222,-23),(283,-12)],
            [(29,-99),(15,-69),(21,-20)], [(55,-70),(54,-38),(79,-12)], [(75,-58),(115,-71),(155,-56)],
            [(126,-38),(146,-16),(166,-10)], [(196,-33),(245,-54),(266,-45)], [(230,-21),(255,-30),(305,-23)],
            [(7,-123),(34,-156),(46,-196)], [(22,-138),(17,-185),(29,-226)]
        ]
        var random = Ink(seed: 0xC0FFEE)
        for (index, twig) in twigs.enumerated() {
            for k in 1..<twig.count {
                let a = twig[k-1], b = twig[k]
                let thickness = index == 0 ? 6 - 0.58 * CGFloat(k) : 2.4 - 0.7 * CGFloat(k)
                // 褐墨分笔生出枯枝，收笔处聚拢，笔锋之间略透纸底。
                for n in 0..<9 {
                    let bias = (random()-0.5)*thickness
                    ctx.setStrokeColor(color(n == 8 ? 0xD7964D : (n < 4 ? 0x743A25 : 0x361C20), 0.52))
                    ctx.setLineWidth(thickness * (0.13 + random()*0.24))
                    ctx.move(to: CGPoint(x: a.0+bias, y: a.1-bias))
                    ctx.addQuadCurve(to: CGPoint(x: b.0+bias/4, y: b.1-bias/4),
                                     control: CGPoint(x: (a.0+b.0)/2-2+bias, y: (a.1+b.1)/2+3-bias))
                    ctx.strokePath()
                }
            }
        }
        let flowers: [(CGFloat, CGFloat, CGFloat)] = [
            (20,-40,10),(35,-91,14),(42,-115,9),(65,-47,20),(89,-59,8),(112,-69,11),
            (114,-35,16),(143,-20,9),(174,-34,13),(216,-22,9),(240,-54,13),(266,-18,7),
            (33,-157,15),(49,-197,7),(18,-186,8),(17,-225,4),(150,-55,4),(235,-31,5)
        ]
        for (x,y,r) in flowers {
            blossom(in: ctx, x: x, y: y, radius: r, random: &random)
        }
        // 未开的花苞和三两瓣落花。
        for (x,y) in [(20,-19),(79,-12),(166,-10),(265,-46),(283,-12),(304,-23),(244,-29),
                      (185,-26),(101,-52),(83,-85),(22,-88),(47,-172),(33,-213),(58,-137),
                      (171,-85),(195,-57),(80,-170),(29,-245),(298,-46)] {
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(x), y: CGFloat(y))
            ctx.rotate(by: random()*6)
            let size = 0.72+random()*0.42
            ctx.scaleBy(x: size, y: size)
            ctx.setFillColor(color(0xA11023, 0.86))
            ctx.move(to: CGPoint(x: 1, y: -3))
            ctx.addCurve(to: CGPoint(x: -1, y: 5), control1: CGPoint(x: -2, y: -2), control2: CGPoint(x: -5, y: 4))
            ctx.addCurve(to: CGPoint(x: 1, y: -3), control1: CGPoint(x: 3, y: 6), control2: CGPoint(x: 4, y: 0))
            ctx.fillPath()
            ctx.setFillColor(color(0xFC8064, 0.82))
            ctx.fillEllipse(in: CGRect(x: -2.2, y: 0, width: 3.2, height: 4.7))
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    private static func blossom(in ctx: CGContext, x: CGFloat, y: CGFloat, radius: CGFloat, random: inout Ink) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: radius/10, y: radius/10)
        ctx.rotate(by: random() * .pi)
        let red = random() < 0.68
        let tones = [color(0x62091E), color(red ? 0xBE1223 : 0xE34843, 0.96),
                     color(red ? 0xF7583D : 0xFF937C, 0.79), color(0xA0171F, 0.77)]
        guard let wash = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                     colors: tones as CFArray, locations: [0, 0.5, 0.94, 1]) else { return }
        for _ in 0..<5 {
            ctx.rotate(by: .pi*2/5)
            ctx.saveGState()
            ctx.scaleBy(x: 0.86+random()*0.23, y: 0.82+random()*0.28)
            let petal = CGMutablePath()
            petal.move(to: .zero)
            petal.addCurve(to: CGPoint(x: -0.5, y: 10), control1: CGPoint(x: -5, y: 1), control2: CGPoint(x: -7, y: 11))
            petal.addCurve(to: .zero, control1: CGPoint(x: 4.8, y: 12), control2: CGPoint(x: 6.8, y: 3))
            ctx.addPath(petal)
            ctx.clip()
            ctx.drawRadialGradient(wash, startCenter: .zero, startRadius: 0, endCenter: .zero,
                                   endRadius: 10.6, options: .drawsAfterEndLocation)
            for _ in 0..<14 {
                ctx.setStrokeColor(color(random() < 0.52 ? 0x73071A : 0xFFCCC0, 0.14))
                ctx.setLineWidth(0.1+random()*0.45)
                ctx.move(to: CGPoint(x: 0, y: 1))
                ctx.addLine(to: CGPoint(x: random()*10-5, y: random()*7+4))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
        ctx.setFillColor(color(0x560D20, 0.92))
        ctx.fillEllipse(in: circle(1.8))
        ctx.setStrokeColor(color(0xFFE6AC, 0.92))
        ctx.setLineWidth(0.17)
        for _ in 0..<16 {
            ctx.rotate(by: .pi/8)
            let r = 2.1+random()*2.2
            ctx.move(to: .zero)
            ctx.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: 0.48, y: r/2))
            ctx.strokePath()
            ctx.setFillColor(color(random() < 0.45 ? 0xFFC04D : 0xFFF0B9))
            ctx.fillEllipse(in: circle(0.24+random()*0.18, y: r))
        }
    }
}
