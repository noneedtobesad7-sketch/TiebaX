import Foundation

struct RecentForum: Codable, Hashable, Identifiable {
    var name: String
    var avatar: String
    var memberCount: Int

    var id: String { name }

    var avatarURL: URL? { TiebaURL.forumImageCandidates(avatar).first }

    var displayName: String {
        name.hasSuffix("吧") ? name : name + "吧"
    }

    var subtitle: String {
        if memberCount > 0 {
            if memberCount >= 10000 {
                return String(format: "%.1f万关注", Double(memberCount) / 10000)
            }
            return "\(memberCount)关注"
        }
        return "吧"
    }
}

@MainActor
final class SearchHistoryStore: ObservableObject {
    static let shared = SearchHistoryStore()
    @Published private(set) var items: [String] = []
    @Published private(set) var forums: [RecentForum] = []
    private let key = "tiebax.search.history"
    private let forumKey = "tiebax.search.forums"
    private let limit = 30
    private let forumLimit = 12

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = Self.sanitized(defaults.stringArray(forKey: key) ?? [], limit: limit)
        if let data = defaults.data(forKey: forumKey),
           let decoded = try? JSONDecoder().decode([RecentForum].self, from: data) {
            forums = decoded
        }
    }

    private let defaults: UserDefaults

    func remember(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var next = items.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        next.insert(trimmed, at: 0)
        items = Array(next.prefix(limit))
        defaults.set(items, forKey: key)
    }

    func rememberForum(name: String, avatar: String = "", memberCount: Int = 0) {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("吧") { value.removeLast() }
        guard !value.isEmpty else { return }
        var next = forums.filter { $0.name.caseInsensitiveCompare(value) != .orderedSame }
        let previous = forums.first { $0.name.caseInsensitiveCompare(value) == .orderedSame }
        next.insert(
            RecentForum(
                name: value,
                avatar: avatar.isEmpty ? (previous?.avatar ?? "") : avatar,
                memberCount: memberCount > 0 ? memberCount : (previous?.memberCount ?? 0)
            ),
            at: 0
        )
        forums = Array(next.prefix(forumLimit))
        persistForums()
    }

    func remove(_ keyword: String) {
        items.removeAll { $0.caseInsensitiveCompare(keyword) == .orderedSame }
        defaults.set(items, forKey: key)
    }

    func clear() {
        items = []
        forums = []
        defaults.set(items, forKey: key)
        persistForums()
    }

    private func persistForums() {
        if let data = try? JSONEncoder().encode(forums) {
            defaults.set(data, forKey: forumKey)
        }
    }

    static func sanitized(_ raw: [String], limit: Int) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
            if result.count >= limit { break }
        }
        return result
    }
}

@MainActor
final class BlocklistStore: ObservableObject {
    static let shared = BlocklistStore()
    @Published private(set) var rules = BlockRules()
    private let key = "tiebax.block.rules"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(BlockRules.self, from: data) {
            rules = decoded
        }
    }

    func addForum(_ name: String) {
        let value = normalizeForum(name)
        guard !value.isEmpty, !rules.forums.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) else { return }
        rules.forums.insert(value, at: 0)
        persist()
    }

    func addKeyword(_ keyword: String) {
        let value = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !rules.keywords.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) else { return }
        rules.keywords.insert(value, at: 0)
        persist()
    }

    func addUser(id: String, name: String) {
        let uid = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let uname = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !uid.isEmpty || !uname.isEmpty else { return }
        if rules.users.contains(where: { (!$0.id.isEmpty && $0.id == uid) || (!$0.name.isEmpty && $0.name == uname) }) {
            return
        }
        rules.users.insert(BlockedUser(id: uid.isEmpty ? uname : uid, name: uname), at: 0)
        persist()
    }

    func removeForum(_ name: String) {
        rules.forums.removeAll { $0 == name }
        persist()
    }

    func removeKeyword(_ keyword: String) {
        rules.keywords.removeAll { $0 == keyword }
        persist()
    }

    func removeUser(_ user: BlockedUser) {
        rules.users.removeAll { $0.id == user.id }
        persist()
    }

    func renameForum(_ old: String, to name: String) {
        removeForum(old)
        addForum(name)
    }

    func renameKeyword(_ old: String, to keyword: String) {
        removeKeyword(old)
        addKeyword(keyword)
    }

    func updateUser(_ user: BlockedUser, id: String, name: String) {
        removeUser(user)
        addUser(id: id, name: name)
    }

    func blocks(thread: ThreadSummary) -> Bool {
        if blocks(forum: thread.forumName) { return true }
        if blocks(user: thread.author) { return true }
        return blocks(text: thread.title + " " + thread.abstract)
    }

    func blocks(forum name: String) -> Bool {
        let value = normalizeForum(name)
        guard !value.isEmpty else { return false }
        return rules.forums.contains { normalizeForum($0).caseInsensitiveCompare(value) == .orderedSame }
    }

    func blocks(user: TiebaUser) -> Bool {
        rules.users.contains { blocked in
            if !blocked.id.isEmpty, blocked.id == user.id { return true }
            let names = [user.name, user.displayName, user.shownName]
            return names.contains { !$0.isEmpty && $0 == blocked.name }
        }
    }

    func blocks(text: String) -> Bool {
        let haystack = text.lowercased()
        return rules.keywords.contains { keyword in
            let needle = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !needle.isEmpty && haystack.contains(needle)
        }
    }

    func blocks(topic: HotTopic) -> Bool {
        blocks(text: topic.title + " " + topic.summary)
    }

    func blocks(floor: FloorPost) -> Bool {
        blocks(user: floor.author) || blocks(text: floor.text)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(rules) {
            defaults.set(data, forKey: key)
        }
        objectWillChange.send()
    }

    private func normalizeForum(_ name: String) -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("吧") { value.removeLast() }
        return value
    }
}

@MainActor
final class ReadingHistoryStore: ObservableObject {
    static let shared = ReadingHistoryStore()
    @Published private(set) var items: [HistoryRecord] = []
    private let key = "tiebax.reading.history"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([HistoryRecord].self, from: data) {
            items = decoded.sorted { lhs, rhs in
                if lhs.visitedAt == rhs.visitedAt { return lhs.id > rhs.id }
                if lhs.visitedAt <= 0 { return false }
                if rhs.visitedAt <= 0 { return true }
                return lhs.visitedAt > rhs.visitedAt
            }
        }
    }

    func record(_ thread: ThreadSummary) {
        items.removeAll { $0.id == thread.id }
        items.insert(
            HistoryRecord(id: thread.id, title: thread.title, forumName: thread.forumName, visitedAt: Date().timeIntervalSince1970),
            at: 0
        )
        if items.count > 200 { items = Array(items.prefix(200)) }
        persist()
    }

    func clear() {
        items = []
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }
}

@MainActor
final class ArchiveStore: ObservableObject {
    static let shared = ArchiveStore()
    @Published private(set) var records: [ArchiveRecord] = []
    @Published var progressText: String = ""

    private let root: URL
    private let indexURL: URL

    init(root: URL? = nil) {
        let base = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Archives", isDirectory: true)
        self.root = base
        self.indexURL = base.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        loadIndex()
    }

    func isArchived(_ threadID: String) -> Bool {
        records.contains { $0.id == threadID }
    }

    func archive(threadID: String, api: TiebaAPI, client: TiebaClient = .shared, fallbackForum: String = "", fallbackTitle: String = "") async {
        progressText = "正在保存帖子…"
        do {
            var detail = try await api.thread(id: threadID, page: 1)
            var floors = detail.floors
            var page = 1
            while detail.hasMore, page < 30 {
                page += 1
                progressText = "正在保存第 \(page) 页…"
                detail = try await api.thread(id: threadID, page: page)
                let existing = Set(floors.map(\.id))
                floors.append(contentsOf: detail.floors.filter { !existing.contains($0.id) })
                if detail.floors.isEmpty { break }
            }
            for index in floors.indices where floors[index].nestedCount > floors[index].nested.count {
                progressText = "正在保存楼中楼…"
                if let more = try? await api.nestedReplies(threadID: threadID, postID: floors[index].id, page: 1) {
                    floors[index].nested = more.items
                }
            }
            let folder = root.appendingPathComponent(threadID, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var mediaURLs = Set<String>()
            for floor in floors {
                for block in floor.blocks {
                    if let media = block.media {
                        if !media.originalURL.isEmpty { mediaURLs.insert(media.originalURL) }
                        if !media.thumbnailURL.isEmpty { mediaURLs.insert(media.thumbnailURL) }
                        if !media.videoURL.isEmpty { mediaURLs.insert(media.videoURL) }
                    }
                }
            }
            var saved = 0
            for urlString in mediaURLs {
                saved += 1
                progressText = "正在保存媒体 \(saved)/\(mediaURLs.count)…"
                guard let url = TiebaURL.make(urlString) else { continue }
                if let data = try? await client.download(url), !ImageStore.isPlaceholder(data) {
                    let name = Self.fileName(for: urlString)
                    try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
                }
            }
            var thread = detail.thread
            if thread.forumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                thread.forumName = fallbackForum
            }
            if thread.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                thread.title = fallbackTitle
            }
            let payload = ArchivedThread(thread: thread, floors: floors, savedAt: Date().timeIntervalSince1970)
            let data = try JSONEncoder().encode(payload)
            try data.write(to: folder.appendingPathComponent("thread.json"), options: .atomic)
            let size = Self.directorySize(folder)
            let record = ArchiveRecord(
                id: threadID,
                title: thread.title,
                forumName: thread.forumName,
                authorName: thread.author.shownName,
                savedAt: payload.savedAt,
                byteSize: size,
                floorCount: floors.count
            )
            records.removeAll { $0.id == threadID }
            records.insert(record, at: 0)
            saveIndex()
            progressText = ""
        } catch {
            progressText = "保存失败：\(error.localizedDescription)"
        }
    }

    func load(threadID: String) -> ArchivedThread? {
        let url = root.appendingPathComponent(threadID).appendingPathComponent("thread.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ArchivedThread.self, from: data)
    }

    func localFile(threadID: String, remote: String) -> URL? {
        let url = root.appendingPathComponent(threadID).appendingPathComponent(Self.fileName(for: remote))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func delete(threadID: String) {
        let folder = root.appendingPathComponent(threadID, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        records.removeAll { $0.id == threadID }
        saveIndex()
        progressText = ""
    }

    func clearAll() {
        for record in records {
            let folder = root.appendingPathComponent(record.id, isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
        }
        records = []
        saveIndex()
        progressText = ""
    }

    func repairForumNames() {
        var changed = false
        for index in records.indices {
            if records[index].forumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let archived = load(threadID: records[index].id) {
                let name = archived.thread.forumName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    records[index].forumName = name
                    changed = true
                }
            }
            if records[index].savedAt <= 0, let archived = load(threadID: records[index].id), archived.savedAt > 0 {
                records[index].savedAt = archived.savedAt
                changed = true
            }
        }
        let sorted = records.sorted { lhs, rhs in
            if lhs.savedAt == rhs.savedAt { return lhs.id > rhs.id }
            if lhs.savedAt <= 0 { return false }
            if rhs.savedAt <= 0 { return true }
            return lhs.savedAt > rhs.savedAt
        }
        if sorted.map(\.id) != records.map(\.id) {
            records = sorted
            changed = true
        }
        if changed { saveIndex() }
    }

    var totalBytes: Int64 {
        records.reduce(0) { $0 + $1.byteSize }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([ArchiveRecord].self, from: data) else { return }
        records = decoded.sorted { lhs, rhs in
            if lhs.savedAt == rhs.savedAt { return lhs.id > rhs.id }
            if lhs.savedAt <= 0 { return false }
            if rhs.savedAt <= 0 { return true }
            return lhs.savedAt > rhs.savedAt
        }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    static func fileName(for remote: String) -> String {
        let digest = remote.utf8.reduce(into: UInt64(5381)) { hash, byte in
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        let ext = URL(string: remote)?.pathExtension.lowercased() ?? ""
        let safeExt = ["jpg", "jpeg", "png", "gif", "webp", "mp4", "mov"].contains(ext) ? ext : "bin"
        return "\(digest).\(safeExt)"
    }

    nonisolated static func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }
}

struct ArchivedThread: Codable {
    var thread: ThreadSummary
    var floors: [FloorPost]
    var savedAt: TimeInterval
}
