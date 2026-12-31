import SwiftUI

struct ComposeView: View {
    var presetForum: String?
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var follows: FollowStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var forumName = ""
    @State private var forumQuery = ""
    @State private var searchHits: [ForumHit] = []
    @State private var title = ""
    @State private var bodyText = ""
    @State private var message = ""
    @State private var posting = false
    @State private var showLogin = false

    var body: some View {
        NavigationStack {
            Form {
                if !account.isLoggedIn {
                    Section {
                        Text("发帖需要先登录百度账号。")
                        Button("登录百度账号") { showLogin = true }
                    }
                }
                Section("贴吧") {
                    if let presetForum, !presetForum.isEmpty {
                        Text(presetForum.hasSuffix("吧") ? presetForum : presetForum + "吧")
                    } else {
                        TextField("搜索贴吧", text: $forumQuery)
                            .onSubmit { Task { await searchForums() } }
                        if !forumName.isEmpty {
                            Text("发到 \(forumName.hasSuffix("吧") ? forumName : forumName + "吧")")
                        }
                        ForEach(follows.forums) { forum in
                            Button(forum.name.hasSuffix("吧") ? forum.name : forum.name + "吧") {
                                forumName = forum.name
                            }
                        }
                        ForEach(searchHits) { hit in
                            Button(hit.name + "吧") { forumName = hit.name }
                        }
                    }
                }
                Section("标题") {
                    TextField("标题", text: $title)
                }
                Section("正文") {
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 140)
                }
                if !message.isEmpty {
                    Section {
                        Text(message).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("发帖")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("发布") { Task { await publish() } }
                        .disabled(posting || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let presetForum, !presetForum.isEmpty { forumName = presetForum }
            }
            .sheet(isPresented: $showLogin) { LoginView() }
        }
        .accessibilityIdentifier("composeScreen")
    }

    private func searchForums() async {
        let keyword = forumQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        searchHits = (try? await model.api.searchForums(keyword: keyword)) ?? []
    }

    private func publish() async {
        guard account.isLoggedIn else {
            showLogin = true
            return
        }
        let forum = (presetForum?.isEmpty == false ? presetForum! : forumName).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !forum.isEmpty else {
            message = "请选择要发帖的贴吧"
            return
        }
        posting = true
        message = ""
        do {
            let profile = try await model.api.loginProfile()
            let page = try await model.api.forum(name: forum, page: 1)
            let tid = try await model.api.addThread(
                forumName: page.forum.name.isEmpty ? forum : page.forum.name,
                forumID: page.forum.id,
                title: cleanTitle,
                content: cleanBody.isEmpty ? cleanTitle : cleanBody,
                tbs: profile.tbs
            )
            message = tid.isEmpty ? "已提交" : "已发布"
            dismiss()
        } catch {
            message = error.localizedDescription
        }
        posting = false
    }
}
