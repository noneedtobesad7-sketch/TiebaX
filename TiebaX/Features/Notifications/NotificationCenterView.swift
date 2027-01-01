import SwiftUI

struct NotificationCenterView: View {
    @Binding var drawerOpen: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountStore
    @State private var tab: NoticeTab = .all
    @State private var items: [TiebaNotification] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showLogin = false
    @State private var openThread: ThreadSummary?
    @State private var openUser: TiebaUser?
    @StateObject private var headerCollapse = HeaderCollapseState()

    private var showsLoggedOut: Bool {
        !account.isLoggedIn && !model.fixtureMode
    }

    var body: some View {
        CollapsingChrome(state: headerCollapse) {
            VStack(spacing: 0) {
                TopLevelHeader(title: "通知", drawerOpen: $drawerOpen)
                tabStrip
            }
        } content: {
            List {
                if showsLoggedOut {
                    loginRow
                        .listRowSeparator(.hidden)
                    EmptyStateView(title: "暂时没有通知", subtitle: "回复、提到、赞和关注会出现在这里")
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("notificationEmpty")
                } else {
                    if let errorMessage, items.isEmpty {
                        InlineErrorView(message: errorMessage) { Task { await load() } }
                            .listRowSeparator(.hidden)
                    } else if visible.isEmpty && !isLoading {
                        EmptyStateView(title: "暂时没有通知", subtitle: "有新的回复、提到、赞或关注时会出现在这里")
                            .listRowSeparator(.hidden)
                    }
                    ForEach(visible) { item in
                        Button {
                            open(item)
                        } label: {
                            notificationRow(item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("notification-\(item.id)")
                    }
                }
            }
            .listStyle(.plain)
            .tracksTabBarScroll()
            .tracksHeaderScroll(headerCollapse)
            .refreshable { await load() }
            .overlay {
                if isLoading && items.isEmpty && !showsLoggedOut {
                    ProgressView("正在加载通知")
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openThread) { thread in
            ThreadView(threadID: thread.id, preview: thread)
        }
        .navigationDestination(item: $openUser) { user in
            UserView(uid: user.id, fallback: user)
        }
        .sheet(isPresented: $showLogin) { LoginView() }
        .task { await load() }
        .onChange(of: account.isLoggedIn) { _, _ in
            Task { await load() }
        }
        .onChange(of: tab) { _, _ in
            Task { await load() }
        }
        .accessibilityIdentifier("notificationsScreen")
    }

    private var tabStrip: some View {
        HStack(spacing: 0) {
            ForEach(NoticeTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    VStack(spacing: 8) {
                        Text(item.title)
                            .font(.system(size: 15, weight: tab == item ? .bold : .regular))
                            .foregroundStyle(tab == item ? Color.primary : Color.secondary)
                        Capsule()
                            .fill(tab == item ? Color.primary : Color.clear)
                            .frame(width: 28, height: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
            }
        }
        .padding(.top, 4)
        .background(Color(.systemBackground))
    }

    private var loginRow: some View {
        HStack {
            Text("登录后查看通知")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Button("登录") { showLogin = true }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                .buttonStyle(.borderless)
                .accessibilityIdentifier("notificationLogin")
        }
        .padding(.vertical, 4)
    }

    private var visible: [TiebaNotification] {
        items.filter { item in
            switch tab {
            case .all: return true
            case .replies: return item.kind == .reply
            case .mentions: return item.kind == .mention
            case .agrees: return item.kind == .agree
            case .fans: return item.kind == .fan
            }
        }
    }

    private func notificationRow(_ item: TiebaNotification) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(item.kind))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                .frame(width: 28)
            AvatarView(user: item.actor, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.text)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                if !item.snippet.isEmpty {
                    Text(item.snippet)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Text(RelativeTime.string(item.createdAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if !item.thumbnail.isEmpty {
                RemoteImage(url: TiebaURL.make(item.thumbnail))
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.vertical, 6)
    }

    private func icon(_ kind: NotificationKind) -> String {
        switch kind {
        case .reply: return "bubble.left"
        case .mention: return "at"
        case .agree: return "heart"
        case .fan: return "person"
        }
    }

    private func open(_ item: TiebaNotification) {
        if item.kind == .fan {
            openUser = item.actor
            return
        }
        guard !item.threadID.isEmpty else { return }
        openThread = ThreadSummary(
            id: item.threadID,
            title: item.snippet,
            abstract: item.snippet,
            forumID: "",
            forumName: item.forumName,
            author: item.actor,
            replyCount: 0,
            likeCount: 0,
            createdAt: item.createdAt,
            media: [],
            isVideo: false,
            postID: item.postID
        )
    }

    private func load() async {
        guard !showsLoggedOut else {
            items = []
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            switch tab {
            case .all:
                async let replies = model.api.replyNotifications()
                async let mentions = model.api.mentionNotifications()
                async let agrees = model.api.agreeNotifications()
                let uid = try await currentUID()
                async let fans = model.api.fanNotifications(uid: uid)
                let merged = try await replies + mentions + agrees.items + fans
                items = merged.sorted { $0.createdAt > $1.createdAt }
            case .replies:
                items = try await model.api.replyNotifications()
            case .mentions:
                items = try await model.api.mentionNotifications()
            case .agrees:
                items = try await model.api.agreeNotifications().items
            case .fans:
                items = try await model.api.fanNotifications(uid: try await currentUID())
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func currentUID() async throws -> String {
        if let uid = account.session?.uid, !uid.isEmpty { return uid }
        return try await model.api.loginProfile().uid
    }
}

private enum NoticeTab: String, CaseIterable, Identifiable {
    case all = "全部"
    case replies = "回复"
    case mentions = "@我"
    case agrees = "赞"
    case fans = "关注"

    var id: String { rawValue }
    var title: String { rawValue }
}
