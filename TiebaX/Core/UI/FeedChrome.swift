import SwiftUI

struct LoadMoreFooter: View {
    var isLoading: Bool
    var action: () -> Void

    var body: some View {
        HStack {
            Spacer()
            ProgressView()
                .controlSize(.small)
            Spacer()
        }
        .padding(.vertical, 14)
        .onAppear {
            if !isLoading { action() }
        }
        .accessibilityLabel(isLoading ? "正在加载" : "加载更多")
    }
}

struct RefreshingTitle: View {
    var refreshing: Bool
    @State private var pulse = false

    var body: some View {
        Text("TiebaX")
            .font(.system(size: 22, weight: .bold))
            .scaleEffect(refreshing && pulse ? 1.06 : 1)
            .opacity(refreshing && pulse ? 0.55 : 1)
            .overlay {
                if refreshing {
                    Text("TiebaX")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.primary.opacity(0.15), .primary, .primary.opacity(0.15)],
                                startPoint: pulse ? .leading : .trailing,
                                endPoint: pulse ? .trailing : .leading
                            )
                        )
                        .mask(Text("TiebaX").font(.system(size: 22, weight: .bold)))
                }
            }
            .animation(refreshing ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .easeOut(duration: 0.25), value: pulse)
            .onChange(of: refreshing) { _, active in
                pulse = active
            }
            .onAppear { pulse = refreshing }
            .accessibilityLabel("TiebaX")
    }
}

@MainActor
final class ForumActivityStore: ObservableObject {
    static let shared = ForumActivityStore()

    @Published private(set) var newest: [String: TimeInterval] = [:]
    @Published private(set) var seen: [String: TimeInterval] = [:]
    private var fetchedAt: [String: Date] = [:]
    private let newestKey = "tiebax.forum.newest"
    private let seenKey = "tiebax.forum.seen"

    init() {
        newest = Self.load(newestKey)
        seen = Self.load(seenKey)
    }

    func hasUnread(_ name: String) -> Bool {
        let key = normalize(name)
        guard let latest = newest[key], latest > 0 else { return false }
        return latest > (seen[key] ?? 0)
    }

    func noteVisit(name: String, newest timestamp: TimeInterval) {
        let key = normalize(name)
        if timestamp > (newest[key] ?? 0) {
            newest[key] = timestamp
        }
        seen[key] = max(seen[key] ?? 0, newest[key] ?? timestamp)
        persist()
    }

    func refresh(forums: [FollowedForum], api: TiebaAPI) async {
        let targets = Array(forums.prefix(16))
        for forum in targets {
            let key = normalize(forum.name)
            if let last = fetchedAt[key], Date().timeIntervalSince(last) < 180 { continue }
            guard let result = try? await api.forum(name: forum.name, page: 1) else { continue }
            let latest = result.threads.map(\.createdAt).max() ?? 0
            if latest > (newest[key] ?? 0) {
                newest[key] = latest
            }
            fetchedAt[key] = Date()
            if !result.forum.avatar.isEmpty {
                FollowStore.shared.followLocal(name: forum.name, id: result.forum.id, avatar: result.forum.avatar)
            }
        }
        persist()
    }

    func sorted(_ forums: [FollowedForum]) -> [FollowedForum] {
        forums.sorted { lhs, rhs in
            let left = newest[normalize(lhs.name)] ?? 0
            let right = newest[normalize(rhs.name)] ?? 0
            if left != right { return left > right }
            return lhs.name < rhs.name
        }
    }

    private func persist() {
        Self.save(newest, key: newestKey)
        Self.save(seen, key: seenKey)
    }

    private func normalize(_ name: String) -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("吧") { value.removeLast() }
        return value.lowercased()
    }

    private static func load(_ key: String) -> [String: TimeInterval] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: TimeInterval] ?? [:]
    }

    private static func save(_ value: [String: TimeInterval], key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
