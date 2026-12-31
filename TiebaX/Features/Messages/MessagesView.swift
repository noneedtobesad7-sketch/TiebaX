import SwiftUI

struct MessagesView: View {
    @Binding var drawerOpen: Bool
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var inbox: MessageInbox
    @EnvironmentObject private var model: AppModel
    @State private var query = ""
    @State private var unreadOnly = false
    @State private var showLogin = false

    private var showsLoggedOut: Bool {
        ProcessInfo.processInfo.arguments.contains("-snapshotMessagesLoggedOut")
            || (!account.isLoggedIn && !model.fixtureMode)
    }

    var body: some View {
        VStack(spacing: 0) {
            TopLevelHeader(title: "私信", drawerOpen: $drawerOpen) {
                if !showsLoggedOut {
                    filterMenu
                }
            }
            if showsLoggedOut {
                loggedOut
            } else {
                searchField
                conversationList
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: ConversationSummary.self) { conversation in
            ChatDetailView(conversation: conversation)
        }
        .sheet(isPresented: $showLogin) { LoginView() }
        .task {
            if showsLoggedOut { return }
            if model.fixtureMode {
                inbox.prepareFixture()
            } else {
                await inbox.refresh(account: account)
            }
        }
        .accessibilityIdentifier("messagesScreen")
    }

    private var filterMenu: some View {
        Menu {
            Button {
                unreadOnly = false
            } label: {
                Label("全部", systemImage: unreadOnly ? "" : "checkmark")
            }
            Button {
                unreadOnly = true
            } label: {
                Label("未读", systemImage: unreadOnly ? "checkmark" : "")
            }
            Divider()
            Button("全部标记为已读") {
                Task { await inbox.markAllRead() }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel("筛选私信")
        .accessibilityIdentifier("messageFilter")
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("messageSearch")
        }
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var conversationList: some View {
        List {
            if let errorMessage = inbox.errorMessage, visible.isEmpty {
                InlineErrorView(message: errorMessage) {
                    Task { await inbox.refresh(account: account) }
                }
                .listRowSeparator(.hidden)
            } else if visible.isEmpty && !inbox.isLoading {
                EmptyStateView(title: "还没有私信", subtitle: "和吧友的对话会出现在这里")
                    .listRowSeparator(.hidden)
            }
            ForEach(visible) { conversation in
                NavigationLink(value: conversation) {
                    conversationRow(conversation)
                }
                .accessibilityIdentifier("conversation-\(conversation.id)")
            }
        }
        .listStyle(.plain)
        .tracksTabBarScroll()
        .refreshable { await inbox.refresh(account: account) }
        .overlay {
            if inbox.isLoading && inbox.conversations.isEmpty {
                ProgressView("正在同步私信")
            }
        }
    }

    private func conversationRow(_ conversation: ConversationSummary) -> some View {
        HStack(spacing: 12) {
            portrait(conversation.portrait, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(conversation.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(Self.timeText(conversation.updatedAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text(conversation.preview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if conversation.unread > 0 {
                        Circle()
                            .fill(Color(red: 0.11, green: 0.61, blue: 0.94))
                            .frame(width: 8, height: 8)
                            .accessibilityLabel("未读")
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var loggedOut: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "bubble.left")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("登录后查看私信")
                .font(.title3.bold())
            Text("贴吧私信需要百度账号。登录后可以查看会话并回复文字。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("登录") { showLogin = true }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("messageLogin")
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var visible: [ConversationSummary] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return inbox.conversations.filter { conversation in
            if unreadOnly && conversation.unread == 0 { return false }
            if q.isEmpty { return true }
            return conversation.name.localizedCaseInsensitiveContains(q) || conversation.preview.localizedCaseInsensitiveContains(q)
        }
    }

    private func portrait(_ raw: String, size: CGFloat) -> some View {
        Group {
            if let url = TiebaURL.portrait(raw) {
                RemoteImage(url: url, maxPixel: size * 3)
            } else {
                Circle()
                    .fill(Color(.tertiarySystemFill))
                    .overlay(Image(systemName: "person.fill").foregroundStyle(.secondary))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    static func timeText(_ timestamp: Int) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
        } else {
            formatter.dateFormat = "M月d日"
        }
        return formatter.string(from: date)
    }
}

struct ChatDetailView: View {
    let conversation: ConversationSummary
    @EnvironmentObject private var inbox: MessageInbox
    @EnvironmentObject private var account: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var sendError: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(inbox.messages(for: conversation.id)) { message in
                            bubble(message)
                                .id(message.id)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: inbox.messages(for: conversation.id).count) { _, _ in
                    if let last = inbox.messages(for: conversation.id).last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            if let sendError {
                Text(sendError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
            }
            inputBar
        }
        .navigationTitle(conversation.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("返回")
                .accessibilityIdentifier("chatBack")
            }
        }
        .accessibilityIdentifier("chatScreen")
        .task { await inbox.markRead(peerID: conversation.id) }
    }

    private func bubble(_ message: IMMessage) -> some View {
        HStack {
            if message.outgoing { Spacer(minLength: 48) }
            Text(message.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(message.outgoing ? Color(red: 0.11, green: 0.61, blue: 0.94) : Color(.secondarySystemBackground))
                .foregroundStyle(message.outgoing ? Color.white : Color.primary)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if !message.outgoing { Spacer(minLength: 48) }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("私信", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .accessibilityIdentifier("chatInput")
            Button("发送") {
                let text = draft
                draft = ""
                Task {
                    do {
                        try await inbox.send(text: text, to: conversation, account: account)
                        sendError = nil
                    } catch {
                        draft = text
                        sendError = error.localizedDescription
                    }
                }
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("chatSend")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground), in: Capsule())
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

extension ConversationSummary: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
