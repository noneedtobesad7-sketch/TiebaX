import SwiftUI

struct SideDrawer: View {
    @Binding var isOpen: Bool
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var follows: FollowStore
    @State private var showLogin = false

    var body: some View {
        ZStack(alignment: .leading) {
            if isOpen {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { isOpen = false }
                panel
                    .frame(width: 300)
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.easeOut(duration: 0.2), value: isOpen)
        .sheet(isPresented: $showLogin) {
            LoginView()
        }
        .accessibilityIdentifier("sideDrawer")
    }

    private var panel: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        if let session = account.session, let url = TiebaURL.portrait(session.portrait) {
                            RemoteImage(url: url)
                                .frame(width: 48, height: 48)
                                .clipShape(Circle())
                        } else {
                            Circle()
                                .fill(Color(.tertiarySystemFill))
                                .frame(width: 48, height: 48)
                                .overlay(Image(systemName: "person.fill").foregroundStyle(.secondary))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.session?.name.isEmpty == false ? (account.session?.name ?? "") : "游客")
                                .font(.headline)
                            Text(account.isLoggedIn ? "已登录百度账号" : "未登录，关注的吧只存在本机")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button(account.isLoggedIn ? "账号与登录" : "登录") { showLogin = true }
                    if account.isLoggedIn {
                        Button("退出登录", role: .destructive) { account.logout() }
                    }
                    if !account.loginMessage.isEmpty {
                        Text(account.loginMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    NavigationLink("关注的吧") { FollowedForumsView() }
                    if account.isLoggedIn {
                        NavigationLink("消息") { NotificationsView() }
                    }
                    NavigationLink("收藏 / 离线存档") { FavoritesView(initialSegment: 0) }
                    NavigationLink("浏览历史") { FavoritesView(initialSegment: 1) }
                    NavigationLink("屏蔽管理") { SettingsView() }
                    NavigationLink("设置") { SettingsView() }
                }
                if !follows.forums.isEmpty {
                    Section("最近关注") {
                        ForEach(follows.forums.prefix(6)) { forum in
                            NavigationLink(forum.name + "吧") { ForumView(name: forum.name) }
                        }
                    }
                }
            }
            .navigationTitle("TiebaX")
            .navigationBarTitleDisplayMode(.inline)
        }
        .background(Color(.systemBackground))
    }
}

struct FollowedForumsView: View {
    @EnvironmentObject private var follows: FollowStore

    var body: some View {
        List {
            if follows.forums.isEmpty {
                EmptyStateView(title: "还没有关注的吧", subtitle: "在吧页点关注，未登录也会保存在本机")
                    .listRowSeparator(.hidden)
            }
            ForEach(follows.forums) { forum in
                NavigationLink {
                    ForumView(name: forum.name)
                } label: {
                    HStack(spacing: 12) {
                        RemoteImage(url: forum.avatarURL)
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading) {
                            Text(forum.name + "吧")
                            Text(forum.synced ? "已同步到账号" : "仅保存在本机")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { offsets in
                offsets.map { follows.forums[$0].name }.forEach(follows.unfollowLocal)
            }
        }
        .navigationTitle("关注的吧")
    }
}

struct NotificationsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountStore
    @State private var items: [String] = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            if !account.isLoggedIn {
                EmptyStateView(title: "登录后查看回复", subtitle: "消息需要百度账号。游客仍可浏览帖子。")
                    .listRowSeparator(.hidden)
            } else if let errorMessage {
                InlineErrorView(message: errorMessage) { Task { await load() } }
                    .listRowSeparator(.hidden)
            } else if items.isEmpty {
                EmptyStateView(title: "暂无新回复", subtitle: "有人回复你时会出现在这里")
                    .listRowSeparator(.hidden)
            }
            ForEach(items, id: \.self) { item in
                Text(item).font(.subheadline)
            }
        }
        .navigationTitle("消息")
        .task { await load() }
    }

    private func load() async {
        guard account.isLoggedIn else { return }
        do {
            items = try await model.api.replyNotifications()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
