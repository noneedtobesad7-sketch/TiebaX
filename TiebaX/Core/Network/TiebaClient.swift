import Foundation

actor TiebaClient {
    static let shared = TiebaClient()

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func getText(url: URL, headers: [String: String] = [:]) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        attachSession(&request)
        let data = try await send(request)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    func getJSON(url: URL, headers: [String: String] = [:]) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        attachSession(&request)
        let data = try await send(request)
        return try Self.decodeObject(data)
    }

    func postForm(url: URL, fields: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("bdtb for Android 12.52.1.0", forHTTPHeaderField: "User-Agent")
        var signedFields = fields
        let cookie = SessionCookie.header
        if !cookie.isEmpty, signedFields["BDUSS"] == nil, let bduss = Self.cookieValue(cookie, name: "BDUSS") {
            signedFields["BDUSS"] = bduss
        }
        let signed = TiebaSigner.signed(signedFields)
        request.httpBody = Self.formBody(signed)
        attachSession(&request)
        let data = try await send(request)
        let object = try Self.decodeObject(data)
        let code = JSONValue.int(object["error_code"] ?? object["no"] ?? object["errno"])
        if code != 0 {
            let message = JSONValue.firstString(object, ["error_msg", "error", "errmsg"])
            throw TiebaError.server(message)
        }
        return object
    }

    func postProtobuf(url: URL, payload: Data) async throws -> Data {
        let boundary = "--------tiebax7da3d81520810*"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"data\"; filename=\"file\"\r\n".utf8))
        body.append(Data("Content-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(payload)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: url, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("protobuf", forHTTPHeaderField: "X-BD-DATA-TYPE")
        request.setValue("bdtb for Android 12.52.1.0", forHTTPHeaderField: "User-Agent")
        let cookie = SessionCookie.header
        request.setValue(cookie.isEmpty ? "ka=open" : cookie, forHTTPHeaderField: "Cookie")
        return try await send(request)
    }

    func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 40)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 tieba/12.52.1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("https://tieba.baidu.com/", forHTTPHeaderField: "Referer")
        request.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    private func attachSession(_ request: inout URLRequest) {
        let cookie = SessionCookie.header
        guard !cookie.isEmpty else { return }
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
    }

    static func cookieValue(_ header: String, name: String) -> String? {
        for part in header.split(separator: ";") {
            let piece = part.trimmingCharacters(in: .whitespaces)
            if piece.hasPrefix(name + "=") {
                return String(piece.dropFirst(name.count + 1))
            }
        }
        return nil
    }

    private func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else {
                throw TiebaError.network("网络错误（\(status)）")
            }
            return data
        } catch let error as TiebaError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw TiebaError.network(error.localizedDescription)
        }
    }

    static func decodeObject(_ data: Data) throws -> [String: Any] {
        guard !data.isEmpty else { throw TiebaError.empty }
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        guard let dict = object as? [String: Any] else { throw TiebaError.decode }
        return dict
    }

    static func formBody(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?"))
        let pairs = fields.keys.sorted().map { key -> String in
            let value = fields[key] ?? ""
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }
        return Data(pairs.joined(separator: "&").utf8)
    }

    static func clientFields(extra: [String: String] = [:]) -> [String: String] {
        var fields = [
            "_client_type": "2",
            "_client_version": "12.52.1.0",
            "_client_id": "tiebax",
            "cuid": "tiebax",
            "from": "tieba",
            "net_type": "1"
        ]
        for (key, value) in extra { fields[key] = value }
        return fields
    }
}
