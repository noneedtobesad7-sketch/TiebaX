import SwiftUI

struct ThreadView: View {
    let threadID: String
    var preview: ThreadSummary?
    var archived: ArchivedThread?

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var archives: ArchiveStore
    @EnvironmentObject private var history: ReadingHistoryStore

    @State private var detail: ThreadDetail?
    @State private var floors: [FloorPost] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var mediaSession: MediaSession?
    @State private var onlyOP = false
    @State private var heartScale = 1.0

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                opPost
                HStack {
                    Text("回复")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button(onlyOP ? "查看全部" : "只看楼主") { onlyOP.toggle() }
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
                if let errorMessage, floors.isEmpty {
                    InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
                }
                ForEach(visibleReplies) { floor in
                    ReplyRow(
                        floor: floor,
                        threadID: threadID,
                        opID: opID,
                        onOpenMedia: { items, index in
                            mediaSession = MediaSession(items: items, index: index, archiveID: archived == nil ? nil : threadID)
                        }
                    )
                    Divider().padding(.leading, 62)
                }
                if hasMore && !onlyOP {
                    Button(isLoading ? "加载中…" : "加载更多回复") { Task { await load(reset: false) } }
                        .padding()
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 72)
        }
        .accessibilityIdentifier("threadScreen")
        .navigationTitle("帖子")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await favorite() }
                } label: {
                    Image(systemName: archives.isArchived(threadID) ? "heart.fill" : "heart")
                        .foregroundStyle(archives.isArchived(threadID) ? Color(red: 0.98, green: 0.14, blue: 0.36) : Color.primary)
                        .scaleEffect(heartScale)
                }
                .disabled(archives.isArchived(threadID))
                .accessibilityLabel(archives.isArchived(threadID) ? "已收藏" : "收藏")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !archives.progressText.isEmpty {
                Text(archives.progressText)
                    .font(.caption)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(.ultraThinMaterial)
            }
        }
        .task { await load(reset: true) }
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
    }

    private var thread: ThreadSummary? { detail?.thread ?? preview }

    private var opID: String { thread?.author.id ?? "" }

    private var opFloor: FloorPost? {
        floors.first(where: { $0.floor <= 1 }) ?? floors.first
    }

    private var visibleReplies: [FloorPost] {
        floors.filter { floor in
            if floor.id == opFloor?.id { return false }
            if blocks.blocks(floor: floor) { return false }
            if onlyOP { return floor.author.id == opID && !opID.isEmpty }
            return true
        }
    }

    private var opPost: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                if let author = thread?.author {
                    NavigationLink {
                        UserView(uid: author.id, fallback: author)
                    } label: {
                        AvatarView(user: author, size: 44)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(author.shownName).font(.system(size: 16, weight: .bold))
                            Text("楼主")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(red: 0.11, green: 0.61, blue: 0.94).opacity(0.15))
                                .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                                .clipShape(Capsule())
                                .accessibilityIdentifier("opBadge")
                        }
                        if let forum = thread?.forumName, !forum.isEmpty {
                            NavigationLink(forum + "吧") { ForumView(name: forum) }
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
            }
            Text(thread?.title ?? "帖子")
                .font(.system(size: 20, weight: .bold))
            if let opFloor {
                ForEach(Array(opFloor.blocks.enumerated()), id: \.offset) { _, block in
                    FloorBlockView(block: block, threadID: threadID) { media in
                        mediaSession = MediaSession(items: [media], index: 0, archiveID: archived == nil ? nil : threadID)
                    }
                }
            } else if let preview, !preview.previewText.isEmpty {
                Text(preview.previewText).font(.system(size: 16))
            }
            Text(fullTime(thread?.createdAt ?? opFloor?.createdAt ?? 0))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Text("\(thread?.replyCount ?? 0) 回复")
                Text("\(thread?.likeCount ?? 0) 赞")
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private func favorite() async {
        guard !archives.isArchived(threadID) else { return }
        if !ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { heartScale = 1.35 }
            try? await Task.sleep(nanoseconds: 160_000_000)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { heartScale = 1 }
        }
        await archives.archive(threadID: threadID, api: model.api)
    }

    private func load(reset: Bool) async {
        if let archived {
            detail = ThreadDetail(thread: archived.thread, floors: archived.floors, page: 1, hasMore: false)
            floors = archived.floors
            history.record(archived.thread)
            return
        }
        if reset { page = 1 } else { page += 1 }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await model.api.thread(id: threadID, page: page)
            detail = result
            if reset {
                floors = result.floors
                history.record(result.thread)
            } else {
                let seen = Set(floors.map(\.id))
                floors.append(contentsOf: result.floors.filter { !seen.contains($0.id) })
            }
            hasMore = result.hasMore
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func fullTime(_ timestamp: TimeInterval) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

struct ReplyRow: View {
    let floor: FloorPost
    let threadID: String
    let opID: String
    var onOpenMedia: ([MediaItem], Int) -> Void
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var model: AppModel
    @State private var nested: [NestedReply] = []
    @State private var expanded = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                NavigationLink {
                    UserView(uid: floor.author.id, fallback: floor.author)
                } label: {
                    AvatarView(user: floor.author, size: 36)
                }
                .buttonStyle(.plain)
                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(floor.author.shownName).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    if isOP(floor.author) { OPBadge() }
                    if floor.floor > 0 {
                        Text("\(floor.floor)楼").font(.caption2).foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Text(RelativeTime.string(floor.createdAt)).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(floor.blocks.enumerated()), id: \.offset) { _, block in
                    FloorBlockView(block: block, threadID: threadID) { media in
                        onOpenMedia([media], 0)
                    }
                }
                if floor.nestedCount > 0 || !floor.nested.isEmpty {
                    Button(expanded ? "收起楼中楼" : "展开楼中楼") {
                        expanded.toggle()
                        if expanded { Task { await loadNested() } }
                    }
                    .font(.caption.weight(.semibold))
                    if expanded {
                        ForEach(nested.isEmpty ? floor.nested : nested) { reply in
                            HStack(alignment: .top, spacing: 8) {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.12))
                                    .frame(width: 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(reply.author.shownName).font(.caption.weight(.semibold))
                                        if isOP(reply.author) { OPBadge() }
                                    }
                                    Text(reply.text).font(.system(size: 14))
                                }
                            }
                            .padding(.leading, 8)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contextMenu {
            Button("屏蔽作者", role: .destructive) {
                blocks.addUser(id: floor.author.id, name: floor.author.shownName)
            }
        }
    }

    private func isOP(_ user: TiebaUser) -> Bool {
        !opID.isEmpty && user.id == opID
    }

    private func loadNested() async {
        nested = floor.nested
        if let more = try? await model.api.nestedReplies(threadID: threadID, postID: floor.id, page: 1), !more.isEmpty {
            nested = more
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

struct FloorBlockView: View {
    let block: StoredBlock
    let threadID: String
    var onOpen: (MediaItem) -> Void

    var body: some View {
        switch block.kind {
        case "image", "video":
            if let media = block.media {
                Button {
                    onOpen(media)
                } label: {
                    RemoteImage(url: localOrRemote(media.thumbnailURL.isEmpty ? media.originalURL : media.thumbnailURL))
                        .frame(maxWidth: .infinity)
                        .frame(height: media.isLongImage ? 280 : 200)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
                        .overlay {
                            if media.kind == .video {
                                Image(systemName: "play.circle.fill").font(.largeTitle).foregroundStyle(.white)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("floorMedia")
            }
        case "link":
            Text(block.text).font(.body).foregroundStyle(.tint)
        default:
            Text(block.text).font(.system(size: 16)).textSelection(.enabled)
        }
    }

    private func localOrRemote(_ remote: String) -> URL? {
        if let local = ArchiveStore.shared.localFile(threadID: threadID, remote: remote) {
            return local
        }
        return TiebaURL.make(remote)
    }
}
