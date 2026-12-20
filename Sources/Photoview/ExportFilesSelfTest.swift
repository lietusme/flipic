import AppKit

/// --exportfilestest <输出目录>：导出到文件夹时「导出哪些文件」的自测。
/// 在输出目录里造一个混合 CR3 / ARW / NEF / JPG / HEIC / XMP 的文件夹，验证格式清单与张数、只要 RAW（带 / 不带 .xmp）、只要 JPG、
/// 取消勾选、跳过张数、新扩展名默认勾上、移动只动选中的文件、面板控件、看图窗口端到端，
/// 以及（Pro）工作台筛选栏的类型筛选；截图存在输出目录的 shots 里。最后一行 EXPFILES summary
enum ExportFilesSelfTest {
    /// 把一个控件放进真的窗口里按窗口号截图（离屏的 cacheDisplay 画不出按钮和文字）；窗口在自测里压在最底层
    static func snapshot(_ v: NSView, size: NSSize, to url: URL) {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .aqua)
        w.backgroundColor = .windowBackgroundColor
        w.isReleasedWhenClosed = false
        let host = NSView(frame: NSRect(origin: .zero, size: size))
        w.contentView = host
        host.addSubview(v)
        w.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        if let img = CGWindowListCreateImage(.null, [.optionIncludingWindow], CGWindowID(w.windowNumber), [.bestResolution, .boundsIgnoreFraming]),
           let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
        }
        v.removeFromSuperview()
        w.orderOut(nil)
        w.close()
    }

    static func run(outDir: String, viewer: ViewerViewController?) {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: outDir)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        let shots = root.appendingPathComponent("shots")
        try? fm.createDirectory(at: shots, withIntermediateDirectories: true)
        var failures = 0
        func log(_ s: String) { NSLog("EXPFILES %@", s) }
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            if !ok { failures += 1 }
            log("\(ok ? "PASS" : "FAIL") \(name) \(detail)")
        }
        // 恢复用户设置
        let d = UserDefaults.standard
        let savedKeys = ["exportFiles.mode", "exportFiles.excluded", "exportFiles.withXmp"]
        let savedValues = savedKeys.map { d.object(forKey: $0) }
        defer {
            for (k, v) in zip(savedKeys, savedValues) { if let v { d.set(v, forKey: k) } else { d.removeObject(forKey: k) } }
        }

        /// 造一个源文件夹：A1-A3 CR3（A1、A2 有 .xmp，A1 有同名 JPG）、B1-B2 ARW（B1 有 .xmp 和 JPG）、C1 NEF + JPG、D1 D2 只有 JPG、E1 HEIC、V1 视频
        func makeSource(_ name: String) -> URL {
            let dir = root.appendingPathComponent(name)
            try? fm.removeItem(at: dir)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for f in ["A1.CR3", "A2.CR3", "A3.CR3", "A1.xmp", "A2.xmp", "B1.ARW", "B2.ARW", "B1.xmp", "C1.NEF",
                      "A1.JPG", "B1.JPG", "C1.JPG", "D1.JPG", "D2.jpg", "E1.HEIC", "V1.MOV"] {
                try? Data("x\(f)".utf8).write(to: dir.appendingPathComponent(f))
            }
            return dir
        }
        func images(_ dir: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension.lowercased() != "xmp" }.sorted { $0.path < $1.path }
        }
        func names(_ dir: URL) -> String {
            ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted().joined(separator: ",")
        }
        func choice(_ m: ExportFileChoice.Mode, excluded: Set<String> = [], xmp: Bool = true) -> ExportFileChoice {
            var c = ExportFileChoice(); c.mode = m; c.excluded = excluded; c.withXmp = xmp; return c
        }
        func export(_ src: URL, _ c: ExportFileChoice, to name: String, move: Bool = false) -> (ExportFiles.Plan, URL) {
            let dest = root.appendingPathComponent(name)
            try? fm.removeItem(at: dest)
            let plan = ExportFiles.plan(images(src), c)
            _ = ViewerViewController.transferBatch(plan.files, to: dest, move: move, isCancelled: nil, progress: nil, include: plan.include)
            return (plan, dest)
        }

        let src = makeSource("src")
        let all = images(src)

        // 1. 格式清单与张数
        let f = ExportFiles.formats(in: all)
        check("formats raw", f.raw.map { "\($0.ext)=\($0.count)" } == ["cr3=3", "arw=2", "nef=1"], f.raw.map { "\($0.ext)=\($0.count)" }.joined(separator: ","))
        check("formats still", f.still.map { "\($0.ext)=\($0.count)" } == ["jpg=5", "heic=1"], f.still.map { "\($0.ext)=\($0.count)" }.joined(separator: ","))
        check("video not listed", !(f.raw + f.still).contains { $0.ext == "mov" })
        check("brand cr3/arw/nef/jpg", ExportFiles.brand("cr3") != nil && ExportFiles.brand("arw") != nil && ExportFiles.brand("nef") != nil && ExportFiles.brand("jpg") == nil && ExportFiles.brand("xyz") == nil)
        check("title unknown ext", ExportFiles.title("zzz") == "ZZZ")

        // 2. 全部：和以前一样，什么都带（含 .xmp、视频）
        let (pAll, dAll) = export(src, choice(.all), to: "out_all")
        check("all: everything incl xmp", names(dAll) == names(src), names(dAll))
        check("all: no filter, skipped 0", pAll.include == nil && pAll.skipped == 0)

        // 3. 只要 RAW（带 xmp）
        let (pRaw, dRaw) = export(src, choice(.raw), to: "out_raw")
        check("raw+xmp files", names(dRaw) == "A1.CR3,A1.xmp,A2.CR3,A2.xmp,A3.CR3,B1.ARW,B1.xmp,B2.ARW,C1.NEF", names(dRaw))
        check("raw skipped = D1 D2 E1", pRaw.skipped == 3 && pRaw.photos == 6, "skipped=\(pRaw.skipped) photos=\(pRaw.photos)")
        let (_, dRaw2) = export(src, choice(.raw, xmp: false), to: "out_raw_noxmp")
        check("raw without xmp", names(dRaw2) == "A1.CR3,A2.CR3,A3.CR3,B1.ARW,B2.ARW,C1.NEF", names(dRaw2))

        // 4. 只要 JPG：没有 xmp、没有 RAW
        let (pJ, dJ) = export(src, choice(.still), to: "out_jpg")
        check("jpg only", names(dJ) == "A1.JPG,B1.JPG,C1.JPG,D1.JPG,D2.jpg,E1.HEIC", names(dJ))
        check("jpg skipped = A2 A3 B2", pJ.skipped == 3, "\(pJ.skipped)")
        let (pJ2, dJ2) = export(src, choice(.still, excluded: ["heic"]), to: "out_jpg_noheic")
        check("jpg only, heic unchecked", names(dJ2) == "A1.JPG,B1.JPG,C1.JPG,D1.JPG,D2.jpg", names(dJ2))
        check("heic unchecked: skipped 4", pJ2.skipped == 4, "\(pJ2.skipped)")

        // 5. 取消勾选 CR3
        let (pNoCr3, dNoCr3) = export(src, choice(.raw, excluded: ["cr3"]), to: "out_nocr3")
        check("raw, cr3 unchecked", names(dNoCr3) == "B1.ARW,B1.xmp,B2.ARW,C1.NEF", names(dNoCr3))
        check("raw, cr3 unchecked: skipped 6", pNoCr3.skipped == 6, "\(pNoCr3.skipped)")
        let (pNone, _) = export(src, choice(.raw, excluded: ["cr3", "arw", "nef"]), to: "out_none")
        check("nothing checked -> empty plan", pNone.files.isEmpty)

        // 6. 新扩展名默认勾上；选择能存、能读
        try? Data("x".utf8).write(to: src.appendingPathComponent("F1.RWL"))
        let f2 = ExportFiles.formats(in: images(src))
        check("new ext listed", f2.raw.contains { $0.ext == "rwl" && $0.count == 1 })
        var stored = choice(.raw, excluded: ["cr3"], xmp: false)
        ExportFileChoice.saved = stored
        let back = ExportFileChoice.saved
        check("choice persisted", back == stored)
        let (_, dNew) = export(src, back, to: "out_newext")
        check("new ext not skipped by saved choice", names(dNew).contains("F1.RWL"), names(dNew))
        stored.mode = .all
        try? fm.removeItem(at: src.appendingPathComponent("F1.RWL"))

        // 7. 移动：只动选中的文件，其余留在原处
        let mvSrc = makeSource("src_move")
        let (_, dMv) = export(mvSrc, choice(.raw), to: "out_move", move: true)
        check("move raw: dest", names(dMv) == "A1.CR3,A1.xmp,A2.CR3,A2.xmp,A3.CR3,B1.ARW,B1.xmp,B2.ARW,C1.NEF", names(dMv))
        check("move raw: source keeps jpg/heic/video", names(mvSrc) == "A1.JPG,B1.JPG,C1.JPG,D1.JPG,D2.jpg,E1.HEIC,V1.MOV", names(mvSrc))
        let mvSrc2 = makeSource("src_move2")
        _ = export(mvSrc2, choice(.raw, xmp: false), to: "out_move2", move: true)
        check("move raw no xmp: xmp stays", names(mvSrc2).contains("A1.xmp") && names(mvSrc2).contains("B1.xmp") && !names(mvSrc2).contains("CR3"), names(mvSrc2))
        let mvSrc3 = makeSource("src_move3")
        try? Data("live".utf8).write(to: mvSrc3.appendingPathComponent("A1.MOV"))
        _ = export(mvSrc3, choice(.still), to: "out_move3", move: true)
        check("move jpg: raw, xmp and matching mov stay", names(mvSrc3) == "A1.CR3,A1.MOV,A1.xmp,A2.CR3,A2.xmp,A3.CR3,B1.ARW,B1.xmp,B2.ARW,C1.NEF,V1.MOV", names(mvSrc3))
        let linkedSrc = makeSource("src_linked")
        let linkedRaw = linkedSrc.appendingPathComponent("A1.ARW")
        try? Data("other camera".utf8).write(to: linkedRaw)
        let previousLinks = ViewerViewController.linkedFiles
        ViewerViewController.linkedFiles = { $0.lastPathComponent == "A1.CR3" ? [linkedRaw] : [] }
        let (_, linkedDest) = export(linkedSrc, choice(.raw, excluded: ["arw"]), to: "out_linked", move: true)
        ViewerViewController.linkedFiles = previousLinks
        check("unchecked same-name linked raw stays", fm.fileExists(atPath: linkedRaw.path)
              && !names(linkedDest).contains("ARW") && names(linkedDest).contains("A1.CR3"), names(linkedDest))
        let model = FolderModel()
        model.open(url: src)
        let rawA = src.appendingPathComponent("A1.CR3")
        let rawB = src.appendingPathComponent("B1.ARW")
        model.setHidden([rawA, rawB])
        model.removeTransferred([src.appendingPathComponent("A1.JPG")])
        check("move merged jpg reveals only its raw partner", model.hidden == [rawB]
              && model.items.contains { $0.url == rawA } && !model.items.contains { $0.url == rawB })

        // 8. 面板控件
        let acc = ExportFilesAccessory(files: all, moves: false, choice: choice(.all))
        func shot(_ v: NSView, _ name: String) {
            let size = v.fittingSize
            v.setFrameSize(size)
            v.frame.origin = .zero
            snapshot(v, size: NSSize(width: max(size.width, 460), height: size.height), to: shots.appendingPathComponent(name + ".png"))
        }
        let h0 = acc.view.frame.height
        shot(acc.view, "accessory_all")
        acc.debugSetMode(.raw)
        let hRaw = acc.view.frame.height
        check("accessory grows in raw mode", hRaw > h0, "\(h0) -> \(hRaw)")
        check("accessory raw plan counts", acc.plan.files.count == 6 && acc.plan.skipped == 3)
        shot(acc.view, "accessory_raw")
        acc.debugToggle(ext: "cr3")
        check("toggle cr3 off", acc.choice.excluded == ["cr3"] && acc.plan.files.count == 3)
        acc.debugToggle(ext: "arw"); acc.debugToggle(ext: "nef")
        check("all unchecked -> empty", acc.isEmptySelection)
        var threw = false
        do { try acc.panel(NSObject(), validate: src) } catch { threw = true }
        check("validate blocks empty selection", threw)
        shot(acc.view, "accessory_raw_none")
        acc.debugSetMode(.still)
        check("still mode ok", !acc.isEmptySelection && acc.plan.files.count == 6)
        shot(acc.view, "accessory_jpg")
        acc.debugSetMode(.all)
        check("all mode never empty", !acc.isEmptySelection)

        // 9. 看图窗口端到端（真的走 exportToFolder + 进度条 + 汇总）
        func finish() {
            #if FLIPIC_PRO
            runWorkbenchPart(root: root, shots: shots, report: check)
            #endif
            log("summary failures=\(failures)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
        }
        guard let viewer, viewer.folder.count > 0 else {
            check("viewer opened scratch folder", false)
            finish()
            return
        }
        ExportFileChoice.saved = choice(.raw, xmp: true)
        let e2e = root.appendingPathComponent("out_viewer")
        try? fm.removeItem(at: e2e)
        ViewerViewController.exportFolderMoves = false
        viewer.debugExportTarget = e2e
        viewer.beginFolderExport(preferred: .folder)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            check("viewer e2e raw+xmp", names(e2e) == "A1.CR3,A1.xmp,A2.CR3,A2.xmp,A3.CR3,B1.ARW,B1.xmp,B2.ARW,C1.NEF", names(e2e))
            viewer.debugExportTarget = nil
            finish()
        }
    }

    #if FLIPIC_PRO
    /// 工作台筛选栏的类型筛选：计数、合并显示时 RAW / JPG 的含义、17 万张的速度，以及筛选栏截图
    private static func runWorkbenchPart(root: URL, shots: URL, report: (String, Bool, String) -> Void) {
        func check(_ n: String, _ ok: Bool, _ d: String = "") { report(n, ok, d) }
        func p(_ path: String, hidden: [String] = []) -> WorkbenchPhoto {
            var w = WorkbenchPhoto(url: URL(fileURLWithPath: "/x/" + path), marked: false, rating: nil)
            w.hidden = hidden.map { URL(fileURLWithPath: "/x/" + $0) }
            return w
        }
        // 合并显示：A1 主 JPG 藏 CR3，B1 主 JPG 藏 ARW，C1 只有 JPG，D1 只有 CR3，E1 NEF + 藏 JPG
        let merged = [p("A1.JPG", hidden: ["A1.CR3"]), p("B1.JPG", hidden: ["B1.ARW"]), p("C1.JPG"), p("D1.CR3"), p("E1.NEF", hidden: ["E1.JPG"])]
        func count(_ k: WorkbenchFilter.Kind) -> Int { merged.filter { WorkbenchFilter.has($0, k) }.count }
        check("wb filter raw (merged)", count(.raw) == 4, "\(count(.raw))")
        check("wb filter jpg (merged)", count(.still) == 4, "\(count(.still))")
        check("wb filter cr3", count(.ext("cr3")) == 2, "\(count(.ext("cr3")))")
        check("wb filter any", count(.any) == 5)
        var f = WorkbenchFilter(); f.kind = .raw
        check("wb filter not empty / needs match", !f.isEmpty && f.needsPerPhotoMatch && f.matches(merged[0]) && !f.matches(merged[2]))
        f.kind = .still
        check("wb filter jpg matches D1? no", !f.matches(merged[3]))

        // 17 万张：数一遍类型、按类型筛一遍都只看内存里的扩展名
        let exts = ["CR3", "ARW", "NEF", "JPG"]
        var big: [WorkbenchPhoto] = []
        big.reserveCapacity(170_000)
        for i in 0..<170_000 { big.append(p("IMG_\(i).\(exts[i % 4])", hidden: i % 7 == 0 ? ["IMG_\(i).JPG"] : [])) }
        let vc = WorkbenchViewController()
        vc.photos = big
        let t0 = CFAbsoluteTimeGetCurrent()
        let counts = vc.typeCounts()
        let t1 = CFAbsoluteTimeGetCurrent()
        _ = vc.typeCounts()
        let t2 = CFAbsoluteTimeGetCurrent()
        var raw = WorkbenchFilter(); raw.kind = .raw
        let n = big.filter { raw.matches($0) }.count
        let t3 = CFAbsoluteTimeGetCurrent()
        check("wb 170k counts", counts.formats.count == 4 && counts.raw > 0 && n == counts.raw, "raw=\(counts.raw) still=\(counts.still) filtered=\(n)")
        check("wb 170k speed", t1 - t0 < 1.0 && t2 - t1 < 0.05 && t3 - t2 < 1.0,
              String(format: "count %.0fms cached %.2fms filter %.0fms", (t1 - t0) * 1000, (t2 - t1) * 1000, (t3 - t2) * 1000))

        // 筛选栏截图（宽、窄两种宽度）
        let vc2 = WorkbenchViewController()
        vc2.photos = merged + [p("F1.ARW"), p("G1.ARW")]
        let bar = WorkbenchFilterBar()
        let c = WorkbenchFilterBar.Counts(types: vc2.typeCounts(), marked: 12, closed: 0, blurry: 0, burstGroups: 0, burstPhotos: 0, byStar: [3, 1, 2, 4, 5, 1])
        bar.update(counts: c, scan: nil)
        check("wb bar type menu", bar.debugTypeMenu.contains("RAW (6)") && bar.debugTypeMenu.contains("CR3"), bar.debugTypeMenu)
        func barShot(_ name: String, width: CGFloat) {
            bar.frame = NSRect(x: 12, y: 10, width: width, height: 10)
            bar.layoutSubtreeIfNeeded()
            let h = bar.flowHeight(for: width)
            bar.frame = NSRect(x: 12, y: 10, width: width, height: h)
            bar.needsLayout = true
            snapshot(bar, size: NSSize(width: width + 24, height: h + 20), to: shots.appendingPathComponent(name + ".png"))
        }
        barShot("filterbar_wide", width: 560)
        barShot("filterbar_narrow", width: 300)
        bar.debugPickType(.raw)
        check("wb bar pick raw", bar.filter.kind == .raw)
        barShot("filterbar_raw_selected", width: 560)
        bar.debugPickType(.ext("arw"))
        check("wb bar pick arw", bar.filter.kind == .ext("arw") && bar.debugTypeMenu.contains("selected=ARW"), bar.debugTypeMenu)
        bar.debugPickType(.ext("jpg"))
        check("wb jpg extension distinct from group", bar.filter.kind == .ext("jpg") && bar.debugTypeMenu.contains("selected=.JPG"), bar.debugTypeMenu)
        bar.debugSet(WorkbenchFilter())
        check("wb bar reset", bar.filter.isEmpty)
    }
    #endif
}
