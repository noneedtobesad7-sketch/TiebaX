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
    @State private var expandedFloor: FloorPost?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if let errorMessage, floors.isEmpty {
                    InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
                }
                ForEach(visibleFloors) { floor in
                    FloorRow(floor: floor, threadID: threadID) { items, index in
                        mediaSession = MediaSession(items: items, index: index, archiveID: archived == nil ? nil : threadID)
                    } onOpenNested: {
                        expandedFloor = floor
                    }
                    Divider().padding(.leading, 68)
                }
                if hasMore {
                    Button(isLoading ? "加载中…" : "加载更多楼层") { Task { await load(reset: false) } }
                        .padding()
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityIdentifier("threadScreen")
        .navigationTitle(preview?.forumName.isEmpty == false ? (preview?.forumName ?? "") + "吧" : "帖子")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(archives.isArchived(threadID) ? "已收藏" : "收藏") {
                    Task { await archives.archive(threadID: threadID, api: model.api) }
                }
                .disabled(archives.isArchived(threadID) || model.fixtureMode)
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
        .sheet(item: $expandedFloor) { floor in
            NestedReplySheet(threadID: threadID, floor: floor)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(detail?.thread.title ?? preview?.title ?? "帖子")
                .font(.title2.bold())
            if let thread = detail?.thread ?? preview {
                HStack {
                    Text(thread.author.shownName).font(.subheadline.weight(.semibold))
                    Text(RelativeTime.string(thread.createdAt)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(thread.replyCount)回复").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
    }

    private var visibleFloors: [FloorPost] {
        floors.filter { !blocks.blocks(floor: $0) }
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
}

struct FloorRow: View {
    let floor: FloorPost
    let threadID: String
    var onOpenMedia: ([MediaItem], Int) -> Void
    var onOpenNested: () -> Void
    @EnvironmentObject private var blocks: BlocklistStore

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink {
                UserView(uid: floor.author.id, fallback: floor.author)
            } label: {
                AvatarView(user: floor.author, size: 36)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(floor.author.shownName).font(.subheadline.weight(.semibold))
                    Text(floor.floor > 0 ? "\(floor.floor)楼" : "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(RelativeTime.string(floor.createdAt)).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(floor.blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
                if floor.nestedCount > 0 || !floor.nested.isEmpty {
                    Button {
                        onOpenNested()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(floor.nested.prefix(2)) { reply in
                                Text("\(reply.author.shownName)：\(reply.text)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Text("查看全部 \(max(floor.nestedCount, floor.nested.count)) 条回复")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contextMenu {
            Button("屏蔽作者", role: .destructive) {
                blocks.addUser(id: floor.author.id, name: floor.author.shownName)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: StoredBlock) -> some View {
        switch block.kind {
        case "image", "video":
            if let media = block.media {
                Button {
                    onOpenMedia([media], 0)
                } label: {
                    RemoteImage(url: localOrRemote(media.thumbnailURL.isEmpty ? media.originalURL : media.thumbnailURL))
                        .frame(maxWidth: .infinity)
                        .frame(height: media.isLongImage ? 280 : 200)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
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
            Text(block.text).font(.body).textSelection(.enabled)
        }
    }

    private func localOrRemote(_ remote: String) -> URL? {
        if let local = ArchiveStore.shared.localFile(threadID: threadID, remote: remote) {
            return local
        }
        return TiebaURL.make(remote)
    }
}

struct NestedReplySheet: View {
    let threadID: String
    let floor: FloorPost
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var replies: [NestedReply] = []
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    InlineErrorView(message: errorMessage) { Task { await load() } }
                }
                ForEach(replies) { reply in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reply.author.shownName).font(.subheadline.weight(.semibold))
                        Text(reply.text).font(.body)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("楼中楼")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        replies = floor.nested
        do {
            let more = try await model.api.nestedReplies(threadID: threadID, postID: floor.id, page: 1)
            if !more.isEmpty { replies = more }
        } catch {
            if replies.isEmpty { errorMessage = error.localizedDescription }
        }
    }
}
