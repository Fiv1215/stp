import Foundation
import Combine
import UIKit

@MainActor
final class AppLibrary: ObservableObject {
    @Published private(set) var items: [SideloadItem] = []
    @Published var errorMessage: String?
    @Published var busy: Bool = false

    private var libraryURL: URL { AppPaths.documents.appendingPathComponent("library.json") }

    init() {
        AppPaths.prepare()
        load()
    }

    // MARK: - 增删查

    func importIPA(from url: URL) async throws {
        busy = true
        defer { busy = false }
        let item = try await Task.detached(priority: .userInitiated) {
            try IPAWorkshop.ingest(ipaURL: url)
        }.value
        // 同 Bundle ID 视为升级，替换旧记录
        if let index = items.firstIndex(where: { $0.bundleID == item.bundleID }) {
            let old = items[index]
            try? FileManager.default.removeItem(at: AppPaths.absolute(old.folder))
            items[index] = item
        } else {
            items.insert(item, at: 0)
        }
        save()
    }

    func delete(_ item: SideloadItem) {
        try? FileManager.default.removeItem(at: AppPaths.absolute(item.folder))
        items.removeAll { $0.id == item.id }
        save()
    }

    func rename(_ item: SideloadItem, to name: String) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].displayName = name
        save()
    }

    func exportUnsigned(_ item: SideloadItem) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try IPAWorkshop.repackage(item: item)
        }.value
    }

    // MARK: - 统计

    var totalSize: Int64 { items.reduce(0) { $0 + $1.sizeBytes } }
    var totalSizeText: String { ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file) }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: libraryURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        items = (try? decoder.decode([SideloadItem].self, from: data)) ?? []
        // 清掉磁盘已被删除的残留记录
        items.removeAll { !FileManager.default.fileExists(atPath: $0.payloadURL.path) }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: libraryURL, options: .atomic)
    }
}
