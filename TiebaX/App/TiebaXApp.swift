import SwiftUI
import UIKit

@main
struct TiebaXApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var settings = AppSettings.shared

    init() {
        if ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
            UIView.setAnimationsEnabled(false)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(model)
                .environmentObject(SearchHistoryStore.shared)
                .environmentObject(BlocklistStore.shared)
                .environmentObject(ArchiveStore.shared)
                .environmentObject(ReadingHistoryStore.shared)
                .environmentObject(AccountStore.shared)
                .environmentObject(FollowStore.shared)
                .environmentObject(MessageInbox.shared)
                .environmentObject(settings)
                .tint(Color(red: 0.11, green: 0.61, blue: 0.94))
                .preferredColorScheme(settings.appearance.colorScheme)
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let api: TiebaAPI
    let fixtureMode: Bool

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-fixtureMode") {
            // 截图测试只能走打包夹具。夹具缺失时直接失败，避免退回真网把界面测试卡住。
            guard let fixtures = FixtureStore.load() else {
                fatalError("fixtureMode 已打开，但应用包里没有 Fixtures")
            }
            fixtureMode = true
            api = TiebaAPI(fixtures: fixtures)
        } else {
            fixtureMode = false
            api = TiebaAPI()
        }
        if args.contains("-seedSearchHistory") {
            SearchHistoryStore.shared.clear()
            SearchHistoryStore.shared.remember("python")
            SearchHistoryStore.shared.remember("孙笑川")
            SearchHistoryStore.shared.rememberForum(name: "python", avatar: "", memberCount: 0)
        }
        if args.contains("-seedBlocks") {
            BlocklistStore.shared.addForum("示例吧")
            BlocklistStore.shared.addKeyword("广告")
        }
        if args.contains("-snapshotDark") {
            AppSettings.shared.appearance = .dark
        }
        if args.contains("-snapshotLight") {
            AppSettings.shared.appearance = .light
        }
    }
}
