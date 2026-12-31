import Foundation

/// 只管理可再下载的图片、视频和网络缓存。收藏归档、阅读历史、设置和登录不在这里。
enum MediaCache {
    static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("TiebaXMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func fileURL(for remote: URL) -> URL {
        directory.appendingPathComponent(fileName(for: remote.absoluteString))
    }

    private static func fileName(for remote: String) -> String {
        let digest = remote.utf8.reduce(into: UInt64(5381)) { hash, byte in
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        let ext = URL(string: remote)?.pathExtension.lowercased() ?? ""
        let safeExt = ["jpg", "jpeg", "png", "gif", "webp", "mp4", "mov"].contains(ext) ? ext : "bin"
        return "\(digest).\(safeExt)"
    }

    static func data(for remote: URL) -> Data? {
        let url = fileURL(for: remote)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func localFile(for remote: URL) -> URL? {
        let url = fileURL(for: remote)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func store(_ data: Data, for remote: URL) {
        guard !remote.isFileURL, !data.isEmpty else { return }
        try? data.write(to: fileURL(for: remote), options: .atomic)
    }

    static func prefetch(_ remote: URL) async {
        guard !remote.isFileURL, localFile(for: remote) == nil else { return }
        guard let data = try? await TiebaClient.shared.download(remote), !ImageStore.isPlaceholder(data) else { return }
        store(data, for: remote)
    }

    static func byteSize() -> Int64 {
        ArchiveStore.directorySize(directory)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}

enum AppCache {
    static func byteSize() -> Int64 {
        let network = Int64(URLCache.shared.currentDiskUsage)
        return MediaCache.byteSize() + network + temporaryMediaBytes()
    }

    static func clear() async {
        await ImageStore.shared.clearMemory()
        MediaCache.clear()
        URLCache.shared.removeAllCachedResponses()
        clearTemporaryMedia()
    }

    private static func temporaryMediaBytes() -> Int64 {
        temporaryMediaFiles().reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    private static func clearTemporaryMedia() {
        for url in temporaryMediaFiles() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func temporaryMediaFiles() -> [URL] {
        let folder = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { $0.pathExtension.lowercased() == "mp4" }
    }
}
