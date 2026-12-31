import CryptoKit
import Foundation

enum TiebaSigner {
    /// 客户端表单签名：按键排序后拼接 `key=value`，再追加 `tiebaclient!!!` 做 MD5。
    static func sign(_ fields: [String: String]) -> String {
        let joined = fields.keys.sorted().map { key in
            "\(key)=\(fields[key] ?? "")"
        }.joined()
        let digest = Insecure.MD5.hash(data: Data((joined + "tiebaclient!!!").utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    static func signed(_ fields: [String: String]) -> [String: String] {
        var copy = fields
        copy["sign"] = sign(fields)
        return copy
    }
}
