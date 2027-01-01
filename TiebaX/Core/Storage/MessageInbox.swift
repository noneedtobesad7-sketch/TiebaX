import Foundation

struct ConversationSummary: Identifiable, Equatable, Hashable {
    var id: Int64
    var name: String
    var portrait: String
    var preview: String
    var updatedAt: Int
    var unread: Int
}

@MainActor
final class MessageInbox: ObservableObject {
    static let shared = MessageInbox()

    @Published private(set) var conversations: [ConversationSummary] = []
    @Published private(set) var messagesByPeer: [Int64: [IMMessage]] = [:]
    @Published var errorMessage: String?
    @Published var isLoading = false
    @Published var statusNote = ""

    static let examplePeerID: Int64 = -1

    private var readThrough: [Int64: Int64] = [:]
    private let defaults: UserDefaults
    private var fixture = false
    private var exampleOnly = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    func prepareLoggedOutExample() {
        fixture = false
        exampleOnly = true
        messagesByPeer = [:]
        readThrough = [:]
        let now = Int(Date().timeIntervalSince1970)
        let samples = [
            IMMessage(id: 9001, peerID: Self.examplePeerID, peerName: "吧友", peerPortrait: "", text: "这是一条本地示例，不会发给任何人。", createdAt: now - 180, outgoing: false, msgType: 1),
            IMMessage(id: 9002, peerID: Self.examplePeerID, peerName: "吧友", peerPortrait: "", text: "登录后才能收发真实私信。", createdAt: now - 120, outgoing: true, msgType: 1),
            IMMessage(id: 9003, peerID: Self.examplePeerID, peerName: "吧友", peerPortrait: "", text: "点下面的输入栏可以看看聊天界面。", createdAt: now - 60, outgoing: false, msgType: 1)
        ]
        for sample in samples {
            append(sample)
        }
        statusNote = "示例对话只存在本机。"
        errorMessage = nil
    }

    func prepareFixture() {
        fixture = true
        exampleOnly = false
        let now = Int(Date().timeIntervalSince1970)
        let samples: [IMMessage] = [
            IMMessage(id: 11, peerID: 101, peerName: "林间", peerPortrait: "", text: "今晚那帖的楼中楼我看了", createdAt: now - 3600, outgoing: false, msgType: 1),
            IMMessage(id: 12, peerID: 101, peerName: "林间", peerPortrait: "", text: "我回头把链接发你", createdAt: now - 3500, outgoing: true, msgType: 1),
            IMMessage(id: 21, peerID: 202, peerName: "北岛", peerPortrait: "", text: "吧务通知已经处理", createdAt: now - 7200, outgoing: false, msgType: 1),
            IMMessage(id: 31, peerID: 303, peerName: "青石", peerPortrait: "", text: "收到，谢谢", createdAt: now - 86_400, outgoing: false, msgType: 1)
        ]
        for sample in samples {
            append(sample)
        }
        readThrough[202] = 21
        readThrough[303] = 31
        rebuild()
        statusNote = "截图夹具会话，不是真实账号私信。"
    }

    func refresh(account: AccountStore) async {
        if fixture { return }
        guard let session = account.session else {
            prepareLoggedOutExample()
            return
        }
        if exampleOnly {
            exampleOnly = false
            messagesByPeer = [:]
            readThrough = [:]
            conversations = []
            load()
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let client = TiebaIMClient.shared
            await client.setPushHandler { [weak self] in
                Task { @MainActor in
                    await self?.refresh(account: account)
                }
            }
            try await client.connect(bduss: session.bduss, stoken: session.stoken)
            var pulled = try await client.pullMessages(getType: 1)
            if pulled.isEmpty {
                pulled = try await client.pullMessages(getType: 2)
            }
            let selfID = await client.selfUser.id
            ingest(pulled, selfID: selfID)
            save()
            errorMessage = nil
            statusNote = "已从贴吧私信通道同步。这一版只收发文字。"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func messages(for peerID: Int64) -> [IMMessage] {
        (messagesByPeer[peerID] ?? []).sorted { $0.createdAt < $1.createdAt || ($0.createdAt == $1.createdAt && $0.id < $1.id) }
    }

    func send(text: String, to peer: ConversationSummary, account: AccountStore) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if peer.id == Self.examplePeerID || exampleOnly {
            throw TiebaError.network("请先登录")
        }
        if fixture {
            let message = IMMessage(
                id: Int64(Date().timeIntervalSince1970 * 1000),
                peerID: peer.id,
                peerName: peer.name,
                peerPortrait: peer.portrait,
                text: trimmed,
                createdAt: Int(Date().timeIntervalSince1970),
                outgoing: true,
                msgType: 1
            )
            append(message)
            save()
            return
        }
        guard account.session != nil else { throw TiebaError.network("请先登录") }
        let client = TiebaIMClient.shared
        if let session = account.session {
            try await client.connect(bduss: session.bduss, stoken: session.stoken)
        }
        let msgID = try await client.sendText(to: peer.id, content: trimmed)
        let message = IMMessage(
            id: msgID,
            peerID: peer.id,
            peerName: peer.name,
            peerPortrait: peer.portrait,
            text: trimmed,
            createdAt: Int(Date().timeIntervalSince1970),
            outgoing: true,
            msgType: 1
        )
        append(message)
        save()
    }

    func markRead(peerID: Int64) async {
        let latest = messages(for: peerID).map(\.id).max() ?? 0
        readThrough[peerID] = max(readThrough[peerID] ?? 0, latest)
        rebuild()
        save()
        guard !fixture, !exampleOnly, latest > 0 else { return }
        try? await TiebaIMClient.shared.markRead(userID: peerID, msgID: latest)
    }

    func markAllRead() async {
        for conversation in conversations where conversation.unread > 0 {
            await markRead(peerID: conversation.id)
        }
    }

    private func ingest(_ incoming: [IMMessage], selfID: Int64) {
        for var message in incoming {
            if message.outgoing || (selfID != 0 && message.peerID == selfID) {
                continue
            }
            guard message.peerID != 0 else { continue }
            if message.peerName.isEmpty { message.peerName = "用户\(message.peerID)" }
            append(message)
        }
    }

    private func append(_ message: IMMessage) {
        var list = messagesByPeer[message.peerID] ?? []
        if let index = list.firstIndex(where: { $0.id == message.id && message.id != 0 }) {
            list[index] = message
        } else {
            list.append(message)
        }
        messagesByPeer[message.peerID] = list
        rebuild()
    }

    private func rebuild() {
        conversations = messagesByPeer.compactMap { peerID, list in
            guard let last = list.max(by: { $0.createdAt < $1.createdAt }) else { return nil }
            let named = list.last(where: { !$0.peerName.isEmpty })
            let readID = readThrough[peerID] ?? 0
            let unread = list.filter { !$0.outgoing && $0.id > readID }.count
            return ConversationSummary(
                id: peerID,
                name: named?.peerName ?? "用户\(peerID)",
                portrait: named?.peerPortrait ?? "",
                preview: last.text,
                updatedAt: last.createdAt,
                unread: unread
            )
        }
        .sorted { $0.updatedAt > $1.updatedAt }
    }

    private func load() {
        guard let data = defaults.data(forKey: "tiebax.messages"),
              let saved = try? JSONDecoder().decode(SavedInbox.self, from: data) else { return }
        messagesByPeer = Dictionary(grouping: saved.messages, by: \.peerID)
        readThrough = saved.readThrough
        rebuild()
    }

    private func save() {
        guard !fixture, !exampleOnly else { return }
        let saved = SavedInbox(messages: messagesByPeer.values.flatMap { $0 }, readThrough: readThrough)
        if let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: "tiebax.messages")
        }
    }
}

private struct SavedInbox: Codable {
    var messages: [IMMessage]
    var readThrough: [Int64: Int64]
}

extension TiebaIMClient {
    func setPushHandler(_ handler: @escaping @Sendable () -> Void) {
        onPush = handler
    }
}
