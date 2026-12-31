import SwiftUI

enum ForumSort: String, CaseIterable, Identifiable {
    case reply = "最新回复"
    case post = "最新发布"
    case hot = "默认排序"

    var id: String { rawValue }

    /// aiotieba: forums with a hot section use 0=hot, 1=create, >=6=reply.
    var apiValue: Int {
        switch self {
        case .hot: return 0
        case .post: return 1
        case .reply: return 6
        }
    }
}

struct ForumView: View {
    let name: String
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var history: SearchHistoryStore
    @EnvironmentObject private var settings: AppSettings
    @State private var forum: ForumInfo?
    @State private var sort: ForumSort = .hot
    @State private var threads: [ThreadSummary] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var mediaSession: MediaSession?
    @State private var tab = 0
    @State private var signMessage = ""
    @State private var pinsExpanded = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                Picker("帖子", selection: $tab) {
                    Text("全部").tag(0)
                    Text("精品").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .onChange(of: tab) { _, _ in
                    Task { await load(reset: true) }
                }
                Picker("排序", selection: $sort) {
                    ForEach(ForumSort.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.menu)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .onChange(of: sort) { _, _ in
                    Task { await load(reset: true) }
                }
                if let errorMessage, threads.isEmpty {
                    InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
                }
                if tab == 0, !pinnedThreads.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { pinsExpanded.toggle() }
                    } label: {
                        HStack {
                            Text("置顶帖")
                                .font(.system(size: 14, weight: .semibold))
                            Text("\(pinnedThreads.count)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: pinsExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pinnedToggle")
                    if pinsExpanded {
                        ForEach(pinnedThreads) { thread in
                            TimelineRow(thread: thread) { items, index in
                                mediaSession = MediaSession(items: items, index: index)
                            }
                            Divider()
                        }
                    }
                }
                ForEach(regularThreads) { thread in
                    TimelineRow(thread: thread) { items, index in
                        mediaSession = MediaSession(items: items, index: index)
                    }
                    Divider()
                }
                if hasMore {
                    LoadMoreFooter(isLoading: isLoading) {
                        Task { await load(reset: false) }
                    }
                }
            }
            .padding(.bottom, 72)
        }
        .tracksTabBarScroll()
        .navigationTitle(name + "吧")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(follows.isFollowing(name) ? "取消关注" : "关注") {
                        Task { await toggleFollow() }
                    }
                    if account.isLoggedIn {
                        Button("签到") { Task { await sign() } }
                    }
                    Button("屏蔽此吧", role: .destructive) { blocks.addForum(name) }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("更多")
            }
        }
        .task { await load(reset: true) }
        .refreshable { await load(reset: true) }
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
        .overlay(alignment: .bottom) {
            if !signMessage.isEmpty {
                Text(signMessage).font(.caption).padding(8).background(.ultraThinMaterial, in: Capsule()).padding(.bottom, 80)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: forum?.bannerURL, fallbacks: forum?.bannerFallbacks ?? [], maxPixel: 1400)
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(Color.black.opacity(0.25))
                RemoteImage(url: forum?.avatarURL, fallbacks: forum?.avatarFallbacks ?? [], maxPixel: 240)
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.systemBackground), lineWidth: 3))
                    .offset(x: 16, y: 28)
            }
            .padding(.bottom, 28)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text((forum?.name ?? name) + "吧").font(.system(size: 22, weight: .bold))
                    Text("\(forum?.memberCount ?? 0) 关注 · \(forum?.threadCount ?? 0) 帖")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let slogan = forum?.slogan, !slogan.isEmpty {
                        Text(slogan).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer()
                Button(follows.isFollowing(name) ? "正在关注" : "关注") {
                    Task { await toggleFollow() }
                }
                .font(.system(size: 14, weight: .bold))
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(follows.isFollowing(name) ? Color.clear : Color.primary)
                .foregroundStyle(follows.isFollowing(name) ? Color.primary : Color(.systemBackground))
                .overlay(Capsule().stroke(Color.primary.opacity(follows.isFollowing(name) ? 0.35 : 0), lineWidth: 1))
                .clipShape(Capsule())
                .accessibilityIdentifier("followForum")
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }

    private var visibleThreads: [ThreadSummary] {
        threads.filter { !blocks.blocks(thread: $0) && !settings.hides($0) }
    }

    private var pinnedThreads: [ThreadSummary] {
        var seen = Set<String>()
        return visibleThreads.filter { $0.isTop && seen.insert($0.id).inserted }
    }

    private var regularThreads: [ThreadSummary] {
        let pinned = Set(pinnedThreads.map(\.id))
        return visibleThreads.filter { !pinned.contains($0.id) }
    }

    private func toggleFollow() async {
        if follows.isFollowing(name) {
            follows.unfollowLocal(name)
            if account.isLoggedIn, let forum {
                let tbs = (try? await model.api.loginProfile().tbs) ?? ""
                try? await model.api.setForumFollowed(name: name, forumID: forum.id, follow: false, tbs: tbs)
            }
        } else {
            follows.followLocal(name: name, id: forum?.id ?? "", avatar: forum?.avatar ?? "")
            if account.isLoggedIn, let forum {
                let tbs = (try? await model.api.loginProfile().tbs) ?? ""
                do {
                    try await model.api.setForumFollowed(name: name, forumID: forum.id, follow: true, tbs: tbs)
                    follows.markSynced(name, synced: true)
                } catch {
                    follows.markSynced(name, synced: false)
                }
            }
        }
    }

    private func sign() async {
        do {
            let tbs = try await model.api.loginProfile().tbs
            signMessage = try await model.api.signForum(name: name, tbs: tbs)
        } catch {
            signMessage = error.localizedDescription
        }
    }

    private func load(reset: Bool) async {
        if reset { page = 1 } else { page += 1 }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await model.api.forum(name: name, page: page, goodOnly: tab == 1, sortType: sort.apiValue)
            forum = result.forum
            history.rememberForum(name: result.forum.name, avatar: result.forum.avatar, memberCount: result.forum.memberCount)
            ForumActivityStore.shared.noteVisit(name: result.forum.name, newest: result.threads.map(\.createdAt).max() ?? 0)
            if reset { threads = result.threads } else {
                let seen = Set(threads.map(\.id))
                threads.append(contentsOf: result.threads.filter { !seen.contains($0.id) })
            }
            hasMore = result.hasMore
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
