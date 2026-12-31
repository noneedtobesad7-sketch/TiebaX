import Foundation

/// 贴吧接口经常把同一个字段发成字符串、数字、空对象或 null。
/// 所有读取都走这里，缺字段或类型不对时返回空值，不崩溃。
enum JSONValue {
    static func object(_ raw: Any?) -> [String: Any] {
        raw as? [String: Any] ?? [:]
    }

    static func array(_ raw: Any?) -> [Any] {
        if let list = raw as? [Any] { return list }
        if let dict = raw as? [String: Any] { return Array(dict.values) }
        return []
    }

    static func dictionaries(_ raw: Any?) -> [[String: Any]] {
        array(raw).compactMap { $0 as? [String: Any] }
    }

    static func string(_ raw: Any?) -> String {
        switch raw {
        case let value as String:
            return value
        case let value as NSNumber:
            return value.stringValue
        case let value as Int:
            return String(value)
        case let value as Int64:
            return String(value)
        case let value as Double where value.isFinite:
            if value.rounded() == value, abs(value) < Double(Int64.max) {
                return String(Int64(value))
            }
            return String(value)
        default:
            return ""
        }
    }

    static func int(_ raw: Any?) -> Int {
        Int(clamping: int64(raw))
    }

    static func int64(_ raw: Any?) -> Int64 {
        switch raw {
        case let value as Int64:
            return value
        case let value as Int:
            return Int64(value)
        case let value as NSNumber:
            return value.int64Value
        case let value as Double where value.isFinite:
            return Int64(value)
        case let value as String:
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = Int64(trimmed) { return parsed }
            if let parsed = Double(trimmed), parsed.isFinite { return Int64(parsed) }
            return 0
        default:
            return 0
        }
    }

    static func double(_ raw: Any?) -> Double {
        switch raw {
        case let value as Double:
            return value.isFinite ? value : 0
        case let value as NSNumber:
            return value.doubleValue
        case let value as String:
            return Double(value.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        default:
            return 0
        }
    }

    static func bool(_ raw: Any?) -> Bool {
        switch raw {
        case let value as Bool:
            return value
        case let value as NSNumber:
            return value.boolValue
        case let value as String:
            return ["1", "true", "yes"].contains(value.lowercased())
        default:
            return int64(raw) != 0
        }
    }

    static func firstString(_ object: [String: Any], _ keys: [String]) -> String {
        for key in keys {
            let value = string(object[key]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return ""
    }
}

enum HTMLText {
    static func plain(_ raw: String) -> String {
        var text = raw
        if text.contains("<") {
            text = text.replacingOccurrences(of: "(?is)<(script|style)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
            text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        }
        let entities = [
            "&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
            "&#39;": "'", "&apos;": "'", "&hellip;": "…", "&amp;": "&"
        ]
        for (key, value) in entities {
            text = text.replacingOccurrences(of: key, with: value, options: .caseInsensitive)
        }
        return text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
