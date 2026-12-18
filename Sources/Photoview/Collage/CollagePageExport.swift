import AppKit

extension CollageWindowController {
    /// 多页导出：每页一个文件，写进所选文件夹，文件名「<名称>-01.png」。格式、倍率、透明背景沿用导出面板的选择。
    func writeMultiPageExport(to dst: URL, options: CollageExportPanel) {
        let targets = options.targetPages
        guard targets.count > 1, options.validSize else { return }
        let format = options.format
        let scale = options.scale
        let scope = options.pageOutputScope
        let folder = dst.deletingLastPathComponent()
        let stem = dst.deletingPathExtension().lastPathComponent
        let width = max(2, String(pages.pageCount).count)
        let files = targets.map {
            folder.appendingPathComponent(stem + "-" + String(format: "%0\(width)d", $0.number) + "." + format.fileExtension)
        }
        var missing = [URL]()
        for page in targets {
            for url in CollageRenderer.missingSourceURLs(in: page.state, scope: scope) where !missing.contains(url) { missing.append(url) }
        }
        guard missing.isEmpty else { showMissingSourceToast(missing); return }

        let existing = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        let run = { [weak self] in
            guard let self else { return }
            self.runMultiPageExport(targets: targets, files: files, folder: folder, format: format, scale: scale, scope: scope)
        }
        guard !existing.isEmpty, let win = window else { run(); return }
        let alert = NSAlert()
        alert.messageText = L10n.f("collage.pages.replaceTitle", "文件夹里已有 %d 个同名文件", existing.count)
        alert.informativeText = L10n.f("collage.pages.replaceInfo", "「%@」等文件会被替换。", existing[0].lastPathComponent)
        alert.addButton(withTitle: L10n.t("collage.pages.replace", "替换"))
        alert.addButton(withTitle: L10n.t("alert.cancel", "取消"))
        alert.beginSheetModal(for: win) { response in
            if response == .alertFirstButtonReturn { run() }
        }
    }

    private func runMultiPageExport(targets: [CollagePageManager.ExportPage], files: [URL], folder: URL,
                                    format: CollageRenderer.ExportFormat, scale: CGFloat, scope: CollageRenderer.OutputScope) {
        exportBtn.isEnabled = false
        let total = targets.count
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failed: [CollagePageManager.ExportPage] = []
            for (i, page) in targets.enumerated() {
                let ok = autoreleasepool { () -> Bool in
                    guard let cg = CollageRenderer.renderFinalCGImage(state: page.state, highResScale: scale, scope: scope) else { return false }
                    return CollageRenderer.write(cgImage: cg, to: files[i], format: format)
                }
                if !ok { failed.append(page); NSLog("PAGES export page %d failed", page.number) }
                DispatchQueue.main.async {
                    self?.showToast(L10n.f("collage.pages.exporting", "正在导出 %d / %d", i + 1, total), progress: i + 1 < total)
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.exportBtn.isEnabled = true
                if failed.isEmpty {
                    CollageDestinations.remember(files[0])
                    self.showToast(L10n.f("collage.pages.exported", "已导出 %d 页到「%@」", total, folder.lastPathComponent))
                } else {
                    self.showToast(L10n.f("collage.pages.exportFailed", "有 %d 页导出失败：%@", failed.count, failed[0].title))
                }
            }
        }
    }
}
