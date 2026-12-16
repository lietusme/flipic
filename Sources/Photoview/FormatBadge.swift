import AppKit

/// 图片格式彩色角标：按格式固定语义底色（与访达 DocIcons/*.icns 共用同一套色板），
/// 默认关闭，可在「设置 › 看图」里按需开启并调整位置与 RAW 文案形式。
enum FormatBadgeStyle {
    enum Corner: String, CaseIterable {
        case bottomLeft
        case topRight
        case bottomRight
    }

    struct Spec: Equatable {
        let text: String
        let color: NSColor
        let tooltip: String
    }

    static let enabledKey = "formatBadgeEnabled"
    static let cornerKey = "formatBadgeCorner"
    static let rawExtKey = "formatBadgeRawExt"

    /// 默认关闭，保持极简无打扰看图体验
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// 大图角标位置：默认左下角（与胶片条角标一致，自然避开顶部导航与右上快捷按钮）
    static var corner: Corner {
        get {
            UserDefaults.standard.string(forKey: cornerKey).flatMap(Corner.init(rawValue:)) ?? .bottomLeft
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: cornerKey) }
    }

    /// RAW 角标文案：true 显示具体后缀（ARW / CR3 / DNG），false 统一显示 RAW
    static var rawShowsExtension: Bool {
        get {
            if UserDefaults.standard.object(forKey: rawExtKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: rawExtKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: rawExtKey) }
    }

    // 与 Resources/DocIcons/*.icns 完全一致的 9 色语义色板（暗/亮底均高可读、低刺眼）
    static let jpgColor  = NSColor(calibratedRed: 38.0 / 255.0,  green: 108.0 / 255.0, blue: 212.0 / 255.0, alpha: 1)
    static let pngColor  = NSColor(calibratedRed: 24.0 / 255.0,  green: 142.0 / 255.0, blue: 92.0 / 255.0,  alpha: 1)
    static let heicColor = NSColor(calibratedRed: 126.0 / 255.0, green: 76.0 / 255.0,  blue: 202.0 / 255.0, alpha: 1)
    static let webpColor = NSColor(calibratedRed: 14.0 / 255.0,  green: 138.0 / 255.0, blue: 156.0 / 255.0, alpha: 1)
    static let avifColor = NSColor(calibratedRed: 18.0 / 255.0,  green: 152.0 / 255.0, blue: 142.0 / 255.0, alpha: 1)
    static let jxlColor  = NSColor(calibratedRed: 12.0 / 255.0,  green: 116.0 / 255.0, blue: 146.0 / 255.0, alpha: 1)
    static let rawColor  = NSColor(calibratedRed: 204.0 / 255.0, green: 112.0 / 255.0, blue: 12.0 / 255.0,  alpha: 1)
    static let psdColor  = NSColor(calibratedRed: 38.0 / 255.0,  green: 66.0 / 255.0,  blue: 172.0 / 255.0, alpha: 1)
    static let gifColor  = NSColor(calibratedRed: 206.0 / 255.0, green: 66.0 / 255.0,  blue: 108.0 / 255.0, alpha: 1)
    static let icnsColor = NSColor(calibratedRed: 154.0 / 255.0, green: 68.0 / 255.0,  blue: 158.0 / 255.0, alpha: 1)
    static let icoColor  = NSColor(calibratedRed: 184.0 / 255.0, green: 86.0 / 255.0,  blue: 52.0 / 255.0,  alpha: 1)
    static let bmpColor  = NSColor(calibratedRed: 75.0 / 255.0,  green: 110.0 / 255.0, blue: 140.0 / 255.0, alpha: 1)
    static let jp2Color  = NSColor(calibratedRed: 61.0 / 255.0,  green: 90.0 / 255.0,  blue: 153.0 / 255.0, alpha: 1)
    static let tgaColor  = NSColor(calibratedRed: 91.0 / 255.0,  green: 138.0 / 255.0, blue: 60.0 / 255.0,  alpha: 1)
    static let exrColor  = NSColor(calibratedRed: 168.0 / 255.0, green: 114.0 / 255.0, blue: 30.0 / 255.0,  alpha: 1)
    static let hdrColor  = NSColor(calibratedRed: 196.0 / 255.0, green: 99.0 / 255.0,  blue: 28.0 / 255.0,  alpha: 1)
    static let movColor  = NSColor(calibratedRed: 186.0 / 255.0, green: 56.0 / 255.0,  blue: 56.0 / 255.0,  alpha: 1)
    static let miscColor = NSColor(calibratedRed: 88.0 / 255.0,  green: 98.0 / 255.0,  blue: 114.0 / 255.0, alpha: 1)

    static func resolve(url: URL, hiddenPartners: [URL] = [], compact: Bool = false) -> Spec? {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return nil }
        let up = ext.uppercased()

        let rawKind = RawFormatKind.classify(url: url, hiddenPartners: hiddenPartners)
        if rawKind.isCurrentRaw {
            let label = rawShowsExtension ? up : "RAW"
            return Spec(text: label, color: rawColor, tooltip: L10n.f("tip.rawFormat", "RAW 原片（.%@）", up))
        }
        if rawKind == .pairShowingJpg {
            let label = compact ? "R+J" : "RAW+JPG"
            return Spec(text: label, color: rawColor, tooltip: L10n.t("tip.switchPair", "点击切换看 JPG / RAW"))
        }

        switch ext {
        case "jpg", "jpeg", "jpe":
            return Spec(text: "JPG", color: jpgColor, tooltip: "JPEG")
        case "png":
            return Spec(text: "PNG", color: pngColor, tooltip: "PNG")
        case "heic":
            return Spec(text: "HEIC", color: heicColor, tooltip: "HEIC")
        case "heif":
            return Spec(text: "HEIF", color: heicColor, tooltip: "HEIF")
        case "webp":
            return Spec(text: "WEBP", color: webpColor, tooltip: "WebP")
        case "avif":
            return Spec(text: "AVIF", color: avifColor, tooltip: "AVIF")
        case "jxl":
            return Spec(text: "JXL", color: jxlColor, tooltip: "JPEG XL")
        case "psd":
            return Spec(text: "PSD", color: psdColor, tooltip: "Photoshop PSD")
        case "gif":
            return Spec(text: "GIF", color: gifColor, tooltip: "GIF")
        case "icns":
            return Spec(text: "ICNS", color: icnsColor, tooltip: "Apple Icon (ICNS)")
        case "ico":
            return Spec(text: "ICO", color: icoColor, tooltip: "Icon (ICO)")
        case "bmp":
            return Spec(text: "BMP", color: bmpColor, tooltip: "BMP")
        case "jp2":
            return Spec(text: "JP2", color: jp2Color, tooltip: "JPEG 2000")
        case "tga":
            return Spec(text: "TGA", color: tgaColor, tooltip: "TGA")
        case "exr":
            return Spec(text: "EXR", color: exrColor, tooltip: "OpenEXR")
        case "hdr":
            return Spec(text: "HDR", color: hdrColor, tooltip: "Radiance HDR")
        case "mp4", "mov", "m4v":
            return Spec(text: up, color: movColor, tooltip: up)
        case "tif", "tiff":
            return Spec(text: "TIFF", color: miscColor, tooltip: "TIFF")
        default:
            let short = String(up.prefix(5))
            return Spec(text: short, color: miscColor, tooltip: up)
        }
    }
}

/// 看图窗口大图角落的格式彩色胶囊角标（方案 A：macOS 原生贴角圆角胶囊，亮/暗画面均高可读）
final class FormatCornerBadgeView: NSView {
    private let label = NSTextField(labelWithString: "")
    private(set) var currentSpec: FormatBadgeStyle.Spec?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        shadow = {
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.42)
            s.shadowBlurRadius = 5
            s.shadowOffset = NSSize(width: 0, height: -1.5)
            return s
        }()

        label.font = .systemFont(ofSize: 11.5, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byClipping
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 3.5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3.5),
        ])
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(url: URL?, hiddenPartners: [URL] = []) {
        guard let url, let spec = FormatBadgeStyle.resolve(url: url, hiddenPartners: hiddenPartners, compact: false) else {
            currentSpec = nil
            label.stringValue = ""
            toolTip = nil
            return
        }
        currentSpec = spec
        label.stringValue = spec.text
        toolTip = spec.tooltip
        layer?.backgroundColor = spec.color.withAlphaComponent(0.92).cgColor
        invalidateIntrinsicContentSize()
    }

    var text: String { isHidden ? "" : label.stringValue }

    override var intrinsicContentSize: NSSize {
        guard currentSpec != nil else { return .zero }
        let s = label.intrinsicContentSize
        return NSSize(width: ceil(s.width) + 18, height: ceil(s.height) + 7)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

#if DEBUG
extension ViewerViewController {
    func runFormatBadgeTest(outDir: String) {
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        let savedEnabled = UserDefaults.standard.object(forKey: FormatBadgeStyle.enabledKey)
        let savedCorner = UserDefaults.standard.object(forKey: FormatBadgeStyle.cornerKey)
        let savedRawExt = UserDefaults.standard.object(forKey: FormatBadgeStyle.rawExtKey)
        func restore() {
            if let v = savedEnabled { UserDefaults.standard.set(v, forKey: FormatBadgeStyle.enabledKey) } else { UserDefaults.standard.removeObject(forKey: FormatBadgeStyle.enabledKey) }
            if let v = savedCorner { UserDefaults.standard.set(v, forKey: FormatBadgeStyle.cornerKey) } else { UserDefaults.standard.removeObject(forKey: FormatBadgeStyle.cornerKey) }
            if let v = savedRawExt { UserDefaults.standard.set(v, forKey: FormatBadgeStyle.rawExtKey) } else { UserDefaults.standard.removeObject(forKey: FormatBadgeStyle.rawExtKey) }
        }
        var checks = 0, failures = 0
        func assertCheck(_ cond: Bool, _ msg: String) {
            checks += 1
            if !cond { failures += 1; print("FORMATBADGE FAIL: \(msg)") } else { print("FORMATBADGE PASS: \(msg)") }
            fflush(stdout)
        }
        func snap(_ name: String) {
            guard let w = view.window else { return }
            w.layoutIfNeeded()
            if let img = CGWindowListCreateImage(.null, [.optionIncludingWindow], CGWindowID(w.windowNumber), [.bestResolution, .boundsIgnoreFraming]),
               let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(outDir)/\(name).png") as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, img, nil)
                CGImageDestinationFinalize(dest)
            }
        }

        // 1. Default OFF
        FormatBadgeStyle.enabled = false
        FormatBadgeStyle.corner = .bottomLeft
        FormatBadgeStyle.rawShowsExtension = true
        SettingsWindowController.notify("formatBadge")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            assertCheck(self.debugFormatBadgeText.isEmpty, "default OFF hides badge (got '\(self.debugFormatBadgeText)')")
            snap("01-default-off")

            // 2. Turn ON (Bottom-Left) on first photo (JPG)
            FormatBadgeStyle.enabled = true
            SettingsWindowController.notify("formatBadge")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                assertCheck(self.debugFormatBadgeText == "JPG", "ON shows JPG badge (got '\(self.debugFormatBadgeText)')")
                assertCheck(self.debugFormatBadgeFrame.width > 20, "badge has non-zero frame \(self.debugFormatBadgeFrame)")
                snap("02-on-bottom-left-jpg")

                // 3. Step to PNG
                self.navigateForward(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    assertCheck(self.debugFormatBadgeText == "PNG", "second photo shows PNG badge (got '\(self.debugFormatBadgeText)')")
                    snap("03-on-bottom-left-png")

                    // 4. Mark photo -> verify badge shifts above markBadge with zero overlap
                    self.toggleMark(nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        let f = self.debugFormatBadgeFrame
                        snap("04-marked-stacked")
                        self.toggleMark(nil)

                        // 5. Switch to Top-Right on next photo (HEIC)
                        FormatBadgeStyle.corner = .topRight
                        SettingsWindowController.notify("formatBadge")
                        self.navigateForward(nil)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            let f2 = self.debugFormatBadgeFrame
                            assertCheck(self.debugFormatBadgeText == "HEIC", "third photo shows HEIC badge (got '\(self.debugFormatBadgeText)')")
                            assertCheck(f2.minX > f.maxX && f2.minY > f.maxY, "topRight frame \(f2) moved above & right of bottomLeft \(f)")
                            snap("05-on-top-right-heic")

                            print("FORMATBADGE summary checks=\(checks) failures=\(failures)")
                            fflush(stdout)
                            restore()
                            NSApp.terminate(nil)
                        }
                    }
                }
            }
        }
    }
}
#endif
