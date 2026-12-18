import AppKit
import Foundation

/// 「应用模板页…」面板：页码解析、奇偶/指定范围、替换现有、清除与迁移、调整页面大小、一步撤销、右键快捷项，以及面板截图。
extension CollageSelfTest {
    @MainActor private static func amSpin(_ t: TimeInterval = 0.12) async {
        try? await Task.sleep(nanoseconds: UInt64(t * 1_000_000_000))
    }

    @MainActor static func verifyApplyMaster(_ ctrl: CollageWindowController, _ urls: [URL], _ out: URL) async {
        guard let window = ctrl.window, urls.count >= 9 else { check(false, "ApplyMaster: fixtures"); return }
        let pages = ctrl.pages
        let lang = (Locale.preferredLanguages.first ?? "xx").replacingOccurrences(of: "-", with: "_")
        window.setContentSize(NSSize(width: 1320, height: 840))

        // ---- 1. 页码解析 ----
        func ok(_ text: String, _ n: Int) -> [Int]? { if case .success(let v) = CollagePageSpec.parse(text, pageCount: n) { return v }; return nil }
        func fail(_ text: String, _ n: Int) -> CollagePageSpec.SpecError? { if case .failure(let f) = CollagePageSpec.parse(text, pageCount: n) { return f }; return nil }
        check(ok("1-3, 5, 8-", 10) == [1, 2, 3, 5, 8, 9, 10], "ApplyMaster spec: '1-3, 5, 8-' on 10 pages")
        check(ok(" 2 - 4 ,3，6 ", 6) == [2, 3, 4, 6] && ok("-3", 6) == [1, 2, 3] && ok("1,,2", 6) == [1, 2] && ok("5-", 6) == [5, 6],
              "ApplyMaster spec: spaces, full-width comma, open ends, duplicates, empty items")
        check(fail("", 6) == .empty && fail("  , ", 6) == .empty, "ApplyMaster spec: empty input is an error")
        check(fail("abc", 6) == .invalid("abc") && fail("1-x", 6) == .invalid("1-x") && fail("-", 6) == .invalid("-") && fail("1.5", 6) == .invalid("1.5"),
              "ApplyMaster spec: non-numbers are invalid")
        check(fail("0", 6) == .outOfRange(0, 6) && fail("7", 6) == .outOfRange(7, 6) && fail("2-9", 6) == .outOfRange(9, 6) && fail("8-", 6) == .outOfRange(8, 6),
              "ApplyMaster spec: out of range")
        check(fail("5-2", 6) == .reversed("5-2"), "ApplyMaster spec: reversed range")
        check(!(fail("9", 6)?.message ?? "").isEmpty, "ApplyMaster spec: error has a message")
        check(CollagePageSpec.format([1, 2, 3, 5, 8, 9]) == "1-3, 5, 8-9" && CollagePageSpec.format([4]) == "4" && CollagePageSpec.format([]) == "",
              "ApplyMaster spec: format")
        check(CollagePageSpec.pageNumbers(scope: .odd, specified: [], pageCount: 6) == [1, 3, 5]
              && CollagePageSpec.pageNumbers(scope: .even, specified: [], pageCount: 6) == [2, 4, 6]
              && CollagePageSpec.pageNumbers(scope: .all, specified: [], pageCount: 4) == [1, 2, 3, 4]
              && CollagePageSpec.pageNumbers(scope: .specified, specified: [5, 2], pageCount: 6) == [2, 5]
              && CollagePageSpec.pageNumbers(scope: .odd, specified: [], pageCount: 1) == [1]
              && CollagePageSpec.pageNumbers(scope: .even, specified: [], pageCount: 1).isEmpty, "ApplyMaster spec: scopes by page number")

        // ---- 2. 搭建：6 页 + 模板页 A、B ----
        ctrl.present(photoURLs: Array(urls.prefix(6)))
        ctrl.switchMode(to: .freeform)
        await amSpin(0.3)
        for _ in 0..<5 { pages.addPage() }
        await amSpin()
        let ids = pages.project.pages.map(\.id)
        check(ids.count == 6, "ApplyMaster: six pages")
        func newMaster(_ color: String, _ frame: CGRect, _ url: URL) -> UUID {
            pages.newMaster()
            var m = ctrl.state
            m.background = .solid(color)
            m.choseSolidColor = true
            var decor = CollageItem(url: url, frame: frame)
            decor.imageAspect = CollageRenderer.imageAspect(for: url)
            m.freeformItems = [decor]
            m.photoSlots = []
            ctrl.commitState(m, actionName: "master")
            let id = pages.currentID
            pages.leaveMaster()
            return id
        }
        let A = newMaster("#336699", CGRect(x: 0.08, y: 0.08, width: 0.34, height: 0.26), urls[7])
        let B = newMaster("#1F2A36", CGRect(x: 0.5, y: 0.6, width: 0.3, height: 0.2), urls[8])
        let decorA = pages.project.entry(A)!.state.freeformItems[0].id
        func links() -> [UUID?] { pages.project.pages.map(\.masterID) }
        func sheet(master: UUID? = nil, pageIDs: Set<UUID>? = nil) -> CollageApplyMasterSheet? {
            pages.presentApplyMasterSheet(masterID: master, pageIDs: pageIDs)
            return pages.applySheet
        }
        func choose(_ s: CollageApplyMasterSheet, master: Int = 0, scope: CollageApplyScope, text: String? = nil) {
            s.masterPopup.selectItem(at: master)
            s.scopePopup.selectItem(at: scope.rawValue)
            if let text { s.pagesField.stringValue = text }
            s.controlsChanged()
            if text != nil { s.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: s.pagesField)) }
        }
        pages.select(ids[0])
        await amSpin()

        // ---- 3. 面板默认值 ----
        guard let s0 = sheet() else { check(false, "ApplyMaster: sheet opens"); return }
        check(s0.panel.sheetParent === window && s0.masterPopup.numberOfItems == 4 && s0.masterPopup.indexOfSelectedItem == 0,
              "ApplyMaster sheet: opens as a sheet; popup lists both masters, a separator and None")
        check(s0.scope == .all && s0.replaceCheck.state == .on && s0.contentSeg.selectedSegment == 0 && s0.adjustSeg.selectedSegment == 0,
              "ApplyMaster sheet: defaults are all pages, replace on, clear, no adjustment")
        NSLog("AMDBG field=%@ enabled=%d ok=%d key=%@ sel=%@", s0.pagesField.stringValue, s0.pagesField.isEnabled ? 1 : 0, s0.okButton.isEnabled ? 1 : 0, s0.okButton.keyEquivalent, "\(pages.pageNumbers(of: pages.selection))")
        check(s0.pagesField.stringValue == "1" && !s0.pagesField.isEnabled && s0.okButton.isEnabled && s0.panel.defaultButtonCell === s0.okButton.cell, "ApplyMaster sheet: field prefilled with the selected page, disabled unless specified; OK is the default button")
        s0.masterPopup.selectItem(at: 3)
        s0.controlsChanged()
        check(s0.noneSelected && !s0.adjustSeg.isEnabled, "ApplyMaster sheet: choosing None disables page adjustment")
        s0.cancel()
        await amSpin(0.2)
        check(pages.applySheet == nil && window.attachedSheet == nil && links().allSatisfy { $0 == nil }, "ApplyMaster sheet: cancel changes nothing")

        // 多选默认指定的页面。
        pages.select(ids[1])
        pages.select(ids[2], toggle: true)
        pages.select(ids[4], toggle: true)
        if let s = sheet() {
            check(s.scope == .specified && s.pagesField.stringValue == "2-3, 5" && s.pagesField.isEnabled,
                  "ApplyMaster sheet: several selected pages default to Specified Pages with the list prefilled")
            s.cancel()
            await amSpin(0.2)
        } else { check(false, "ApplyMaster sheet: multi-select open") }
        pages.select(ids[0])

        // ---- 4. 范围：奇数 / 偶数 / 指定 / 全部，一步撤销 ----
        let untouched = pages.project.pages
        if let s = sheet() {
            choose(s, scope: .odd)
            s.confirm()
            await amSpin(0.2)
            check(links() == [A, nil, A, nil, A, nil], "ApplyMaster scope: odd pages by number")
            ctrl.performUndo()
            await amSpin(0.2)
            check(pages.project.pages == untouched, "ApplyMaster scope: one undo restores everything")
            ctrl.performRedo()
            await amSpin(0.2)
            check(links() == [A, nil, A, nil, A, nil], "ApplyMaster scope: redo applies again")
            ctrl.performUndo()
        } else { check(false, "ApplyMaster scope: open") }
        if let s = sheet() {
            choose(s, master: 1, scope: .even)
            s.confirm()
            await amSpin(0.2)
            check(links() == [nil, B, nil, B, nil, B], "ApplyMaster scope: even pages with the second master")
            ctrl.performUndo()
        } else { check(false, "ApplyMaster scope: even open") }
        if let s = sheet() {
            choose(s, scope: .specified, text: "2, 4-5")
            s.confirm()
            await amSpin(0.2)
            check(links() == [nil, A, nil, A, A, nil], "ApplyMaster scope: specified pages")
            ctrl.performUndo()
        } else { check(false, "ApplyMaster scope: specified open") }
        if let s = sheet() {
            choose(s, scope: .specified, text: "9")
            check(!s.okButton.isEnabled && !s.errorLabel.isHidden && !s.errorLabel.stringValue.isEmpty, "ApplyMaster sheet: invalid page list shows an inline error and disables OK")
            s.confirm()
            check(links().allSatisfy { $0 == nil } && pages.applySheet === s, "ApplyMaster sheet: confirm is ignored while the list is invalid")
            choose(s, scope: .specified, text: "")
            check(!s.okButton.isEnabled && !s.errorLabel.isHidden, "ApplyMaster sheet: empty list is an error")
            choose(s, scope: .specified, text: "1-3")
            check(s.okButton.isEnabled && s.errorLabel.isHidden, "ApplyMaster sheet: error clears once the list is valid")
            s.cancel()
            await amSpin(0.2)
        } else { check(false, "ApplyMaster scope: invalid open") }
        if let s = sheet() {
            choose(s, scope: .all)
            s.confirm()
            await amSpin(0.2)
            check(links().allSatisfy { $0 == A }, "ApplyMaster scope: all pages")
            ctrl.performUndo()
        }

        // ---- 5. 替换现有 ----
        pages.applyMaster(A, to: [ids[0], ids[2], ids[4]])
        let withA = pages.project.pages
        if let s = sheet() {
            s.replaceCheck.state = .off
            choose(s, master: 1, scope: .all)
            s.confirm()
            await amSpin(0.2)
            check(links() == [A, B, A, B, A, B], "ApplyMaster replace off: pages that already have a master keep it")
            ctrl.performUndo()
            check(pages.project.pages == withA, "ApplyMaster replace off: undo")
        } else { check(false, "ApplyMaster replace: open") }
        if let s = sheet() {
            check(s.replaceCheck.state == .off && s.masterPopup.indexOfSelectedItem == 1 && s.scope == .all,
                  "ApplyMaster sheet: last choices are remembered (master, replace, scope)")
            s.replaceCheck.state = .on
            choose(s, master: 1, scope: .all)
            s.confirm()
            await amSpin(0.2)
            check(links().allSatisfy { $0 == B }, "ApplyMaster replace on: every page switches")
            ctrl.performUndo()
        }
        if let s = sheet() {
            check(s.replaceCheck.state == .on, "ApplyMaster sheet: replace choice remembered as on")
            s.replaceCheck.state = .off
            choose(s, master: 3, scope: .all)
            s.confirm()
            await amSpin(0.2)
            check(links() == [A, nil, A, nil, A, nil], "ApplyMaster None with replace off: pages with a master keep it")
        }
        if let s = sheet() {
            s.replaceCheck.state = .on
            choose(s, master: 3, scope: .all)
            s.confirm()
            await amSpin(0.2)
            check(links().allSatisfy { $0 == nil }, "ApplyMaster None with replace on: removes every master")
            ctrl.performUndo()
        }
        pages.applyMaster(nil, to: Set(ids))
        let undoDepthMark = pages.canUndo
        check(undoDepthMark, "ApplyMaster: fixture reset to no masters")
        CollageApplyMasterSheet.forgetChoices()

        // ---- 6. 清除 vs 迁移 ----
        func makeOverride(on page: UUID) async -> CollageItem? {
            pages.applyMaster(A, to: [page])
            pages.select(page)
            await amSpin(0.3)
            pages.overrideMasterItem(decorA)
            await amSpin(0.2)
            return ctrl.state.freeformItems.first
        }
        // 当前页上：清除。
        guard let local = await makeOverride(on: ids[1]) else { check(false, "ApplyMaster content: override fixture"); return }
        NSLog("AMDBG override mode=%@ layer=%d items=%d hidden=%@", "\(ctrl.state.mode)", ctrl.state.masterLayer == nil ? 0 : 1, ctrl.state.freeformItems.count, "\(String(describing: ctrl.state.hiddenMasterItems))")
        check(local.masterSourceID == decorA && ctrl.state.hiddenMasterItems == [decorA], "ApplyMaster content: fixture page has an overridden master item")
        var movedState = ctrl.state
        movedState.freeformItems[0].frame.origin = CGPoint(x: 0.55, y: 0.45)
        ctrl.commitState(movedState, actionName: "move override")
        let movedItem = ctrl.state.freeformItems[0]
        let beforeSwap = pages.project.pages
        pages.applyMaster(B, to: [ids[1]])
        await amSpin(0.3)
        check(ctrl.state.freeformItems.isEmpty && ctrl.state.hiddenMasterItems == nil && pages.masterID(of: ids[1]) == B,
              "ApplyMaster content: Clear drops the overridden items (current page)")
        ctrl.performUndo()
        await amSpin(0.2)
        check(pages.project.pages == beforeSwap, "ApplyMaster content: Clear is one undo")
        // 迁移（经面板）。
        if let s = sheet() {
            s.contentSeg.selectedSegment = 1
            choose(s, master: 1, scope: .specified, text: "2")
            s.confirm()
            await amSpin(0.3)
            let kept = ctrl.state.freeformItems
            check(pages.masterID(of: ids[1]) == B && kept.count == 1 && kept[0].masterSourceID == nil && kept[0].frame == movedItem.frame
                  && kept[0].url == movedItem.url && kept[0].id == movedItem.id, "ApplyMaster content: Migrate keeps the item as a normal page item, same place and content")
            check(ctrl.state.hiddenMasterItems == nil && !ctrl.state.photoSlots.isEmpty, "ApplyMaster content: Migrate hides nothing of the new master and keeps the photo slot")
            if let layer = ctrl.state.masterLayer {
                let visible = CollageRenderer.visibleMaster(layer, page: ctrl.state)
                check(visible.freeformItems.count == layer.state.freeformItems.count && !visible.freeformItems.isEmpty,
                      "ApplyMaster content: the new master is fully visible on the page")
            } else { check(false, "ApplyMaster content: new master layer present") }
            check(!ctrl.undoStack.contains { $0.freeformItems.contains { $0.masterSourceID != nil } },
                  "ApplyMaster content: page history holds no stale master references after Migrate")
            // 之后改模板页：迁移过来的图层不动，新模板页完整显示。
            pages.switchTo(B)
            await amSpin(0.2)
            var edited = ctrl.state
            edited.freeformItems[0].frame = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
            edited.background = .solid("#223344")
            ctrl.commitState(edited, actionName: "edit B")
            pages.leaveMaster()
            pages.select(ids[1])
            await amSpin(0.3)
            let after = ctrl.state.freeformItems
            check(after.count == 1 && after[0] == kept[0] && ctrl.state.hiddenMasterItems == nil,
                  "ApplyMaster content: migrated item is unchanged when the master is edited later")
            if let layer = ctrl.state.masterLayer {
                let visible = CollageRenderer.visibleMaster(layer, page: ctrl.state)
                check(visible.freeformItems.first?.frame == CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2) && visible.background == .solid("#223344"),
                      "ApplyMaster content: the edited master shows through on the migrated page")
            } else { check(false, "ApplyMaster content: layer after edit") }
        } else { check(false, "ApplyMaster content: Migrate open") }
        // 非当前页上：清除与迁移。
        pages.applyMaster(nil, to: Set(ids))
        guard await makeOverride(on: ids[2]) != nil else { check(false, "ApplyMaster content: second override fixture"); return }
        pages.select(ids[5])
        await amSpin(0.2)
        let off = pages.project.entry(ids[2])!.state
        check(off.freeformItems.count == 1 && off.hiddenMasterItems == [decorA], "ApplyMaster content: off-screen page has the override")
        pages.applyMaster(B, to: [ids[2]], options: CollageApplyOptions(replaceExisting: true, content: .clear, adjustSize: false))
        let cleared = pages.project.entry(ids[2])!.state
        check(cleared.freeformItems.isEmpty && cleared.hiddenMasterItems == nil, "ApplyMaster content: Clear on a page that is not open")
        ctrl.performUndo()
        pages.applyMaster(B, to: [ids[2]], options: CollageApplyOptions(replaceExisting: true, content: .migrate, adjustSize: false))
        let migrated = pages.project.entry(ids[2])!.state
        check(migrated.freeformItems.count == 1 && migrated.freeformItems[0].masterSourceID == nil && migrated.hiddenMasterItems == nil
              && migrated.freeformItems[0].frame == off.freeformItems[0].frame, "ApplyMaster content: Migrate on a page that is not open")
        pages.applyMaster(nil, to: [ids[2]], options: CollageApplyOptions(replaceExisting: true, content: .migrate, adjustSize: false))
        check(pages.project.entry(ids[2])!.state.freeformItems.count == 1 && pages.masterID(of: ids[2]) == nil,
              "ApplyMaster content: Migrate also works when the master is removed")
        pages.applyMaster(nil, to: Set(ids))

        // ---- 7. 调整页面：大小 ----
        pages.switchTo(A)
        await amSpin(0.2)
        var wide = ctrl.state
        wide.canvasPreset = .r16x9
        ctrl.commitState(wide, actionName: "master ratio")
        pages.leaveMaster()
        await amSpin(0.2)
        pages.select(ids[0])
        await amSpin(0.2)
        let sizeBase = ctrl.state.canvasPreset
        check(sizeBase != .r16x9 && pages.project.pages.allSatisfy { $0.state.canvasPreset == sizeBase }, "ApplyMaster size: fixture pages keep their own ratio")
        let framesBefore = pages.project.pages.map { $0.state.freeformItems.map(\.frame) }
        let beforeSize = pages.project.pages
        if let s = sheet() {
            s.adjustSeg.selectedSegment = 1
            choose(s, master: 0, scope: .specified, text: "1-2")
            s.confirm()
            await amSpin(0.3)
            let presets = pages.project.pages.map { $0.state.canvasPreset }
            check(presets[0] == .r16x9 && presets[1] == .r16x9 && presets[2...].allSatisfy { $0 == sizeBase }, "ApplyMaster size: target pages take the master's ratio, others keep theirs")
            check(ctrl.state.canvasPreset == .r16x9 && CollageRenderer.canvasPixelSize(for: ctrl.state) == CGSize(width: 3200, height: 1800),
                  "ApplyMaster size: the open page switches to the master's output size")
            check(pages.project.pages.map { $0.state.freeformItems.map(\.frame) } == framesBefore, "ApplyMaster size: items keep their relative layout")
            check(links()[0] == A && links()[1] == A && links()[2] == nil, "ApplyMaster size: master linked on the targets")
            ctrl.performUndo()
            await amSpin(0.2)
            check(pages.project.pages == beforeSize && ctrl.state.canvasPreset == sizeBase, "ApplyMaster size: one undo restores ratio and links")
        } else { check(false, "ApplyMaster size: open") }
        // 大小选「无」：比例不变。
        pages.applyMaster(A, to: Set(ids))
        check(pages.project.pages.allSatisfy { $0.state.canvasPreset == sizeBase }, "ApplyMaster size: adjustment None keeps the page ratio")
        // 已经是该模板页的页面也能单独调整大小。
        let n = pages.applyMaster(A, to: Set(ids), options: CollageApplyOptions(replaceExisting: true, content: .clear, adjustSize: true))
        check(n == 6 && pages.project.pages.allSatisfy { $0.state.canvasPreset == .r16x9 }, "ApplyMaster size: resizes pages that already use the master")
        check(pages.applyMaster(A, to: Set(ids), options: CollageApplyOptions(replaceExisting: true, content: .clear, adjustSize: true)) == 0,
              "ApplyMaster: nothing to change records no undo step and reports 0")
        pages.applyMaster(nil, to: Set(ids))
        ctrl.performUndo()
        ctrl.performUndo()
        pages.switchTo(A)
        await amSpin(0.2)
        var narrow = ctrl.state
        narrow.canvasPreset = sizeBase
        ctrl.commitState(narrow, actionName: "master ratio back")
        pages.leaveMaster()
        pages.applyMaster(nil, to: Set(ids))
        pages.select(ids[0])
        await amSpin(0.2)

        // ---- 8. 右键快捷项仍然可用，并能打开面板 ----
        guard let strip = pages.strip else { check(false, "ApplyMaster menu: strip present"); return }
        func fire(_ item: NSMenuItem) { if let action = item.action { _ = NSApp.sendAction(action, to: item.target, from: item) } }
        let menu = strip.menuForTest(pages:[ids[1], ids[3]])
        let applyTitle = L10n.t("collage.pages.applyMaster", "应用模板页")
        let applyAllTitle = L10n.t("collage.pages.applyAll", "应用到所有页面")
        let dialogTitle = L10n.t("collage.applyMaster.menu", "应用模板页…")
        if let sub = menu.items.first(where: { $0.title == applyTitle })?.submenu, let first = sub.items.first {
            fire(first)
            check(links() == [nil, A, nil, A, nil, nil], "ApplyMaster menu: quick 'Apply Master > A' still applies to the selected pages")
            ctrl.performUndo()
        } else { check(false, "ApplyMaster menu: quick submenu") }
        if let sub = menu.items.first(where: { $0.title == applyAllTitle })?.submenu, sub.items.count >= 2 {
            fire(sub.items[1])
            check(links().allSatisfy { $0 == B }, "ApplyMaster menu: quick 'Apply to All Pages > B' still applies to every page")
            fire(sub.items[sub.items.count - 1])
            check(links().allSatisfy { $0 == nil }, "ApplyMaster menu: quick 'Apply to All Pages > None' removes every master")
            ctrl.performUndo()
            ctrl.performUndo()
        } else { check(false, "ApplyMaster menu: quick all submenu") }
        check(links().allSatisfy { $0 == nil }, "ApplyMaster menu: quick paths undo cleanly")
        pages.select(ids[1])
        pages.select(ids[3], toggle: true)
        let menu2 = strip.menuForTest(pages:pages.selection)
        if let item = menu2.items.first(where: { $0.title == dialogTitle }) {
            fire(item)
            await amSpin(0.2)
            check(pages.applySheet != nil && pages.applySheet?.scope == .specified && pages.applySheet?.pagesField.stringValue == "2, 4",
                  "ApplyMaster menu: page right-click opens the sheet with the selected pages")
            pages.applySheet?.cancel()
            await amSpin(0.2)
        } else { check(false, "ApplyMaster menu: page menu has the sheet item") }
        if let item = strip.menuForTest(master:B).items.first(where: { $0.title == dialogTitle }) {
            fire(item)
            await amSpin(0.2)
            check(pages.applySheet?.selectedMasterID == B, "ApplyMaster menu: master right-click opens the sheet with that master selected")
            pages.applySheet?.cancel()
            await amSpin(0.2)
        } else { check(false, "ApplyMaster menu: master menu has the sheet item") }
        ctrl.showApplyMasterSheet(nil)
        await amSpin(0.2)
        check(pages.applySheet != nil && ctrl.validateMenuItem(NSMenuItem(title: "", action: #selector(CollageWindowController.showApplyMasterSheet(_:)), keyEquivalent: "")),
              "ApplyMaster menu: the menu command opens the sheet")
        pages.applySheet?.cancel()
        await amSpin(0.2)

        // ---- 9. 面板截图 ----
        pages.select(ids[1])
        pages.select(ids[2], toggle: true)
        pages.select(ids[4], toggle: true)
        if let s = sheet() {
            s.contentSeg.selectedSegment = 1
            s.adjustSeg.selectedSegment = 1
            s.controlsChanged()
            await amSpin(0.4)
            snapshotView(s.panel.contentView!, to: out.appendingPathComponent("apply-master-sheet-\(lang).png"))
            choose(s, scope: .specified, text: "2-3, 12")
            await amSpin(0.2)
            snapshotView(s.panel.contentView!, to: out.appendingPathComponent("apply-master-sheet-error-\(lang).png"))
            s.cancel()
            await amSpin(0.2)
        }
        pages.applyMaster(nil, to: Set(ids))
        CollageApplyMasterSheet.forgetChoices()
    }
}
