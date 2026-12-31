import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var forumDraft = ""
    @State private var keywordDraft = ""
    @State private var userDraft = ""

    var body: some View {
        Form {
            Section("屏蔽贴吧") {
                HStack {
                    TextField("吧名，例如 孙笑川", text: $forumDraft)
                    Button("添加") {
                        blocks.addForum(forumDraft)
                        forumDraft = ""
                    }
                    .disabled(forumDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(blocks.rules.forums, id: \.self) { name in
                    Text(name + "吧")
                }
                .onDelete { offsets in
                    offsets.map { blocks.rules.forums[$0] }.forEach(blocks.removeForum)
                }
            }
            Section("屏蔽关键词") {
                HStack {
                    TextField("匹配标题、摘要和楼层", text: $keywordDraft)
                    Button("添加") {
                        blocks.addKeyword(keywordDraft)
                        keywordDraft = ""
                    }
                    .disabled(keywordDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(blocks.rules.keywords, id: \.self) { word in
                    Text(word)
                }
                .onDelete { offsets in
                    offsets.map { blocks.rules.keywords[$0] }.forEach(blocks.removeKeyword)
                }
            }
            Section("屏蔽用户") {
                HStack {
                    TextField("用户名或用户 ID", text: $userDraft)
                    Button("添加") {
                        let value = userDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if value.allSatisfy(\.isNumber) {
                            blocks.addUser(id: value, name: "")
                        } else {
                            blocks.addUser(id: "", name: value)
                        }
                        userDraft = ""
                    }
                    .disabled(userDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(blocks.rules.users) { user in
                    Text(user.name.isEmpty ? user.id : user.name)
                }
                .onDelete { offsets in
                    offsets.map { blocks.rules.users[$0] }.forEach(blocks.removeUser)
                }
            }
            Section("关于") {
                Text("TiebaX 是第三方贴吧客户端，游客即可浏览。屏蔽规则、搜索历史、收藏和阅读记录都只存在这台设备上。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("版本 0.3.0")
            }
        }
        .navigationTitle("设置")
        .accessibilityIdentifier("blockingSettings")
    }
}
