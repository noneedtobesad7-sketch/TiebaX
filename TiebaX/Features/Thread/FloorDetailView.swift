import SwiftUI

struct FloorDetailView: View {
    let threadID: String
    let floor: FloorPost
    let opID: String
    let forumName: String
    let forumID: String
    let archived: Bool
    @ObservedObject var session: ThreadSession

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var chrome: AppChrome
    @Environment(\.tabBarChrome) private var tabBarChrome

    @State private var replies: [NestedReply] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var mediaSession: MediaSession?
    @State private var replyExpanded = false
    @State private var replyText = ""
    @State private var replyPlaceholder = "发布你的回复"
    @State private var quoteID = ""
    @State private var replyMessage = ""
    @State private var sending = false
    @State private var showLogin = false
    @FocusState private var replyFocused: Bool

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                focusedFloor
                Divider()
                Text("回复")
                    .font(.system(size: 15, weight: .bold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                if let errorMessage, replies.isEmpty {
                    InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
                }
                ForEach(visibleReplies) { reply in
                    nestedRow(reply)
                    Divider()
                }
                if hasMore {
                    LoadMoreFooter(isLoading: loading) {
                        Task { await load(reset: false) }
                    }
                }
            }
            .padding(.bottom, 28)
        }
        .tracksTabBarScroll()
        .navigationTitle("楼层")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("floorDetailScreen")
        .safeAreaInset(edge: .bottom) { replyBar }
        .sheet(isPresented: $showLogin) { LoginView() }
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
        .onAppear { chrome.enterThread() }
        .onDisappear { chrome.leaveThread() }
        .task { await load(reset: true) }
    }

    private var visibleReplies: [NestedReply] {
        replies.filter { !blocks.blocks(user: $0.author) }
    }

    private var focusedFloor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                NavigationLink {
                    UserView(uid: floor.author.id, fallback: floor.author)
                } label: {
                    AvatarView(user: floor.author, size: 48)
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(floor.author.shownName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                        if isOP(floor.author) { OPBadge() }
                        if floor.floor > 0 {
                            Text("\(floor.floor)楼")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(RelativeTime.string(floor.createdAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            FloorContentView(blocks: floor.blocks, threadID: threadID, fontSize: 17) { media in
                mediaSession = MediaSession(items: [media], index: 0, archiveID: archived ? threadID : nil)
            }
            HStack(spacing: 0) {
                Button {
                    beginReply(quoteID: floor.id, name: floor.author.shownName)
                } label: {
                    actionLabel(systemImage: "bubble.left", text: CountFormat.short(max(floor.nestedCount, replies.count)))
                }
                .buttonStyle(.plain)
                Spacer()
                actionLabel(systemImage: "heart", text: CountFormat.short(floor.likeCount ?? 0))
                Spacer()
                ShareLink(item: ThreadLink.floor(threadID: threadID, postID: floor.id)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                }
            }
        }
        .padding(16)
        .commentMenu(
            text: floor.text,
            author: floor.author,
            link: ThreadLink.floor(threadID: threadID, postID: floor.id)
        ) {
            beginReply(quoteID: floor.id, name: floor.author.shownName)
        }
    }

    private func nestedRow(_ reply: NestedReply) -> some View {
        HStack(alignment: .top, spacing: 10) {
            NavigationLink {
                UserView(uid: reply.author.id, fallback: reply.author)
            } label: {
                AvatarView(user: reply.author, size: 36)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(reply.author.shownName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                        .lineLimit(1)
                    if isOP(reply.author) { OPBadge() }
                    Spacer()
                    Text(RelativeTime.string(reply.createdAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !reply.replyToName.isEmpty {
                    Text("回复 @\(reply.replyToName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                EmoticonText(text: reply.text, font: .system(size: 16), pointSize: 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 16) {
                    Button {
                        beginReply(quoteID: reply.id, name: reply.author.shownName)
                    } label: {
                        Image(systemName: "bubble.left")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 28, minHeight: 28, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("回复 \(reply.author.shownName)")
                    .accessibilityIdentifier("nestedReplyButton")
                    HStack(spacing: 4) {
                        Image(systemName: "heart")
                        Text(CountFormat.short(reply.likeCount ?? 0))
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("点赞 \(reply.likeCount ?? 0)")
                    .accessibilityIdentifier("nestedLike")
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture {
            beginReply(quoteID: reply.id, name: reply.author.shownName)
        }
        .commentMenu(
            text: reply.text,
            author: reply.author,
            link: ThreadLink.floor(threadID: threadID, postID: reply.id)
        ) {
            beginReply(quoteID: reply.id, name: reply.author.shownName)
        }
        .accessibilityIdentifier("nestedReply-\(reply.id)")
    }

    private var replyBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if replyExpanded {
                TextField(replyPlaceholder, text: $replyText, axis: .vertical)
                    .focused($replyFocused)
                    .lineLimit(1...5)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                HStack {
                    if !replyMessage.isEmpty {
                        Text(replyMessage).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("发送") { Task { await sendReply() } }
                        .font(.system(size: 15, weight: .semibold))
                        .disabled(sending || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            } else {
                Button {
                    beginReply(quoteID: floor.id, name: floor.author.shownName)
                } label: {
                    Text("发布你的回复")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("floorReplyBar")
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, (tabBarChrome?.collapsed ?? false) ? 58 : 68)
    }

    private func actionLabel(systemImage: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(text)
        }
        .font(.system(size: 15))
        .foregroundStyle(.secondary)
        .frame(minHeight: 36)
    }

    private func beginReply(quoteID: String, name: String) {
        guard account.isLoggedIn else {
            showLogin = true
            return
        }
        self.quoteID = quoteID
        replyPlaceholder = name.isEmpty ? "发布你的回复" : "回复 @\(name)"
        replyExpanded = true
        replyFocused = true
    }

    private func sendReply() async {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        replyMessage = ""
        do {
            let profile = try await model.api.loginProfile()
            let pid = try await model.api.addReply(
                forumName: forumName,
                forumID: forumID,
                threadID: threadID,
                content: text,
                tbs: profile.tbs,
                floorNumber: floor.floor,
                quoteID: quoteID.isEmpty ? floor.id : quoteID
            )
            let author = TiebaUser(
                id: account.session?.uid ?? "",
                name: account.session?.name ?? "",
                displayName: account.session?.name ?? "",
                portrait: account.session?.portrait ?? ""
            )
            let nested = NestedReply(
                id: pid.isEmpty ? UUID().uuidString : pid,
                author: author,
                text: text,
                createdAt: Date().timeIntervalSince1970,
                replyToName: replyPlaceholder.replacingOccurrences(of: "回复 @", with: ""),
                likeCount: 0
            )
            replies.append(nested)
            if let index = session.floors.firstIndex(where: { $0.id == floor.id }) {
                session.floors[index].nested.append(nested)
                session.floors[index].nestedCount += 1
            }
            replyText = ""
            replyExpanded = false
            replyFocused = false
            quoteID = ""
        } catch {
            replyMessage = error.localizedDescription
        }
        sending = false
    }

    private func load(reset: Bool) async {
        if loading { return }
        if reset {
            page = 1
            hasMore = true
            replies = floor.nested
        } else {
            page += 1
        }
        if archived {
            hasMore = false
            return
        }
        loading = true
        errorMessage = nil
        do {
            let result = try await model.api.nestedReplies(threadID: threadID, postID: floor.id, page: page)
            if reset {
                replies = result.items.isEmpty ? floor.nested : result.items
            } else {
                let seen = Set(replies.map(\.id))
                replies.append(contentsOf: result.items.filter { !seen.contains($0.id) })
            }
            hasMore = result.hasMore
        } catch {
            errorMessage = error.localizedDescription
            if !reset { page = max(1, page - 1) }
        }
        loading = false
    }

    private func isOP(_ user: TiebaUser) -> Bool {
        !opID.isEmpty && user.id == opID
    }
}
