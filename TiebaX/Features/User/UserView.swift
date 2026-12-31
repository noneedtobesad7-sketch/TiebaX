import SwiftUI

struct UserView: View {
    let uid: String
    var fallback: TiebaUser
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var blocks: BlocklistStore
    @State private var profile: UserProfile?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    AvatarView(user: profile?.user ?? fallback, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text((profile?.user ?? fallback).shownName).font(.title3.bold())
                        if let intro = profile?.user.intro, !intro.isEmpty {
                            Text(intro).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button("屏蔽此用户", role: .destructive) {
                    let user = profile?.user ?? fallback
                    blocks.addUser(id: user.id, name: user.shownName)
                }
            }
            if let errorMessage {
                InlineErrorView(message: errorMessage) { Task { await load() } }
            }
            ForEach((profile?.threads ?? []).filter { !blocks.blocks(thread: $0) }) { thread in
                NavigationLink {
                    ThreadView(threadID: thread.id, preview: thread)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(thread.title).font(.body.weight(.semibold))
                        Text(thread.forumName.isEmpty ? "" : thread.forumName + "吧")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("用户")
        .tracksTabBarScroll()
        .task { await load() }
    }

    private func load() async {
        guard !uid.isEmpty else {
            profile = UserProfile(user: fallback, threads: [])
            return
        }
        do {
            profile = try await model.api.profile(uid: uid)
        } catch {
            errorMessage = error.localizedDescription
            profile = UserProfile(user: fallback, threads: [])
        }
    }
}
