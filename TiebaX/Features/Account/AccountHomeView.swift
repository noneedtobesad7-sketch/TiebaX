import SwiftUI

struct AccountHomeView: View {
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var settings: AppSettings
    @State private var showLogin = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    AccountAvatar(size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(account.isLoggedIn ? displayName : "游客")
                            .font(.title3.bold())
                        Text(account.isLoggedIn ? "已登录百度账号" : "未登录，浏览和本地设置仍可使用")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if account.isLoggedIn {
                    Button("退出登录", role: .destructive) { account.logout() }
                } else {
                    Button("登录百度账号") { showLogin = true }
                        .accessibilityIdentifier("openLogin")
                }
                if !account.loginMessage.isEmpty {
                    Text(account.loginMessage).font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("外观") {
                Picker("外观", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("appearancePicker")
            }

            Section("浏览") {
                Toggle("不看视频帖", isOn: $settings.hideVideoPosts)
                    .accessibilityIdentifier("hideVideoToggle")
                Text("打开后，首页、热榜、吧页和搜索会隐藏视频帖。设置只存在本机。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                NavigationLink("关注的吧") { FollowedForumsView() }
                if account.isLoggedIn {
                    NavigationLink("回复消息") { NotificationsView() }
                }
                NavigationLink("我的收藏") { MyFavoritesView() }
                NavigationLink("我的时间线") { MyTimelineView() }
                NavigationLink("屏蔽管理") { SettingsView() }
            }

            Section("关于") {
                Text("版本 0.4.3")
                Text("TiebaX 是第三方贴吧客户端，与百度无关。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("我的")
        .tracksTabBarScroll()
        .sheet(isPresented: $showLogin) { LoginView() }
        .accessibilityIdentifier("accountScreen")
    }

    private var displayName: String {
        let name = account.session?.name ?? ""
        return name.isEmpty ? "已登录" : name
    }
}
