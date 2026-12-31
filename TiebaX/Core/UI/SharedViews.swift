import SwiftUI

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: contentMode)
            case .failure:
                placeholder
            case .empty:
                placeholder.overlay(ProgressView().controlSize(.small))
            @unknown default:
                placeholder
            }
        }
    }

    private var placeholder: some View {
        Rectangle().fill(Color(.tertiarySystemFill))
    }
}

struct AvatarView: View {
    let user: TiebaUser
    var size: CGFloat = 40

    var body: some View {
        RemoteImage(url: user.portraitURL)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color(.separator), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

struct InlineErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重试", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}

struct EmptyStateView: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

struct MediaGrid: View {
    let items: [MediaItem]
    var onOpen: (Int) -> Void

    var body: some View {
        let shown = Array(items.prefix(4))
        Group {
            if shown.count == 1, let item = shown.first {
                mediaCell(item, index: 0, height: item.isLongImage ? 280 : 200)
            } else if shown.count == 3 {
                HStack(spacing: 2) {
                    mediaCell(shown[0], index: 0, height: 196)
                    VStack(spacing: 2) {
                        mediaCell(shown[1], index: 1, height: 97)
                        mediaCell(shown[2], index: 2, height: 97)
                    }
                }
            } else {
                let rows = stride(from: 0, to: shown.count, by: 2).map { start in
                    Array(shown[start..<min(start + 2, shown.count)])
                }
                VStack(spacing: 2) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                        HStack(spacing: 2) {
                            ForEach(Array(row.enumerated()), id: \.offset) { column, item in
                                mediaCell(item, index: rowIndex * 2 + column, height: 132)
                            }
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
    }

    private func mediaCell(_ item: MediaItem, index: Int, height: CGFloat) -> some View {
        Button {
            onOpen(index)
        } label: {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: TiebaURL.make(item.thumbnailURL.isEmpty ? item.originalURL : item.thumbnailURL))
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipped()
                if item.kind == .video {
                    Image(systemName: "play.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(.black.opacity(0.55))
                        .clipShape(Circle())
                        .padding(8)
                } else if item.kind == .gif {
                    Text("GIF")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.7))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(8)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mediaThumb")
    }
}

struct ThreadCard: View {
    let thread: ThreadSummary
    var onOpenMedia: (([MediaItem], Int) -> Void)?
    @EnvironmentObject private var blocks: BlocklistStore

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink {
                UserView(uid: thread.author.id, fallback: thread.author)
            } label: {
                AvatarView(user: thread.author)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(thread.author.shownName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if !thread.forumName.isEmpty {
                        Text(thread.forumName + "吧")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(RelativeTime.string(thread.createdAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(thread.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if !thread.previewText.isEmpty, thread.previewText != thread.title {
                    Text(thread.previewText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
                if !thread.media.isEmpty {
                    MediaGrid(items: thread.media) { index in
                        onOpenMedia?(thread.media, index)
                    }
                }
                HStack(spacing: 18) {
                    Label("\(thread.replyCount)", systemImage: "bubble.left")
                    Label("\(thread.likeCount)", systemImage: "heart")
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .contextMenu {
            Button("屏蔽作者", role: .destructive) {
                blocks.addUser(id: thread.author.id, name: thread.author.shownName)
            }
            if !thread.forumName.isEmpty {
                Button("屏蔽此吧", role: .destructive) {
                    blocks.addForum(thread.forumName)
                }
            }
        }
    }
}

enum RelativeTime {
    static func string(_ timestamp: TimeInterval) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60))分钟" }
        if seconds < 86400 { return "\(Int(seconds / 3600))小时" }
        if seconds < 86400 * 7 { return "\(Int(seconds / 86400))天" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }
}

struct ByteFormat {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
