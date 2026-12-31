import Foundation

struct TiebaUser: Hashable, Identifiable, Codable {
    var id: String
    var name: String
    var displayName: String
    var portrait: String
    var intro: String = ""
    var fans: Int = 0
    var tiebaAge: String = ""

    var shownName: String {
        let shown = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !shown.isEmpty { return shown }
        let raw = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "吧友" : raw
    }

    var portraitURL: URL? { TiebaURL.portrait(portrait) }
}

struct MediaItem: Hashable, Identifiable, Codable {
    enum Kind: String, Codable {
        case image
        case gif
        case video
    }

    var id: String
    var kind: Kind
    var thumbnailURL: String
    var originalURL: String
    var videoURL: String = ""
    var width: Int = 0
    var height: Int = 0

    var heightOverWidth: Double? {
        guard width > 0, height > 0 else { return nil }
        return Double(height) / Double(width)
    }

    var isLongImage: Bool {
        guard let ratio = heightOverWidth else { return false }
        return ratio >= 2.0
    }

    /// Display height for a single timeline image, clamped so wide or tall shots stay inside the column.
    func timelineHeight(forWidth width: CGFloat) -> CGFloat {
        let ratio = heightOverWidth ?? 0.75
        let clamped = min(max(ratio, 0.5), isLongImage ? 1.2 : 2.0)
        let capped = min(clamped, 1.2)
        return max(width * CGFloat(capped), 96)
    }
}

struct ThreadSummary: Hashable, Identifiable, Codable {
    var id: String
    var title: String
    var abstract: String
    var forumID: String
    var forumName: String
    var author: TiebaUser
    var replyCount: Int
    var likeCount: Int
    var createdAt: TimeInterval
    var media: [MediaItem]
    var isVideo: Bool

    var previewText: String {
        let text = abstract.trimmingCharacters(in: .whitespacesAndNewlines)
        return text
    }
}

struct ForumInfo: Hashable, Identifiable, Codable {
    var id: String
    var name: String
    var avatar: String
    var memberCount: Int
    var threadCount: Int
    var slogan: String

    var banner: String = ""

    var avatarURL: URL? { TiebaURL.make(avatar) }
    var bannerURL: URL? { TiebaURL.make(banner.isEmpty ? avatar : banner) }
}

struct ForumHit: Hashable, Identifiable {
    var id: String { name }
    var name: String
    var avatar: String
    var memberCount: Int
    var threadCount: Int
    var intro: String
}

struct HotTopic: Hashable, Identifiable {
    var id: String
    var rank: Int
    var title: String
    var heat: Int
    var tag: String
    var thumbnail: String
    var summary: String
}

enum ContentBlock: Hashable, Identifiable {
    case text(String)
    case image(MediaItem)
    case video(MediaItem)
    case link(title: String, url: String)

    var id: String {
        switch self {
        case .text(let text): return "t:\(text.hashValue)"
        case .image(let item), .video(let item): return item.id
        case .link(let title, let url): return "l:\(title)|\(url)"
        }
    }
}

struct FloorPost: Hashable, Identifiable, Codable {
    var id: String
    var floor: Int
    var author: TiebaUser
    var createdAt: TimeInterval
    var text: String
    var blocks: [StoredBlock]
    var nestedCount: Int
    var nested: [NestedReply]
    var likeCount: Int? = 0
}

struct NestedReply: Hashable, Identifiable, Codable {
    var id: String
    var author: TiebaUser
    var text: String
    var createdAt: TimeInterval
    var replyToName: String = ""
}

struct StoredBlock: Hashable, Identifiable, Codable {
    var kind: String
    var text: String
    var media: MediaItem?

    var id: String {
        if let media { return "\(kind):\(media.id)" }
        return "\(kind):\(text)"
    }
}

enum ThreadFloorSort: String, CaseIterable, Identifiable {
    case floor = "默认"
    case onlyOP = "只看楼主"
    case likes = "按点赞"
    case reverse = "倒序"

    var id: String { rawValue }

    var apiReverse: String {
        self == .reverse ? "1" : "0"
    }
}

struct ThreadDetail: Hashable {
    var thread: ThreadSummary
    var floors: [FloorPost]
    var page: Int
    var hasMore: Bool
}

struct UserProfile: Hashable {
    var user: TiebaUser
    var threads: [ThreadSummary]
}

struct ArchiveRecord: Hashable, Identifiable, Codable {
    var id: String
    var title: String
    var forumName: String
    var authorName: String
    var savedAt: TimeInterval
    var byteSize: Int64
    var floorCount: Int
}

struct HistoryRecord: Hashable, Identifiable, Codable {
    var id: String
    var title: String
    var forumName: String
    var visitedAt: TimeInterval
}

struct BlockRules: Codable, Equatable {
    var forums: [String] = []
    var keywords: [String] = []
    var users: [BlockedUser] = []
}

struct BlockedUser: Codable, Hashable, Identifiable {
    var id: String
    var name: String
}

enum TiebaURL {
    static func make(_ raw: String?) -> URL? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.hasPrefix("//") { text = "https:" + text }
        if text.hasPrefix("http://") {
            text = "https://" + text.dropFirst("http://".count)
        }
        return URL(string: text)
    }

    static func portrait(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.hasPrefix("http") { return make(trimmed) }
        let token = trimmed.split(separator: "?").first.map(String.init) ?? trimmed
        return URL(string: "https://gss0.bdstatic.com/6LZ1dD3d1sgCo2Kml5_Y_D3/sys/portrait/item/\(token)")
    }

    /// Rewrite Baidu CDN size tokens so list images request a width near the screen, not a tiny thumb.
    static func sized(_ raw: String, width: Int) -> String {
        guard width > 0, var text = make(raw)?.absoluteString else { return raw }
        let patterns = [
            #"w%3D\d+"#,
            #"w=\d+"#,
            #"wh%3D\d+"#,
            #"wh=\d+"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                if regex.firstMatch(in: text, range: range) != nil {
                    let replacement = pattern.contains("%3D") ? "w%3D\(width)" : "w=\(width)"
                    text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
                    return text
                }
            }
        }
        return text
    }
}

enum TiebaError: LocalizedError {
    case network(String)
    case server(String)
    case empty
    case decode

    var errorDescription: String? {
        switch self {
        case .network(let message): return message
        case .server(let message): return message.isEmpty ? "贴吧服务暂时不可用" : message
        case .empty: return "没有返回内容"
        case .decode: return "返回数据无法解析"
        }
    }
}
