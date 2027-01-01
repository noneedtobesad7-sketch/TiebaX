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

    private let memoryCap = 500
    private var liveRecommendScroll: String?
    private var liveFollowingScroll: String?
    private var fetchedRecommend = false
    private var fetchedFollowing = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recommend.threads = Self.loadCache(key: "tiebax.home.recommend", defaults: defaults)
        following.threads = Self.loadCache(key: "tiebax.home.following", defaults: defaults)
        recommend.didLoad = !recommend.threads.isEmpty
        following.didLoad = !following.threads.isEmpty
        recommend.hasMore = true
        following.hasMore = true
    }

    var pending: [ThreadSummary] {
        feed == .following ? pendingFollowing : pendingRecommend
    }

    var current: PageState {
        feed == .following ? following : recommend
    }

    func loadIfNeeded(api: TiebaAPI, follows: FollowStore) async {
        guard !current.isLoading else { return }
        if current.threads.isEmpty {
            await loadFresh(api: api, follows: follows)
            return
        }
        let alreadyFetched = feed == .following ? fetchedFollowing : fetchedRecommend
        guard !alreadyFetched else { return }
        await prependLatest(api: api, follows: follows, scrollToTop: true)
    }

    func reload(api: TiebaAPI, follows: FollowStore) async {
        clearPending()
        if current.threads.isEmpty {
            await loadFresh(api: api, follows: follows)
        } else {
            await prependLatest(api: api, follows: follows, scrollToTop: false)
        }
    }

    func checkForNewer(api: TiebaAPI, follows: FollowStore) async {
        guard current.didLoad, !current.isLoading, pending.isEmpty else { return }
        let target = feed
        do {
            let latest: [ThreadSummary]
            if target == .following {
                latest = try await loadFollowed(page: 1, api: api, follows: follows)
            } else {
                latest = try await api.personalized(page: 1)
            }
            let known = Set(state(for: target).threads.map(\.id))
            let fresh = await Task.detached(priority: .utility) {
                latest.filter { !known.contains($0.id) }
            }.value
            guard !fresh.isEmpty else { return }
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
            state.threads = Self.prepending(fresh, onto: state.threads)
            state.scrollID = fresh.first?.id ?? state.threads.first?.id
            Self.trim(&state, cap: memoryCap)
        }
        if feed == .following {
            liveFollowingScroll = following.scrollID
        } else {
            liveRecommendScroll = recommend.scrollID
        }
        clearPending()
        persistCurrent()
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
            guard !pendingFollowing.isEmpty else { return }
            pendingFollowing = []
        } else {
            guard !pendingRecommend.isEmpty else { return }
            pendingRecommend = []
        }
    }

    var currentScrollID: String? {
        feed == .following ? (liveFollowingScroll ?? following.scrollID) : (liveRecommendScroll ?? recommend.scrollID)
    }

    func loadMore(api: TiebaAPI, follows: FollowStore) async {
        guard current.hasMore, !current.isLoading else { return }
        updateCurrent { $0.page += 1 }
        await load(reset: false, api: api, follows: follows)
    }

    func setScrollID(_ id: String?) {
        if feed == .following {
            liveFollowingScroll = id
        } else {
            liveRecommendScroll = id
        }
    }

    private func loadFresh(api: TiebaAPI, follows: FollowStore) async {
        let target = feed
        update(target) { state in
            state.page = 1
            state.hasMore = true
            state.isLoading = true
            state.errorMessage = nil
        }
        do {
            let items = try await fetch(page: 1, feed: target, api: api, follows: follows)
            update(target) { state in
                state.threads = items
                state.hasMore = !items.isEmpty
                state.didLoad = true
                state.isLoading = false
                Self.trim(&state, cap: memoryCap)
            }
            markFetched(target)
            persist(target)
        } catch is CancellationError {
            update(target) { $0.isLoading = false }
        } catch {
            update(target) { state in
                state.errorMessage = error.localizedDescription
                state.isLoading = false
            }
        }
    }

    private func prependLatest(api: TiebaAPI, follows: FollowStore, scrollToTop: Bool) async {
        let target = feed
        let anchor = currentScrollID
        update(target) { state in
            state.isLoading = true
            state.errorMessage = nil
        }
        do {
            let latest = try await fetch(page: 1, feed: target, api: api, follows: follows)
            update(target) { state in
                let known = Set(state.threads.map(\.id))
                let fresh = latest.filter { !known.contains($0.id) }
                state.threads = Self.prepending(fresh, onto: state.threads)
                if scrollToTop {
                    state.scrollID = state.threads.first?.id
                } else if let firstNew = fresh.first?.id {
                    state.scrollID = firstNew
                } else {
                    state.scrollID = anchor
                }
                state.didLoad = true
                state.isLoading = false
                state.hasMore = true
                Self.trim(&state, cap: memoryCap)
            }
            markFetched(target)
            persist(target)
            if target == .following {
                liveFollowingScroll = following.scrollID
            } else {
                liveRecommendScroll = recommend.scrollID
            }
            if scrollToTop { atTop = true }
        } catch is CancellationError {
            update(target) { $0.isLoading = false }
        } catch {
            update(target) { state in
                state.errorMessage = error.localizedDescription
                state.isLoading = false
            }
        }
    }

    private func load(reset: Bool, api: TiebaAPI, follows: FollowStore) async {
        let target = feed
        update(target) { state in
            state.isLoading = true
            state.errorMessage = nil
        }
        do {
            let items = try await fetch(page: state(for: target).page, feed: target, api: api, follows: follows)
            update(target) { state in
                let seen = Set(state.threads.map(\.id))
                state.threads.append(contentsOf: items.filter { !seen.contains($0.id) })
                state.hasMore = !items.isEmpty
                state.didLoad = true
                state.isLoading = false
                Self.trim(&state, cap: memoryCap)
            }
            persist(target)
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

    private func fetch(page: Int, feed: Feed, api: TiebaAPI, follows: FollowStore) async throws -> [ThreadSummary] {
        if feed == .following {
            return try await loadFollowed(page: page, api: api, follows: follows)
        }
        return try await api.personalized(page: page)
    }

    private func markFetched(_ feed: Feed) {
        if feed == .following {
            fetchedFollowing = true
        } else {
            fetchedRecommend = true
        }
    }

    private func persistCurrent() {
        persist(feed)
    }

    private func persist(_ feed: Feed) {
        let key = feed == .following ? "tiebax.home.following" : "tiebax.home.recommend"
        let threads = state(for: feed).threads
        if let data = try? JSONEncoder().encode(threads) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadCache(key: String, defaults: UserDefaults) -> [ThreadSummary] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([ThreadSummary].self, from: data) else { return [] }
        return decoded
    }

    private static func prepending(_ fresh: [ThreadSummary], onto existing: [ThreadSummary]) -> [ThreadSummary] {
        let seen = Set(fresh.map(\.id))
        return fresh + existing.filter { !seen.contains($0.id) }
    }

    private static func trim(_ state: inout PageState, cap: Int) {
        guard state.threads.count > cap else { return }
        let anchorIndex = state.threads.firstIndex(where: { $0.id == state.scrollID }) ?? 0
        let keep = min(state.threads.count, max(cap, anchorIndex + 40))
        if keep < state.threads.count {
            state.threads = Array(state.threads.prefix(keep))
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
