import AppKit

extension CollageSelfTest {
    /// 每个 verifyXxx 开始前调用：把编辑器拉回一个已知的干净状态，前面的测试留下什么都不影响后面。
    /// 持久化的偏好（复制清晰度、画布外背景）也在这里还原到出厂默认，测试副本的 UserDefaults 会跨次运行保留。
    static func resetCollageTestState(_ ctrl: CollageWindowController, _ urls: [URL]) {
        let canvas = ctrl.canvasView
        // 偏好回到默认：新装的复制清晰度是 1×，画布外是深色。
        UserDefaults.standard.removeObject(forKey: CollageCopyScale.key)
        CollageCopyScale.maxPixelsOverride = nil
        CollagePasteboard.current = .dark
        CollageApplyMasterSheet.forgetChoices()
        // 浮层和模式。
        ctrl.closeCanvasTextEditor(refocusCanvas: false)
        canvas.isPreviewingFinal = false
        canvas.hideChromeForSnapshot = false
        canvas.isEditingContent = false
        canvas.endSpacePan()
        if ctrl.trayDock.isPreviewOpen { ctrl.trayDock.closePreview() }
        // 单页干净文档：重新装入照片会回到一页、清空撤销历史。
        if !urls.isEmpty {
            ctrl.present(photoURLs: urls)
        }
        // 组合编辑、选择、缩放、焦点。
        var guardCount = 0
        while ctrl.editingGroupID != nil, guardCount < 8 { ctrl.exitGroupEdit(); guardCount += 1 }
        ctrl.selectFreeformItems(ids: [])
        canvas.fitCanvasToWindow()
        ctrl.window?.makeFirstResponder(canvas)
        ctrl.window?.layoutIfNeeded()
    }
}
