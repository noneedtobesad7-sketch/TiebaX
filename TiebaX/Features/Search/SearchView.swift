import SwiftUI

struct SearchView: View {
    @Binding var drawerOpen: Bool
    var onBack: (() -> Void)? = nil
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: SearchHistoryStore
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var settings: AppSettings
    @State private var query = ""
    @State private var submitted = ""
    @State private var scope: SearchScope = .threads
    @State private var threads: [ThreadSummary] = []
    @State private var forums: [ForumHit] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var mediaSession: MediaSession?
    @FocusState private var focused: Bool
    @StateObject private var headerCollapse = HeaderCollapseState()

    enum SearchScope: String, CaseIterable {
        case threads = "帖子"
        case forums = "贴吧"
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            if showRecentSearches {
                recentPanel
            } else {
                results
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
        .onAppear {
            focused = true
        }
        .accessibilityIdentifier("searchScreen")
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Button {
                onBack?()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("返回")
            .accessibilityIdentifier("searchBack")
            searchField
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索贴吧或帖子", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { Task { await runSearch(reset: true) } }
                .accessibilityIdentifier("searchField")
            if !query.isEmpty {
                Button {
                    query = ""
                    submitted = ""
                    threads = []
                    forums = []
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var showRecentSearches: Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if focused && trimmed != submitted { return submitted.isEmpty }
        return submitted.isEmpty
    }

    private var recentPanel: some View {
        List {
            HStack {
                Text("最近搜索")
                    .font(.system(size: 20, weight: .bold))
                Spacer()
                if !history.items.isEmpty || !history.forums.isEmpty {
                    Button {
                        history.clear()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Color(.tertiarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空最近搜索")
                    .accessibilityIdentifier("clearRecentSearch")
                }
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

            if !history.forums.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(history.forums.filter { !blocks.blocks(forum: $0.name) }) { forum in
                            NavigationLink {
                                ForumView(name: forum.name)
                            } label: {
                                VStack(spacing: 6) {
                                    RemoteImage(url: forum.avatarURL)
                                        .frame(width: 64, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    Text(forum.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(forum.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 76)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("recentForum-\(forum.name)")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            }

            if history.items.isEmpty && history.forums.isEmpty {
                EmptyStateView(title: "没有最近搜索", subtitle: "搜过的贴吧和帖子会保存在本机")
                    .listRowSeparator(.hidden)
            }

            ForEach(history.items, id: \.self) { item in
                HStack(spacing: 12) {
                    Button {
                        query = item
                        Task { await runSearch(reset: true) }
                    } label: {
                        Text(item)
                            .font(.system(size: 17))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    Button {
                        query = item
                        submitted = ""
                        focused = true
                    } label: {
                        Image(systemName: "arrow.up.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("填入搜索框")
                }
                .swipeActions {
                    Button("删除", role: .destructive) { history.remove(item) }
                }
            }
        }
        .listStyle(.plain)
        .tracksHeaderScroll(headerCollapse, forceVisible: focused)
        .accessibilityIdentifier("searchHistory")
    }

    private var results: some View {
        VStack(spacing: 0) {
            Picker("范围", selection: $scope) {
                ForEach(SearchScope.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .onChange(of: scope) { _, _ in
                Task { await runSearch(reset: true) }
            }

            ScrollView {
                LazyVStack(spacing: 0) {
                    if let errorMessage {
                        InlineErrorView(message: errorMessage) { Task { await runSearch(reset: true) } }
                    }
                    if scope == .forums {
                        ForEach(forums.filter { !blocks.blocks(forum: $0.name) }) { forum in
                            NavigationLink {
                                ForumView(name: forum.name)
                            } label: {
                                HStack(spacing: 12) {
                                    RemoteImage(url: TiebaURL.forumImageCandidates(forum.avatar).first, fallbacks: Array(TiebaURL.forumImageCandidates(forum.avatar).dropFirst()))
                                        .frame(width: 44, height: 44)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(forum.name + "吧").font(.body.weight(.semibold)).foregroundStyle(.primary)
                                        Text("\(forum.memberCount)关注 · \(forum.threadCount)帖")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    } else {
                        ForEach(threads.filter { !blocks.blocks(thread: $0) && !settings.hides($0) }) { thread in
                            TimelineRow(thread: thread) { items, index in
                                mediaSession = MediaSession(items: items, index: index)
                            }
                            .accessibilityIdentifier("searchThread-\(thread.id)")
                            Divider()
                        }
                        if hasMore, !threads.isEmpty {
                            LoadMoreFooter(isLoading: isLoading) {
                                Task { await runSearch(reset: false) }
                            }
                        }
                    }
                    if !isLoading && errorMessage == nil && currentEmpty {
                        EmptyStateView(title: "没有结果", subtitle: "换个关键词试试")
                    }
                }
                .padding(.bottom, 72)
            }
            .tracksTabBarScroll()
            .tracksHeaderScroll(headerCollapse, forceVisible: focused)
            .refreshable { await runSearch(reset: true) }
            .overlay { if isLoading && threads.isEmpty && forums.isEmpty { ProgressView() } }
        }
    }

    private var currentEmpty: Bool {
        scope == .forums ? forums.isEmpty : threads.isEmpty
    }

    private func runSearch(reset: Bool) async {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        focused = false
        submitted = keyword
        history.remember(keyword)
        Task { await rememberMatchingForum(keyword) }
        if reset { page = 1 } else { page += 1 }
        isLoading = true
        errorMessage = nil
        do {
            if scope == .forums {
                forums = try await model.api.searchForums(keyword: keyword)
            } else {
                let result = try await model.api.searchThreads(keyword: keyword, page: page)
                if reset { threads = result.items } else {
                    let seen = Set(threads.map(\.id))
                    threads.append(contentsOf: result.items.filter { !seen.contains($0.id) })
                }
                hasMore = result.hasMore
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func rememberMatchingForum(_ keyword: String) async {
        let normalized = keyword.hasSuffix("吧") ? String(keyword.dropLast()) : keyword
        guard let hits = try? await model.api.searchForums(keyword: normalized) else { return }
        if let match = hits.first(where: {
            $0.name.caseInsensitiveCompare(normalized) == .orderedSame
                || ($0.name + "吧").caseInsensitiveCompare(keyword) == .orderedSame
        }) {
            history.rememberForum(name: match.name, avatar: match.avatar, memberCount: match.memberCount)
        }
    }
}
