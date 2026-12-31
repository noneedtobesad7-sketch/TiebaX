import SwiftUI

struct FavoritesView: View {
    @EnvironmentObject private var archives: ArchiveStore
    @EnvironmentObject private var history: ReadingHistoryStore
    @State private var query = ""
    @State private var segment = 0

    init(initialSegment: Int = 0) {
        _segment = State(initialValue: initialSegment)
    }

    var body: some View {
        VStack {
            Picker("列表", selection: $segment) {
                Text("收藏归档").tag(0)
                Text("阅读历史").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            if segment == 0 {
                archiveList
            } else {
                historyList
            }
        }
        .navigationTitle("收藏")
        .searchable(text: $query, prompt: "搜索收藏或历史")
        .onAppear { archives.repairForumNames() }
    }

    private func forumLabel(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "未知吧" }
        return trimmed.hasSuffix("吧") ? trimmed : trimmed + "吧"
    }

    private var archiveList: some View {
        List {
            Section {
                Text("已占用 \(ByteFormat.string(archives.totalBytes)) · \(archives.records.count) 帖")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if filteredArchives.isEmpty {
                EmptyStateView(title: "还没有本地收藏", subtitle: "在帖子页点收藏，会把楼层和媒体存到本机")
                    .listRowSeparator(.hidden)
            }
            ForEach(filteredArchives) { record in
                NavigationLink {
                    ArchivedThreadLoader(threadID: record.id)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.title).font(.body.weight(.semibold)).lineLimit(2)
                        Text("\(forumLabel(record.forumName)) · \(record.floorCount)楼 · \(ByteFormat.string(record.byteSize))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { offsets in
                for index in offsets {
                    archives.delete(threadID: filteredArchives[index].id)
                }
            }
        }
        .listStyle(.plain)
        .tracksTabBarScroll()
    }

    private var historyList: some View {
        List {
            if filteredHistory.isEmpty {
                EmptyStateView(title: "还没有阅读历史", subtitle: "打开过的帖子会记在这里")
                    .listRowSeparator(.hidden)
            }
            ForEach(filteredHistory) { item in
                NavigationLink {
                    ThreadView(threadID: item.id, preview: nil)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.body.weight(.semibold)).lineLimit(2)
                        Text(item.forumName.isEmpty ? "帖子" : item.forumName + "吧")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !history.items.isEmpty {
                Button("清空阅读历史", role: .destructive) { history.clear() }
            }
        }
        .listStyle(.plain)
        .tracksTabBarScroll()
    }

    private var filteredArchives: [ArchiveRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return archives.records }
        return archives.records.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.forumName.localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredHistory: [HistoryRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return history.items }
        return history.items.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.forumName.localizedCaseInsensitiveContains(q)
        }
    }
}

struct ArchivedThreadLoader: View {
    let threadID: String
    @EnvironmentObject private var archives: ArchiveStore

    var body: some View {
        if let archived = archives.load(threadID: threadID) {
            ThreadView(threadID: threadID, preview: archived.thread, archived: archived)
        } else {
            EmptyStateView(title: "归档不存在", subtitle: "这条收藏可能已被删除")
        }
    }
}
