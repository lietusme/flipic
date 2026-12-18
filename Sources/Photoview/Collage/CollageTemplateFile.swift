import Foundation

/// 单文件模板（.flipiclayout）。一份二进制属性列表：版式项目、模板页用到的素材、缩略图。
/// 用户的照片从不进文件：空相框只有占位地址，素材只来自模板页和底图。
struct CollageTemplateFile: Codable {
    static let magic = "flipiclayout"
    static let currentVersion = 1
    static let fileExtension = "flipiclayout"

    var magic = CollageTemplateFile.magic
    var version = CollageTemplateFile.currentVersion
    var name: String
    var created: Date
    var project: CollageProject
    /// 虚拟素材名 -> 文件内容。
    var assets: [String: Data]
    var thumbnail: Data?

    enum Failure: LocalizedError, Equatable {
        case notTemplate
        case newerVersion
        case damaged

        var errorDescription: String? {
            switch self {
            case .notTemplate: return L10n.t("tpl.err.notTemplate", "这个文件不是 Flipic Lens 的拼图模板。")
            case .newerVersion: return L10n.t("tpl.err.newer", "这个模板由更新版本的 Flipic Lens 创建。请先更新 App，再导入它。")
            case .damaged: return L10n.t("tpl.err.damaged", "这个模板文件已损坏，无法导入。")
            }
        }
    }

    /// 先只读文件头：版本比自己新就直接拒绝，不去解读也许已经变了的内容。
    private struct Header: Decodable { let magic: String; let version: Int }

    static func isSafe(assetName name: String) -> Bool {
        !name.isEmpty && name.count <= 80 && !name.hasPrefix(".")
            && name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0) }
    }

    func encoded() throws -> Data {
        try PropertyListEncoder.binary.encode(self)
    }

    static func decode(_ data: Data) throws -> CollageTemplateFile {
        guard let header = try? PropertyListDecoder().decode(Header.self, from: data), header.magic == magic else {
            throw Failure.notTemplate
        }
        guard header.version <= currentVersion else { throw Failure.newerVersion }
        guard header.version >= 1, let file = try? PropertyListDecoder().decode(CollageTemplateFile.self, from: data),
              !file.project.pages.isEmpty, file.assets.keys.allSatisfy(isSafe(assetName:)) else {
            throw Failure.damaged
        }
        // 文件里不应有任何真实路径，只有占位和虚拟素材。
        let stray = CollageTemplateMaker.referencedFiles(in: file.project).filter {
            guard let name = CollageTemplateAsset.name(of: URL(fileURLWithPath: $0)) else { return true }
            return !file.assets.keys.contains(name)
        }
        guard stray.isEmpty else { throw Failure.damaged }
        return file
    }
}

private extension PropertyListEncoder {
    static var binary: PropertyListEncoder {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return e
    }
}
