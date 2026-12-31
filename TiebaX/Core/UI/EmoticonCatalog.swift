import Foundation
import UIKit

enum EmoticonCatalog {
    private static let lock = NSLock()
    private static var learned: [String: String] = [:]

    /// Classic Tieba names. Content items also carry the image id, which is preferred when present.
    static let names: [String: String] = [
        "呵呵": "image_emoticon1",
        "哈哈": "image_emoticon2",
        "吐舌": "image_emoticon3",
        "啊": "image_emoticon4",
        "酷": "image_emoticon5",
        "怒": "image_emoticon6",
        "开心": "image_emoticon7",
        "汗": "image_emoticon8",
        "泪": "image_emoticon9",
        "黑线": "image_emoticon10",
        "鄙视": "image_emoticon11",
        "不高兴": "image_emoticon12",
        "真棒": "image_emoticon13",
        "钱": "image_emoticon14",
        "疑问": "image_emoticon15",
        "阴险": "image_emoticon16",
        "吐": "image_emoticon17",
        "咦": "image_emoticon18",
        "委屈": "image_emoticon19",
        "花心": "image_emoticon20",
        "呼~": "image_emoticon21",
        "笑眼": "image_emoticon22",
        "冷": "image_emoticon23",
        "太开心": "image_emoticon24",
        "滑稽": "image_emoticon25",
        "勉强": "image_emoticon26",
        "狂汗": "image_emoticon27",
        "乖": "image_emoticon28",
        "睡觉": "image_emoticon29",
        "惊哭": "image_emoticon30",
        "生气": "image_emoticon31",
        "惊讶": "image_emoticon32",
        "喷": "image_emoticon33",
        "爱心": "image_emoticon34",
        "心碎": "image_emoticon35",
        "玫瑰": "image_emoticon36",
        "礼物": "image_emoticon37",
        "彩虹": "image_emoticon38",
        "星星月亮": "image_emoticon39",
        "太阳": "image_emoticon40",
        "钱币": "image_emoticon41",
        "灯泡": "image_emoticon42",
        "茶杯": "image_emoticon43",
        "蛋糕": "image_emoticon44",
        "音乐": "image_emoticon45",
        "haha": "image_emoticon46",
        "胜利": "image_emoticon47",
        "大拇指": "image_emoticon48",
        "弱": "image_emoticon49",
        "OK": "image_emoticon50",
        "沙发": "image_emoticon77",
        "手纸": "image_emoticon78",
        "香蕉": "image_emoticon79",
        "便便": "image_emoticon80",
        "药丸": "image_emoticon81",
        "红领巾": "image_emoticon82",
        "蜡烛": "image_emoticon83",
        "三道杠": "image_emoticon84",
        "吃瓜": "image_emoticon86",
        "喝酒": "image_emoticon87",
        "文字啊": "image_emoticon134"
    ]

    static func remember(id: String, name: String) {
        let cleanID = normalizedID(id)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, !cleanName.isEmpty else { return }
        lock.lock()
        learned[cleanName] = cleanID
        lock.unlock()
    }

    static func normalizedID(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value == "image_emoticon" { return "image_emoticon1" }
        return value
    }

    static func id(forToken token: String) -> String? {
        let value = token.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if value.hasPrefix("image_emoticon") || value.hasPrefix("shoubai_emoji") || value.hasPrefix("ali_") || value.hasPrefix("yz_") || value.hasPrefix("B_") || value.hasPrefix("b") {
            return normalizedID(value)
        }
        lock.lock()
        let learnedID = learned[value]
        lock.unlock()
        if let learnedID { return learnedID }
        return names[value]
    }

    static func bundledImage(id: String) -> UIImage? {
        let file = normalizedID(id)
        guard file.hasPrefix("image_emoticon") else { return nil }
        let directories = ["Emoticons", "Resources/Emoticons", nil]
        for directory in directories {
            if let url = Bundle.main.url(forResource: file, withExtension: "png", subdirectory: directory),
               let image = UIImage(contentsOfFile: url.path) {
                return image
            }
        }
        return nil
    }

    static func remoteURLs(for rawID: String) -> [URL] {
        let id = normalizedID(rawID)
        var paths: [String] = []
        if id.hasPrefix("image_emoticon") {
            let number = Int(id.dropFirst("image_emoticon".count)) ?? 0
            paths.append("client/\(id).png")
            if (51...61).contains(number) {
                paths.append("face/i_f\(number).png")
                paths.append("face/i_f\(number).gif")
            }
        } else if id.hasPrefix("shoubai_emoji") {
            paths.append("client/\(id).png")
        } else if id.hasPrefix("ali_") {
            paths.append("ali/\(padded(id, prefix: "ali_", width: 3)).gif")
        } else if id.hasPrefix("yz_") {
            paths.append("shadow/\(padded(id, prefix: "yz_", width: 3)).gif")
        } else if id.hasPrefix("B_") {
            paths.append("bobo/\(padded(id, prefix: "B_", width: 4)).gif")
        } else if id.hasPrefix("llb_") {
            paths.append("luoluobu/\(padded(id, prefix: "llb_", width: 2)).gif")
        } else if id.range(of: #"^b\d+$"#, options: .regularExpression) != nil {
            paths.append("qpx_n/\(padded(id, prefix: "b", width: 2)).gif")
        } else if id.hasPrefix("w_") {
            paths.append("ldw/\(padded(id, prefix: "w_", width: 4)).gif")
        } else if id.hasPrefix("t_") {
            paths.append("tsj/\(padded(id, prefix: "t_", width: 4)).gif")
        } else if !id.isEmpty {
            paths.append("client/\(id).png")
        }
        return paths.compactMap { URL(string: "https://tb2.bdstatic.com/tb/editor/images/\($0)") }
    }

    private static func padded(_ id: String, prefix: String, width: Int) -> String {
        let number = id.dropFirst(prefix.count)
        guard let value = Int(number) else { return id }
        return prefix + String(format: "%0\(width)d", value)
    }
}

enum EmoticonParser {
    enum Piece: Equatable {
        case text(String)
        case emoticon(id: String, fallback: String)
    }

    static func pieces(in raw: String) -> [Piece] {
        guard !raw.isEmpty else { return [] }
        let pattern = #"\[([^\[\]]{1,24})\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [.text(raw)] }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        var pieces: [Piece] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                pieces.append(.text(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))))
            }
            let token = ns.substring(with: match.range)
            let inner = ns.substring(with: match.range(at: 1))
            if let id = EmoticonCatalog.id(forToken: inner) {
                pieces.append(.emoticon(id: id, fallback: token))
            } else {
                pieces.append(.text(token))
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            pieces.append(.text(ns.substring(from: cursor)))
        }
        return pieces
    }
}
