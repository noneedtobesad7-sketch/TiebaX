import SwiftUI

enum AppTab: Hashable {
    case home, search, notifications, messages, me

    var title: String {
        switch self {
        case .home: return "首页"
        case .search: return "搜索"
        case .notifications: return "通知"
        case .messages: return "私信"
        case .me: return "我的"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .notifications: return "bell"
        case .messages: return "bubble.left"
        case .me: return "person.fill"
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject private var account: AccountStore
    @StateObject private var tabBar = TabBarChrome()
    @StateObject private var homeFeed = HomeFeedModel()
    @StateObject private var forumSessions = ForumSessionStore()
    @StateObject private var threadSessions = ThreadSessionStore()
    @StateObject private var chrome = AppChrome()
    @State private var showCompose = false
    @State private var showLogin = false
    @State private var tab: AppTab = {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-snapshotSearch") { return .search }
        if args.contains("-snapshotMessages") || args.contains("-snapshotMessagesLoggedOut") { return .messages }
        if args.contains("-snapshotHot") { return .search }
        if args.contains("-snapshotNotifications") || args.contains("-snapshotNotificationsLoggedOut") { return .notifications }
        if args.contains("-snapshotMe") { return .me }
        return .home
    }()
    @State private var drawerOpen = false
    @State private var drawerForum: String?

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                liquidTabs
            } else {
                legacyTabs
            }
        }
        .environment(\.tabBarChrome, tabBar)
        .environmentObject(homeFeed)
        .environmentObject(forumSessions)
        .environmentObject(threadSessions)
        .environmentObject(chrome)
        .environment(\.selectedTab, tab)
        .overlay(alignment: .bottomTrailing) {
            HomeFloatingButtons(
                tab: tab,
                tabBar: tabBar,
                onCompose: {
                    if account.isLoggedIn {
                        showCompose = true
                    } else {
                        showLogin = true
                    }
                }
            )
        }
        .sheet(isPresented: $showCompose) {
            ComposeView(presetForum: nil)
        }
        .sheet(isPresented: $showLogin) { LoginView() }
        .transaction { transaction in
            if ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
                transaction.disablesAnimations = true
            }
        }
        .accessibilityIdentifier(ProcessInfo.processInfo.arguments.contains("-fixtureMode") ? "fixtureMode" : "liveMode")
        .onChange(of: tab) { _, _ in
            tabBar.reset()
        }
    }

    @available(iOS 26.0, *)
    private var liquidTabs: some View {
        ZStack {
            TabView(selection: $tab) {
                Tab(AppTab.home.title, systemImage: AppTab.home.icon, value: AppTab.home) {
                    NavigationStack { HomeView(drawerOpen: $drawerOpen, forumToOpen: $drawerForum) }
                }
                Tab(AppTab.search.title, systemImage: AppTab.search.icon, value: AppTab.search) {
                    NavigationStack { ExploreView(drawerOpen: $drawerOpen) }
                }
                Tab(AppTab.notifications.title, systemImage: AppTab.notifications.icon, value: AppTab.notifications) {
                    NavigationStack { NotificationCenterView(drawerOpen: $drawerOpen) }
                }
                Tab(AppTab.messages.title, systemImage: AppTab.messages.icon, value: AppTab.messages) {
                    NavigationStack { MessagesView(drawerOpen: $drawerOpen) }
                }
                Tab(value: AppTab.me) {
                    NavigationStack { AccountHomeView() }
                } label: {
                    Label {
                        Text(AppTab.me.title)
                    } icon: {
                        AccountAvatar(size: 22)
                    }
                }
            }
            .tabBarMinimizeBehavior(.onScrollDown)

            SideDrawer(isOpen: $drawerOpen) { name in
                tab = .home
                drawerForum = name
            }
        }
    }

    @ViewBuilder
    private var messagesTab: some View {
        MessagesView(drawerOpen: $drawerOpen)
    }

    private var legacyTabs: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                NavigationStack { HomeView(drawerOpen: $drawerOpen, forumToOpen: $drawerForum) }
                    .opacity(tab == .home ? 1 : 0)
                    .allowsHitTesting(tab == .home)
                    .accessibilityHidden(tab != .home)
                if tab != .home {
                    switch tab {
                    case .home:
                        EmptyView()
                    case .search:
                        NavigationStack { ExploreView(drawerOpen: $drawerOpen) }
                    case .notifications:
                        NavigationStack { NotificationCenterView(drawerOpen: $drawerOpen) }
                    case .messages:
                        NavigationStack { messagesTab }
                    case .me:
                        NavigationStack { AccountHomeView() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaPadding(.bottom, 72)

            tabBarView
            SideDrawer(isOpen: $drawerOpen) { name in
                tab = .home
                drawerForum = name
            }
        }
    }

    private var tabBarView: some View {
        HStack {
            if tabBar.collapsed {
                Button {
                    tabBar.expand()
                } label: {
                    collapsedIcon
                        .frame(width: 52, height: 52)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("展开标签栏")
                .accessibilityIdentifier("tabBarCollapsed")
                Spacer(minLength: 0)
            } else {
                HStack {
                    tabButton(.home, icon: tab == .home ? "house.fill" : "house", label: "首页")
                    tabButton(.search, icon: "magnifyingglass", label: "搜索")
                    tabButton(.notifications, icon: tab == .notifications ? "bell.fill" : "bell", label: "通知")
                    tabButton(.messages, icon: tab == .messages ? "bubble.left.fill" : "bubble.left", label: "私信")
                    accountTabButton
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: tabBar.collapsed)
        .accessibilityIdentifier("tabBar")
    }

    @ViewBuilder
    private var collapsedIcon: some View {
        if tab == .me {
            AccountAvatar(size: 26)
        } else {
            Image(systemName: tab.icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.primary)
        }
    }

    private func tabButton(_ value: AppTab, icon: String, label: String) -> some View {
        Button {
            tab = value
        } label: {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(tab == value ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(tab == value ? .isSelected : [])
    }

    private var accountTabButton: some View {
        Button {
            tab = .me
        } label: {
            AccountAvatar(size: 26)
                .overlay {
                    if tab == .me {
                        Circle().stroke(Color.primary, lineWidth: 1.5)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 36)
        }
        .accessibilityLabel("我的")
        .accessibilityAddTraits(tab == .me ? .isSelected : [])
    }
}

struct AccountAvatar: View {
    @EnvironmentObject private var account: AccountStore
    var size: CGFloat = 32

    var body: some View {
        if let portrait = account.session?.portrait, let url = TiebaURL.portrait(portrait) {
            RemoteImage(url: url, maxPixel: size * 3)
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Circle()
                .fill(Color(.tertiarySystemFill))
                .frame(width: size, height: size)
                .overlay(Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(.secondary))
        }
    }
}

private struct HomeFloatingButtons: View {
    var tab: AppTab
    @ObservedObject var tabBar: TabBarChrome
    var onCompose: () -> Void
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        VStack(spacing: 12) {
            if chrome.showsForumRefresh(on: tab) {
                Button {
                    chrome.refreshForum?()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color(red: 0.11, green: 0.61, blue: 0.94), in: Circle())
                        .rotationEffect(.degrees(chrome.forumSpin ? 360 : 0))
                        .animation(chrome.forumSpin ? .linear(duration: 0.8).repeatForever(autoreverses: false) : nil, value: chrome.forumSpin)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("刷新吧页")
                .accessibilityIdentifier("forumRefresh")
            } else if chrome.showsCompose(on: tab) {
                Button(action: onCompose) {
                    Image(systemName: "plus")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color(red: 0.11, green: 0.61, blue: 0.94), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("发帖")
                .accessibilityIdentifier("composeFAB")
            }
        }
        .padding(.trailing, 18)
        .padding(.bottom, tabBar.collapsed ? 60 : 70)
    }
}
