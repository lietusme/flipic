import AppKit

/// 导出到文件夹时「导出哪些文件」的选择：全部 / 只要 RAW / 只要 JPG（非 RAW 的静态图）。
/// 可选的格式不写死，从要导出的文件里现数；是不是 RAW 一律问 CleanupUnit.isRaw（全 App 唯一的 RAW 判断）。
/// 看图窗口和工作台共用这一份：选择、面板控件、挑文件的算法都在这里，不依赖 Pro 的任何符号。
struct ExportFileChoice: Equatable {
    enum Mode: String { case all, raw, still }
    var mode: Mode = .all
    /// 取消勾选的扩展名（小写）。没记录过的新扩展名默认勾上，不会悄悄漏掉新机型的格式
    var excluded: Set<String> = []
    /// 只要 RAW 时带上同名 .xmp
    var withXmp = true

    private static let modeKey = "exportFiles.mode"
    private static let excludedKey = "exportFiles.excluded"
    private static let xmpKey = "exportFiles.withXmp"

    static var saved: ExportFileChoice {
        get {
            let d = UserDefaults.standard
            var c = ExportFileChoice()
            c.mode = Mode(rawValue: d.string(forKey: modeKey) ?? "") ?? .all
            c.excluded = Set(d.stringArray(forKey: excludedKey) ?? [])
            c.withXmp = d.object(forKey: xmpKey) as? Bool ?? true
            return c
        }
        set {
            let d = UserDefaults.standard
            d.set(newValue.mode.rawValue, forKey: modeKey)
            d.set(newValue.excluded.sorted(), forKey: excludedKey)
            d.set(newValue.withXmp, forKey: xmpKey)
        }
    }
}

enum ExportFiles {
    struct Format: Equatable {
        let ext: String      // 小写
        let count: Int
        let isRaw: Bool
    }

    struct Formats: Equatable {
        var raw: [Format] = []
        var still: [Format] = []
    }

    /// 一次挑选的结果
    struct Plan {
        /// 要导出的文件（附属文件由 transferBatch 按 include 再决定）
        let files: [URL]
        /// 一个文件都没选中的照片张数（同名的 RAW + JPG 算一张）
        let skipped: Int
        /// 要导出的照片张数
        let photos: Int
        /// 作用在同名 .xmp 和附属文件上的筛子；nil 表示照旧全带
        let include: ((URL) -> Bool)?
    }

    /// 静态图（不是视频，也不是 RAW）
    static func isStill(_ url: URL) -> Bool { !Video.isVideo(url) && !CleanupUnit.isRaw(url) }

    /// 从这些文件里数出现过的格式，按张数从多到少
    static func formats(in files: [URL]) -> Formats {
        var counts: [String: Int] = [:]
        var raws = Set<String>()
        for u in files where !Video.isVideo(u) {
            let e = u.pathExtension.lowercased()
            guard !e.isEmpty else { continue }
            counts[e, default: 0] += 1
            if CleanupUnit.isRaw(u) { raws.insert(e) }
        }
        func sorted(_ isRaw: Bool) -> [Format] {
            counts.filter { raws.contains($0.key) == isRaw }
                .map { Format(ext: $0.key, count: $0.value, isRaw: isRaw) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0.ext < $1.ext }
        }
        return Formats(raw: sorted(true), still: sorted(false))
    }

    private static func stem(_ u: URL) -> String { u.deletingPathExtension().path.lowercased() }

    static func plan(_ files: [URL], _ c: ExportFileChoice) -> Plan {
        if c.mode == .all {
            return Plan(files: files, skipped: 0, photos: Set(files.map(stem)).count, include: nil)
        }
        let wantRaw = c.mode == .raw
        let chosen = files.filter { u in
            guard !Video.isVideo(u) else { return false }
            return CleanupUnit.isRaw(u) == wantRaw && !c.excluded.contains(u.pathExtension.lowercased())
        }
        var all = Set<String>()
        for u in files where !Video.isVideo(u) { all.insert(stem(u)) }
        let kept = Set(chosen.map(stem))
        let withXmp = c.withXmp
        // 勾选的照片已在 chosen 中。只允许所选的 XMP 附带导出，避免实况 MOV
        // 或「关联文件」设置把取消勾选的同名照片也移走。
        let include: (URL) -> Bool = { f in
            wantRaw && withXmp && f.pathExtension.lowercased() == "xmp"
        }
        return Plan(files: chosen, skipped: all.subtracting(kept).count, photos: kept.count, include: include)
    }

    // MARK: - 相机品牌（只是显示用的提示，不决定能不能导出）

    static func brand(_ ext: String) -> String? {
        switch ext.lowercased() {
        case "cr2", "cr3", "crw": return L10n.t("brand.canon", "佳能")
        case "arw", "srf", "sr2": return L10n.t("brand.sony", "索尼")
        case "nef", "nrw": return L10n.t("brand.nikon", "尼康")
        case "raf": return L10n.t("brand.fujifilm", "富士")
        case "rw2": return L10n.t("brand.panasonic", "松下")
        case "orf": return L10n.t("brand.olympus", "奥林巴斯")
        case "pef": return L10n.t("brand.pentax", "宾得")
        case "dng": return L10n.t("brand.dng", "通用")
        case "3fr", "fff": return L10n.t("brand.hasselblad", "哈苏")
        case "iiq": return L10n.t("brand.phaseone", "飞思")
        case "x3f": return L10n.t("brand.sigma", "适马")
        case "rwl": return L10n.t("brand.leica", "徕卡")
        case "srw": return L10n.t("brand.samsung", "三星")
        default: return nil
        }
    }

    static func number(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// 「CR3 · 佳能」；没有品牌提示的只有大写扩展名
    static func title(_ ext: String) -> String {
        let up = ext.uppercased()
        guard let b = brand(ext) else { return up }
        return "\(up) · \(b)"
    }
}

/// 导出面板下面的控件：复制 / 移动，加上「导出哪些文件」。看图窗口和工作台共用
final class ExportFilesAccessory: NSObject, NSOpenSavePanelDelegate {
    let view = NSStackView()
    private(set) var choice: ExportFileChoice
    private(set) var isMove: Bool
    private var formats: ExportFiles.Formats
    private(set) var files: [URL]
    private let scopes: [FolderExportScope]
    let scopePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    var onChange: (() -> Void)?
    var scope: FolderExportScope? {
        let index = scopePicker.indexOfSelectedItem
        return scopes.indices.contains(index) ? scopes[index] : nil
    }
    private let copyButton: NSButton
    private let moveButton: NSButton
    private var modeButtons: [(ExportFileChoice.Mode, NSButton)] = []
    private let detail = NSStackView()

    init(files: [URL], moves: Bool, choice: ExportFileChoice = .saved,
         scopes: [FolderExportScope] = [], initial: FolderExportScope.Kind = .current) {
        self.scopes = scopes
        self.files = files
        self.formats = ExportFiles.formats(in: files)
        self.choice = choice
        self.isMove = moves
        copyButton = NSButton(radioButtonWithTitle: L10n.t("exp.f.copy", "复制（原文件留在这里）"), target: nil, action: nil)
        moveButton = NSButton(radioButtonWithTitle: L10n.t("exp.f.move", "移动（从这里移走）"), target: nil, action: nil)
        super.init()
        copyButton.state = moves ? .off : .on
        moveButton.state = moves ? .on : .off
        // 同一个 action 才会互斥
        for b in [copyButton, moveButton] { b.target = self; b.action = #selector(moveModeChanged(_:)) }
        let moveRow = NSStackView(views: [copyButton, moveButton])
        moveRow.spacing = 18

        let label = NSTextField(labelWithString: L10n.t("exp.files.label", "文件类型"))
        var row2: [NSView] = [label]
        for (m, key, fb) in [(ExportFileChoice.Mode.all, "exp.files.all", "全部"),
                             (.raw, "exp.files.raw", "只要 RAW"),
                             (.still, "exp.files.still", "只要 JPG")] {
            let b = NSButton(radioButtonWithTitle: L10n.t(key, fb), target: self, action: #selector(fileModeChanged(_:)))
            b.state = choice.mode == m ? .on : .off
            modeButtons.append((m, b))
            row2.append(b)
        }
        let modeRow = NSStackView(views: row2)
        modeRow.spacing = 14

        detail.orientation = .vertical
        detail.alignment = .leading
        detail.spacing = 5
        detail.edgeInsets = NSEdgeInsets(top: 0, left: 22, bottom: 0, right: 0)

        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 9
        view.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        if !scopes.isEmpty {
            let title = L10n.t("exp.scope.label", "导出范围")
            let label = NSTextField(labelWithString: title)
            scopePicker.setAccessibilityLabel(title)
            scopePicker.addItems(withTitles: scopes.map(\.title))
            scopePicker.selectItem(at: scopes.firstIndex { $0.kind == initial } ?? 0)
            scopePicker.toolTip = scope?.title
            scopePicker.cell?.lineBreakMode = .byTruncatingMiddle
            scopePicker.widthAnchor.constraint(equalToConstant: 292).isActive = true
            scopePicker.target = self
            scopePicker.action = #selector(scopeChanged)
            let scopeRow = NSStackView(views: [label, scopePicker])
            scopeRow.spacing = 12
            view.addArrangedSubview(scopeRow)
        }
        for row in [moveRow, modeRow, detail] { view.addArrangedSubview(row) }
        view.translatesAutoresizingMaskIntoConstraints = true
        rebuildDetail()
    }

    /// 现在的选择对应的导出计划
    var plan: ExportFiles.Plan { ExportFiles.plan(files, choice) }

    /// 选了「只要 …」却一个格式都没勾（或者根本没有这一类）：没东西可导出
    var isEmptySelection: Bool { choice.mode != .all && plan.files.isEmpty }

    /// 记住的类型在当前范围里不存在时，不能提示用户去勾一个并不存在的选项。
    private var emptyMessage: String {
        if (choice.mode == .raw && formats.raw.isEmpty) || (choice.mode == .still && formats.still.isEmpty) {
            return L10n.t("exp.files.unavailable", "当前范围内没有这种文件，请更改文件类型或导出范围。")
        }
        return L10n.t("exp.files.none", "没有可导出的文件，请至少勾选一种格式")
    }

    /// 点了「导出」：记住这次的选择
    func commit() {
        isMove = moveButton.state == .on
        ExportFileChoice.saved = choice
    }

    @objc private func scopeChanged() {
        guard let scope else { return }
        scopePicker.toolTip = scope.title
        files = scope.files()
        formats = ExportFiles.formats(in: files)
        rebuildDetail()
        onChange?()
    }

    @objc private func moveModeChanged(_ s: NSButton) {
        isMove = s === moveButton
        moveButton.state = isMove ? .on : .off
        copyButton.state = isMove ? .off : .on
        onChange?()
    }

    @objc private func fileModeChanged(_ s: NSButton) {
        if let m = modeButtons.first(where: { $0.1 === s })?.0 { choice.mode = m }
        for (m, b) in modeButtons { b.state = m == choice.mode ? .on : .off }
        rebuildDetail()
    }

    @objc private func formatToggled(_ s: NSButton) {
        guard let e = s.identifier?.rawValue else { return }
        if s.state == .on { choice.excluded.remove(e) } else { choice.excluded.insert(e) }
        rebuildDetail()
    }

    @objc private func xmpToggled(_ s: NSButton) {
        choice.withXmp = s.state == .on
        rebuildDetail()
    }

    private func rebuildDetail() {
        for v in detail.arrangedSubviews { detail.removeArrangedSubview(v); v.removeFromSuperview() }
        if choice.mode != .all {
            let list = choice.mode == .raw ? formats.raw : formats.still
            for f in list {
                let cb = NSButton(checkboxWithTitle: ExportFiles.title(f.ext), target: self, action: #selector(formatToggled(_:)))
                cb.identifier = NSUserInterfaceItemIdentifier(f.ext)
                cb.state = choice.excluded.contains(f.ext) ? .off : .on
                cb.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
                let n = NSTextField(labelWithString: (f.count == 1 ? L10n.t("exp.files.countOne", "1 张") : L10n.f("exp.files.count", "%@ 张", ExportFiles.number(f.count))))
                n.textColor = .secondaryLabelColor
                let r = NSStackView(views: [cb, n])
                r.spacing = 10
                detail.addArrangedSubview(r)
            }
            if choice.mode == .raw && !list.isEmpty {
                let x = NSButton(checkboxWithTitle: L10n.t("exp.files.xmp", "带上 .xmp（星级和标签在里面）"), target: self, action: #selector(xmpToggled(_:)))
                x.state = choice.withXmp ? .on : .off
                detail.addArrangedSubview(x)
            }
            let p = plan
            var note: String?
            var warn = false
            if p.files.isEmpty {
                note = emptyMessage
                warn = true
            } else if p.skipped > 0 {
                note = choice.mode == .raw
                    ? L10n.f("exp.files.skipRaw", "有 %d 张没有选中的 RAW，导出时会跳过", p.skipped)
                    : L10n.f("exp.files.skipStill", "有 %d 张没有选中的 JPG，导出时会跳过", p.skipped)
            }
            if let note {
                let l = NSTextField(labelWithString: note)
                l.font = .systemFont(ofSize: 12)
                l.textColor = warn ? .systemOrange : .secondaryLabelColor
                detail.addArrangedSubview(l)
            }
        }
        detail.isHidden = detail.arrangedSubviews.isEmpty
        view.layoutSubtreeIfNeeded()
        view.setFrameSize(view.fittingSize)
    }

    /// 面板上的「导出」：什么都没勾时拦下来
    func panel(_ sender: Any, validate url: URL) throws {
        guard isEmptySelection else { return }
        throw NSError(domain: "FlipicExport", code: 1, userInfo: [NSLocalizedDescriptionKey: emptyMessage])
    }

    // MARK: - 测试用

    func debugSetMode(_ m: ExportFileChoice.Mode) {
        guard let b = modeButtons.first(where: { $0.0 == m })?.1 else { return }
        fileModeChanged(b)
    }
    func debugToggle(ext: String) {
        for case let r as NSStackView in detail.arrangedSubviews {
            if let cb = r.arrangedSubviews.first as? NSButton, cb.identifier?.rawValue == ext {
                cb.state = cb.state == .on ? .off : .on
                formatToggled(cb)
            }
        }
    }
}
