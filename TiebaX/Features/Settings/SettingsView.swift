import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var forumDraft = ""
    @State private var keywordDraft = ""
    @State private var userDraft = ""
    @State private var editTarget: BlockEdit?

    var body: some View {
        List {
            Section {
                addRow(placeholder: "吧名，例如 孙笑川", text: $forumDraft) {
                    blocks.addForum(forumDraft)
                    forumDraft = ""
                }
                if blocks.rules.forums.isEmpty {
                    Text("还没有屏蔽的贴吧")
                        .foregroundStyle(.secondary)
                }
                ForEach(blocks.rules.forums, id: \.self) { name in
                    Button(name.hasSuffix("吧") ? name : name + "吧") {
                        editTarget = BlockEdit(kind: .forum, original: name, draft: name)
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in
                    offsets.map { blocks.rules.forums[$0] }.forEach(blocks.removeForum)
                }
            } header: {
                Text("贴吧 · \(blocks.rules.forums.count)")
            }

            Section {
                addRow(placeholder: "匹配标题、摘要和楼层", text: $keywordDraft) {
                    blocks.addKeyword(keywordDraft)
                    keywordDraft = ""
                }
                if blocks.rules.keywords.isEmpty {
                    Text("还没有屏蔽的关键词")
                        .foregroundStyle(.secondary)
                }
                ForEach(blocks.rules.keywords, id: \.self) { word in
                    Button(word) {
                        editTarget = BlockEdit(kind: .keyword, original: word, draft: word)
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in
                    offsets.map { blocks.rules.keywords[$0] }.forEach(blocks.removeKeyword)
                }
            } header: {
                Text("关键词 · \(blocks.rules.keywords.count)")
            }

            Section {
                addRow(placeholder: "用户名或用户 ID", text: $userDraft) {
                    let value = userDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if value.allSatisfy(\.isNumber) {
                        blocks.addUser(id: value, name: "")
                    } else {
                        blocks.addUser(id: "", name: value)
                    }
                    userDraft = ""
                }
                if blocks.rules.users.isEmpty {
                    Text("还没有屏蔽的用户")
                        .foregroundStyle(.secondary)
                }
                ForEach(blocks.rules.users) { user in
                    Button(user.name.isEmpty ? user.id : user.name) {
                        editTarget = BlockEdit(kind: .user, original: user.id, draft: user.name.isEmpty ? user.id : user.name, user: user)
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in
                    offsets.map { blocks.rules.users[$0] }.forEach(blocks.removeUser)
                }
            } header: {
                Text("用户 · \(blocks.rules.users.count)")
            }
        }
        .navigationTitle("屏蔽")
        .navigationBarTitleDisplayMode(.inline)
        .tracksTabBarScroll()
        .accessibilityIdentifier("blockingSettings")
        .alert("修改屏蔽", isPresented: Binding(
            get: { editTarget != nil },
            set: { if !$0 { editTarget = nil } }
        )) {
            TextField("内容", text: Binding(
                get: { editTarget?.draft ?? "" },
                set: { editTarget?.draft = $0 }
            ))
            Button("保存") { saveEdit() }
            Button("取消", role: .cancel) { editTarget = nil }
        }
    }

    private func addRow(placeholder: String, text: Binding<String>, add: @escaping () -> Void) -> some View {
        HStack {
            TextField(placeholder, text: text)
            Button("添加", action: add)
                .disabled(text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func saveEdit() {
        guard let editTarget else { return }
        let value = editTarget.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        switch editTarget.kind {
        case .forum:
            blocks.renameForum(editTarget.original, to: value)
        case .keyword:
            blocks.renameKeyword(editTarget.original, to: value)
        case .user:
            if let user = editTarget.user {
                if value.allSatisfy(\.isNumber) {
                    blocks.updateUser(user, id: value, name: user.name)
                } else {
                    blocks.updateUser(user, id: user.id, name: value)
                }
            }
        }
        self.editTarget = nil
    }
}

private struct BlockEdit {
    enum Kind { case forum, keyword, user }
    var kind: Kind
    var original: String
    var draft: String
    var user: BlockedUser?
}
