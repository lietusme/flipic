import AppKit

/// --localizationtest <预期语言>。实际使用的语言由 test_app.sh 的 -AppleLanguages 决定。
/// 检查 AppKit 面板的属性，不弹出文件选择器，也不启动全屏播放。
enum LocalizationSelfTest {
    static func run(expected: String) -> Never {
        let main = Bundle.main
        guard main.localizations.contains(expected) else { print("L10N FAIL unknown language"); exit(1) }
        var failures = 0, checks = 0
        func check(_ ok: Bool, _ label: String) {
            checks += 1
            if !ok { failures += 1; print("L10N FAIL \(label)") }
        }
        func read(_ table: String, _ lang: String) -> [String: String] {
            let file = main.resourceURL!.appendingPathComponent("\(lang).lproj/\(table).strings")
            if let data = try? Data(contentsOf: file),
               let strings = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] {
                return strings
            }
            check(false, "cannot read \(file.lastPathComponent) (\(lang))")
            return [:]
        }

        let language = main.preferredLocalizations.first ?? ""
        check(language == expected, "preferred \(language), expected \(expected)")
        let strings = read("Localizable", expected)
        let en = read("Localizable", "en")
        for (key, english) in en {
            let actual = L10n.t(key, "missing")
            check(actual == AppInfo.branded(strings[key] ?? english), key)
        }
        for key in ["about.wechat", "feedback.wechat", "feedback.wechatCopy", "si.message"] {
            check(L10n.optional(key) == strings[key], "optional \(key)")
        }
        for (key, value) in read("InfoPlist", expected) {
            check(main.localizedString(forKey: key, value: nil, table: "InfoPlist") == value, key)
        }

        let panel = ViewerViewController.makeOpenFolderPanel(directory: nil)
        check(panel.canChooseFiles && panel.canChooseDirectories && !panel.allowsMultipleSelection, "selection")
        check(panel.message == (strings["open.folderOrImage"] ?? en["open.folderOrImage"]), "open")
        print("L10N open=\(panel.message ?? "")")
        func verify(_ text: String, _ key: String) {
            let template = strings[key] ?? en[key] ?? ""
            check(text == String(format: template, 7) && text.contains("7"), key)
            print("L10N \(key)=\(text)")
        }
        verify(ViewerViewController.slideshowStatus(seconds: 7), "msg.slideshowOnN")
        // 不显示窗口。用真实标题栏检查起始边距不会随窗宽增长（含系统 RTL 布局）。
        let probe = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 510),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
        func leadingInset(_ width: CGFloat) -> CGFloat? {
            probe.setContentSize(NSSize(width: width, height: 510))
            probe.contentView?.layoutSubtreeIfNeeded()
            return probe.contentView?.titlebarButtonInsets?.leading
        }
        let narrow = leadingInset(640), wide = leadingInset(960)
        check(narrow != nil && wide != nil && abs((narrow ?? 0) - (wide ?? 0)) < 1, "titlebar leading inset")
        #if FLIPIC_PRO
        verify(WorkbenchViewController.slideshowStatus(seconds: 7), "wb.slideshowOn")
        if WorkbenchStore.isIsolated {
            let center = WorkbenchCenterController()
            probe.contentViewController = center
            let message = WorkbenchViewController.slideshowStatus(seconds: 10)
            center.flash(message)
            for width: CGFloat in [440, 394, 278, 560] {
                probe.setContentSize(NSSize(width: width, height: 510))
                center.view.layoutSubtreeIfNeeded()
                let frame = center.debugFlashFrame
                check(frame.width > 0 && frame.minX >= 0 && frame.maxX <= width && center.debugLastFlash == message,
                      "workbench slideshow at \(Int(width)) pt")
            }
        }
        #endif
        print("L10N summary language=\(language) checks=\(checks) failures=\(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
