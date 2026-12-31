import SwiftUI
import UIKit

struct TimelineRow: View {
    let thread: ThreadSummary
    var onOpenMedia: (([MediaItem], Int) -> Void)?

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var archives: ArchiveStore
    @State private var heartScale = 1.0

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            NavigationLink {
                UserView(uid: thread.author.id, fallback: thread.author)
            } label: {
                AvatarView(user: thread.author, size: 40)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                header
                NavigationLink {
                    ThreadView(threadID: thread.id, preview: thread)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(thread.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if !thread.previewText.isEmpty, thread.previewText != thread.title {
                            Text(thread.previewText)
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)
                                .lineLimit(4)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                if !thread.media.isEmpty {
                    MediaGrid(items: thread.media) { index in
                        onOpenMedia?(thread.media, index)
                    }
                    .padding(.top, 6)
                }
                actionRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(thread.author.shownName)
                .font(.system(size: 15, weight: .bold))
                .lineLimit(1)
            if !thread.forumName.isEmpty {
                NavigationLink {
                    ForumView(name: thread.forumName)
                } label: {
                    Text(thread.forumName + "吧")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            Text("·")
                .foregroundStyle(.secondary)
            Text(RelativeTime.string(thread.createdAt))
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Menu {
                Button("屏蔽作者", role: .destructive) {
                    blocks.addUser(id: thread.author.id, name: thread.author.shownName)
                }
                if !thread.forumName.isEmpty {
                    Button("屏蔽此吧", role: .destructive) {
                        blocks.addForum(thread.forumName)
                    }
                }
                Button("复制链接") {
                    UIPasteboard.general.string = "https://tieba.baidu.com/p/\(thread.id)"
                }
                ShareLink(item: URL(string: "https://tieba.baidu.com/p/\(thread.id)")!) {
                    Text("分享")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 22)
            }
            .accessibilityLabel("更多")
        }
    }

    private var actionRow: some View {
        HStack(spacing: 0) {
            actionLabel(systemImage: "bubble.left", text: compact(thread.replyCount))
            Spacer()
            ShareLink(item: URL(string: "https://tieba.baidu.com/p/\(thread.id)")!) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 28)
            }
            Spacer()
            Button {
                Task { await toggleFavorite() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: archives.isArchived(thread.id) ? "heart.fill" : "heart")
                        .foregroundStyle(archives.isArchived(thread.id) ? Color(red: 0.98, green: 0.14, blue: 0.36) : Color.secondary)
                        .scaleEffect(heartScale)
                    Text(compact(thread.likeCount))
                        .foregroundStyle(archives.isArchived(thread.id) ? Color(red: 0.98, green: 0.14, blue: 0.36) : Color.secondary)
                }
                .font(.system(size: 13))
                .frame(minWidth: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(archives.isArchived(thread.id) ? "已收藏" : "收藏")
            .disabled(archives.isArchived(thread.id))
            Spacer()
            actionLabel(systemImage: "chart.bar", text: compact(max(thread.likeCount, thread.replyCount)))
            Spacer()
            Image(systemName: "bookmark")
                .font(.system(size: 14))
                .foregroundStyle(archives.isArchived(thread.id) ? Color.primary : Color.secondary)
        }
        .padding(.top, 6)
    }

    private func actionLabel(systemImage: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(text)
        }
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
    }

    private func toggleFavorite() async {
        guard !archives.isArchived(thread.id) else { return }
        if !ProcessInfo.processInfo.arguments.contains("-disableAnimations") {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.45)) { heartScale = 1.35 }
            try? await Task.sleep(nanoseconds: 160_000_000)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { heartScale = 1 }
        }
        await archives.archive(threadID: thread.id, api: model.api)
    }

    private func compact(_ value: Int) -> String {
        if value >= 10000 { return String(format: "%.1f万", Double(value) / 10000) }
        return "\(value)"
    }
}
