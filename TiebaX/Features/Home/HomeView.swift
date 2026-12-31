import SwiftUI

struct HomeView: View {
    @Binding var drawerOpen: Bool
    @Binding var forumToOpen: String?
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var settings: AppSettings
    @State private var feed: HomeFeed = .recommend
    @State private var threads: [ThreadSummary] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var isRefreshing = false
    @State private var errorMessage: String?
    @State private var mediaSession: MediaSession?

    enum HomeFeed: String, CaseIterable {
        case recommend = "推荐"
        case following = "关注"
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            feedTabs
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let errorMessage, threads.isEmpty {
                        InlineErrorView(message: errorMessage) { Task { await reload() } }
                    } else if threads.isEmpty && isLoading {
                        ProgressView("正在加载").padding(40)
                    } else if threads.isEmpty {
                        EmptyStateView(
                            title: feed == .following ? "还没有关注的吧" : "暂无推荐",
                            subtitle: feed == .following ? "打开一个吧并点关注，这里会汇总那些吧的新帖" : "下拉刷新试试"
                        )
                    }
                    ForEach(visible) { thread in
                        TimelineRow(thread: thread) { items, index in
                            mediaSession = MediaSession(items: items, index: index)
                        }
                        .accessibilityIdentifier("homeThread-\(thread.id)")
                        Divider()
                    }
                    if hasMore, !threads.isEmpty {
                        LoadMoreFooter(isLoading: isLoading) {
                            Task { await loadMore() }
                        }
                    }
                }
                .padding(.bottom, 72)
            }
            .refreshable { await reload() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $forumToOpen) { name in
            ForumView(name: name)
        }
        .task { if threads.isEmpty { await reload() } }
        .onChange(of: feed) { _, _ in
            Task { await reload() }
        }
        .fullScreenCover(item: $mediaSession) { session in
            MediaViewer(session: session)
        }
        .gesture(
            DragGesture(minimumDistance: 20).onEnded { value in
                if value.startLocation.x < 24, value.translation.width > 60 {
                    drawerOpen = true
                }
            }
        )
    }

    private var topBar: some View {
        HStack {
            Button {
                drawerOpen = true
            } label: {
                AccountAvatar(size: 36)
            }
            .accessibilityLabel("打开侧栏")
            Spacer()
            RefreshingTitle(refreshing: isRefreshing)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var feedTabs: some View {
        HStack(spacing: 0) {
            ForEach(HomeFeed.allCases, id: \.self) { item in
                Button {
                    feed = item
                } label: {
                    VStack(spacing: 8) {
                        Text(item.rawValue)
                            .font(.system(size: 15, weight: feed == item ? .bold : .regular))
                            .foregroundStyle(feed == item ? Color.primary : Color.secondary)
                        Capsule()
                            .fill(feed == item ? Color(red: 0.11, green: 0.61, blue: 0.94) : Color.clear)
                            .frame(width: 36, height: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.rawValue)
            }
        }
        .padding(.top, 4)
    }

    private var visible: [ThreadSummary] {
        threads.filter { !blocks.blocks(thread: $0) && !settings.hides($0) }
    }

    private func reload() async {
        page = 1
        hasMore = true
        isRefreshing = true
        await load(reset: true)
        isRefreshing = false
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        page += 1
        await load(reset: false)
    }

    private func load(reset: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            if feed == .following {
                let items = try await loadFollowed(page: page)
                if reset { threads = items } else {
                    let seen = Set(threads.map(\.id))
                    threads.append(contentsOf: items.filter { !seen.contains($0.id) })
                }
                hasMore = !items.isEmpty
            } else {
                let items = try await model.api.personalized(page: page)
                if reset { threads = items } else {
                    let seen = Set(threads.map(\.id))
                    threads.append(contentsOf: items.filter { !seen.contains($0.id) })
                }
                hasMore = !items.isEmpty
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
            if !reset { page = max(page - 1, 1) }
        }
        isLoading = false
    }

    private func loadFollowed(page: Int) async throws -> [ThreadSummary] {
        var merged: [ThreadSummary] = []
        var seen = Set<String>()
        for forum in follows.forums.prefix(8) {
            let result = try await model.api.forum(name: forum.name, page: page)
            for thread in result.threads where seen.insert(thread.id).inserted {
                merged.append(thread)
            }
        }
        return merged.sorted { $0.createdAt > $1.createdAt }
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
