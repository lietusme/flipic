import Foundation

/// 组合的层级。照片的 `groupID` 指向最内层组合，`CollageGroup.parentID` 把组合串成树。
/// 对外统一按「层」操作：当前层（编辑中的组合的直接子级，或最顶层）的每个组合算一个整体。
extension CollageDocumentState {
    func groupParent(of gid: UUID) -> UUID? {
        freeformGroups.first { $0.id == gid }?.parentID
    }

    /// 从最外层到 `gid` 自己。
    func groupChain(ofGroup gid: UUID) -> [UUID] {
        var chain = [gid]
        var cur = gid
        while chain.count < 32, let p = groupParent(of: cur), !chain.contains(p) {
            chain.insert(p, at: 0)
            cur = p
        }
        return chain
    }

    /// 照片所在的全部组合，最外层在前。
    func groupChain(of item: CollageItem) -> [UUID] {
        item.groupID.map { groupChain(ofGroup: $0) } ?? []
    }

    func topGroupID(of item: CollageItem) -> UUID? {
        groupChain(of: item).first
    }

    /// `gid` 本身和它下面所有层级的组合。
    func groupSubtree(_ gid: UUID) -> Set<UUID> {
        var result: Set<UUID> = [gid]
        var frontier = [gid]
        while let g = frontier.popLast() {
            for child in freeformGroups where child.parentID == g && result.insert(child.id).inserted {
                frontier.append(child.id)
            }
        }
        return result
    }

    /// 属于该组合（含全部子组合）的照片下标，保持 z 序。
    func itemIndices(inGroup gid: UUID) -> [Int] {
        let tree = groupSubtree(gid)
        return freeformItems.indices.filter { freeformItems[$0].groupID.map(tree.contains) == true }
    }

    func itemIDs(inGroup gid: UUID) -> Set<UUID> {
        Set(itemIndices(inGroup: gid).map { freeformItems[$0].id })
    }

    /// 在「编辑中的组合 `editing`」这一层，该照片属于哪个整体：返回组合 ID，nil 表示照片自己。
    /// 不在编辑，或照片不在编辑中的组合里时，取最外层组合。
    func unitGroupID(of item: CollageItem, editing: UUID?) -> UUID? {
        let chain = groupChain(of: item)
        if let e = editing, let pos = chain.firstIndex(of: e) {
            return pos + 1 < chain.count ? chain[pos + 1] : nil
        }
        return chain.first
    }

    /// 点中某张照片时应当选中的集合（同一层的整体）。已锁定的不选。
    func unitSelection(forItemAt idx: Int, editing: UUID?) -> Set<UUID> {
        guard freeformItems.indices.contains(idx), !freeformItems[idx].isLocked else { return [] }
        let item = freeformItems[idx]
        if let gid = unitGroupID(of: item, editing: editing) {
            return Set(itemIndices(inGroup: gid).map { freeformItems[$0] }.filter { !$0.isLocked }.map(\.id))
        }
        return [item.id]
    }

    /// 选区刚好等于某个组合的全部成员时，返回其中最外层的那个组合。
    func groupMatching(selection ids: Set<UUID>) -> CollageGroup? {
        guard !ids.isEmpty else { return nil }
        let items = freeformItems.filter { ids.contains($0.id) }
        guard let first = items.first, items.count == ids.count else { return nil }
        for gid in groupChain(of: first) where itemIDs(inGroup: gid) == ids {
            return freeformGroups.first { $0.id == gid }
        }
        return nil
    }

    /// 把整个子树的参数化网格外框平移 (dx, dy)。
    mutating func shiftGroupBounds(in gid: UUID, dx: CGFloat, dy: CGFloat) {
        let tree = groupSubtree(gid)
        for i in freeformGroups.indices where tree.contains(freeformGroups[i].id) {
            freeformGroups[i].layoutMeta?.bounds.origin.x += dx
            freeformGroups[i].layoutMeta?.bounds.origin.y += dy
        }
    }
}
