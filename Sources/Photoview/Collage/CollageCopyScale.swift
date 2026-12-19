import AppKit

/// 复制和拖出 PNG 使用的清晰度倍数。导出面板选过的 1× / 1.5× 与复制菜单共用同一个记忆值。
enum CollageCopyScale {
    static let key = "collage.copyScale"
    static let choices: [CGFloat] = [1, 1.5, 2, 3]
    /// 剪贴板的安全像素上限，比导出文件的 1.2 亿低。常见 2160 × 3240 画布 3× 约 6300 万，刚好放得下。
    static let defaultMaxPixels: CGFloat = 64_000_000
    static let maxEdge: CGFloat = 16_000
    /// 仅供自测收紧上限。
    nonisolated(unsafe) static var maxPixelsOverride: CGFloat?
    static var maxPixels: CGFloat { maxPixelsOverride ?? defaultMaxPixels }

    static var current: CGFloat {
        get {
            let value = CGFloat(UserDefaults.standard.double(forKey: key))
            return choices.contains(value) ? value : 1
        }
        set { UserDefaults.standard.set(Double(choices.contains(newValue) ? newValue : 1), forKey: key) }
    }

    static func label(_ scale: CGFloat) -> String {
        scale == scale.rounded() ? "\(Int(scale))×" : String(format: "%.1f×", Double(scale))
    }

    struct Plan {
        let scale: CGFloat
        /// 实际输出像素。
        let size: CGSize
        /// 超过安全上限，已整体等比缩小。
        let capped: Bool
        /// 超限时传给渲染器的目标尺寸。
        let targetSize: CGSize?
    }

    /// 计算复制输出：先按倍数取真实尺寸，超过安全像素数时等比缩小。
    static func plan(state: CollageDocumentState, scope: CollageRenderer.OutputScope,
                     scale: CGFloat = CollageCopyScale.current) -> Plan? {
        let raw = CollageRenderer.outputSize(for: state, scope: scope, highResScale: scale)
        guard raw.size.width > 0, raw.size.height > 0 else { return nil }
        var size = raw.size
        var factor: CGFloat = 1
        if size.width > maxEdge { factor = min(factor, maxEdge / size.width) }
        if size.height > maxEdge { factor = min(factor, maxEdge / size.height) }
        if size.width * size.height * factor * factor > maxPixels {
            factor = min(factor, (maxPixels / (size.width * size.height)).squareRoot())
        }
        guard factor < 1 || raw.wasCapped else {
            return Plan(scale: scale, size: size, capped: false, targetSize: nil)
        }
        if factor < 1 {
            size = CGSize(width: max(1, floor(size.width * factor)), height: max(1, floor(size.height * factor)))
        }
        return Plan(scale: scale, size: size, capped: true, targetSize: size)
    }
}

extension CollageCopyScale {
    /// 复制按钮菜单里的清晰度选项，勾选当前记忆值。
    static func addMenuItems(to menu: NSMenu, target: AnyObject) {
        menu.addItem(.separator())
        let header = NSMenuItem(title: L10n.t("collage.copy.scaleHeader", "复制清晰度"), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for (index, scale) in choices.enumerated() {
            let item = NSMenuItem(title: label(scale), action: #selector(CollageWindowController.chooseCopyScale(_:)),
                                  keyEquivalent: "")
            item.target = target
            item.tag = index
            item.indentationLevel = 1
            menu.addItem(item)
        }
    }
}

extension CollageWindowController: NSMenuItemValidation {
    @objc func chooseCopyScale(_ sender: NSMenuItem) {
        guard CollageCopyScale.choices.indices.contains(sender.tag) else { return }
        CollageCopyScale.current = CollageCopyScale.choices[sender.tag]
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(chooseCopyScale(_:)) {
            item.state = CollageCopyScale.choices.indices.contains(item.tag)
                && CollageCopyScale.choices[item.tag] == CollageCopyScale.current ? .on : .off
        }
        if item.action == #selector(undo(_:)) {
            item.title = pages.nextUndoName.map { L10n.f("collage.menu.undoNamed", "撤销「%@」", $0) } ?? L10n.t("menu.undo", "撤销")
            return pages.canUndo
        }
        if item.action == #selector(redo(_:)) {
            item.title = pages.nextRedoName.map { L10n.f("collage.menu.redoNamed", "重做「%@」", $0) } ?? L10n.t("menu.redo", "重做")
            return pages.canRedo
        }
        if item.action == #selector(showApplyMasterSheet(_:)) {
            return !pages.project.masters.isEmpty && !pages.editingMaster
        }
        if item.action == #selector(toggleFinalPreview(_:)) {
            item.state = finalPreviewActive ? .on : .off
        } else if item.action == #selector(setPasteboardColor(_:)) {
            item.state = item.tag == CollagePasteboard.current.rawValue ? .on : .off
        }
        return true
    }
}
