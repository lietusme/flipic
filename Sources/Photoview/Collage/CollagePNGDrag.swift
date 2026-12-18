import AppKit
import UniformTypeIdentifiers

/// 一次拖动只渲染一次。访达取临时成品文件，支持直接读取位图的软件取同一份 PNG 字节。
final class CollagePNGDrag: NSObject, NSPasteboardItemDataProvider {
    private static let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("Flipic-Selection-Drag", isDirectory: true)
    private static let lifetime: TimeInterval = 24 * 60 * 60
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    let file = directory.appendingPathComponent("Flipic-Selection-\(UUID().uuidString).png")
    private let render = BlockOperation()

    init(state: CollageDocumentState, selection: [CollageItem], onFailure: @escaping () -> Void) {
        super.init()
        let file = file
        let plan = CollageCopyScale.plan(state: state, scope: .selection(selection))
        render.addExecutionBlock {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: Self.directory, withIntermediateDirectories: true,
                                       attributes: [.posixPermissions: 0o700])
                Self.cleanExpired()
                guard let image = CollageRenderer.renderFinalCGImage(state: state, highResScale: plan?.scale ?? 1,
                                                          scope: .selection(selection), targetSize: plan?.targetSize),
                      let data = CollageRenderer.encoded(image, as: UTType.png.identifier as CFString) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try data.write(to: file, options: .withoutOverwriting)
                // 成功投放后不能立即删除，接收端可能稍后才打开文件。
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.lifetime) {
                    try? fm.removeItem(at: file)
                }
            } catch { DispatchQueue.main.async(execute: onFailure) }
        }
        Self.queue.addOperation(render)
    }

    private static func cleanExpired() {
        let fm = FileManager.default
        let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
        let cutoff = Date().addingTimeInterval(-lifetime)
        let prefix = "Flipic-Selection-"
        for url in files ?? [] where url.pathExtension == "png" && url.lastPathComponent.hasPrefix(prefix) {
            guard UUID(uuidString: String(url.deletingPathExtension().lastPathComponent.dropFirst(prefix.count))) != nil,
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true, let date = values.contentModificationDate, date < cutoff else { continue }
            try? fm.removeItem(at: url)
        }
    }

    func pasteboardItem() -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setDataProvider(self, forTypes: [.fileURL, .png])
        return item
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        render.waitUntilFinished()
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        if type == .fileURL { item.setString(file.absoluteString, forType: .fileURL) }
        if type == .png, let data = try? Data(contentsOf: file, options: .mappedIfSafe) {
            item.setData(data, forType: .png)
        }
    }

    func cancel() {
        let file = file
        Self.queue.addOperation { try? FileManager.default.removeItem(at: file) }
    }
}

/// 单独的拖出手柄，画布拖拽仍只负责移动图层。点击或键盘激活打开保存面板。
final class CollagePNGDragButton: NSButton, NSDraggingSource {
    var makeDrag: (() -> CollagePNGDrag?)?
    private var activeDrag: CollagePNGDrag?
    private var down: NSPoint?

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        down = event.locationInWindow
        highlight(true)
    }

    override func mouseUp(with event: NSEvent) {
        highlight(false)
        guard down != nil else { return }
        down = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)), let action {
            sendAction(action, to: target)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = event.locationInWindow
        guard let down, hypot(p.x - down.x, p.y - down.y) >= 4 else { return }
        self.down = nil
        highlight(false)
        guard let drag = makeDrag?() else { return }
        activeDrag = drag
        let item = NSDraggingItem(pasteboardWriter: drag.pasteboardItem())
        let point = convert(p, from: nil)
        let icon = NSWorkspace.shared.icon(for: .png)
        item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation.isEmpty { activeDrag?.cancel() }
        activeDrag = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}
