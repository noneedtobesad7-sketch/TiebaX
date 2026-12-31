import SwiftUI
import WebKit

struct LoginView: View {
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showWebLogin = false

    var body: some View {
        NavigationStack {
            Group {
                if showWebLogin && !model.fixtureMode {
                    LoginWebView { bduss, stoken in
                        Task { await finish(bduss: bduss, stoken: stoken) }
                    }
                } else {
                    statusPage
                }
            }
            .navigationTitle("登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("loginScreen")
    }

    private var statusPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("登录百度账号")
                    .font(.system(size: 28, weight: .bold))
                Text("游客可以继续浏览、搜索、关注和收藏。登录后，TiebaX 会保存百度通行证 Cookie，用来同步账号关注的吧，并显示回复消息。")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                accountCard
                if account.isLoggedIn {
                    Button("退出登录", role: .destructive) {
                        account.logout()
                    }
                    .buttonStyle(.bordered)
                } else if model.fixtureMode {
                    Text("夹具模式不会打开百度登录页。")
                        .foregroundStyle(.secondary)
                    Button("使用夹具账号") {
                        account.save(AccountSession(bduss: "fixture", stoken: "", name: "夹具用户", portrait: "", uid: "1"))
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("打开百度登录页") {
                        showWebLogin = true
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("startBaiduLogin")
                }
                if !account.loginMessage.isEmpty {
                    Text(account.loginMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
    }

    private var accountCard: some View {
        HStack(spacing: 12) {
            if let session = account.session, let url = TiebaURL.portrait(session.portrait) {
                RemoteImage(url: url)
                    .frame(width: 52, height: 52)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(Color(.tertiarySystemFill))
                    .frame(width: 52, height: 52)
                    .overlay(Image(systemName: "person.fill").foregroundStyle(.secondary))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(account.isLoggedIn ? displayName : "未登录")
                    .font(.headline)
                Text(account.isLoggedIn ? "已登录百度账号" : "当前以游客身份浏览")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var displayName: String {
        let name = account.session?.name ?? ""
        return name.isEmpty ? "已登录" : name
    }

    private func finish(bduss: String, stoken: String) async {
        account.save(AccountSession(bduss: bduss, stoken: stoken, name: "", portrait: "", uid: ""))
        do {
            let profile = try await model.api.loginProfile()
            account.updateProfile(name: profile.name, portrait: profile.portrait, uid: profile.uid)
            let remote = try await model.api.likedForums()
            follows.mergeRemote(remote)
        } catch {
            account.loginMessage = "已保存登录状态，但读取账号资料失败：\(error.localizedDescription)"
        }
        showWebLogin = false
    }
}

struct LoginWebView: UIViewRepresentable {
    var onLogin: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onLogin: onLogin)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        let url = URL(string: "https://wappass.baidu.com/passport/?login&tpl=tb&u=https%3A%2F%2Ftieba.baidu.com%2Findex%2Ftbwise%2Fmine")!
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onLogin: (String, String) -> Void
        private var finished = false

        init(onLogin: @escaping (String, String) -> Void) {
            self.onLogin = onLogin
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self, !self.finished else { return }
                let bduss = cookies.first(where: { $0.name == "BDUSS" && !$0.value.isEmpty })?.value ?? ""
                let stoken = cookies.first(where: { $0.name == "STOKEN" && !$0.value.isEmpty })?.value ?? ""
                guard !bduss.isEmpty else { return }
                self.finished = true
                DispatchQueue.main.async {
                    self.onLogin(bduss, stoken)
                }
            }
        }
    }
}
