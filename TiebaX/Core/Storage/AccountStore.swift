import Foundation
import Security

struct AccountSession: Codable, Equatable {
    var bduss: String
    var stoken: String
    var name: String
    var portrait: String
    var uid: String

    var cookieHeader: String {
        var parts = ["BDUSS=\(bduss)"]
        if !stoken.isEmpty { parts.append("STOKEN=\(stoken)") }
        return parts.joined(separator: "; ")
    }
}

enum SessionCookie {
    private static let lock = NSLock()
    private static var value = ""

    static var header: String {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    static func update(_ header: String) {
        lock.lock()
        value = header
        lock.unlock()
    }
}

@MainActor
final class AccountStore: ObservableObject {
    static let shared = AccountStore()

    @Published private(set) var session: AccountSession?
    @Published var loginMessage: String = ""

    var isLoggedIn: Bool { session != nil }

    init() {
        session = KeychainBox.load()
        SessionCookie.update(session?.cookieHeader ?? "")
    }

    func save(_ session: AccountSession) {
        self.session = session
        KeychainBox.save(session)
        SessionCookie.update(session.cookieHeader)
        loginMessage = ""
    }

    func updateProfile(name: String, portrait: String, uid: String) {
        guard var current = session else { return }
        if !name.isEmpty { current.name = name }
        if !portrait.isEmpty { current.portrait = portrait }
        if !uid.isEmpty { current.uid = uid }
        save(current)
    }

    func logout() {
        session = nil
        KeychainBox.delete()
        SessionCookie.update("")
    }
}

enum KeychainBox {
    private static let service = "com.noneedtobesad7.tiebax.account"
    private static let account = "baidu-session"

    static func save(_ session: AccountSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        delete()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load() -> AccountSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(AccountSession.self, from: data)
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
