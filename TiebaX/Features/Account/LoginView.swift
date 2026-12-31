import SwiftUI
import WebKit

struct LoginView: View {
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.fixtureMode {
                    VStack(spacing: 16) {
                        Text("夹具模式不会打开百度登录页。")
                            .foregroundStyle(.secondary)
                        Button("使用夹具账号") {
                            account.save(AccountSession(bduss: "fixture", stoken: "", name: "夹具用户", portrait: "", uid: "1"))
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else {
                    LoginWebView { bduss, stoken in
                        Task { await finish(bduss: bduss, stoken: stoken) }
                    }
                }
            }
            .navigationTitle("登录百度账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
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
        dismiss()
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
