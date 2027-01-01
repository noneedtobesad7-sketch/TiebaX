import SwiftUI
import UIKit

struct TimelineRow: View {
    let thread: ThreadSummary
    var onOpenMedia: (([MediaItem], Int) -> Void)?

    @EnvironmentObject private var blocks: BlocklistStore
    @State private var openThread = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            NavigationLink {
                UserView(uid: thread.author.id, fallback: thread.author)
            } label: {
                AvatarView(user: thread.author, size: 40)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    header
                    Button {
                        openThread = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if thread.isTop {
                                    Text("置顶")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.16))
                                        .foregroundStyle(.orange)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                                Text(thread.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !thread.previewText.isEmpty, thread.previewText != thread.title {
                                EmoticonText(text: thread.previewText, font: .system(size: 15), pointSize: 15, lineLimit: 4)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("threadLink-\(thread.id)")

                    if !thread.media.isEmpty {
                        MediaGrid(items: thread.media, opensOnTap: true) { index in
                            onOpenMedia?(thread.media, index)
                        }
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                    }

                    if let quote = thread.quote {
                        QuoteCard(quote: quote)
                            .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    Button {
                        openThread = true
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                }

                ThreadActionRow(thread: thread)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .navigationDestination(isPresented: $openThread) {
            ThreadView(threadID: thread.id, preview: thread)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Button {
                openThread = true
            } label: {
                HStack(spacing: 4) {
                    Text(thread.author.shownName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(red: 0.11, green: 0.61, blue: 0.94))
                        .lineLimit(1)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(RelativeTime.string(thread.createdAt))
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            ForumNameLink(name: thread.forumName)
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
}
