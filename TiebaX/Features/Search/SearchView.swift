import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var history: SearchHistoryStore
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var query = ""
    @State private var submitted = ""
    @State private var scope: SearchScope = .threads
    @State private var threads: [ThreadSummary] = []
    @State private var forums: [ForumHit] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    enum SearchScope: String, CaseIterable {
        case threads = "帖子"
        case forums = "贴吧"
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            if submitted.isEmpty || focused && query != submitted {
                historyPanel
            } else {
                results
            }
        }
        .navigationTitle("搜索")
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-snapshotSearch") {
                focused = true
            }
        }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索贴吧或帖子", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { Task { await runSearch(reset: true) } }
                .accessibilityIdentifier("searchField")
            if !query.isEmpty {
                Button {
                    query = ""
                    submitted = ""
                    threads = []
                    forums = []
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var historyPanel: some View {
        List {
            if history.items.isEmpty {
                EmptyStateView(title: "没有搜索历史", subtitle: "搜过的贴吧和帖子会保存在本机")
                    .listRowSeparator(.hidden)
            } else {
                Section {
                    ForEach(history.items, id: \.self) { item in
                        Button {
                            query = item
                            Task { await runSearch(reset: true) }
                        } label: {
                            HStack {
                                Image(systemName: "clock").foregroundStyle(.secondary)
                                Text(item).foregroundStyle(.primary)
                                Spacer()
                            }
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) { history.remove(item) }
                        }
                    }
                } header: {
                    HStack {
                        Text("搜索历史")
                        Spacer()
                        Button("清空") { history.clear() }
                            .font(.caption)
                    }
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("searchHistory")
    }

    private var results: some View {
        VStack(spacing: 0) {
            Picker("范围", selection: $scope) {
                ForEach(SearchScope.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .onChange(of: scope) { _, _ in
                Task { await runSearch(reset: true) }
            }

            List {
                if let errorMessage {
                    InlineErrorView(message: errorMessage) { Task { await runSearch(reset: true) } }
                        .listRowSeparator(.hidden)
                }
                if scope == .forums {
                    ForEach(forums.filter { !blocks.blocks(forum: $0.name) }) { forum in
                        NavigationLink {
                            ForumView(name: forum.name)
                        } label: {
                            HStack(spacing: 12) {
                                RemoteImage(url: TiebaURL.make(forum.avatar))
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(forum.name + "吧").font(.body.weight(.semibold))
                                    Text("\(forum.memberCount)关注 · \(forum.threadCount)帖")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    ForEach(threads.filter { !blocks.blocks(thread: $0) }) { thread in
                        NavigationLink {
                            ThreadView(threadID: thread.id, preview: thread)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(thread.title).font(.body.weight(.semibold)).lineLimit(2)
                                Text(thread.previewText).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                Text("\(thread.forumName)吧 · \(thread.author.shownName)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    if hasMore {
                        Button("加载更多") { Task { await runSearch(reset: false) } }
                    }
                }
                if !isLoading && errorMessage == nil && currentEmpty {
                    EmptyStateView(title: "没有结果", subtitle: "换个关键词试试")
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .overlay { if isLoading { ProgressView() } }
        }
    }

    private var currentEmpty: Bool {
        scope == .forums ? forums.isEmpty : threads.isEmpty
    }

    private func runSearch(reset: Bool) async {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        focused = false
        submitted = keyword
        history.remember(keyword)
        if reset { page = 1 } else { page += 1 }
        isLoading = true
        errorMessage = nil
        do {
            if scope == .forums {
                forums = try await model.api.searchForums(keyword: keyword)
            } else {
                let result = try await model.api.searchThreads(keyword: keyword, page: page)
                if reset { threads = result.items } else {
                    let seen = Set(threads.map(\.id))
                    threads.append(contentsOf: result.items.filter { !seen.contains($0.id) })
                }
                hasMore = result.hasMore
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
