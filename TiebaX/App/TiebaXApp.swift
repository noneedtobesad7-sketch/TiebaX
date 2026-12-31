import SwiftUI

@main
struct TiebaXApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(model)
                .environmentObject(SearchHistoryStore.shared)
                .environmentObject(BlocklistStore.shared)
                .environmentObject(ArchiveStore.shared)
                .environmentObject(ReadingHistoryStore.shared)
                .tint(Color(red: 0.11, green: 0.61, blue: 0.94))
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let api: TiebaAPI
    let fixtureMode: Bool

    init() {
        let args = ProcessInfo.processInfo.arguments
        let fixtures = args.contains("-fixtureMode") ? FixtureStore.load() : nil
        fixtureMode = fixtures != nil
        api = TiebaAPI(fixtures: fixtures)
        if args.contains("-seedSearchHistory") {
            SearchHistoryStore.shared.clear()
            SearchHistoryStore.shared.remember("python")
            SearchHistoryStore.shared.remember("孙笑川")
        }
        if args.contains("-seedBlocks") {
            BlocklistStore.shared.addForum("示例吧")
            BlocklistStore.shared.addKeyword("广告")
        }
    }
}
