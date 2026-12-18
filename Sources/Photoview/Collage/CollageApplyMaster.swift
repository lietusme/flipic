import AppKit

// MARK: - 选项与页码解析

enum CollageApplyContent: Int { case clear = 0, migrate = 1 }

enum CollageApplyScope: Int { case all = 0, odd, even, specified }

struct CollageApplyOptions {
    /// 关闭时，已有模板页的页面保持原样。
    var replaceExisting = true
    var content: CollageApplyContent = .clear
    /// 打开时，把目标页面的画布尺寸改成模板页的尺寸。
    var adjustSize = false
}

/// 「1-3, 5, 8-」这样的页码描述：从 1 开始，按当前页面顺序。
enum CollagePageSpec {
    enum SpecError: Error, Equatable {
        case empty
        case invalid(String)
        case outOfRange(Int, Int)
        case reversed(String)

        var message: String {
            switch self {
            case .empty: return L10n.t("collage.applyMaster.errEmpty", "请输入页码。")
            case .invalid(let t): return L10n.f("collage.applyMaster.errInvalid", "无法识别「%@」。", t)
            case .outOfRange(let n, let total): return L10n.f("collage.applyMaster.errRange", "第 %d 页超出范围（1-%d）。", n, total)
            case .reversed(let t): return L10n.f("collage.applyMaster.errOrder", "范围「%@」的起止页顺序颠倒。", t)
            }
        }
    }

    /// 返回升序去重的 1 起始页码。
    static func parse(_ text: String, pageCount: Int) -> Result<[Int], SpecError> {
        let separators = CharacterSet(charactersIn: ",，、;；")
        let tokens = text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return .failure(.empty) }
        var set = Set<Int>()
        for token in tokens {
            let normalized = token.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
                .replacingOccurrences(of: "~", with: "-").replacingOccurrences(of: "～", with: "-")
                .replacingOccurrences(of: " ", with: "")
            let parts = normalized.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            func number(_ t: String) -> Int? { t.isEmpty || !t.allSatisfy(\.isASCII) ? nil : Int(t) }
            if parts.count == 1 {
                guard let n = number(parts[0]) else { return .failure(.invalid(token)) }
                guard n >= 1, n <= pageCount else { return .failure(.outOfRange(n, pageCount)) }
                set.insert(n)
            } else {
                let lo = parts[0].isEmpty ? 1 : number(parts[0])
                let hi = parts[1].isEmpty ? pageCount : number(parts[1])
                guard parts[0].isEmpty == false || parts[1].isEmpty == false else { return .failure(.invalid(token)) }
                guard let lo, let hi else { return .failure(.invalid(token)) }
                guard lo >= 1, lo <= pageCount else { return .failure(.outOfRange(lo, pageCount)) }
                guard hi >= 1, hi <= pageCount else { return .failure(.outOfRange(hi, pageCount)) }
                guard lo <= hi else { return .failure(.reversed(token)) }
                for n in lo...hi { set.insert(n) }
            }
        }
        return .success(set.sorted())
    }

    /// [1,2,3,5,8,9] -> "1-3, 5, 8-9"
    static func format(_ numbers: [Int]) -> String {
        let sorted = Array(Set(numbers)).sorted()
        var parts: [String] = []
        var i = 0
        while i < sorted.count {
            var j = i
            while j + 1 < sorted.count, sorted[j + 1] == sorted[j] + 1 { j += 1 }
            parts.append(j > i ? "\(sorted[i])-\(sorted[j])" : "\(sorted[i])")
            i = j + 1
        }
        return parts.joined(separator: ", ")
    }

    /// 范围解析成页码：奇偶按当前顺序里的页码（第 1、3、5 页是奇数页）。
    static func pageNumbers(scope: CollageApplyScope, specified: [Int], pageCount: Int) -> [Int] {
        let all = Array(1...max(1, pageCount)).filter { $0 <= pageCount }
        switch scope {
        case .all: return all
        case .odd: return all.filter { $0 % 2 == 1 }
        case .even: return all.filter { $0 % 2 == 0 }
        case .specified: return specified.filter { $0 >= 1 && $0 <= pageCount }.sorted()
        }
    }
}

extension CollagePageManager {
    /// 按顺序取得页面 ID。
    func pageIDs(forNumbers numbers: [Int]) -> Set<UUID> {
        Set(numbers.compactMap { project.pages.indices.contains($0 - 1) ? project.pages[$0 - 1].id : nil })
    }

    func pageNumbers(of ids: Set<UUID>) -> [Int] {
        project.pages.enumerated().filter { ids.contains($1.id) }.map { $0.offset + 1 }
    }

    /// 打开「应用模板页…」面板。pageIDs 是预填的页面；masterID 是预选的模板页（模板页右键进入时给出）。
    func presentApplyMasterSheet(masterID: UUID? = nil, pageIDs: Set<UUID>? = nil) {
        guard !project.masters.isEmpty, let window = c.window else { return }
        applySheet?.dismiss()
        let sheet = CollageApplyMasterSheet(manager: self, masterID: masterID, pageIDs: pageIDs ?? selection)
        applySheet = sheet
        sheet.present(on: window)
    }
}

extension CollageWindowController {
    @objc func showApplyMasterSheet(_ sender: Any?) {
        pages.presentApplyMasterSheet()
    }
}

// MARK: - 面板

final class CollageApplyMasterSheet: NSObject, NSTextFieldDelegate {
    private enum Key {
        static let master = "collage.applyMaster.master"
        static let scope = "collage.applyMaster.scope"
        static let replace = "collage.applyMaster.replace"
        static let content = "collage.applyMaster.content"
        static let adjust = "collage.applyMaster.adjust"
        static var all: [String] { [master, scope, replace, content, adjust] }
    }

    /// 测试复位用：清掉记住的选择。
    static func forgetChoices() { Key.all.forEach { UserDefaults.standard.removeObject(forKey: $0) } }

    unowned let manager: CollagePageManager
    let panel: NSPanel
    let masterPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let scopePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let pagesField = NSTextField()
    let errorLabel = NSTextField(labelWithString: "")
    let replaceCheck = NSButton(checkboxWithTitle: L10n.t("collage.applyMaster.replace", "替换现有"), target: nil, action: nil)
    let contentSeg = NSSegmentedControl(labels: [L10n.t("collage.applyMaster.clear", "清除"), L10n.t("collage.applyMaster.migrate", "迁移")],
                                        trackingMode: .selectOne, target: nil, action: nil)
    let adjustSeg = NSSegmentedControl(labels: [L10n.t("collage.pages.noneMaster", "无"), L10n.t("collage.applyMaster.size", "大小")],
                                       trackingMode: .selectOne, target: nil, action: nil)
    let cancelButton = NSButton(title: L10n.t("alert.cancel", "取消"), target: nil, action: nil)
    let okButton = NSButton(title: L10n.t("collage.applyMaster.ok", "确定"), target: nil, action: nil)
    private var masterIDs: [UUID] = []

    init(manager: CollagePageManager, masterID: UUID?, pageIDs: Set<UUID>) {
        self.manager = manager
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        super.init()
        build(preselect: masterID, pageIDs: pageIDs)
    }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.alignment = .right
        l.font = .systemFont(ofSize: 13)
        return l
    }

    private func build(preselect: UUID?, pageIDs: Set<UUID>) {
        let project = manager.project
        let defaults = UserDefaults.standard
        masterIDs = project.masters.map(\.id)
        for n in project.masters.indices { masterPopup.addItem(withTitle: project.masterTitle(at: n)) }
        masterPopup.menu?.addItem(.separator())
        masterPopup.addItem(withTitle: L10n.t("collage.pages.noneMaster", "无"))
        var masterIndex = 0
        if let preselect, let i = masterIDs.firstIndex(of: preselect) { masterIndex = i }
        else if let raw = defaults.string(forKey: Key.master) {
            if raw == "none" { masterIndex = masterIDs.count + 1 }
            else if let id = UUID(uuidString: raw), let i = masterIDs.firstIndex(of: id) { masterIndex = i }
        }
        masterPopup.selectItem(at: masterIndex)

        for key in ["collage.applyMaster.all", "collage.applyMaster.odd", "collage.applyMaster.even", "collage.applyMaster.specified"] {
            let titles = ["collage.applyMaster.all": L10n.t("collage.applyMaster.all", "所有页面"),
                          "collage.applyMaster.odd": L10n.t("collage.applyMaster.odd", "奇数页"),
                          "collage.applyMaster.even": L10n.t("collage.applyMaster.even", "偶数页"),
                          "collage.applyMaster.specified": L10n.t("collage.applyMaster.specified", "指定的页面")]
            scopePopup.addItem(withTitle: titles[key] ?? key)
        }
        let remembered = CollageApplyScope(rawValue: defaults.integer(forKey: Key.scope)) ?? .all
        scopePopup.selectItem(at: (pageIDs.count > 1 ? CollageApplyScope.specified : remembered).rawValue)
        pagesField.stringValue = CollagePageSpec.format(manager.pageNumbers(of: pageIDs))
        pagesField.placeholderString = L10n.t("collage.applyMaster.placeholder", "例如 1-3, 5, 8-")
        pagesField.delegate = self
        pagesField.setAccessibilityIdentifier("collage.applyMaster.pages")

        replaceCheck.state = (defaults.object(forKey: Key.replace) as? Bool ?? true) ? .on : .off
        contentSeg.selectedSegment = defaults.integer(forKey: Key.content) == CollageApplyContent.migrate.rawValue ? 1 : 0
        adjustSeg.selectedSegment = defaults.bool(forKey: Key.adjust) ? 1 : 0
        contentSeg.segmentStyle = .rounded
        adjustSeg.segmentStyle = .rounded

        errorLabel.font = .systemFont(ofSize: 11)
        errorLabel.textColor = .systemRed
        errorLabel.lineBreakMode = .byWordWrapping
        errorLabel.maximumNumberOfLines = 2
        errorLabel.preferredMaxLayoutWidth = 250
        errorLabel.isHidden = true

        masterPopup.target = self; masterPopup.action = #selector(controlsChanged)
        scopePopup.target = self; scopePopup.action = #selector(controlsChanged)
        cancelButton.target = self; cancelButton.action = #selector(cancel)
        cancelButton.keyEquivalent = "\u{1b}"
        okButton.target = self; okButton.action = #selector(confirm)
        okButton.keyEquivalent = "\r"
        okButton.setAccessibilityIdentifier("collage.applyMaster.ok")

        let fieldColumn = NSStackView(views: [pagesField, errorLabel])
        fieldColumn.orientation = .vertical
        fieldColumn.alignment = .leading
        fieldColumn.spacing = 4
        pagesField.translatesAutoresizingMaskIntoConstraints = false
        pagesField.widthAnchor.constraint(equalToConstant: 250).isActive = true

        let grid = NSGridView(views: [
            [label(L10n.t("collage.applyMaster.master", "模板页")), masterPopup],
            [label(L10n.t("collage.applyMaster.scope", "应用至")), scopePopup],
            [NSGridCell.emptyContentView, fieldColumn],
            [NSGridCell.emptyContentView, replaceCheck],
            [label(L10n.t("collage.applyMaster.content", "内容")), contentSeg],
            [label(L10n.t("collage.applyMaster.adjust", "调整页面")), adjustSeg],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        for row in 0..<grid.numberOfRows { grid.row(at: row).yPlacement = .center }

        let title = NSTextField(labelWithString: L10n.t("collage.pages.applyMaster", "应用模板页"))
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        let buttons = NSStackView(views: [NSView(), cancelButton, okButton])
        buttons.spacing = 10
        let root = NSStackView(views: [title, grid, buttons])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 18, right: 22)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -44).isActive = true
        let content = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        panel.contentView = content
        panel.defaultButtonCell = okButton.cell as? NSButtonCell
        panel.setContentSize(content.fittingSize)
        controlsChanged()
    }

    var noneSelected: Bool { masterPopup.indexOfSelectedItem >= masterIDs.count }
    var selectedMasterID: UUID? {
        let i = masterPopup.indexOfSelectedItem
        return masterIDs.indices.contains(i) ? masterIDs[i] : nil
    }
    var scope: CollageApplyScope { CollageApplyScope(rawValue: scopePopup.indexOfSelectedItem) ?? .all }

    /// 当前输入是否合法；非法时给出错误。
    private func evaluate() -> CollagePageSpec.SpecError? {
        guard scope == .specified else { return nil }
        if case .failure(let f) = CollagePageSpec.parse(pagesField.stringValue, pageCount: manager.pageCount) { return f }
        return nil
    }

    @objc func controlsChanged() {
        pagesField.isEnabled = scope == .specified
        adjustSeg.isEnabled = !noneSelected
        if noneSelected { adjustSeg.selectedSegment = 0 }
        let failure = evaluate()
        errorLabel.stringValue = failure?.message ?? ""
        errorLabel.isHidden = failure == nil
        okButton.isEnabled = failure == nil
        if scope == .specified, panel.isVisible { panel.makeFirstResponder(pagesField) }
    }

    func controlTextDidChange(_ obj: Notification) { controlsChanged() }

    func present(on window: NSWindow) {
        window.beginSheet(panel, completionHandler: nil)
        if scope == .specified { panel.makeFirstResponder(pagesField) }
    }

    func dismiss() {
        guard let parent = panel.sheetParent else { return }
        parent.endSheet(panel)
        panel.orderOut(nil)
        if manager.applySheet === self { manager.applySheet = nil }
    }

    @objc func cancel() { dismiss() }

    @objc func confirm() {
        guard evaluate() == nil else { return }
        let defaults = UserDefaults.standard
        defaults.set(noneSelected ? "none" : (selectedMasterID?.uuidString ?? "none"), forKey: Key.master)
        defaults.set(scope.rawValue, forKey: Key.scope)
        defaults.set(replaceCheck.state == .on, forKey: Key.replace)
        defaults.set(contentSeg.selectedSegment, forKey: Key.content)
        defaults.set(adjustSeg.selectedSegment == 1, forKey: Key.adjust)
        var specified: [Int] = []
        if scope == .specified, case .success(let numbers) = CollagePageSpec.parse(pagesField.stringValue, pageCount: manager.pageCount) {
            specified = numbers
        }
        let numbers = CollagePageSpec.pageNumbers(scope: scope, specified: specified, pageCount: manager.pageCount)
        let options = CollageApplyOptions(replaceExisting: replaceCheck.state == .on,
                                          content: contentSeg.selectedSegment == 1 ? .migrate : .clear,
                                          adjustSize: adjustSeg.selectedSegment == 1 && !noneSelected)
        let master = selectedMasterID
        let ids = manager.pageIDs(forNumbers: numbers)
        dismiss()
        if manager.applyMaster(master, to: ids, options: options) == 0 {
            manager.c.showToast(L10n.t("collage.applyMaster.toastNothing", "没有页面需要更改"))
        }
    }
}
