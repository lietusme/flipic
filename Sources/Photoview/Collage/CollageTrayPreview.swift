import AppKit

/// 照片盒的大图预览。盖在画布区域上方，不改动画布内容；解码全部在后台完成。
final class CollageTrayPreviewView: NSView {
    var onClose: (() -> Void)?
    private(set) var url: URL?
    /// 当前显示的是否已经是高清预览（不是缩略图占位）。
    private(set) var hasFullImage = false
    private let imageView = NSImageView()
    private let caption = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "")
    private var generation = 0
    private static let queue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = 1
        return q
    }()
    static let maxPixel = 2000

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.05, alpha: 0.94).cgColor
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        for label in [caption, hint] {
            label.alignment = .center
            label.lineBreakMode = .byTruncatingMiddle
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        caption.font = .systemFont(ofSize: 13, weight: .medium)
        caption.textColor = .white
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = NSColor(white: 1, alpha: 0.55)
        hint.stringValue = L10n.t("collage.tray.previewHint", "空格或 Esc 关闭 · 左右方向键切换")
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            imageView.bottomAnchor.constraint(equalTo: caption.topAnchor, constant: -10),
            caption.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            caption.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            caption.bottomAnchor.constraint(equalTo: hint.topAnchor, constant: -3),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            hint.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.t("collage.tray.previewLabel", "照片预览"))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { onClose?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 先放缓存里已有的缩略图，再在后台解大图。快速连翻时旧请求作废。
    func show(url: URL, position: Int, total: Int) {
        self.url = url
        generation += 1
        let request = generation
        hasFullImage = false
        caption.stringValue = "\(url.lastPathComponent)   \(position) / \(total)"
        setAccessibilityValue(caption.stringValue)
        if let cg = CollageRenderer.cachedPreview(url: url, minPixel: Self.maxPixel) {
            imageView.image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            hasFullImage = true
            return
        }
        if let cg = CollageRenderer.cachedThumbnail(for: url) {
            imageView.image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        } else {
            imageView.image = nil
        }
        Self.queue.cancelAllOperations()
        Self.queue.addOperation { [weak self] in
            guard let cg = CollageRenderer.loadCGImage(url: url, maxPixel: Self.maxPixel, useCache: true) else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == request else { return }
                self.imageView.image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                self.hasFullImage = true
            }
        }
    }

    /// 后台预热前后一张，翻页时不用等。
    func prefetch(_ urls: [URL]) {
        for url in urls {
            Self.queue.addOperation {
                _ = CollageRenderer.loadCGImage(url: url, maxPixel: Self.maxPixel, useCache: true)
            }
        }
    }

    func cancel() {
        generation += 1
        Self.queue.cancelAllOperations()
        imageView.image = nil
        url = nil
    }
}
