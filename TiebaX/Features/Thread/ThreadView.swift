import SwiftUI

struct ThreadView: View {
    let threadID: String
    var preview: ThreadSummary?
    var archived: ArchivedThread?
    @EnvironmentObject private var sessions: ThreadSessionStore
    @EnvironmentObject private var chrome: AppChrome

    var body: some View {
        ThreadScreen(threadID: threadID, preview: preview, archived: archived, session: sessions.session(for: threadID))
            .onAppear { chrome.enterThread() }
            .onDisappear { chrome.leaveThread() }
    }
}

private struct ThreadScreen: View {
    let threadID: String
    var preview: ThreadSummary?
    var archived: ArchivedThread?
    @ObservedObject var session: ThreadSession

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var archives: ArchiveStore
    @EnvironmentObject private var history: ReadingHistoryStore
    @EnvironmentObject private var account: AccountStore
    @Environment(\.tabBarChrome) private var tabBarChrome

    @State private var mediaSession: MediaSession?
    @State private var floorDetail: FloorPost?
    @State private var replyExpanded = false
    @State private var replyText = ""
    @State private var replyPlaceholder = "发布你的回复"
    @State private var replyFloor: FloorPost?
    @State private var replyQuoteID = ""
    @State private var replyMessage = ""
    @State private var sendingReply = false
    @State private var showLogin = false
    @FocusState private var replyFocused: Bool

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                opPost
                    .id("threadTop")
                HStack {
                    Text("回复")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Menu(session.sort.rawValue) {
                        ForEach(ThreadFloorSort.allCases) { item in
                            Button(item.rawValue) {
                                session.sort = item
                                Task { await load(reset: true) }
                            }
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityIdentifier("floorSort")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
                if let errorMessage = session.errorMessage, session.floors.isEmpty {
                    InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
                }
                ForEach(visibleReplies) { floor in
                    ReplyRow(
                        floor: floor,
                        threadID: threadID,
                        opID: opID,
                        onOpenMedia: { items, index in
                            mediaSession = MediaSession(items: items, index: index, archiveID: archived == nil ? nil : threadID)
                        },
                        onReply: { floor, quoteID, name in
                            beginReply(floor: floor, quoteID: quoteID, name: name)
                        },
                        onOpenFloor: { floorDetail = $0 }
                    )
                    .id(floor.id)
                    Divider()
                }
                if session.hasMore && session.sort != .onlyOP {
                    LoadMoreFooter(isLoading: session.isLoading) {
                        Task { await load(reset: false) }
                    }
                }
            }
            .padding(.bottom, 28)
        }
        .scrollPosition(id: $session.scrollID, anchor: .top)
        .tracksTabBarScroll()
        .accessibilityIdentifier("threadScreen")
        .navigationTitle("帖子")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if !archives.progressText.isEmpty {
                    Text(archives.progressText)
                        .font(.caption)
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial)
                }
                replyBar
            }
        }
        .sheet(isPresented: $showLogin) { LoginView() }
        .task {
            guard !session.didLoad else { return }
            await load(reset: true)
        }
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
        .navigationDestination(item: $floorDetail) { floor in
            FloorDetailView(
                threadID: threadID,
                floor: floor,
                opID: opID,
                forumName: thread?.forumName ?? "",
                forumID: thread?.forumID ?? "",
                archived: archived != nil,
                session: session
            )
        }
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
                        .disabled(sendingReply || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("sendReply")
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            } else {
                Button {
                    beginReply(floor: nil, quoteID: "", name: "")
                } label: {
                    Text(replyPlaceholder)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("replyBar")
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, (tabBarChrome?.collapsed ?? false) ? 64 : 78)
    }

    private func beginReply(floor: FloorPost?, quoteID: String, name: String) {
        guard account.isLoggedIn else {
            showLogin = true
            return
        }
        replyFloor = floor
        replyQuoteID = quoteID
        replyPlaceholder = name.isEmpty ? "发布你的回复" : "回复 @\(name)"
        replyExpanded = true
        replyFocused = true
    }

    private func sendReply() async {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sendingReply = true
        replyMessage = ""
        do {
            let profile = try await model.api.loginProfile()
            let forumName = thread?.forumName ?? ""
            let forumID = thread?.forumID ?? ""
            let pid = try await model.api.addReply(
                forumName: forumName,
                forumID: forumID,
                threadID: threadID,
                content: text,
                tbs: profile.tbs,
                floorNumber: replyFloor?.floor,
                quoteID: replyQuoteID.isEmpty ? replyFloor?.id : replyQuoteID
            )
            insertLocalReply(text: text, pid: pid)
            replyText = ""
            replyExpanded = false
            replyFocused = false
            replyPlaceholder = "发布你的回复"
            replyFloor = nil
            replyQuoteID = ""
        } catch {
            replyMessage = error.localizedDescription
        }
        sendingReply = false
    }

    private func insertLocalReply(text: String, pid: String) {
        let author = TiebaUser(
            id: account.session?.uid ?? "",
            name: account.session?.name ?? "",
            displayName: account.session?.name ?? "",
            portrait: account.session?.portrait ?? ""
        )
        if let floor = replyFloor, let index = session.floors.firstIndex(where: { $0.id == floor.id }) {
            let nested = NestedReply(
                id: pid.isEmpty ? UUID().uuidString : pid,
                author: author,
                text: text,
                createdAt: Date().timeIntervalSince1970,
                replyToName: replyPlaceholder.replacingOccurrences(of: "回复 @", with: "")
            )
            session.floors[index].nested.append(nested)
            session.floors[index].nestedCount += 1
        } else {
            let nextFloor = (session.floors.map(\.floor).max() ?? 1) + 1
            session.floors.append(
                FloorPost(
                    id: pid.isEmpty ? UUID().uuidString : pid,
                    floor: nextFloor,
                    author: author,
                    createdAt: Date().timeIntervalSince1970,
                    text: text,
                    blocks: [StoredBlock(kind: "text", text: text, media: nil)],
                    nestedCount: 0,
                    nested: [],
                    likeCount: 0
                )
            )
        }
    }

    private var thread: ThreadSummary? { session.detail?.thread ?? preview }

    private var opID: String { thread?.author.id ?? "" }

    private var opFloor: FloorPost? {
        session.floors.first(where: { $0.floor <= 1 }) ?? session.floors.first
    }

    private var visibleReplies: [FloorPost] {
        let filtered = session.floors.filter { floor in
            if floor.id == opFloor?.id { return false }
            if blocks.blocks(floor: floor) { return false }
            if session.sort == .onlyOP { return floor.author.id == opID && !opID.isEmpty }
            return true
        }
        switch session.sort {
        case .likes:
            return filtered.sorted { ($0.likeCount ?? 0) > ($1.likeCount ?? 0) }
        case .reverse:
            return filtered.reversed()
        case .floor, .onlyOP:
            return filtered
        }
    }

    private var opPost: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                if let author = thread?.author {
                    NavigationLink {
                        UserView(uid: author.id, fallback: author)
                    } label: {
                        AvatarView(user: author, size: 48)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(author.shownName)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                            OPBadge()
                        }
                        ForumNameLink(name: thread?.forumName ?? "", font: .system(size: 13, weight: .semibold), pill: true)
                    }
                }
                Spacer()
            }
            Text(thread?.title ?? "帖子")
                .font(.system(size: 22, weight: .bold))
            if let opFloor {
                FloorContentView(blocks: opFloor.blocks, threadID: threadID, fontSize: 17) { media in
                    mediaSession = MediaSession(items: [media], index: 0, archiveID: archived == nil ? nil : threadID)
                }
            } else if let preview, !preview.previewText.isEmpty {
                EmoticonText(text: preview.previewText, font: .system(size: 17), pointSize: 17)
            }
            if let quote = thread?.quote ?? preview?.quote {
                QuoteCard(quote: quote)
            }
            metaLine
            if let thread {
                ThreadActionRow(thread: thread)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground).opacity(0.35))
        .commentMenu(
            text: opCopyText,
            author: thread?.author ?? TiebaUser(id: "", name: "", displayName: "", portrait: ""),
            link: ThreadLink.thread(threadID)
        ) {
            beginReply(floor: nil, quoteID: "", name: "")
        }
    }

    private var opCopyText: String {
        let title = thread?.title ?? ""
        let body = opFloor?.text ?? preview?.previewText ?? ""
        if body.isEmpty || body == title { return title }
        if title.isEmpty { return body }
        return title + "\n" + body
    }

    private func load(reset: Bool) async {
        if let archived {
            session.detail = ThreadDetail(thread: archived.thread, floors: archived.floors, page: 1, hasMore: false)
            session.floors = archived.floors
            session.didLoad = true
            history.record(archived.thread)
            return
        }
        if reset { session.page = 1 } else { session.page += 1 }
        session.isLoading = true
        session.errorMessage = nil
        do {
            var result = try await model.api.thread(id: threadID, page: session.page, sort: session.sort)
            if result.thread.forumName.isEmpty, let preview, !preview.forumName.isEmpty {
                result.thread.forumName = preview.forumName
            }
            if let preview {
                if result.thread.viewCount == 0 { result.thread.viewCount = preview.viewCount }
                if result.thread.shareCount == 0 { result.thread.shareCount = preview.shareCount }
                if result.thread.likeCount == 0 { result.thread.likeCount = preview.likeCount }
                if result.thread.postID.isEmpty { result.thread.postID = preview.postID }
            }
            if result.thread.postID.isEmpty, let first = result.floors.first {
                result.thread.postID = first.id
            }
            session.detail = result
            if reset {
                session.floors = result.floors
                history.record(result.thread)
            } else {
                let seen = Set(session.floors.map(\.id))
                session.floors.append(contentsOf: result.floors.filter { !seen.contains($0.id) })
            }
            session.hasMore = result.hasMore
            session.didLoad = true
        } catch {
            session.errorMessage = error.localizedDescription
        }
        session.isLoading = false
    }

    private var metaLine: some View {
        let timestamp = thread?.createdAt ?? opFloor?.createdAt ?? 0
        let date = Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        let time = DateFormatter()
        time.locale = Locale(identifier: "zh_CN")
        time.dateFormat = "HH:mm"
        let day = DateFormatter()
        day.locale = Locale(identifier: "zh_CN")
        day.dateFormat = "yyyy/MM/dd"
        let views = thread?.viewCount ?? 0
        return HStack(spacing: 4) {
            if timestamp > 0 {
                Text(time.string(from: date))
                Text("·")
                Text(day.string(from: date))
                Text("·")
            }
            Text(CountFormat.short(views)).fontWeight(.bold).foregroundStyle(.primary)
            Text("次查看")
        }
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("threadMeta")
    }
}

struct ReplyRow: View {
    let floor: FloorPost
    let threadID: String
    let opID: String
    var onOpenMedia: ([MediaItem], Int) -> Void
    var onReply: (FloorPost, String, String) -> Void
    var onOpenFloor: (FloorPost) -> Void
    @EnvironmentObject private var model: AppModel
    @State private var nested: [NestedReply] = []

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            NavigationLink {
                UserView(uid: floor.author.id, fallback: floor.author)
            } label: {
                AvatarView(user: floor.author, size: 36)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(floor.author.shownName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                        .lineLimit(1)
                    if isOP(floor.author) { OPBadge() }
                    if floor.floor > 0 {
                        Text("\(floor.floor)楼")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(RelativeTime.string(floor.createdAt)).font(.caption).foregroundStyle(.secondary)
                }
                FloorContentView(blocks: floor.blocks, threadID: threadID, fontSize: 16) { media in
                    onOpenMedia([media], 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { onOpenFloor(floor) }
                floorActions
                if floor.nestedCount > 0 || !previewItems.isEmpty {
                    nestedBox
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .commentMenu(
            text: floor.text,
            author: floor.author,
            link: ThreadLink.floor(threadID: threadID, postID: floor.id)
        ) {
            onReply(floor, floor.id, floor.author.shownName)
        }
        .task { await loadPreview() }
    }

    private var floorActions: some View {
        HStack(spacing: 0) {
            Button {
                onOpenFloor(floor)
            } label: {
                floorAction(systemImage: "bubble.left", text: CountFormat.short(max(floor.nestedCount, floor.nested.count)))
                    .frame(minWidth: 44, minHeight: 36, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("楼中楼 \(max(floor.nestedCount, floor.nested.count))")
            .accessibilityIdentifier("floorReplyCount")
            Spacer(minLength: 0)
            floorAction(systemImage: "heart", text: CountFormat.short(floor.likeCount ?? 0))
                .accessibilityLabel("点赞 \(floor.likeCount ?? 0)")
                .accessibilityIdentifier("floorLike")
            Spacer(minLength: 0)
            ShareLink(item: URL(string: "https://tieba.baidu.com/p/\(threadID)")!) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("分享")
        }
        .padding(.top, 2)
    }

    private func floorAction(systemImage: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(text)
        }
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
    }

    private var previewItems: [NestedReply] {
        let items = nested.isEmpty ? floor.nested : nested
        return Array(items.prefix(3))
    }

    private var nestedBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(previewItems.enumerated()), id: \.element.id) { index, reply in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(reply.author.shownName)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                        if isOP(reply.author) { OPBadge() }
                        if !reply.replyToName.isEmpty {
                            Text("回复 @\(reply.replyToName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    EmoticonText(text: reply.text, font: .system(size: 14), pointSize: 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .commentMenu(
                    text: reply.text,
                    author: reply.author,
                    link: ThreadLink.floor(threadID: threadID, postID: reply.id)
                ) {
                    onReply(floor, reply.id, reply.author.shownName)
                }
                if index < previewItems.count - 1 {
                    Divider()
                }
            }
            let total = max(floor.nestedCount, nested.count, floor.nested.count)
            if total > previewItems.count {
                Text("查看全部 \(total) 条回复")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                    .accessibilityIdentifier("viewAllReplies")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { onOpenFloor(floor) }
        .accessibilityIdentifier("nestedPreview")
    }

    private func isOP(_ user: TiebaUser) -> Bool {
        !opID.isEmpty && user.id == opID
    }

    private func loadPreview() async {
        nested = floor.nested
        guard floor.nestedCount > floor.nested.count else { return }
        if let more = try? await model.api.nestedReplies(threadID: threadID, postID: floor.id, page: 1), !more.items.isEmpty {
            nested = more.items
        }
    }
}

struct OPBadge: View {
    var body: some View {
        Text("楼主")
            .font(.caption2.bold())
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color(red: 0.11, green: 0.61, blue: 0.94).opacity(0.15))
            .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
            .clipShape(Capsule())
            .accessibilityIdentifier("opBadge")
    }
}

struct FloorContentView: View {
    let blocks: [StoredBlock]
    let threadID: String
    var fontSize: CGFloat = 16
    var onOpen: (MediaItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                if group.count == 1, let block = group.first, block.kind == "image" || block.kind == "video" {
                    FloorBlockView(block: block, threadID: threadID, onOpen: onOpen)
                } else {
                    EmoticonText(
                        text: group.map(\.text).joined(),
                        font: .system(size: fontSize),
                        pointSize: fontSize
                    )
                }
            }
        }
    }

    private var groups: [[StoredBlock]] {
        var result: [[StoredBlock]] = []
        for block in blocks {
            if block.kind == "image" || block.kind == "video" {
                result.append([block])
            } else if result.last?.last?.kind != "image", result.last?.last?.kind != "video", !result.isEmpty {
                result[result.count - 1].append(block)
            } else {
                result.append([block])
            }
        }
        return result
    }
}

struct FloorBlockView: View {
    let block: StoredBlock
    let threadID: String
    var onOpen: (MediaItem) -> Void

    var body: some View {
        switch block.kind {
        case "image", "video":
            if let media = block.media {
                Color.clear
                    .aspectRatio(1 / displayRatio(media), contentMode: .fit)
                    .overlay {
                        GeometryReader { proxy in
                            MediaThumb(
                                item: localItem(media),
                                width: proxy.size.width,
                                height: proxy.size.height,
                                cropTop: media.isLongImage
                            ) {
                                onOpen(media)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("floorMedia")
            }
        case "link":
            Text(block.text).font(.body).foregroundStyle(.tint)
        default:
            EmoticonText(text: block.text, font: .system(size: 16), pointSize: 16)
        }
    }

    private func displayRatio(_ media: MediaItem) -> CGFloat {
        if media.isLongImage { return 1.2 }
        let raw = CGFloat(media.heightOverWidth ?? 0.75)
        return min(max(raw, 0.5), 1.2)
    }

    private func localItem(_ media: MediaItem) -> MediaItem {
        var copy = media
        if let local = ArchiveStore.shared.localFile(threadID: threadID, remote: media.thumbnailURL.isEmpty ? media.originalURL : media.thumbnailURL) {
            copy.thumbnailURL = local.absoluteString
        }
        if let local = ArchiveStore.shared.localFile(threadID: threadID, remote: media.originalURL) {
            copy.originalURL = local.absoluteString
        }
        return copy
    }
}
