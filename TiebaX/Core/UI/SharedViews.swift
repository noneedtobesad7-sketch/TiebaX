import SwiftUI
import UIKit

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill

    var body: some View {
        if let url, url.isFileURL, let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
        } else {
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
        grid(shown)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .padding(4)
    }

    @ViewBuilder
    private func grid(_ shown: [MediaItem]) -> some View {
        if shown.count == 1, let item = shown.first {
            let ratio = displayRatio(item)
            Color.clear
                .aspectRatio(1 / ratio, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        MediaThumb(
                            item: item,
                            width: proxy.size.width,
                            height: proxy.size.height,
                            cropTop: item.isLongImage
                        ) { onOpen(0) }
                    }
                }
                .frame(maxWidth: .infinity)
        } else if shown.count == 3 {
            HStack(spacing: 2) {
                fixedCell(shown[0], index: 0, height: 196)
                VStack(spacing: 2) {
                    fixedCell(shown[1], index: 1, height: 97)
                    fixedCell(shown[2], index: 2, height: 97)
                }
            }
            .frame(height: 196)
            .frame(maxWidth: .infinity)
        } else {
            let rows = stride(from: 0, to: shown.count, by: 2).map { start in
                Array(shown[start..<min(start + 2, shown.count)])
            }
            VStack(spacing: 2) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: 2) {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, item in
                            fixedCell(item, index: rowIndex * 2 + column, height: 132)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func displayRatio(_ item: MediaItem) -> CGFloat {
        let raw = CGFloat(item.heightOverWidth ?? 0.75)
        if item.isLongImage { return 1.2 }
        return min(max(raw, 0.5), 1.2)
    }

    private func fixedCell(_ item: MediaItem, index: Int, height: CGFloat) -> some View {
        GeometryReader { proxy in
            MediaThumb(
                item: item,
                width: proxy.size.width,
                height: height,
                cropTop: item.isLongImage
            ) { onOpen(index) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
    }
}

struct MediaThumb: View {
    let item: MediaItem
    var width: CGFloat
    var height: CGFloat
    var cropTop: Bool
    var onOpen: () -> Void
    @State private var touchStarted = Date.distantPast
    @State private var moved = false

    var body: some View {
        ZStack(alignment: cropTop ? .top : .center) {
            RemoteImage(url: TiebaURL.make(item.thumbnailURL.isEmpty ? item.originalURL : item.thumbnailURL))
                .frame(width: width, height: height, alignment: cropTop ? .top : .center)
                .clipped()
            badges
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous).inset(by: 8))
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if touchStarted == .distantPast { touchStarted = Date() }
                    if hypot(value.translation.width, value.translation.height) > 10 {
                        moved = true
                    }
                }
                .onEnded { value in
                    let distance = hypot(value.translation.width, value.translation.height)
                    let inside = value.location.x >= 8 && value.location.y >= 8
                        && value.location.x <= width - 8 && value.location.y <= height - 8
                    if !moved && distance < 10 && inside {
                        onOpen()
                    }
                    moved = false
                    touchStarted = .distantPast
                }
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("mediaThumb")
        .accessibilityAction { onOpen() }
    }

    @ViewBuilder
    private var badges: some View {
        HStack(spacing: 6) {
            if item.kind == .video {
                Image(systemName: "play.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(.black.opacity(0.55))
                    .clipShape(Circle())
            } else if item.kind == .gif {
                badge("GIF")
            }
            if item.isLongImage || cropTop {
                badge("长图")
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.7))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

struct ForumNameLink: View {
    let name: String
    var font: Font = .system(size: 14)

    var body: some View {
        if !name.isEmpty {
            NavigationLink {
                ForumView(name: name)
            } label: {
                Text(name.hasSuffix("吧") ? name : name + "吧")
                    .font(font)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("forumLink")
        }
    }
}

struct FavoriteButton: View {
    let thread: ThreadSummary
    var showsCount: Bool = true
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var archives: ArchiveStore
    @State private var heartScale = 1.0
    @State private var confirmDelete = false

    var body: some View {
        Button {
            if archives.isArchived(thread.id) {
                confirmDelete = true
            } else {
                Task { await favorite() }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: archives.isArchived(thread.id) ? "heart.fill" : "heart")
                    .foregroundStyle(archives.isArchived(thread.id) ? Color(red: 0.98, green: 0.14, blue: 0.36) : Color.secondary)
                    .scaleEffect(heartScale)
                if showsCount {
                    Text(compact(thread.likeCount))
                        .foregroundStyle(archives.isArchived(thread.id) ? Color(red: 0.98, green: 0.14, blue: 0.36) : Color.secondary)
                }
            }
            .font(.system(size: 13))
            .frame(minWidth: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(archives.isArchived(thread.id) ? "取消收藏" : "收藏")
        .accessibilityIdentifier("favoriteButton")
        .confirmationDialog("取消收藏会删除本机离线存档", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除收藏", role: .destructive) {
                archives.delete(threadID: thread.id)
            }
            Button("保留", role: .cancel) {}
        }
    }

    private func favorite() async {
        if !ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { heartScale = 1.35 }
            try? await Task.sleep(nanoseconds: 160_000_000)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { heartScale = 1 }
        }
        await archives.archive(threadID: thread.id, api: model.api, fallbackForum: thread.forumName, fallbackTitle: thread.title)
    }

    private func compact(_ value: Int) -> String {
        if value >= 10000 { return String(format: "%.1f万", Double(value) / 10000) }
        return "\(value)"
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
                    ForumNameLink(name: thread.forumName, font: .caption)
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
