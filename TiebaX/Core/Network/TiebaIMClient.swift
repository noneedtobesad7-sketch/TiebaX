import Foundation

struct IMUser: Equatable {
    var id: Int64
    var name: String
    var portrait: String
}

struct IMMessage: Equatable, Identifiable, Codable {
    var id: Int64
    var peerID: Int64
    var peerName: String
    var peerPortrait: String
    var text: String
    var createdAt: Int
    var outgoing: Bool
    var msgType: Int
}

struct IMGroup: Equatable {
    var id: Int64
    var type: Int
    var lastMsgID: Int64
}

/// 贴吧私信走 `ws://im.tieba.baidu.com:8000`。握手后用 CMD 1001 上报客户端信息，
/// 再用 CMD 202003 拉消息、CMD 205001 发文本、CMD 205006 标记已读。
actor TiebaIMClient {
    static let shared = TiebaIMClient()

    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var secret = Data()
    private var nextRequestID: Int32 = Int32(Date().timeIntervalSince1970)
    private var pending: [Int32: CheckedContinuation<Data, Error>] = [:]
    private var listenTask: Task<Void, Never>?
    private(set) var selfUser = IMUser(id: 0, name: "", portrait: "")
    private(set) var privateGroupID: Int64 = 0
    private var pulledMsgID: Int64 = 0
    private var localMsgIDs: [Int64: Int64] = [:]
    var onPush: (@Sendable () -> Void)?

    func connect(bduss: String, stoken: String) async throws {
        if task != nil, selfUser.id != 0 { return }
        disconnect()
        secret = TiebaIMCrypto.randomSecret()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        let urlSession = URLSession(configuration: configuration)
        session = urlSession
        guard let url = URL(string: "ws://im.tieba.baidu.com:8000") else {
            throw TiebaError.network("私信地址无效")
        }
        var request = URLRequest(url: url)
        request.setValue("im_version=2.3", forHTTPHeaderField: "Sec-WebSocket-Extensions")
        request.setValue("bdtb for Android 12.52.1.0", forHTTPHeaderField: "User-Agent")
        let socket = urlSession.webSocketTask(with: request)
        socket.maximumMessageSize = 4 * 1024 * 1024
        task = socket
        socket.resume()
        listenTask = Task { await self.listen() }

        let encrypted = try TiebaIMCrypto.rsaEncrypt(secret: secret)
        let device = #"{"_client_type":"2","_client_version":"12.52.1.0"}"#
        var data = Data()
        data += ProtoWire.stringField(1, bduss)
        data += ProtoWire.stringField(2, device)
        data += ProtoWire.bytesField(3, encrypted)
        if !stoken.isEmpty {
            data += ProtoWire.stringField(12, stoken)
        }
        var payload = ProtoWire.stringField(1, "-|com.baidu.tieba12.52.1.0")
        payload += ProtoWire.messageField(2, data)
        let response = try await send(payload, cmd: 1001, encrypt: false)
        try parseInit(response)
    }

    func pullMessages(getType: Int = 1) async throws -> [IMMessage] {
        guard privateGroupID != 0 else { throw TiebaError.network("私信通道还没有就绪") }
        var group = ProtoWire.intField(1, privateGroupID)
        group += ProtoWire.intField(2, pulledMsgID)
        var data = ProtoWire.messageField(6, group)
        data += ProtoWire.stringField(7, String(getType))
        let payload = ProtoWire.messageField(2, data)
        let response = try await send(payload, cmd: 202003, encrypt: true)
        let messages = try parseGroups(response)
        if let newest = messages.map(\.id).max(), newest > pulledMsgID {
            pulledMsgID = newest
        }
        return messages
    }

    func sendText(to userID: Int64, content: String) async throws -> Int64 {
        let localID = nextLocalID(for: userID)
        var data = ProtoWire.intField(2, userID)
        data += ProtoWire.intField(3, 1)
        data += ProtoWire.stringField(4, content)
        data += ProtoWire.intField(6, localID)
        let payload = ProtoWire.messageField(1, data)
        let response = try await send(payload, cmd: 205001, encrypt: true)
        let msgID = try parseSend(response)
        localMsgIDs[userID] = localID
        if msgID > pulledMsgID { pulledMsgID = msgID }
        return msgID
    }

    func markRead(userID: Int64, msgID: Int64) async throws {
        guard privateGroupID != 0, msgID > 0 else { return }
        var data = ProtoWire.intField(1, privateGroupID)
        data += ProtoWire.intField(2, userID)
        data += ProtoWire.intField(3, 22)
        data += ProtoWire.intField(4, msgID)
        let payload = ProtoWire.messageField(1, data)
        _ = try await send(payload, cmd: 205006, encrypt: true)
    }

    func disconnect() {
        listenTask?.cancel()
        listenTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        let waiting = pending
        pending.removeAll()
        for (_, continuation) in waiting {
            continuation.resume(throwing: TiebaError.network("私信连接已断开"))
        }
        selfUser = IMUser(id: 0, name: "", portrait: "")
        privateGroupID = 0
    }

    private func nextLocalID(for userID: Int64) -> Int64 {
        let base = max(localMsgIDs[userID] ?? 0, pulledMsgID * 100)
        return base + 1
    }

    private func send(_ payload: Data, cmd: Int32, encrypt: Bool) async throws -> Data {
        guard let task else { throw TiebaError.network("私信还没有连接") }
        nextRequestID += 1
        let requestID = nextRequestID
        let packet = try TiebaIMCrypto.pack(payload: payload, cmd: cmd, requestID: requestID, secret: secret, encrypt: encrypt, compress: false)
        return try await withCheckedThrowingContinuation { continuation in
            pending[requestID] = continuation
            Task {
                do {
                    try await task.send(.data(packet))
                } catch {
                    self.fail(requestID, error)
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                self.fail(requestID, TiebaError.network("私信请求超时"))
            }
        }
    }

    private func fail(_ requestID: Int32, _ error: Error) {
        guard let continuation = pending.removeValue(forKey: requestID) else { return }
        continuation.resume(throwing: error)
    }

    private func listen() async {
        while !Task.isCancelled {
            guard let task else { return }
            do {
                let message = try await task.receive()
                let packet: Data
                switch message {
                case .data(let data):
                    packet = data
                case .string(let text):
                    packet = Data(text.utf8)
                @unknown default:
                    continue
                }
                let unpacked = try TiebaIMCrypto.unpack(packet, secret: secret)
                if unpacked.cmd == 202006 {
                    onPush?()
                    continue
                }
                if let continuation = pending.removeValue(forKey: unpacked.requestID) {
                    continuation.resume(returning: unpacked.payload)
                }
            } catch {
                let waiting = pending
                pending.removeAll()
                for (_, continuation) in waiting {
                    continuation.resume(throwing: error)
                }
                return
            }
        }
    }

    private func parseInit(_ payload: Data) throws {
        let root = try fields(payload)
        if let error = root.bytes(1) {
            let code = try fields(error).int(1)
            if code != 0 {
                let message = try fields(error).string(2)
                throw TiebaError.server(message.isEmpty ? "私信登录失败" : message)
            }
        }
        guard let data = root.bytes(2) else { throw TiebaError.decode }
        let body = try fields(data)
        var groups: [IMGroup] = []
        for blob in body.allBytes(1) {
            let item = try fields(blob)
            groups.append(IMGroup(id: item.int(1), type: Int(item.int(20)), lastMsgID: item.int(21)))
        }
        if let userBlob = body.bytes(2) {
            let user = try fields(userBlob)
            selfUser = IMUser(id: user.int(1), name: user.string(2), portrait: user.string(4))
        }
        guard let privateGroup = groups.first(where: { $0.type == 6 }) else {
            throw TiebaError.server("没有找到私信分组")
        }
        privateGroupID = privateGroup.id
        // 从 0 开始拉，才能拿到已有会话，而不是只等新消息。
        pulledMsgID = 0
    }

    private func parseGroups(_ payload: Data) throws -> [IMMessage] {
        let root = try fields(payload)
        if let error = root.bytes(1) {
            let code = try fields(error).int(1)
            if code != 0 {
                throw TiebaError.server(try fields(error).string(2))
            }
        }
        guard let data = root.bytes(2) else { return [] }
        var messages: [IMMessage] = []
        for groupBlob in try fields(data).allBytes(1) {
            let group = try fields(groupBlob)
            let info = group.bytes(1).flatMap { try? fields($0) }
            let groupType = Int(info?.int(20) ?? 0)
            guard groupType == 6 || groupType == 0 else { continue }
            for msgBlob in group.allBytes(2) {
                let msg = try fields(msgBlob)
                let msgType = Int(msg.int(3))
                if msgType == 22 { continue }
                var user = IMUser(id: 0, name: "", portrait: "")
                if let userBlob = msg.bytes(10) {
                    let parsed = try fields(userBlob)
                    user = IMUser(id: parsed.int(1), name: parsed.string(2), portrait: parsed.string(4))
                }
                let outgoing = user.id != 0 && user.id == selfUser.id
                let text = displayText(msg.string(5), msgType: msgType)
                guard !text.isEmpty || msgType != 1 else { continue }
                messages.append(
                    IMMessage(
                        id: msg.int(1),
                        peerID: outgoing ? 0 : user.id,
                        peerName: outgoing ? "" : user.name,
                        peerPortrait: outgoing ? "" : user.portrait,
                        text: text,
                        createdAt: Int(msg.int(8)),
                        outgoing: outgoing,
                        msgType: msgType
                    )
                )
            }
        }
        return messages
    }

    private func parseSend(_ payload: Data) throws -> Int64 {
        let root = try fields(payload)
        if let error = root.bytes(1) {
            let code = try fields(error).int(1)
            if code != 0 {
                throw TiebaError.server(try fields(error).string(2))
            }
        }
        guard let data = root.bytes(2) else { throw TiebaError.decode }
        let body = try fields(data)
        if let block = body.bytes(6) {
            let blockFields = try fields(block)
            let code = blockFields.int(1)
            if code != 0 {
                let message = blockFields.string(2)
                throw TiebaError.server(message.isEmpty ? "对方暂时不能接收私信" : message)
            }
        }
        let msgID = body.int(1)
        guard msgID != 0 else { throw TiebaError.server("私信没有发出") }
        return msgID
    }

    private func displayText(_ raw: String, msgType: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"), trimmed.contains("eventId") { return "" }
        if msgType != 1, trimmed.isEmpty { return "[非文本消息]" }
        if msgType != 1, !trimmed.isEmpty, trimmed.hasPrefix("http") { return "[图片]" }
        return trimmed
    }

    private func fields(_ data: Data) throws -> ProtoFields {
        var reader = ProtoWire.Reader(data: data)
        return ProtoFields(items: try reader.fields())
    }
}

private struct ProtoFields {
    var items: [(field: Int, wire: Int, payload: ProtoWire.FieldPayload)]

    func int(_ field: Int) -> Int64 {
        for item in items where item.field == field {
            if case .varint(let value) = item.payload { return Int64(bitPattern: value) }
        }
        return 0
    }

    func string(_ field: Int) -> String {
        guard let data = bytes(field) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func bytes(_ field: Int) -> Data? {
        for item in items where item.field == field {
            if case .bytes(let data) = item.payload { return data }
        }
        return nil
    }

    func allBytes(_ field: Int) -> [Data] {
        items.compactMap { item in
            guard item.field == field, case .bytes(let data) = item.payload else { return nil }
            return data
        }
    }
}
