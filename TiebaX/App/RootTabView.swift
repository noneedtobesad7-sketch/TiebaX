import SwiftUI

enum AppTab: Hashable {
    case home, hot, search, favorites, me
}

struct RootTabView: View {
    @EnvironmentObject private var account: AccountStore
    @State private var tab: AppTab = {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-snapshotSearch") { return .search }
        if args.contains("-snapshotFavorites") { return .favorites }
        if args.contains("-snapshotHot") { return .hot }
        if args.contains("-snapshotMe") { return .me }
        return .home
    }()
    @State private var drawerOpen = false
    @State private var drawerForum: String?

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home:
                    NavigationStack { HomeView(drawerOpen: $drawerOpen, forumToOpen: $drawerForum) }
                case .hot:
                    NavigationStack { HotListView() }
                case .search:
                    NavigationStack { SearchView() }
                case .favorites:
                    NavigationStack { FavoritesView() }
                case .me:
                    NavigationStack { AccountHomeView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            tabBar
            SideDrawer(isOpen: $drawerOpen) { name in
                tab = .home
                drawerForum = name
            }
        }
        .transaction { transaction in
            if ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
                transaction.disablesAnimations = true
            }
        }
        .accessibilityIdentifier(ProcessInfo.processInfo.arguments.contains("-fixtureMode") ? "fixtureMode" : "liveMode")
    }

    private var tabBar: some View {
        HStack {
            tabButton(.home, icon: tab == .home ? "house.fill" : "house", label: "首页")
            tabButton(.hot, icon: tab == .hot ? "flame.fill" : "flame", label: "热榜")
            tabButton(.search, icon: "magnifyingglass", label: "搜索")
            tabButton(.favorites, icon: tab == .favorites ? "heart.fill" : "heart", label: "收藏")
            accountTabButton
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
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
