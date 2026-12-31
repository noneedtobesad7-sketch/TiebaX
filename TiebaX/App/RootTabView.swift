import SwiftUI

enum AppTab: Hashable {
    case home, search, notifications, favorites
}

struct RootTabView: View {
    @EnvironmentObject private var account: AccountStore
    @State private var tab: AppTab = {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-snapshotSearch") { return .search }
        if args.contains("-snapshotFavorites") { return .favorites }
        return .home
    }()
    @State private var drawerOpen = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home:
                    NavigationStack { HomeView(drawerOpen: $drawerOpen) }
                case .search:
                    NavigationStack { SearchView() }
                case .notifications:
                    NavigationStack { NotificationsView() }
                case .favorites:
                    NavigationStack { FavoritesView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            tabBar
            SideDrawer(isOpen: $drawerOpen)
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
            tabButton(.search, icon: "magnifyingglass", label: "搜索")
            if account.isLoggedIn {
                tabButton(.notifications, icon: tab == .notifications ? "bell.fill" : "bell", label: "消息")
            }
            tabButton(.favorites, icon: tab == .favorites ? "bookmark.fill" : "bookmark", label: "收藏")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        .padding(.horizontal, 28)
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
}
