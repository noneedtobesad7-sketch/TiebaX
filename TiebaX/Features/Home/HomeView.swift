import SwiftUI

struct HomeView: View {
    @Binding var drawerOpen: Bool
    @Binding var forumToOpen: String?
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var home: HomeFeedModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var settings: AppSettings
    @State private var pullDistance: CGFloat = 0
    @State private var peakPull: CGFloat = 0
    @State private var refreshLoading = false
    @State private var mediaSession: MediaSession?
    @StateObject private var headerCollapse = HeaderCollapseState()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.selectedTab) private var selectedTab
    @EnvironmentObject private var chrome: AppChrome

    private let refreshThreshold: CGFloat = 78

    private var headerForcedVisible: Bool {
        pullDistance > 0 || refreshLoading
    }

    var body: some View {
        let headerHidden = headerCollapse.hidden && !headerForcedVisible
        ZStack(alignment: .top) {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                topBar
                feedTabs
                Divider()
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: HomeHeaderHeightKey.self, value: proxy.size.height)
                }
            )
            .offset(y: headerHidden ? -headerCollapse.height : 0)
            .frame(height: headerHidden ? 0 : nil, alignment: .top)
            .clipped()
            .opacity(headerHidden ? 0 : 1)
            .allowsHitTesting(!headerHidden)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let errorMessage = home.current.errorMessage, home.current.threads.isEmpty {
                        InlineErrorView(message: errorMessage) { Task { await home.reload(api: model.api, follows: follows) } }
                    } else if home.current.threads.isEmpty && home.current.isLoading {
                        ProgressView("正在加载").padding(40)
                    } else if home.current.threads.isEmpty {
                        EmptyStateView(
                            title: home.feed == .following ? "还没有关注的吧" : "暂无推荐",
                            subtitle: home.feed == .following ? "打开一个吧并点关注，这里会汇总那些吧的新帖" : "下拉刷新试试"
                        )
                    }
                    ForEach(visible) { thread in
                        TimelineRow(thread: thread) { items, index in
                            mediaSession = MediaSession(items: items, index: index)
                        }
                        .id(thread.id)
                        .accessibilityIdentifier("homeThread-\(thread.id)")
                        Divider()
                    }
                    if home.current.hasMore, !home.current.threads.isEmpty {
                        LoadMoreFooter(isLoading: home.current.isLoading) {
                            Task { await home.loadMore(api: model.api, follows: follows) }
                        }
                    }
                }
                .padding(.top, refreshLoading ? 54 : 0)
                .padding(.bottom, 72)
            }
            .scrollIndicators(.hidden)
            .scrollPosition(id: scrollBinding, anchor: .top)
            .tracksTabBarScroll()
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                home.atTop = offset <= 8
                if home.atTop, !ProcessInfo.processInfo.arguments.contains("-seedNewPosts") {
                    home.clearPending()
                }
                let pulling = offset < 0 || refreshLoading
                headerCollapse.note(offset: offset, forceVisible: pulling || refreshLoading)
                guard !refreshLoading else { return }
                pullDistance = max(0, -offset)
                peakPull = max(peakPull, pullDistance)
            }
            .onScrollPhaseChange { oldPhase, phase in
                guard !refreshLoading else { return }
                let released = oldPhase == .interacting && (phase == .decelerating || phase == .idle)
                if released, pullDistance >= refreshThreshold {
                    peakPull = 0
                    Task { await beginPullRefresh() }
                } else if phase == .idle {
                    peakPull = 0
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        pullDistance = 0
                    }
                }
            }
        }
        .onPreferenceChange(HomeHeaderHeightKey.self) { height in
            if height > 1 { headerCollapse.height = height }
        }
        .animation(.easeOut(duration: 0.22), value: headerHidden)
            if headerHidden {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .frame(height: 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
            }
            if !home.pending.isEmpty, !home.atTop, !headerHidden, headerCollapse.height > 1 {
                newPostsPill
                    .padding(.top, headerCollapse.height + 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .safeAreaPadding(.top, 2)
        .onAppear {
            if headerCollapse.height < 80 { headerCollapse.height = 108 }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $forumToOpen) { name in
            ForumView(name: name)
        }
        .task {
            await home.loadIfNeeded(api: model.api, follows: follows)
            if ProcessInfo.processInfo.arguments.contains("-seedNewPosts") {
                home.seedPendingForScreenshot()
            } else {
                await home.checkForNewer(api: model.api, follows: follows)
            }
        }
        .onChange(of: home.feed) { _, _ in
            Task { await home.loadIfNeeded(api: model.api, follows: follows) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, home.pending.isEmpty {
                Task { await home.checkForNewer(api: model.api, follows: follows) }
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                guard selectedTab == .home, chrome.forumName == nil, chrome.threadDepth == 0 else { continue }
                guard home.pending.isEmpty else { continue }
                await home.checkForNewer(api: model.api, follows: follows)
            }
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

    private var newPostsPill: some View {
        Button {
            home.insertPending()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .bold))
                HStack(spacing: -8) {
                    ForEach(Array(home.pending.prefix(3))) { thread in
                        AvatarView(user: thread.author, size: 22)
                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
                    }
                }
                Text("新帖")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(red: 0.11, green: 0.61, blue: 0.94), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看新帖")
        .accessibilityIdentifier("newPostsPill")
    }

    private var scrollBinding: Binding<String?> {
        Binding(
            get: { home.current.scrollID },
            set: { home.setScrollID($0) }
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
            RefreshingTitle(progress: min(pullDistance / refreshThreshold, 1), loading: refreshLoading)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private var feedTabs: some View {
        HStack(spacing: 0) {
            ForEach(HomeFeedModel.Feed.allCases, id: \.self) { item in
                Button {
                    home.feed = item
                } label: {
                    VStack(spacing: 8) {
                        Text(item.rawValue)
                            .font(.system(size: 15, weight: home.feed == item ? .bold : .regular))
                            .foregroundStyle(home.feed == item ? Color.primary : Color.secondary)
                        Capsule()
                            .fill(home.feed == item ? Color(red: 0.11, green: 0.61, blue: 0.94) : Color.clear)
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
        home.current.threads.filter { !blocks.blocks(thread: $0) && !settings.hides($0) }
    }

    private func beginPullRefresh() async {
        refreshLoading = true
        pullDistance = refreshThreshold
        await home.reload(api: model.api, follows: follows)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) {
            refreshLoading = false
            pullDistance = 0
        }
    }
}

private struct HomeHeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
