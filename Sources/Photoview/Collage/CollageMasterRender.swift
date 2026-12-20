import AppKit

/// 模板页画在页面底色之上、页面自己的内容之下。页面底色保持默认白色时显示模板页的底；
/// 页面自己设过底色或底图就保留页面的，模板页只出内容。
extension CollageRenderer {
    static func masterShowsBackground(for page: CollageDocumentState, transparent: Bool) -> Bool {
        !transparent && page.hasDefaultBackground
    }

    /// 以「铺满」方式把模板页渲染到页面尺寸。比例不同时居中裁切，所以返回的图可能比页面大一圈。
    static func masterCoverImage(_ master: CollageDocumentState, pageSize: CGSize, withBackground: Bool,
                                 allowMissingFallback: Bool) -> CGImage? {
        let raw = canvasPixelSize(for: master)
        guard raw.width > 0, raw.height > 0, pageSize.width >= 1, pageSize.height >= 1 else { return nil }
        let factor = max(pageSize.width / raw.width, pageSize.height / raw.height)
        let target = CGSize(width: max(1, (raw.width * factor).rounded(.up)), height: max(1, (raw.height * factor).rounded(.up)))
        return renderFinalCGImage(state: master, allowMissingFallback: allowMissingFallback,
                                  scope: withBackground ? .canvas : .transparentCanvas, targetSize: target)
    }

    static func drawMasterCover(_ image: CGImage, in ctx: CGContext, rect: CGRect) {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let factor = max(rect.width / w, rect.height / h)
        let size = CGSize(width: w * factor, height: h * factor)
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                   width: size.width, height: size.height))
        ctx.restoreGState()
    }

    static func drawMasterLayer(_ layer: CollageMasterLayer, page: CollageDocumentState, in ctx: CGContext, rect: CGRect,
                                transparent: Bool, allowMissingFallback: Bool, didFailDecode: inout Bool) {
        let withBackground = masterShowsBackground(for: page, transparent: transparent)
        guard let image = masterCoverImage(visibleMaster(layer, page: page), pageSize: rect.size, withBackground: withBackground,
                                           allowMissingFallback: allowMissingFallback) else {
            if !allowMissingFallback { didFailDecode = true }
            return
        }
        drawMasterCover(image, in: ctx, rect: rect)
    }

    /// 页面连同模板页要用到、但已经不在磁盘上的文件。
    /// 去掉此页已解除锁定的图层后的模板页内容。
    static func visibleMaster(_ layer: CollageMasterLayer, page: CollageDocumentState) -> CollageDocumentState {
        guard let hidden = page.hiddenMasterItems, !hidden.isEmpty else { return layer.state }
        var master = layer.state
        let ids = Set(hidden)
        master.freeformItems.removeAll { ids.contains($0.id) }
        return master
    }

    static func missingMasterURLs(for page: CollageDocumentState, scope: OutputScope) -> [URL] {
        guard let layer = page.masterLayer else { return [] }
        let master = visibleMaster(layer, page: page)
        switch scope {
        case .selection: return []
        case .transparentCanvas: return missingSourceURLs(in: master, scope: .transparentCanvas)
        case .canvas:
            return missingSourceURLs(in: master, scope: masterShowsBackground(for: page, transparent: false) ? .canvas : .transparentCanvas)
        }
    }
}
