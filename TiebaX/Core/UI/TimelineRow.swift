import SwiftUI
import UIKit

struct TimelineRow: View {
    let thread: ThreadSummary
    var onOpenMedia: (([MediaItem], Int) -> Void)?

    @EnvironmentObject private var blocks: BlocklistStore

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
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("threadLink-\(thread.id)")

                if !thread.media.isEmpty {
                    MediaGrid(items: thread.media) { index in
                        onOpenMedia?(thread.media, index)
                    }
                    .padding(.top, 2)
                }
                actionRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            NavigationLink {
                ThreadView(threadID: thread.id, preview: thread)
            } label: {
                Color.clear
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
        .clipped()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(thread.author.shownName)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                .lineLimit(1)
            ForumNameLink(name: thread.forumName)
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
            FavoriteButton(thread: thread)
            Spacer()
            actionLabel(systemImage: "chart.bar", text: compact(max(thread.likeCount, thread.replyCount)))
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

    private func compact(_ value: Int) -> String {
        if value >= 10000 { return String(format: "%.1f万", Double(value) / 10000) }
        return "\(value)"
    }
}
