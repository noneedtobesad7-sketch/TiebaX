import SwiftUI

struct ForumView: View {
    let name: String
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var forum: ForumInfo?
    @State private var threads: [ThreadSummary] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var mediaSession: MediaSession?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let forum {
                    HStack(spacing: 12) {
                        RemoteImage(url: forum.avatarURL)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(forum.name + "吧").font(.title2.bold())
                            Text("\(forum.memberCount)关注 · \(forum.threadCount)帖")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !forum.slogan.isEmpty {
                                Text(forum.slogan).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                    .padding(16)
                }
                if let errorMessage, threads.isEmpty {
                    InlineErrorView(message: errorMessage) { Task { await load(reset: true) } }
                }
                ForEach(threads.filter { !blocks.blocks(thread: $0) }) { thread in
                    NavigationLink {
                        ThreadView(threadID: thread.id, preview: thread)
                    } label: {
                        ThreadCard(thread: thread) { items, index in
                            mediaSession = MediaSession(items: items, index: index)
                        }
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 68)
                }
                if hasMore {
                    Button(isLoading ? "加载中…" : "加载更多") { Task { await load(reset: false) } }
                        .padding()
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle(name + "吧")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("屏蔽此吧") { blocks.addForum(name) }
            }
        }
        .task { await load(reset: true) }
        .refreshable { await load(reset: true) }
        .fullScreenCover(item: $mediaSession) { MediaViewer(session: $0) }
    }

    private func load(reset: Bool) async {
        if reset { page = 1 } else { page += 1 }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await model.api.forum(name: name, page: page)
            forum = result.forum
            if reset { threads = result.threads } else {
                let seen = Set(threads.map(\.id))
                threads.append(contentsOf: result.threads.filter { !seen.contains($0.id) })
            }
            hasMore = result.hasMore
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
