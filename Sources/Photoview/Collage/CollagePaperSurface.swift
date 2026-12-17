import AppKit

/// 细纹按短边等比平铺，整张纸的色泽、纹脉和金箔只画一次。所有坐标绑定到画布，
/// 同一张纸在侧栏、草稿、缩放预览和导出之间复用，不按导出像素数分配中间位图。
final class CollagePaperSurface {
    private let grain: CGImage
    private let wash: CGImage
    private let foil: [(CGColor, CGPath)]
    private let print: CollageFestivePrint?
    private static let cache: NSCache<NSString, CollagePaperSurface> = {
        let cache = NSCache<NSString, CollagePaperSurface>()
        cache.totalCostLimit = 56 * 1024 * 1024
        return cache
    }()
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()
    // 侧栏在改动文档时会重建。相同材质在主线程合并请求，完成后只更新仍存在的卡片。
    private static var pending = [CollagePaperStyle: [(CollagePaperSurface?) -> Void]]()

    static func prepare(_ style: CollagePaperStyle, completion: @escaping (CollagePaperSurface?) -> Void) {
        if let cached = cache.object(forKey: style.rawValue as NSString) { completion(cached); return }
        pending[style, default: []].append(completion)
        guard pending[style]?.count == 1 else { return }
        queue.addOperation {
            let surface = load(style)
            DispatchQueue.main.async {
                let callbacks = pending.removeValue(forKey: style)
                callbacks?.forEach { $0(surface) }
            }
        }
    }

    static func load(_ style: CollagePaperStyle) -> CollagePaperSurface? {
        let key = style.rawValue as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let surface = CollagePaperSurface(style) else { return nil }
        let cost = surface.grain.bytesPerRow * surface.grain.height + surface.wash.bytesPerRow * surface.wash.height
        cache.setObject(surface, forKey: key, cost: cost + (surface.print?.cost ?? 0))
        return surface
    }

    static func forPreview(_ style: CollagePaperStyle) -> CollagePaperSurface? {
        if let cached = cache.object(forKey: style.rawValue as NSString) { return cached }
        prepare(style) { surface in
            if surface != nil { CollageWindowController.shared.canvasView.needsDisplay = true }
        }
        return nil
    }

    func draw(in ctx: CGContext, rect: CGRect, swatch: Bool = false) {
        guard rect.width > 0, rect.height > 0 else { return }
        let side = max(rect.width, rect.height)
        let pitch = swatch ? rect.width * 1.65 : max(side / 16, min(rect.width, rect.height) * CGFloat(grain.width) / 2160)
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.interpolationQuality = .high
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.draw(grain, in: CGRect(x: -pitch / 2, y: -pitch / 2, width: pitch, height: pitch), byTiling: true)
        ctx.draw(wash, in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
        if !foil.isEmpty {
            // 碎金箔在输出像素上直接绘制矢量轮廓，避免色泽层放大后的小方块。
            ctx.translateBy(x: -side/2, y: -side/2)
            ctx.scaleBy(x: side/640, y: side/640)
            for (color, path) in foil {
                ctx.setFillColor(color)
                ctx.addPath(path)
                ctx.fillPath()
            }
        }
        ctx.restoreGState()
        print?.draw(in: ctx, rect: rect, swatch: swatch)
    }

    private static func bitmap(_ side: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                         bytesPerRow: side * 4, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private init?(_ style: CollagePaperStyle) {
        guard let detail = Self.bitmap(512), let tone = Self.bitmap(style == .marble ? 1280 : 640) else { return nil }
        var field = PaperField(style)
        field.drawGrain(in: detail, style: style)
        field.drawWash(in: tone, style: style)
        guard let grain = detail.makeImage(), let wash = tone.makeImage() else { return nil }
        self.grain = grain
        self.wash = wash
        switch style {
        case .gilded: foil = field.goldLeaf()
        case .goldFu, .plumXi: foil = field.goldLeaf(count: 260)
        default: foil = []
        }
        if style.isFestive {
            guard let art = CollageFestivePrint(style: style) else { return nil }
            print = art
        } else { print = nil }
    }
}

/// 固定种子的周期噪声。相邻经纬线、压纹和皮纹跨越单元边界时仍然连续。
private struct PaperField {
    private var seed: UInt64
    private var values = [Double]()

    init(_ style: CollagePaperStyle) {
        seed = style.rawValue.utf8.reduce(0x9E3779B97F4A7C15) { ($0 &* 1315423911) ^ UInt64($1) }
        values.reserveCapacity(256 * 256)
        for _ in 0..<(256 * 256) { values.append(random() - 0.5) }
    }

    @inline(__always) private mutating func random() -> Double {
        seed ^= seed << 13
        seed ^= seed >> 7
        seed ^= seed << 17
        return Double(seed & 0xffff) / 65536
    }

    @inline(__always) private func noise(_ x: Double, _ y: Double, mask: Int = 255) -> Double {
        let ix = Int(floor(x)), iy = Int(floor(y))
        let dx = x - floor(x), dy = y - floor(y)
        let u = dx * dx * (3 - 2 * dx), v = dy * dy * (3 - 2 * dy)
        let a = (iy & mask) * 256, b = ((iy + 1) & mask) * 256
        let l = ix & mask, r = (ix + 1) & mask
        return (values[a + l] * (1 - u) + values[a + r] * u) * (1 - v)
             + (values[b + l] * (1 - u) + values[b + r] * u) * v
    }

    private func clouds(_ x: Double, _ y: Double) -> Double {
        noise(x, y) + 0.53 * noise(2.1*x + 5, 2.1*y)
            + 0.28 * noise(4.3*x, 4.3*y + 9) + 0.15 * noise(8.6*x, 8.6*y)
            + 0.08 * noise(18*x, 18*y) + 0.04 * noise(37*x, 37*y)
    }

    // 皮面颗粒之间的沟槽取最近两颗种子的距离差，迎光边和背光边分别着色。
    private func leather(_ x: Double, _ y: Double) -> Double {
        let col = Int(floor(x)), row = Int(floor(y))
        var nearest = 10.0, second = 10.0, direction = 0.0
        for j in (row - 1)...(row + 1) {
            for i in (col - 1)...(col + 1) {
                let k = (j & 31) * 256 + (i & 31)
                let dx = x - Double(i) - 0.5 - values[k] * 0.85
                let dy = y - Double(j) - 0.5 - values[k + 64] * 0.85
                let dist = dx * dx + dy * dy
                if dist < nearest {
                    second = nearest
                    nearest = dist
                    direction = -(dx + dy)
                } else if dist < second { second = dist }
            }
        }
        let d = sqrt(second) - sqrt(nearest)
        let ridge = max(0, 1 - abs(d - 0.18) * 4)
        return (4 + 30 * ridge) * direction - max(0, 1 - d * 7) * 21
    }

    private func relief(_ style: CollagePaperStyle, _ x: Double, _ y: Double) -> Double {
        switch style {
        case .bookcloth:
            // 每两根纱线交替压在另一根上方，叠加不均匀的纱支和纤维。
            let u = x / 8 + noise(x/16, y/16, mask: 31) * 0.1
            let v = y / 8 + noise(x/32, y/32, mask: 15) * 0.15
            let across = (Int(floor(u)) ^ Int(floor(v))) & 1 == 0
            let thread = across ? v : u
            let crossing = across ? u : v
            let crest = sin((thread - floor(thread)) * .pi)
            let shade = sin((crossing - floor(crossing)) * .pi)
            let slub = values[Int(floor(thread)) & 63] * 12
            return 34 * (crest - 0.62) + 11 * (shade - 0.6) + slub + (across ? 4 : -4)
        case .emboss:
            // 半圆相叠的压花，按斜上方掠射光产生一明一暗的窄边。
            let row = Int(y / 32)
            let dy = 32 - y.truncatingRemainder(dividingBy: 32)
            let dx = (x + Double(row & 1) * 64).truncatingRemainder(dividingBy: 128) - 64
            let r = hypot(dx, dy)
            let alt = hypot(64 - abs(dx), dy + 32)
            let lower = hypot(dx, dy + 64)
            let radius: Double, tangent: Double
            if lower <= 72 {
                radius = lower
                tangent = dx + dy + 64
            } else if alt <= 72 {
                radius = alt
                tangent = (dx < 0 ? dx + 64 : dx - 64) + dy + 32
            } else {
                radius = r
                tangent = dx + dy
            }
            let d = radius.truncatingRemainder(dividingBy: 12)
            return (max(0, 1 - abs(d - 5) / 3) - max(0, 1 - abs(d - 8) / 3))
                * (tangent / max(1, radius) * 16 + 4)
        case .leather:
            return leather(x/16 + noise(x/4, y/4, mask: 127) * 0.16,
                           y/16 + noise(x/8, y/8, mask: 63) * 0.22)
        case .plaster, .watercolor:
            let height = noise(x/4, y/4, mask: 127)
            return 18 * (height - noise((x-1)/4, (y-1)/4, mask: 127))
        case .brocadeXi, .jadeFu, .pearlXi:
            // 斜纹缎的经线细密，纬线稍宽。以整周期跨过拼接处。
            let twill = cos((x + 2*y) * .pi / 4)
            return 4 * twill + 3 * cos(y * .pi / 2) + values[Int(y) & 255] * 5
        default:
            return noise(x/8, y/8, mask: 63) * (style == .marble ? 2 : 6)
        }
    }

    mutating func drawGrain(in ctx: CGContext, style: CollagePaperStyle) {
        guard let buf = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let base = CollageColorHex.color(style.baseHex)
        let r = Int((base.redComponent * 255).rounded())
        let g = Int((base.greenComponent * 255).rounded())
        let b = Int((base.blueComponent * 255).rounded())
        let intensity: Double = style == .marble ? 3 : (style == .kraft ? 17 : 10)
        for y in 0..<ctx.height {
            for x in 0..<ctx.width {
                let delta = Int((relief(style, Double(x), Double(y)) + (random() - 0.5) * intensity).rounded())
                let k = y * ctx.bytesPerRow + x * 4
                buf[k] = UInt8(clamping: r + delta)
                buf[k+1] = UInt8(clamping: g + delta)
                buf[k+2] = UInt8(clamping: b + delta)
                buf[k+3] = 255
            }
        }
        if style == .kraft || style == .gilded || style == .goldFu || style == .plumXi {
            ctx.setLineCap(.round)
            for _ in 0..<(style == .kraft ? 2100 : 800) {
                let x = random() * 512, y = random() * 512, angle = random() * 2 * .pi
                let length = 0.8 + pow(random(), 4) * 12
                let dx = length * cos(angle), dy = length * sin(angle)
                let light = random() > 0.55
                ctx.setStrokeColor(red: light ? 1 : 0.29, green: light ? 0.95 : 0.13,
                                   blue: light ? 0.74 : 0.02, alpha: 0.05 + random() * 0.18)
                ctx.setLineWidth(0.5 + random() * (length < 3 ? 2.4 : 0.9))
                ctx.move(to: CGPoint(x: x, y: y))
                let bend = random() * 0.32 - 0.16
                ctx.addQuadCurve(to: CGPoint(x: x + dx, y: y + dy),
                                 control: CGPoint(x: x + dx/2 - dy*bend, y: y + dy/2 + dx*bend))
                ctx.strokePath()
            }
        }
    }

    /// 色泽层是半透明颜料，保留下面的细纹。浅色来自纸白，深色按材质分别选取。
    mutating func drawWash(in ctx: CGContext, style: CollagePaperStyle) {
        guard let buf = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let ink: (Int, Int, Int)
        switch style {
        case .watercolor: ink = (52, 108, 146)
        case .marble: ink = (75, 83, 94)
        case .plaster: ink = (173, 89, 57)
        case .gilded, .goldFu: ink = (69, 8, 13)
        case .brocadeXi: ink = (47, 0, 11)
        case .jadeFu: ink = (2, 37, 34)
        case .plumXi, .roseXi: ink = (191, 87, 66)
        case .pearlXi: ink = (146, 102, 42)
        default: ink = (32, 24, 17)
        }
        for j in 0..<ctx.height {
            for i in 0..<ctx.width {
                let x = Double(i) / Double(ctx.width), y = Double(j) / Double(ctx.height)
                let t: Double
                switch style {
                case .watercolor:
                    let w = clouds(4*x, 4*y)
                    let pool = clouds(2*x + 0.48*w + 9, 2.6*y - 0.24*w) + w * 0.45
                    let edge = max(0, 1 - abs(pool - 0.1) * 18)
                    t = pool * 0.59 + edge * 0.10 + (y - x) * 0.19
                case .marble:
                    // 不同尺度的扰动使矿脉断续分叉，较浅的伴生纹沿主脉延伸。
                    let fold = clouds(2.8*x, 3.3*y)
                    let swirl = clouds(7*x + 1.1*fold, 7*y + 0.5*fold)
                    let dust = noise(193*x, 193*y) + 0.5 * noise(407*x, 407*y)
                    let v = 1.8*x + 2.7*y + 1.4*fold + 0.39*swirl + 0.016*dust
                    let d = v - v.rounded()
                    let accent = max(0, min(1, 0.46 + swirl + 0.4*fold))
                    let vein = max(0, 1 - abs(d) * 52) + 0.48 * max(0, 1 - abs(d - 0.22*swirl) * 43)
                    let cloud = max(0, 1 - abs(d) * 4) + 0.43 * max(0, 1 - abs(d + 0.14*fold) * 12)
                    t = accent * (0.18*vein + 0.11*cloud) + 0.16*swirl + 0.11*fold - 0.07
                case .plaster:
                    let plaster = clouds(6*x, 7*y)
                    let strokes = clouds(12*x + 3*y, 19*y + 1.6*plaster)
                    let ridge = max(0, 1 - abs(strokes) * 9)
                    t = 0.39 * plaster + 0.22 * strokes + 0.08 * ridge
                case .gilded, .goldFu:
                    t = clouds(4*x, 4*y) * 0.14 + hypot(x-0.38, y-0.32) * 0.33 - 0.08
                case .brocadeXi, .jadeFu, .pearlXi:
                    let fold = sin(9*x + 5*y + 0.85 * sin(6*y - 2*x))
                    let light = style == .pearlXi ? 0.16 : 0.065
                    t = 0.38 * hypot(x-0.44, y-0.38) - light + fold * 0.105 + noise(6*x, 6*y) * 0.055
                case .plumXi, .roseXi:
                    t = clouds(3*x, 3*y) * 0.10 + 0.31 * abs(x+y-1) - 0.095
                case .leather:
                    t = 0.20 * (x + y) - 0.10 + noise(5*x, 5*y) * 0.07
                default:
                    t = (noise(5*x, 5*y) + noise(20*x, 20*y) * 0.5) * 0.09 + (x+y-1) * 0.04
                }
                let k = j * ctx.bytesPerRow + i * 4
                let alpha = min(235, Int(abs(t) * 255))
                let pigment = t > 0 ? ink : (255, 255, 255)
                buf[k] = UInt8(pigment.0 * alpha / 255)
                buf[k+1] = UInt8(pigment.1 * alpha / 255)
                buf[k+2] = UInt8(pigment.2 * alpha / 255)
                buf[k+3] = UInt8(alpha)
            }
        }
    }

    // 将形状按反光色合并，缩放或平移画布时只需填充四个路径。
    mutating func goldLeaf(count: Int = 820) -> [(CGColor, CGPath)] {
        let colors = [
            CGColor(red: 0.76, green: 0.47, blue: 0.13, alpha: 0.80),
            CGColor(red: 0.95, green: 0.71, blue: 0.28, alpha: 0.92),
            CGColor(red: 1, green: 0.84, blue: 0.47, alpha: 0.92),
            CGColor(red: 1, green: 0.95, blue: 0.72, alpha: 0.90)
        ]
        let paths = colors.map { _ in CGMutablePath() }
        for _ in 0..<count {
            let x = random() * 640, y = random() * 640
            let radius = 0.32 + pow(random(), 4) * 3.2
            for _ in 0..<(1 + Int(random() * 4)) {
                let cx = x + (random()-0.5) * radius * 3.7
                let cy = y + (random()-0.5) * radius * 3.7
                let angle = random() * .pi * 2
                let shade = Int(random()*3)
                let body = paths[shade]
                let glint = paths[shade + 1]
                let count = radius < 1 ? 5 : 13
                let ratio = 0.35 + random() * 0.58
                for i in 0..<count {
                    let a = Double(i) * (.pi * 2 / Double(count))
                    let r = radius * (0.44 + 0.65 * random())
                    let u = r * cos(a), v = r * sin(a) * ratio
                    let tip = CGPoint(x: cx + cos(angle)*u - sin(angle)*v, y: cy + sin(angle)*u + cos(angle)*v)
                    if i == 0 { body.move(to: tip); glint.move(to: tip) }
                    else { body.addLine(to: tip) }
                    if i > 0 && i < count/2 { glint.addLine(to: tip) }
                }
                body.closeSubpath()
                glint.closeSubpath()
            }
        }
        return zip(colors, paths).map { ($0, $1) }
    }
}
