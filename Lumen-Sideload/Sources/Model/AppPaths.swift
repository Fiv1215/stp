import Foundation

/// App 沙盒内的固定目录。
enum AppPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var apps: URL { documents.appendingPathComponent("Apps", isDirectory: true) }
    static var exports: URL { documents.appendingPathComponent("Export", isDirectory: true) }
    static var work: URL { documents.appendingPathComponent("Work", isDirectory: true) }

    static func prepare() {
        let fm = FileManager.default
        for url in [apps, exports, work] where !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    static func appFolder(_ folder: String) -> URL {
        apps.appendingPathComponent(folder, isDirectory: true)
    }

    static func relative(_ url: URL) -> String {
        let base = documents.standardizedFileURL.path
        let target = url.standardizedFileURL.path
        guard target.hasPrefix(base) else { return target }
        var value = String(target.dropFirst(base.count))
        if value.hasPrefix("/") { value.removeFirst() }
        return value
    }

    static func absolute(_ relativePath: String) -> URL {
        documents.appendingPathComponent(relativePath)
    }
}
