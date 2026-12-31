import SwiftUI

@MainActor
final class HomeFeedModel: ObservableObject {
    enum Feed: String, CaseIterable {
        case recommend = "推荐"
        case following = "关注"
    }

    struct PageState {
        var threads: [ThreadSummary] = []
        var page = 1
        var hasMore = true
        var isLoading = false
        var didLoad = false
        var errorMessage: String?
        var scrollID: String?
    }

    @Published var feed: Feed = .recommend
    @Published var recommend = PageState()
    @Published var following = PageState()
    @Published var pendingRecommend: [ThreadSummary] = []
    @Published var pendingFollowing: [ThreadSummary] = []
    @Published var atTop = true

    var pending: [ThreadSummary] {
        feed == .following ? pendingFollowing : pendingRecommend
    }

    var current: PageState {
        feed == .following ? following : recommend
    }

    func loadIfNeeded(api: TiebaAPI, follows: FollowStore) async {
        guard !current.didLoad, !current.isLoading else { return }
        await reload(api: api, follows: follows)
    }

    func reload(api: TiebaAPI, follows: FollowStore) async {
        updateCurrent { state in
            state.page = 1
            state.hasMore = true
        }
        clearPending()
        await load(reset: true, api: api, follows: follows)
    }

    func checkForNewer(api: TiebaAPI, follows: FollowStore) async {
        guard current.didLoad, !current.isLoading else { return }
        let target = feed
        do {
            let latest: [ThreadSummary]
            if target == .following {
                latest = try await loadFollowed(page: 1, api: api, follows: follows)
            } else {
                latest = try await api.personalized(page: 1)
            }
            let known = Set(state(for: target).threads.map(\.id))
            let fresh = latest.filter { !known.contains($0.id) }
            if target == .following {
                pendingFollowing = fresh
            } else {
                pendingRecommend = fresh
            }
        } catch {
            return
        }
    }

    func insertPending() {
        let fresh = pending
        guard !fresh.isEmpty else { return }
        updateCurrent { state in
            let seen = Set(fresh.map(\.id))
            state.threads = fresh + state.threads.filter { !seen.contains($0.id) }
            state.scrollID = fresh.first?.id
        }
        clearPending()
        atTop = true
    }

    func seedPendingForScreenshot() {
        guard pending.isEmpty else { return }
        let sample = Array(current.threads.prefix(3))
        guard !sample.isEmpty else { return }
        if feed == .following {
            pendingFollowing = sample
        } else {
            pendingRecommend = sample
        }
        atTop = false
    }

    func clearPending() {
        if feed == .following {
            pendingFollowing = []
        } else {
            pendingRecommend = []
        }
    }

    func loadMore(api: TiebaAPI, follows: FollowStore) async {
        guard current.hasMore, !current.isLoading else { return }
        updateCurrent { $0.page += 1 }
        await load(reset: false, api: api, follows: follows)
    }

    func setScrollID(_ id: String?) {
        updateCurrent { $0.scrollID = id }
    }

    private func load(reset: Bool, api: TiebaAPI, follows: FollowStore) async {
        let target = feed
        update(target) { state in
            state.isLoading = true
            state.errorMessage = nil
        }
        do {
            let items: [ThreadSummary]
            if target == .following {
                items = try await loadFollowed(page: state(for: target).page, api: api, follows: follows)
            } else {
                items = try await api.personalized(page: state(for: target).page)
            }
            update(target) { state in
                if reset {
                    state.threads = items
                } else {
                    let seen = Set(state.threads.map(\.id))
                    state.threads.append(contentsOf: items.filter { !seen.contains($0.id) })
                }
                state.hasMore = !items.isEmpty
                state.didLoad = true
                state.isLoading = false
            }
        } catch is CancellationError {
            update(target) { $0.isLoading = false }
        } catch {
            update(target) { state in
                state.errorMessage = error.localizedDescription
                state.isLoading = false
                if !reset { state.page = max(state.page - 1, 1) }
            }
        }
    }

    private func loadFollowed(page: Int, api: TiebaAPI, follows: FollowStore) async throws -> [ThreadSummary] {
        var merged: [ThreadSummary] = []
        var seen = Set<String>()
        for forum in follows.forums.prefix(8) {
            let result = try await api.forum(name: forum.name, page: page)
            for thread in result.threads where seen.insert(thread.id).inserted {
                merged.append(thread)
            }
        }
        return merged.sorted { $0.createdAt > $1.createdAt }
    }

    private func state(for feed: Feed) -> PageState {
        feed == .following ? following : recommend
    }

    private func updateCurrent(_ body: (inout PageState) -> Void) {
        update(feed, body)
    }

    private func update(_ feed: Feed, _ body: (inout PageState) -> Void) {
        if feed == .following {
            body(&following)
        } else {
            body(&recommend)
        }
    }
}

@MainActor
final class AppChrome: ObservableObject {
    @Published var threadDepth = 0
    @Published var mediaOpen = false
    @Published var forumName: String?
    @Published var forumHost: AppTab?
    @Published var forumSpin = false
    var refreshForum: (() -> Void)?

    func showsCompose(on tab: AppTab) -> Bool {
        tab == .home && forumName == nil && threadDepth == 0 && !mediaOpen
    }

    func showsForumRefresh(on tab: AppTab) -> Bool {
        forumName != nil && forumHost == tab && threadDepth == 0 && !mediaOpen
    }

    func enterThread() { threadDepth += 1 }
    func leaveThread() { threadDepth = max(0, threadDepth - 1) }
}

@MainActor
final class ForumSession: ObservableObject {
    let name: String
    @Published var forum: ForumInfo?
    @Published var sort: ForumSort = .hot
    @Published var tab = 0
    @Published var threads: [ThreadSummary] = []
    @Published var page = 1
    @Published var hasMore = true
    @Published var isLoading = false
    @Published var didLoad = false
    @Published var errorMessage: String?
    @Published var pinsExpanded = true
    @Published var scrollID: String?
    @Published var signMessage = ""

    init(name: String) {
        self.name = name
    }
}

@MainActor
final class ForumSessionStore: ObservableObject {
    private var sessions: [String: ForumSession] = [:]

    func session(named name: String) -> ForumSession {
        let key = normalize(name)
        if let existing = sessions[key] { return existing }
        let created = ForumSession(name: name)
        sessions[key] = created
        return created
    }

    private func normalize(_ name: String) -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("吧") { value.removeLast() }
        return value.lowercased()
    }
}

@MainActor
final class ThreadSession: ObservableObject {
    let threadID: String
    @Published var detail: ThreadDetail?
    @Published var floors: [FloorPost] = []
    @Published var page = 1
    @Published var hasMore = false
    @Published var isLoading = false
    @Published var didLoad = false
    @Published var errorMessage: String?
    @Published var sort: ThreadFloorSort = .floor
    @Published var scrollID: String?

    init(threadID: String) {
        self.threadID = threadID
    }
}

@MainActor
final class ThreadSessionStore: ObservableObject {
    private var sessions: [String: ThreadSession] = [:]

    func session(for threadID: String) -> ThreadSession {
        if let existing = sessions[threadID] { return existing }
        let created = ThreadSession(threadID: threadID)
        sessions[threadID] = created
        return created
    }
}
