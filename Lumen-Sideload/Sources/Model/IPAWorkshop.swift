import Foundation
import ZIPFoundation
import UIKit

/// 一条待自签的 IPA 记录。
struct SideloadItem: Identifiable, Codable, Hashable {
    var id: UUID
    var displayName: String
    var bundleID: String
    var version: String
    var build: String
    var minimumOS: String
    var fileName: String
    /// 相对 Documents 的目录名，例如 `Apps/2F9C...`。
    var folder: String
    var iconRelativePath: String?
    var sizeBytes: Int64
    var addedAt: Date

    var appBundleName: String { fileName }
    var iconURL: URL? {
        guard let iconRelativePath else { return nil }
        let url = AppPaths.absolute(iconRelativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    var iconImage: UIImage? {
        guard let iconURL, let data = try? Data(contentsOf: iconURL) else { return nil }
        return UIImage(data: data)
    }
    var payloadURL: URL {
        AppPaths.absolute(folder).appendingPathComponent("Payload", isDirectory: true)
    }
    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

extension SideloadItem {
    static func make(from appURL: URL, info: IPAInfo, folderName: String) -> SideloadItem {
        SideloadItem(
            id: UUID(),
            displayName: info.displayName,
            bundleID: info.bundleID,
            version: info.version,
            build: info.build,
            minimumOS: info.minimumOS,
            fileName: appURL.lastPathComponent,
            folder: "Apps/\(folderName)",
            iconRelativePath: nil,
            sizeBytes: info.sizeBytes,
            addedAt: Date()
        )
    }
}

enum IPAError: LocalizedError {
    case unreadableFile
    case notAnIPA
    case noAppBundle
    case invalidInfoPlist
    case zipFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableFile: return "无法读取文件，请确认文件仍在本地。"
        case .notAnIPA: return "这不是一个有效的 IPA 安装包。"
        case .noAppBundle: return "未在 Payload 目录中找到 .app 可执行包。"
        case .invalidInfoPlist: return "无法解析 Info.plist，安装包可能已损坏。"
        case .zipFailed(let reason): return "打包失败：\(reason)"
        }
    }
}

struct IPAInfo {
    var displayName: String
    var bundleID: String
    var version: String
    var build: String
    var minimumOS: String
    var sizeBytes: Int64
    var iconURL: URL?
}

/// IPA 的解包 / 解析 / 重新打包（产出未签名 IPA，供你自签）。
enum IPAWorkshop {

    // MARK: - 导入

    static func ingest(ipaURL: URL) throws -> SideloadItem {
        let fm = FileManager.default
        let scoped = ipaURL.startAccessingSecurityScopedResource()
        defer { if scoped { ipaURL.stopAccessingSecurityScopedResource() } }

        AppPaths.prepare()
        let folderName = UUID().uuidString
        let root = AppPaths.apps.appendingPathComponent(folderName, isDirectory: true)
        try? fm.removeItem(at: root)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        guard let data = try? Data(contentsOf: ipaURL), !data.isEmpty else {
            throw IPAError.unreadableFile
        }
        let localIPA = root.appendingPathComponent("source.ipa")
        try data.write(to: localIPA, options: .atomic)

        let work = root.appendingPathComponent("Work", isDirectory: true)
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        do {
            try fm.unzipItem(at: localIPA, to: work)
        } catch {
            try? fm.removeItem(at: root)
            throw IPAError.notAnIPA
        }

        guard let appURL = findAppBundle(in: work) else {
            try? fm.removeItem(at: root)
            throw IPAError.noAppBundle
        }

        let info = try inspect(appURL: appURL)

        // 先把图标拷出来（此时 appURL 还没被移动）。
        var iconRelative: String?
        if let icon = info.iconURL {
            let dest = root.appendingPathComponent("icon.png")
            if (try? fm.copyItem(at: icon, to: dest)) != nil {
                iconRelative = "Apps/\(folderName)/icon.png"
            }
        }

        // 只保留标准 Payload 结构，方便重新打包。
        let payload = root.appendingPathComponent("Payload", isDirectory: true)
        try? fm.removeItem(at: payload)
        try fm.createDirectory(at: payload, withIntermediateDirectories: true)
        let target = payload.appendingPathComponent(appURL.lastPathComponent, isDirectory: true)
        try fm.moveItem(at: appURL, to: target)

        try? fm.removeItem(at: work)
        try? fm.removeItem(at: localIPA)

        var item = SideloadItem.make(from: appURL, info: info, folderName: folderName)
        item.iconRelativePath = iconRelative
        return item
    }

    static func findAppBundle(in root: URL) -> URL? {
        let fm = FileManager.default
        // 优先标准位置 Payload/*.app
        let payload = root.appendingPathComponent("Payload", isDirectory: true)
        if let contents = try? fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil),
           let app = contents.first(where: { $0.pathExtension.lowercased() == "app" }) {
            return app
        }
        // 兜底：递归找第一个 .app（且内部有 Info.plist）
        guard let enumerator = fm.enumerator(at: root,
                                             includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles]) else { return nil }
        for case let url as URL in enumerator {
            if url.pathExtension.lowercased() == "app" {
                let plist = url.appendingPathComponent("Info.plist")
                if fm.fileExists(atPath: plist.path) { return url }
            }
        }
        return nil
    }

    // MARK: - 解析

    static func inspect(appURL: URL) throws -> IPAInfo {
        let plistURL = appURL.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
            throw IPAError.invalidInfoPlist
        }

        let display = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? appURL.deletingPathExtension().lastPathComponent

        let info = IPAInfo(
            displayName: display,
            bundleID: (plist["CFBundleIdentifier"] as? String) ?? "unknown.bundle.id",
            version: (plist["CFBundleShortVersionString"] as? String) ?? "—",
            build: (plist["CFBundleVersion"] as? String) ?? "—",
            minimumOS: (plist["MinimumOSVersion"] as? String) ?? "—",
            sizeBytes: directorySize(appURL),
            iconURL: primaryIconURL(appURL: appURL, plist: plist)
        )
        return info
    }

    static func primaryIconURL(appURL: URL, plist: [String: Any]) -> URL? {
        var names: [String] = []
        if let icons = plist["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String] {
            names = files
        }
        if names.isEmpty, let icons = plist["CFBundleIcons~ipad"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String] {
            names = files
        }
        if names.isEmpty, let files = plist["CFBundleIconFiles"] as? [String] {
            names = files
        }

        var candidates: [String] = []
        for name in names.reversed() {
            candidates.append(name + "@3x")
            candidates.append(name + "@2x")
            candidates.append(name)
        }
        for name in candidates {
            for ext in ["png", "jpg", "jpeg"] {
                let url = appURL.appendingPathComponent("\(name).\(ext)")
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        return nil
    }

    static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url,
                                             includingPropertiesForKeys: [.fileSizeKey],
                                             options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    // MARK: - 重新打包

    /// 把 `Payload/xxx.app` 打成可直接送进自签工具的标准未签名 IPA。
    static func repackage(item: SideloadItem) throws -> URL {
        let fm = FileManager.default
        let payload = item.payloadURL
        guard fm.fileExists(atPath: payload.path) else { throw IPAError.noAppBundle }

        AppPaths.prepare()
        let safeName = item.displayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let dest = AppPaths.exports.appendingPathComponent("\(safeName)-unsigned.ipa")
        try? fm.removeItem(at: dest)

        do {
            try fm.zipItem(at: payload, to: dest, shouldKeepParent: true)
        } catch {
            throw IPAError.zipFailed(error.localizedDescription)
        }
        return dest
    }
}
