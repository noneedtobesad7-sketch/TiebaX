import SwiftUI

struct ReplyComposerView: View {
    let thread: ThreadSummary
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var expanded = false
    @State private var sending = false
    @State private var message = ""
    @State private var showLogin = false
    @State private var showEmoji = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                quotedPost
                replyTarget
                Spacer(minLength: 0)
                if !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
                if showEmoji {
                    emojiBar
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                    .accessibilityIdentifier("replyComposerClose")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("发布") { Task { await publish() } }
                        .font(.system(size: 15, weight: .semibold))
                        .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("replyComposerSend")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Button {
                        showEmoji.toggle()
                    } label: {
                        Image(systemName: "face.smiling")
                    }
                    .accessibilityLabel("表情")
                    Spacer()
                }
            }
            .sheet(isPresented: $showLogin) { LoginView() }
            .task { focused = true }
        }
        .accessibilityIdentifier("replyComposer")
    }

    private var quotedPost: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                AvatarView(user: thread.author, size: 40)
                Rectangle()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(thread.author.shownName)
                        .font(.system(size: 15, weight: .bold))
                    if !thread.author.name.isEmpty {
                        Text("@\(thread.author.name)")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(RelativeTime.string(thread.createdAt))
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                Text(thread.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(expanded ? nil : 3)
                if !thread.previewText.isEmpty, thread.previewText != thread.title {
                    Text(thread.previewText)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .lineLimit(expanded ? nil : 3)
                }
                if needsMore {
                    Button(expanded ? "收起" : "显示更多") { expanded.toggle() }
                        .font(.system(size: 14, weight: .semibold))
                }
            }
            if let media = thread.media.first {
                RemoteImage(url: TiebaURL.make(media.thumbnailURL.isEmpty ? media.originalURL : media.thumbnailURL))
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(16)
    }

    private var replyTarget: some View {
        HStack(alignment: .top, spacing: 10) {
            AccountAvatar(size: 40)
            VStack(alignment: .leading, spacing: 8) {
                Text("回复 @\(thread.author.shownName)")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                TextField("发布你的回复", text: $text, axis: .vertical)
                    .focused($focused)
                    .lineLimit(3...8)
                    .accessibilityIdentifier("replyComposerField")
            }
        }
        .padding(.horizontal, 16)
    }

    private var emojiBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Self.emojiNames, id: \.self) { name in
                    Button {
                        text += "[\(name)]"
                    } label: {
                        if let id = EmoticonCatalog.id(forToken: name), let image = EmoticonCatalog.bundledImage(id: id) {
                            Image(uiImage: image)
                                .resizable()
                                .frame(width: 28, height: 28)
                        } else {
                            Text(name).font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.secondarySystemBackground))
    }

    private var needsMore: Bool {
        thread.title.count + thread.previewText.count > 80
    }

    private func publish() async {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        guard account.isLoggedIn else {
            showLogin = true
            return
        }
        sending = true
        message = ""
        do {
            let profile = try await model.api.loginProfile()
            _ = try await model.api.addReply(
                forumName: thread.forumName,
                forumID: thread.forumID,
                threadID: thread.id,
                content: content,
                tbs: profile.tbs,
                quoteID: thread.postID.isEmpty ? nil : thread.postID
            )
            dismiss()
        } catch {
            message = error.localizedDescription
        }
        sending = false
    }

    private static let emojiNames = ["呵呵", "哈哈", "吐舌", "怒", "开心", "汗", "泪", "滑稽", "吃瓜", "大拇指"]
}
