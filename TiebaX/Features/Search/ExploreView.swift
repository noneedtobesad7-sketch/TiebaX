import SwiftUI

struct ExploreView: View {
    @Binding var drawerOpen: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var searching = false
    @State private var tab: ExploreTab = .hot
    @State private var topics: [HotTopic] = []
    @State private var forums: [ExploreForum] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @StateObject private var headerCollapse = HeaderCollapseState()

    var body: some View {
        Group {
            if searching {
                SearchView(drawerOpen: $drawerOpen) {
                    searching = false
                }
            } else {
                explore
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var explore: some View {
        CollapsingChrome(state: headerCollapse) {
            VStack(spacing: 0) {
                exploreBar
                tabStrip
            }
        } content: {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let errorMessage, currentEmpty {
                        InlineErrorView(message: errorMessage) { Task { await load() } }
                            .padding(16)
                    }
                    if tab == .hot {
                        hotList
                    } else {
                        forumList
                    }
                }
                .padding(.bottom, 72)
            }
            .tracksTabBarScroll()
            .tracksHeaderScroll(headerCollapse)
            .refreshable { await load() }
            .overlay {
                if isLoading && currentEmpty { ProgressView("正在加载") }
            }
        }
        .task(id: tab) { await load() }
        .accessibilityIdentifier("exploreScreen")
    }

    private var exploreBar: some View {
        HStack(spacing: 12) {
            Button {
                drawerOpen = true
            } label: {
                AccountAvatar(size: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开侧栏")
            .accessibilityIdentifier("openDrawer")
            Button {
                searching = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    Text("搜索")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemBackground), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("searchField")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(ExploreTab.allCases) { item in
                    Button {
                        tab = item
                    } label: {
                        VStack(spacing: 6) {
                            Text(item.title)
                                .font(.system(size: 15, weight: tab == item ? .bold : .regular))
                                .foregroundStyle(tab == item ? Color.primary : Color.secondary)
                            Capsule()
                                .fill(tab == item ? Color.primary : Color.clear)
                                .frame(height: 3)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
        .background(Color(.systemBackground))
    }

    private var visibleTopics: [HotTopic] {
        topics.filter { !blocks.blocks(topic: $0) }
    }

    private var visibleForums: [ExploreForum] {
        forums.filter { !blocks.blocks(forum: $0.name) }
    }

    private var currentEmpty: Bool {
        tab == .hot ? visibleTopics.isEmpty : visibleForums.isEmpty
    }

    @ViewBuilder
    private var hotList: some View {
        if let first = visibleTopics.first {
            NavigationLink {
                TopicView(topic: first)
            } label: {
                hero(first)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("exploreHero")
            ForEach(Array(visibleTopics.dropFirst())) { topic in
                NavigationLink {
                    TopicView(topic: topic)
                } label: {
                    topicRow(topic)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 16)
            }
        }
    }

    private func hero(_ topic: HotTopic) -> some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: TiebaURL.make(topic.thumbnail), maxPixel: 1200)
                .frame(maxWidth: .infinity)
                .frame(height: 210)
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(topic.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(topicLine(topic))
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(16)
        }
        .overlay(alignment: .topTrailing) {
            blockMenu(topic)
                .padding(10)
        }
    }

    private func topicRow(_ topic: HotTopic) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(topic.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(topicLine(topic))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Text("\(CountFormat.short(topic.heat)) 讨论")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            blockMenu(topic)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func topicLine(_ topic: HotTopic) -> String {
        let tag = topic.tag.isEmpty ? "热议" : topic.tag
        return "\(tag) · \(CountFormat.short(topic.heat))热度"
    }

    private func blockMenu(_ topic: HotTopic) -> some View {
        Menu {
            Button("屏蔽此话题", role: .destructive) {
                blocks.addKeyword(topic.title)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(topic.rank == 1 ? Color.white : Color.secondary)
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel("更多")
    }

    private var forumList: some View {
        ForEach(visibleForums) { forum in
            NavigationLink {
                ForumView(name: forum.name)
            } label: {
                HStack(spacing: 12) {
                    RemoteImage(url: TiebaURL.forumImageCandidates(forum.avatar).first, fallbacks: Array(TiebaURL.forumImageCandidates(forum.avatar).dropFirst()))
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(forum.name.hasSuffix("吧") ? forum.name : forum.name + "吧")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(forumSubtitle(forum))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 76)
        }
    }

    private func forumSubtitle(_ forum: ExploreForum) -> String {
        if forum.heat > 0 {
            return "\(CountFormat.short(forum.heat)) 热度"
        }
        if forum.memberCount > 0 {
            return "\(CountFormat.short(forum.memberCount)) 关注 · \(CountFormat.short(forum.threadCount)) 帖"
        }
        return forum.summary.isEmpty ? "贴吧" : forum.summary
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            switch tab {
            case .hot:
                topics = try await model.api.hotTopics()
            case .forums:
                forums = try await model.api.recommendedForums()
            case .category(let category):
                forums = try await model.api.categoryForums(category)
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

private enum ExploreTab: Hashable, Identifiable, CaseIterable {
    case hot
    case forums
    case category(ForumDirectory.Category)

    var id: String { title }

    var title: String {
        switch self {
        case .hot: return "热议"
        case .forums: return "热门吧"
        case .category(let category): return category.title
        }
    }

    static var allCases: [ExploreTab] {
        [.hot, .forums] + ForumDirectory.categories.map { .category($0) }
    }
}
