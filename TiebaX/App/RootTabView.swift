import SwiftUI

enum AppTab: Hashable {
    case home, hot, search, favorites, settings
}

struct RootTabView: View {
    @State private var tab: AppTab = {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-snapshotHot") { return .hot }
        if args.contains("-snapshotSearch") { return .search }
        if args.contains("-snapshotFavorites") { return .favorites }
        if args.contains("-snapshotSettings") { return .settings }
        return .home
    }()

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("首页", systemImage: "house") }
                .tag(AppTab.home)
            NavigationStack { HotListView() }
                .tabItem { Label("热榜", systemImage: "flame") }
                .tag(AppTab.hot)
            NavigationStack { SearchView() }
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            NavigationStack { FavoritesView() }
                .tabItem { Label("收藏", systemImage: "bookmark") }
                .tag(AppTab.favorites)
            NavigationStack { SettingsView() }
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .transaction { transaction in
            if ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
                transaction.disablesAnimations = true
            }
        }
        .accessibilityIdentifier(ProcessInfo.processInfo.arguments.contains("-fixtureMode") ? "fixtureMode" : "liveMode")
    }
}
