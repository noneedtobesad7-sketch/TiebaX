import Foundation

struct FollowedForum: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var avatar: String
    var synced: Bool

    var avatarURL: URL? { TiebaURL.forumImageCandidates(avatar).first }
    var avatarFallbacks: [URL] { Array(TiebaURL.forumImageCandidates(avatar).dropFirst()) }
}

@MainActor
final class FollowStore: ObservableObject {
    static let shared = FollowStore()

    @Published private(set) var forums: [FollowedForum] = []
    private let key = "tiebax.followed.forums"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([FollowedForum].self, from: data) {
            forums = decoded
        }
    }

    func isFollowing(_ name: String) -> Bool {
        let value = normalize(name)
        return forums.contains { normalize($0.name) == value }
    }

    func followLocal(name: String, id: String = "", avatar: String = "") {
        let value = normalize(name)
        guard !value.isEmpty else { return }
        if let index = forums.firstIndex(where: { normalize($0.name) == value }) {
            if !id.isEmpty { forums[index].id = id }
            if !avatar.isEmpty { forums[index].avatar = avatar }
        } else {
            forums.insert(FollowedForum(id: id.isEmpty ? value : id, name: value, avatar: avatar, synced: false), at: 0)
        }
        persist()
    }

    func unfollowLocal(_ name: String) {
        let value = normalize(name)
        forums.removeAll { normalize($0.name) == value }
        persist()
    }

    func mergeRemote(_ remote: [FollowedForum]) {
        var next = forums
        for item in remote {
            let value = normalize(item.name)
            guard !value.isEmpty else { continue }
            if let index = next.firstIndex(where: { normalize($0.name) == value }) {
                next[index].synced = true
                if !item.id.isEmpty { next[index].id = item.id }
                if !item.avatar.isEmpty { next[index].avatar = item.avatar }
            } else {
                var copy = item
                copy.name = value
                copy.synced = true
                next.append(copy)
            }
        }
        forums = next
        persist()
    }

    func markSynced(_ name: String, synced: Bool) {
        let value = normalize(name)
        guard let index = forums.firstIndex(where: { normalize($0.name) == value }) else { return }
        forums[index].synced = synced
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(forums) {
            defaults.set(data, forKey: key)
        }
    }

    private func normalize(_ name: String) -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("吧") { value.removeLast() }
        return value
    }
}
