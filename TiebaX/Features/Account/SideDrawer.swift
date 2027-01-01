import SwiftUI

struct SideDrawer: View {
    @Binding var isOpen: Bool
    var onOpenForum: (String) -> Void
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var activity = ForumActivityStore.shared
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
        .onChange(of: isOpen) { _, open in
            if open {
                Task { await activity.refresh(forums: follows.forums, api: model.api) }
            }
        }
        .accessibilityIdentifier("sideDrawer")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            accountHeader
            Divider()
            Text("关注的吧")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 6)
            ScrollView {
                LazyVStack(spacing: 2) {
                    if follows.forums.isEmpty {
                        Text("还没有关注的吧")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                    ForEach(activity.sorted(follows.forums)) { forum in
                        Button {
                            isOpen = false
                            onOpenForum(forum.name)
                        } label: {
                            HStack(spacing: 12) {
                                RemoteImage(url: forum.avatarURL, fallbacks: forum.avatarFallbacks, maxPixel: 120)
                                    .frame(width: 36, height: 36)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                Text(forum.name.hasSuffix("吧") ? forum.name : forum.name + "吧")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if activity.hasUnread(forum.name) {
                                    Circle()
                                        .fill(Color(red: 0.11, green: 0.61, blue: 0.94))
                                        .frame(width: 8, height: 8)
                                        .accessibilityLabel("有新帖")
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(.systemBackground))
    }

    private var accountHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let session = account.session, let url = TiebaURL.portrait(session.portrait) {
                    RemoteImage(url: url, maxPixel: 144)
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(Color(.tertiarySystemFill))
                        .frame(width: 48, height: 48)
                        .overlay(Image(systemName: "person.fill").foregroundStyle(.secondary))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(account.isLoggedIn ? displayName : "游客")
                        .font(.headline)
                    Text(account.isLoggedIn ? "已登录百度账号" : "登录后可同步关注的吧")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if account.isLoggedIn {
                Button("退出登录", role: .destructive) { account.logout() }
            } else {
                Button("登录") { showLogin = true }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .padding(.top, 12)
    }

    private var displayName: String {
        let name = account.session?.name ?? ""
        return name.isEmpty ? "已登录" : name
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
                        RemoteImage(url: forum.avatarURL, fallbacks: forum.avatarFallbacks)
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
    @State private var items: [TiebaNotification] = []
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
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.text).font(.subheadline.weight(.semibold))
                    if !item.snippet.isEmpty {
                        Text(item.snippet).font(.caption).foregroundStyle(.secondary)
                    }
                }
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
