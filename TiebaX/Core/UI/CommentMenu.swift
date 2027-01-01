import SwiftUI
import UIKit

struct CommentMenu: ViewModifier {
    let text: String
    let author: TiebaUser
    let link: URL
    var onReply: () -> Void
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var showSelector = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("复制") {
                    UIPasteboard.general.string = text
                }
                Button("选择文本") {
                    showSelector = true
                }
                Button("回复", action: onReply)
                Button("复制链接") {
                    UIPasteboard.general.string = link.absoluteString
                }
                ShareLink(item: link) {
                    Text("分享")
                }
                Button("屏蔽作者", role: .destructive) {
                    blocks.addUser(id: author.id, name: author.shownName)
                }
            } preview: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(author.shownName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                    Text(text.isEmpty ? "这条没有文字" : text)
                        .font(.system(size: 15))
                        .foregroundStyle(.primary)
                        .lineLimit(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .frame(width: 300, alignment: .leading)
                .background(Color(.systemBackground))
            }
            .sheet(isPresented: $showSelector) {
                NavigationStack {
                    ScrollView {
                        Text(text.isEmpty ? "这条没有文字" : text)
                            .font(.system(size: 17))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                    .navigationTitle("选择文本")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showSelector = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
    }
}

extension View {
    func commentMenu(text: String, author: TiebaUser, link: URL, onReply: @escaping () -> Void) -> some View {
        modifier(CommentMenu(text: text, author: author, link: link, onReply: onReply))
    }
}

enum ThreadLink {
    static func thread(_ threadID: String) -> URL {
        URL(string: "https://tieba.baidu.com/p/\(threadID)")!
    }

    static func floor(threadID: String, postID: String) -> URL {
        URL(string: "https://tieba.baidu.com/p/\(threadID)?pid=\(postID)") ?? thread(threadID)
    }
}
