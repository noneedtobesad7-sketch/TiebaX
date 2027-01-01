import SwiftUI
import UIKit

struct UserView: View {
    let uid: String
    var fallback: TiebaUser
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var account: AccountStore
    @Environment(\.dismiss) private var dismiss

    @State private var profile: UserProfile?
    @State private var threads: [ThreadSummary] = []
    @State private var forums: [FollowedForumRow] = []
    @State private var tab: ProfileTab = .posts
    @State private var page = 1
    @State private var forumPage = 1
    @State private var hasMorePosts = false
    @State private var hasMoreForums = false
    @State private var loadingMore = false
    @State private var errorMessage: String?
    @State private var forumMessage: String?
    @State private var confirmBlock = false
    @State private var showLogin = false
    @State private var chat: ConversationSummary?
    @State private var mediaSession: MediaSession?
    @StateObject private var headerCollapse = HeaderCollapseState()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                profileHeader
                Section {
                    tabContent
                } header: {
                    tabBar
                }
            }
            .padding(.bottom, 72)
        }
        .tracksTabBarScroll()
        .tracksHeaderScroll(headerCollapse)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar
        }
        .navigationDestination(item: $chat) { conversation in
            ChatDetailView(conversation: conversation)
        }
        .sheet(isPresented: $showLogin) { LoginView() }
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
        .confirmationDialog(blocked ? "取消屏蔽此用户？" : "屏蔽此用户？", isPresented: $confirmBlock, titleVisibility: .visible) {
            if blocked {
                Button("取消屏蔽") { unblock() }
            } else {
                Button("屏蔽此用户", role: .destructive) { block() }
            }
            Button("取消", role: .cancel) {}
        }
        .task { await load(reset: true) }
        .accessibilityIdentifier("userProfileScreen")
    }

    private var user: TiebaUser { profile?.user ?? fallback }

    private var blocked: Bool { blocks.blocks(user: user) }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("返回")
            .accessibilityIdentifier("profileBack")
            Spacer()
            if headerCollapse.hidden {
                Text(user.shownName)
                    .font(.headline)
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                Button("复制 UID") {
                    UIPasteboard.general.string = user.id.isEmpty ? uid : user.id
                }
                if let url = profileURL {
                    ShareLink(item: url) { Text("分享链接") }
                    Button("复制链接") { UIPasteboard.general.string = url.absoluteString }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("更多")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(headerCollapse.hidden ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(.systemBackground)))
    }

    private var profileHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                AvatarView(user: user, size: 72)
                Spacer()
                roundButton(blocked ? "已屏蔽" : "屏蔽", systemImage: blocked ? "hand.raised.fill" : "hand.raised") {
                    confirmBlock = true
                }
                .accessibilityIdentifier("profileBlock")
                roundButton("私信", systemImage: "bubble.left") {
                    openMessage()
                }
                .accessibilityIdentifier("profileMessage")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(user.shownName)
                    .font(.system(size: 24, weight: .bold))
                if !user.name.isEmpty {
                    Text("@\(user.name)")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
            }
            if !user.intro.isEmpty {
                Text(user.intro)
                    .font(.system(size: 15))
            }
            infoRow
            statsRow
            if let errorMessage {
                InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var infoRow: some View {
        HStack(spacing: 12) {
            if let sex = sexLabel {
                Label(sex, systemImage: "person")
            }
            Label(user.id.isEmpty ? uid : user.id, systemImage: "number")
            if let ip = profile?.ipAddress, !ip.isEmpty {
                Label(ip, systemImage: "location")
            }
            if !user.tiebaAge.isEmpty {
                Label("\(user.tiebaAge)年吧龄", systemImage: "calendar")
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }

    private var statsRow: some View {
        HStack(spacing: 16) {
            stat(profile?.followingCount ?? 0, "关注")
            stat(profile?.fansCount ?? user.fans, "粉丝")
            stat(profile?.agreeCount ?? 0, "获赞")
        }
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(CountFormat.social(value)).font(.system(size: 15, weight: .bold))
            Text(label).font(.system(size: 14)).foregroundStyle(.secondary)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(ProfileTab.allCases) { item in
                Button { tab = item } label: {
                    VStack(spacing: 8) {
                        Text(item.title)
                            .font(.system(size: 15, weight: tab == item ? .bold : .regular))
                            .foregroundStyle(tab == item ? Color.primary : Color.secondary)
                        Capsule()
                            .fill(tab == item ? Color.primary : Color.clear)
                            .frame(width: 36, height: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
            }
        }
        .padding(.top, 6)
        .background(Color(.systemBackground))
    }

    @ViewBuilder
    private var tabContent: some View {
        if tab == .posts {
            if profile?.postsHidden == true {
                EmptyStateView(title: "该用户已隐藏", subtitle: "这个用户没有公开帖子")
            } else if threads.isEmpty && errorMessage == nil {
                EmptyStateView(title: "还没有帖子", subtitle: "这个用户公开的帖子会显示在这里")
            }
            ForEach(threads.filter { !blocks.blocks(thread: $0) }) { thread in
                TimelineRow(thread: thread) { items, index in
                    mediaSession = MediaSession(items: items, index: index)
                }
                Divider()
            }
            if hasMorePosts {
                LoadMoreFooter(isLoading: loadingMore) {
                    Task { await loadMorePosts() }
                }
            }
        } else {
            if let forumMessage {
                EmptyStateView(title: forumMessage, subtitle: "关注的吧列表暂时无法显示")
            } else if forums.isEmpty {
                EmptyStateView(title: "还没有关注的吧", subtitle: "公开的关注列表会显示在这里")
            }
            ForEach(forums.filter { !blocks.blocks(forum: $0.name) }) { forum in
                NavigationLink {
                    ForumView(name: forum.name)
                } label: {
                    HStack(spacing: 12) {
                        RemoteImage(url: TiebaURL.forumImageCandidates(forum.avatar).first, fallbacks: Array(TiebaURL.forumImageCandidates(forum.avatar).dropFirst()))
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(forum.name.hasSuffix("吧") ? forum.name : forum.name + "吧")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)
                            if forum.level > 0 {
                                Text("\(forum.level)级")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 72)
            }
            if hasMoreForums {
                LoadMoreFooter(isLoading: loadingMore) {
                    Task { await loadMoreForums() }
                }
            }
        }
    }

    private func roundButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Color(.secondarySystemBackground), in: Circle())
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
    }

    private var sexLabel: String? {
        switch profile?.sex ?? 0 {
        case 1: return "男"
        case 2: return "女"
        default: return nil
        }
    }

    private var profileURL: URL? {
        let id = user.id.isEmpty ? uid : user.id
        guard !id.isEmpty else { return nil }
        return URL(string: "https://tieba.baidu.com/home/main?id=\(id)")
    }

    private func openMessage() {
        guard account.isLoggedIn else {
            showLogin = true
            return
        }
        let peer = Int64(user.id.isEmpty ? uid : user.id) ?? 0
        guard peer != 0 else { return }
        chat = ConversationSummary(id: peer, name: user.shownName, portrait: user.portrait, preview: "", updatedAt: 0, unread: 0)
    }

    private func block() {
        blocks.addUser(id: user.id.isEmpty ? uid : user.id, name: user.shownName)
    }

    private func unblock() {
        if let item = blocks.rules.users.first(where: { $0.id == user.id || $0.name == user.shownName }) {
            blocks.removeUser(item)
        }
    }

    private func load(reset: Bool) async {
        guard !uid.isEmpty else {
            profile = UserProfile(user: fallback, threads: [])
            return
        }
        do {
            let result = try await model.api.profile(uid: uid, page: 1)
            profile = result
            threads = result.threads
            page = 1
            hasMorePosts = result.hasMorePosts
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            if profile == nil { profile = UserProfile(user: fallback, threads: []) }
        }
        await loadForums(reset: true)
    }

    private func loadMorePosts() async {
        guard hasMorePosts, !loadingMore else { return }
        loadingMore = true
        do {
            let next = page + 1
            let result = try await model.api.profile(uid: uid, page: next)
            let seen = Set(threads.map(\.id))
            let fresh = result.threads.filter { !seen.contains($0.id) }
            threads.append(contentsOf: fresh)
            page = next
            hasMorePosts = !fresh.isEmpty
        } catch {
            errorMessage = error.localizedDescription
        }
        loadingMore = false
    }

    private func loadForums(reset: Bool) async {
        if !account.isLoggedIn && !model.fixtureMode {
            forumMessage = "登录后查看关注的吧"
            forums = []
            return
        }
        if profile?.forumsHidden == true {
            forumMessage = "该用户已隐藏"
            forums = []
            return
        }
        do {
            let result = try await model.api.followedForums(uid: uid, page: 1)
            forums = result.items
            forumPage = 1
            hasMoreForums = result.hasMore
            forumMessage = nil
        } catch {
            forumMessage = error.localizedDescription.contains("登录") ? "登录后查看关注的吧" : "该用户已隐藏"
        }
    }

    private func loadMoreForums() async {
        guard hasMoreForums, !loadingMore else { return }
        loadingMore = true
        do {
            let next = forumPage + 1
            let result = try await model.api.followedForums(uid: uid, page: next)
            let seen = Set(forums.map(\.id))
            forums.append(contentsOf: result.items.filter { !seen.contains($0.id) })
            forumPage = next
            hasMoreForums = result.hasMore
        } catch {
            forumMessage = error.localizedDescription
        }
        loadingMore = false
    }
}

private enum ProfileTab: String, CaseIterable, Identifiable {
    case posts = "帖子"
    case forums = "关注的吧"
    var id: String { rawValue }
    var title: String { rawValue }
}
