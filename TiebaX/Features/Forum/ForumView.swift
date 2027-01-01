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
    @EnvironmentObject private var sessions: ForumSessionStore

    var body: some View {
        ForumScreen(session: sessions.session(named: name))
    }
}

private struct ForumScreen: View {
    @ObservedObject var session: ForumSession
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var history: SearchHistoryStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var chrome: AppChrome
    @Environment(\.selectedTab) private var selectedTab
    @Environment(\.dismiss) private var dismiss
    @State private var mediaSession: MediaSession?
    @StateObject private var headerCollapse = HeaderCollapseState()

    var body: some View {
        CollapsingChrome(state: headerCollapse) {
            forumBar
        } content: {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .id("forumTop")
                    Picker("帖子", selection: $session.tab) {
                        Text("全部").tag(0)
                        Text("精品").tag(1)
                        Text("热门").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("forumTabs")
                    .onChange(of: session.tab) { old, new in
                        guard old != new, session.didLoad else { return }
                        session.threads = []
                        session.hasMore = false
                        Task { await load(reset: true) }
                    }
                    if session.tab != 2 {
                        Picker("排序", selection: $session.sort) {
                            ForEach(ForumSort.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .onChange(of: session.sort) { old, new in
                            guard old != new, session.didLoad else { return }
                            Task { await load(reset: true) }
                        }
                    }
                    if let errorMessage = session.errorMessage, session.threads.isEmpty {
                        InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
                    }
                    if session.tab == 0, !pinnedThreads.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { session.pinsExpanded.toggle() }
                        } label: {
                            HStack {
                                Text("置顶帖")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("\(pinnedThreads.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: session.pinsExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pinnedToggle")
                        if session.pinsExpanded {
                            ForEach(pinnedThreads) { thread in
                                TimelineRow(thread: thread) { items, index in
                                    mediaSession = MediaSession(items: items, index: index)
                                }
                                .id(thread.id)
                                Divider()
                            }
                        }
                    }
                    ForEach(regularThreads) { thread in
                        TimelineRow(thread: thread) { items, index in
                            mediaSession = MediaSession(items: items, index: index)
                        }
                        .id(thread.id)
                        Divider()
                    }
                    if session.hasMore {
                        LoadMoreFooter(isLoading: session.isLoading) {
                            Task { await load(reset: false) }
                        }
                    }
                }
                .padding(.bottom, 72)
            }
            .scrollPosition(id: $session.scrollID, anchor: .top)
            .tracksTabBarScroll()
            .tracksHeaderScroll(headerCollapse)
            .onAppear {
                chrome.forumName = session.name
                chrome.forumHost = selectedTab
                chrome.refreshForum = {
                    Task {
                        chrome.forumSpin = true
                        await load(reset: true)
                        proxy.scrollTo("forumTop", anchor: .top)
                        session.scrollID = "forumTop"
                        chrome.forumSpin = false
                    }
                }
            }
            .onDisappear {
                if chrome.forumName == session.name {
                    chrome.forumName = nil
                    chrome.forumHost = nil
                    chrome.refreshForum = nil
                    chrome.forumSpin = false
                }
            }
        }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard !session.didLoad else { return }
            await load(reset: true)
        }
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
        .overlay(alignment: .bottom) {
            if !session.signMessage.isEmpty {
                Text(session.signMessage).font(.caption).padding(8).background(.ultraThinMaterial, in: Capsule()).padding(.bottom, 80)
            }
        }
    }

    private var forumBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("返回")
            .accessibilityIdentifier("forumBack")
            Spacer(minLength: 8)
            Text(session.name + "吧")
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 8)
            Menu {
                Button(follows.isFollowing(session.name) ? "取消关注" : "关注") {
                    Task { await toggleFollow() }
                }
                if account.isLoggedIn {
                    Button("签到") { Task { await sign() } }
                }
                Button("屏蔽此吧", role: .destructive) { blocks.addForum(session.name) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("更多")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.systemBackground))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: session.forum?.bannerURL, fallbacks: session.forum?.bannerFallbacks ?? [], maxPixel: 1400)
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(Color.black.opacity(0.25))
                RemoteImage(url: session.forum?.avatarURL, fallbacks: session.forum?.avatarFallbacks ?? [], maxPixel: 240)
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.systemBackground), lineWidth: 3))
                    .offset(x: 16, y: 28)
            }
            .padding(.bottom, 28)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text((session.forum?.name ?? session.name) + "吧").font(.system(size: 22, weight: .bold))
                    Text("\(session.forum?.memberCount ?? 0) 关注 · \(session.forum?.threadCount ?? 0) 帖")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let slogan = session.forum?.slogan, !slogan.isEmpty {
                        Text(slogan).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer()
                Button(follows.isFollowing(session.name) ? "正在关注" : "关注") {
                    Task { await toggleFollow() }
                }
                .font(.system(size: 14, weight: .bold))
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(follows.isFollowing(session.name) ? Color.clear : Color.primary)
                .foregroundStyle(follows.isFollowing(session.name) ? Color.primary : Color(.systemBackground))
                .overlay(Capsule().stroke(Color.primary.opacity(follows.isFollowing(session.name) ? 0.35 : 0), lineWidth: 1))
                .clipShape(Capsule())
                .accessibilityIdentifier("followForum")
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }

    private var visibleThreads: [ThreadSummary] {
        session.threads.filter { !blocks.blocks(thread: $0) && !settings.hides($0) }
    }

    private var pinnedThreads: [ThreadSummary] {
        var seen = Set<String>()
        return visibleThreads.filter { $0.isTop && seen.insert($0.id).inserted }
    }

    private var regularThreads: [ThreadSummary] {
        guard session.tab == 0 else { return visibleThreads }
        let pinned = Set(pinnedThreads.map(\.id))
        return visibleThreads.filter { !pinned.contains($0.id) }
    }

    private func toggleFollow() async {
        if follows.isFollowing(session.name) {
            follows.unfollowLocal(session.name)
            if account.isLoggedIn, let forum = session.forum {
                let tbs = (try? await model.api.loginProfile().tbs) ?? ""
                try? await model.api.setForumFollowed(name: session.name, forumID: forum.id, follow: false, tbs: tbs)
            }
        } else {
            follows.followLocal(name: session.name, id: session.forum?.id ?? "", avatar: session.forum?.avatar ?? "")
            if account.isLoggedIn, let forum = session.forum {
                let tbs = (try? await model.api.loginProfile().tbs) ?? ""
                do {
                    try await model.api.setForumFollowed(name: session.name, forumID: forum.id, follow: true, tbs: tbs)
                    follows.markSynced(session.name, synced: true)
                } catch {
                    follows.markSynced(session.name, synced: false)
                }
            }
        }
    }

    private func sign() async {
        do {
            let tbs = try await model.api.loginProfile().tbs
            session.signMessage = try await model.api.signForum(name: session.name, tbs: tbs)
        } catch {
            session.signMessage = error.localizedDescription
        }
    }

    private func load(reset: Bool) async {
        if reset { session.page = 1 } else { session.page += 1 }
        session.isLoading = true
        session.errorMessage = nil
        do {
            let hotTab = session.tab == 2
            let result = try await model.api.forum(
                name: session.name,
                page: session.page,
                goodOnly: session.tab == 1,
                sortType: hotTab ? 3 : session.sort.apiValue
            )
            session.forum = result.forum
            history.rememberForum(name: result.forum.name, avatar: result.forum.avatar, memberCount: result.forum.memberCount)
            ForumActivityStore.shared.noteVisit(name: result.forum.name, newest: result.threads.map(\.createdAt).max() ?? 0)
            if hotTab, result.appliedSort != 3 {
                session.threads = []
                session.hasMore = false
                session.errorMessage = "这个吧没有单独的热门列表"
                session.didLoad = true
                session.isLoading = false
                return
            }
            if reset { session.threads = result.threads } else {
                let seen = Set(session.threads.map(\.id))
                session.threads.append(contentsOf: result.threads.filter { !seen.contains($0.id) })
            }
            session.hasMore = result.hasMore
            session.didLoad = true
        } catch {
            session.errorMessage = error.localizedDescription
        }
        session.isLoading = false
    }
}
