import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var threads: [ThreadSummary] = []
    @State private var page = 1
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var mediaSession: MediaSession?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let errorMessage, threads.isEmpty {
                    InlineErrorView(message: errorMessage) { Task { await reload() } }
                } else if threads.isEmpty && isLoading {
                    ProgressView("正在加载推荐").padding(40)
                } else if threads.isEmpty {
                    EmptyStateView(title: "暂无推荐", subtitle: "下拉刷新试试")
                }
                ForEach(visible) { thread in
                    NavigationLink {
                        ThreadView(threadID: thread.id, preview: thread)
                    } label: {
                        ThreadCard(thread: thread) { items, index in
                            mediaSession = MediaSession(items: items, index: index)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeThread-\(thread.id)")
                    Divider().padding(.leading, 68)
                }
                if !threads.isEmpty {
                    Button(isLoading ? "加载中…" : "加载更多") {
                        Task { await loadMore() }
                    }
                    .disabled(isLoading)
                    .padding()
                }
            }
        }
        .navigationTitle("首页")
        .refreshable { await reload() }
        .task { if threads.isEmpty { await reload() } }
        .fullScreenCover(item: $mediaSession) { session in
            MediaViewer(session: session)
        }
    }

    private var visible: [ThreadSummary] {
        threads.filter { !blocks.blocks(thread: $0) }
    }

    private func reload() async {
        page = 1
        await load(reset: true)
    }

    private func loadMore() async {
        page += 1
        await load(reset: false)
    }

    private func load(reset: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            let items = try await model.api.personalized(page: page)
            if reset { threads = items } else {
                let seen = Set(threads.map(\.id))
                threads.append(contentsOf: items.filter { !seen.contains($0.id) })
            }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
            if !reset { page = max(page - 1, 1) }
        }
        isLoading = false
    }
}
