import SwiftUI

struct HomeView: View {
    @Binding var drawerOpen: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var account: AccountStore
    @State private var feed: HomeFeed = .recommend
    @State private var threads: [ThreadSummary] = []
    @State private var page = 1
    @State private var isLoading = false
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
                    if !threads.isEmpty, feed == .recommend {
                        Button(isLoading ? "加载中…" : "加载更多") {
                            Task { await loadMore() }
                        }
                        .disabled(isLoading)
                        .padding()
                    }
                }
                .padding(.bottom, 72)
            }
            .refreshable { await reload() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { if threads.isEmpty { await reload() } }
        .onChange(of: feed) { _, _ in
            Task { await reload() }
        }
        .fullScreenCover(item: $mediaSession) { session in
            MediaViewer(session: session)
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                drawerOpen = true
            } label: {
                if let portrait = account.session?.portrait, let url = TiebaURL.portrait(portrait) {
                    RemoteImage(url: url)
                        .frame(width: 32, height: 32)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(Color(.tertiarySystemFill))
                        .frame(width: 32, height: 32)
                        .overlay(Image(systemName: "person.fill").font(.caption).foregroundStyle(.secondary))
                }
            }
            .accessibilityLabel("打开侧栏")
            Spacer()
            Text("TiebaX")
                .font(.system(size: 17, weight: .bold))
            Spacer()
            Color.clear.frame(width: 32, height: 32)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
        threads.filter { !blocks.blocks(thread: $0) }
    }

    private func reload() async {
        page = 1
        await load(reset: true)
    }

    private func loadMore() async {
        page += 1
        await load(reset: false)
    }

    private func load(reset: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            if feed == .following {
                threads = try await loadFollowed()
            } else {
                let items = try await model.api.personalized(page: page)
                if reset { threads = items } else {
                    let seen = Set(threads.map(\.id))
                    threads.append(contentsOf: items.filter { !seen.contains($0.id) })
                }
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
            if !reset { page = max(page - 1, 1) }
        }
        isLoading = false
    }

    private func loadFollowed() async throws -> [ThreadSummary] {
        var merged: [ThreadSummary] = []
        var seen = Set<String>()
        for forum in follows.forums.prefix(8) {
            let result = try await model.api.forum(name: forum.name, page: 1)
            for thread in result.threads where seen.insert(thread.id).inserted {
                merged.append(thread)
            }
        }
        return merged.sorted { $0.createdAt > $1.createdAt }
    }
}
