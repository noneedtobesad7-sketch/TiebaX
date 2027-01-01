import SwiftUI

struct HotListView: View {
    @Binding var drawerOpen: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var topics: [HotTopic] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @StateObject private var headerCollapse = HeaderCollapseState()

    var body: some View {
        CollapsingChrome(state: headerCollapse) {
            TopLevelHeader(title: "热榜", drawerOpen: $drawerOpen)
        } content: {
            List {
            if let errorMessage, topics.isEmpty {
                InlineErrorView(message: errorMessage) { Task { await load() } }
                    .listRowSeparator(.hidden)
            }
            ForEach(visible) { topic in
                NavigationLink {
                    TopicView(topic: topic)
                } label: {
                    HotRow(topic: topic)
                }
            }
        }
        .listStyle(.plain)
        .tracksTabBarScroll()
        .tracksHeaderScroll(headerCollapse)
        .refreshable { await load() }
        .task { if topics.isEmpty { await load() } }
        .overlay {
            if isLoading && topics.isEmpty { ProgressView("正在加载热榜") }
        }
        }
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("hotScreen")
    }

    private var visible: [HotTopic] {
        topics.filter { !blocks.blocks(topic: $0) }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            topics = try await model.api.hotTopics()
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct HotRow: View {
    let topic: HotTopic

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(topic.rank)")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(topic.rank <= 3 ? Color.red : Color.secondary)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(topic.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if !topic.tag.isEmpty {
                        Text(topic.tag)
                            .font(.caption2.bold())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(tagColor.opacity(0.15))
                            .foregroundStyle(tagColor)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                Text(heatText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let url = TiebaURL.make(topic.thumbnail) {
                RemoteImage(url: url)
                    .frame(width: 56, height: 56)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.vertical, 8)
    }

    private var tagColor: Color {
        switch topic.tag {
        case "爆": return .red
        case "热": return .orange
        case "新": return .blue
        default: return .secondary
        }
    }

    private var heatText: String {
        if topic.heat >= 10000 {
            return String(format: "%.1f万热度", Double(topic.heat) / 10000)
        }
        return "\(topic.heat)热度"
    }
}

struct TopicView: View {
    let topic: HotTopic
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @EnvironmentObject private var settings: AppSettings
    @State private var threads: [ThreadSummary] = []
    @State private var page = 1
    @State private var cursor = ""
    @State private var hasMore = true
    @State private var errorMessage: String?
    @State private var isLoading = false

    var body: some View {
        List {
            Section {
                Text(topic.summary.isEmpty ? topic.title : topic.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let errorMessage, threads.isEmpty {
                InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
            }
            ForEach(threads.filter { !blocks.blocks(thread: $0) && !settings.hides($0) }) { thread in
                NavigationLink {
                    ThreadView(threadID: thread.id, preview: thread)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(thread.title).font(.body.weight(.semibold))
                        Text("\(thread.forumName)吧 · \(thread.replyCount)回复")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            if hasMore {
                LoadMoreFooter(isLoading: isLoading) {
                    Task { await load(reset: false) }
                }
            }
        }
        .navigationTitle(topic.title)
        .navigationBarTitleDisplayMode(.inline)
        .tracksTabBarScroll()
        .task { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        if reset {
            page = 1
            cursor = ""
        } else {
            page += 1
        }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await model.api.topicThreads(id: topic.id, name: topic.title, page: page, cursor: cursor)
            if reset { threads = result.threads } else {
                let seen = Set(threads.map(\.id))
                threads.append(contentsOf: result.threads.filter { !seen.contains($0.id) })
            }
            cursor = result.cursor
            hasMore = result.hasMore
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
