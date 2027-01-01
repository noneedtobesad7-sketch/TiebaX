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
    var shareCount: Int = 0
    var viewCount: Int = 0
    var postID: String = ""
    var hasAgreed: Bool = false
    var isTop: Bool = false
    var quote: QuoteOrigin?

    var previewText: String {
        let text = abstract.trimmingCharacters(in: .whitespacesAndNewlines)
        return text
    }

    enum CodingKeys: String, CodingKey {
        case id, title, abstract, forumID, forumName, author, replyCount, likeCount, createdAt, media, isVideo
        case shareCount, viewCount, postID, hasAgreed, isTop, quote
    }

    init(
        id: String,
        title: String,
        abstract: String,
        forumID: String,
        forumName: String,
        author: TiebaUser,
        replyCount: Int,
        likeCount: Int,
        createdAt: TimeInterval,
        media: [MediaItem],
        isVideo: Bool,
        shareCount: Int = 0,
        viewCount: Int = 0,
        postID: String = "",
        hasAgreed: Bool = false,
        isTop: Bool = false,
        quote: QuoteOrigin? = nil
    ) {
        self.id = id
        self.title = title
        self.abstract = abstract
        self.forumID = forumID
        self.forumName = forumName
        self.author = author
        self.replyCount = replyCount
        self.likeCount = likeCount
        self.createdAt = createdAt
        self.media = media
        self.isVideo = isVideo
        self.shareCount = shareCount
        self.viewCount = viewCount
        self.postID = postID
        self.hasAgreed = hasAgreed
        self.isTop = isTop
        self.quote = quote
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        abstract = try container.decode(String.self, forKey: .abstract)
        forumID = try container.decode(String.self, forKey: .forumID)
        forumName = try container.decode(String.self, forKey: .forumName)
        author = try container.decode(TiebaUser.self, forKey: .author)
        replyCount = try container.decode(Int.self, forKey: .replyCount)
        likeCount = try container.decode(Int.self, forKey: .likeCount)
        createdAt = try container.decode(TimeInterval.self, forKey: .createdAt)
        media = try container.decode([MediaItem].self, forKey: .media)
        isVideo = try container.decode(Bool.self, forKey: .isVideo)
        shareCount = try container.decodeIfPresent(Int.self, forKey: .shareCount) ?? 0
        viewCount = try container.decodeIfPresent(Int.self, forKey: .viewCount) ?? 0
        postID = try container.decodeIfPresent(String.self, forKey: .postID) ?? ""
        hasAgreed = try container.decodeIfPresent(Bool.self, forKey: .hasAgreed) ?? false
        isTop = try container.decodeIfPresent(Bool.self, forKey: .isTop) ?? false
        quote = try container.decodeIfPresent(QuoteOrigin.self, forKey: .quote)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(abstract, forKey: .abstract)
        try container.encode(forumID, forKey: .forumID)
        try container.encode(forumName, forKey: .forumName)
        try container.encode(author, forKey: .author)
        try container.encode(replyCount, forKey: .replyCount)
        try container.encode(likeCount, forKey: .likeCount)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(media, forKey: .media)
        try container.encode(isVideo, forKey: .isVideo)
        try container.encode(shareCount, forKey: .shareCount)
        try container.encode(viewCount, forKey: .viewCount)
        try container.encode(postID, forKey: .postID)
        try container.encode(hasAgreed, forKey: .hasAgreed)
        try container.encode(isTop, forKey: .isTop)
        try container.encodeIfPresent(quote, forKey: .quote)
    }
}

struct QuoteOrigin: Hashable, Codable {
    var tid: String
    var title: String
    var forumName: String
    var authorName: String
    var excerpt: String
    var imageURL: String
}

struct ForumInfo: Hashable, Identifiable, Codable {
    var id: String
    var name: String
    var avatar: String
    var memberCount: Int
    var threadCount: Int
    var slogan: String

    var banner: String = ""

    var avatarURL: URL? { TiebaURL.forumImageCandidates(avatar).first }
    var bannerURL: URL? {
        let primary = avatar.isEmpty ? banner : avatar
        return TiebaURL.forumImageCandidates(primary).first
            ?? TiebaURL.forumImageCandidates(banner).first
    }

    var avatarFallbacks: [URL] { Array(TiebaURL.forumImageCandidates(avatar).dropFirst()) }
    var bannerFallbacks: [URL] {
        let primary = avatar.isEmpty ? banner : avatar
        var urls = Array(TiebaURL.forumImageCandidates(primary).dropFirst())
        for url in TiebaURL.forumImageCandidates(banner) where !urls.contains(url) && url != bannerURL {
            urls.append(url)
        }
        return urls
    }
}

struct ForumHit: Hashable, Identifiable {
    var id: String { name }
    var name: String
    var avatar: String
    var memberCount: Int
    var threadCount: Int
    var intro: String
}

struct ExploreForum: Hashable, Identifiable {
    var id: String { name }
    var name: String
    var avatar: String
    var memberCount: Int
    var threadCount: Int
    var summary: String
    var heat: Int = 0
}

enum ForumDirectory {
    struct Category: Hashable, Identifiable {
        var id: String { title }
        var title: String
        var name: String
        var pci: String
        var ct: String
    }

    /// Parent classes whose forumpark pages returned forums on 2027-01-01.
    static let categories: [Category] = [
        Category(title: "娱乐明星", name: "娱乐明星", pci: "0", ct: "1"),
        Category(title: "体育", name: "体育迷", pci: "275", ct: "0"),
        Category(title: "游戏", name: "游戏", pci: "0", ct: "1"),
        Category(title: "小说", name: "小说", pci: "161", ct: "0"),
        Category(title: "动漫", name: "动漫宅", pci: "206", ct: "0"),
        Category(title: "生活", name: "生活家", pci: "214", ct: "0")
    ]

    static func forums(fromHTML html: String) -> [ExploreForum] {
        let pattern = #"href="/f\?kw=([^"]+)"[\s\S]*?class="ba_pic" src="([^"]+)"[\s\S]*?class="ba_name">([^<]+)</p>[\s\S]*?class="ba_m_num">(\d+)</span><span class="ba_p_num">(\d+)</span>[\s\S]*?class="ba_desc">([^<]*)</p>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges == 7 else { return nil }
            let rawName = ns.substring(with: match.range(at: 3)).removingPercentEncoding ?? ns.substring(with: match.range(at: 3))
            let name = rawName.hasSuffix("吧") ? String(rawName.dropLast()) : rawName
            guard !name.isEmpty else { return nil }
            return ExploreForum(
                name: name,
                avatar: ns.substring(with: match.range(at: 2)),
                memberCount: Int(ns.substring(with: match.range(at: 4))) ?? 0,
                threadCount: Int(ns.substring(with: match.range(at: 5))) ?? 0,
                summary: ns.substring(with: match.range(at: 6))
            )
        }
    }
}

enum NotificationKind: String, Hashable {
    case reply
    case mention
    case agree
    case fan
}

struct TiebaNotification: Hashable, Identifiable {
    var id: String
    var kind: NotificationKind
    var actor: TiebaUser
    var text: String
    var snippet: String
    var forumName: String
    var threadID: String
    var postID: String
    var createdAt: TimeInterval
    var thumbnail: String = ""
    var agreeID: String = ""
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
    var likeCount: Int? = 0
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
    var sex: Int = 0
    var tiebaUID: String = ""
    var ipAddress: String = ""
    var followingCount: Int = 0
    var fansCount: Int = 0
    var agreeCount: Int = 0
    var postsHidden: Bool = false
    var forumsHidden: Bool = false
    var hasMorePosts: Bool = false
}

struct FollowedForumRow: Hashable, Identifiable {
    var id: String
    var name: String
    var avatar: String
    var level: Int
}

struct ArchiveRecord: Hashable, Identifiable, Codable {
    var id: String
    var title: String
    var forumName: String
    var authorName: String
    var savedAt: TimeInterval
    var byteSize: Int64
    var floorCount: Int

    enum CodingKeys: String, CodingKey {
        case id, title, forumName, authorName, savedAt, byteSize, floorCount
    }

    init(id: String, title: String, forumName: String, authorName: String, savedAt: TimeInterval, byteSize: Int64, floorCount: Int) {
        self.id = id
        self.title = title
        self.forumName = forumName
        self.authorName = authorName
        self.savedAt = savedAt
        self.byteSize = byteSize
        self.floorCount = floorCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        forumName = try container.decode(String.self, forKey: .forumName)
        authorName = try container.decode(String.self, forKey: .authorName)
        savedAt = try container.decodeIfPresent(TimeInterval.self, forKey: .savedAt) ?? 0
        byteSize = try container.decode(Int64.self, forKey: .byteSize)
        floorCount = try container.decode(Int.self, forKey: .floorCount)
    }
}

struct HistoryRecord: Hashable, Identifiable, Codable {
    var id: String
    var title: String
    var forumName: String
    var visitedAt: TimeInterval

    enum CodingKeys: String, CodingKey {
        case id, title, forumName, visitedAt
    }

    init(id: String, title: String, forumName: String, visitedAt: TimeInterval) {
        self.id = id
        self.title = title
        self.forumName = forumName
        self.visitedAt = visitedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        forumName = try container.decode(String.self, forKey: .forumName)
        visitedAt = try container.decodeIfPresent(TimeInterval.self, forKey: .visitedAt) ?? 0
    }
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

    /// Signed Baidu CDN URLs break if the size token changes, and the CDN then returns the anti-hotlink placeholder.
    /// Keep the original signed address. Unsigned addresses can still be left unchanged.
    static func sized(_ raw: String, width: Int) -> String {
        _ = width
        return make(raw)?.absoluteString ?? raw
    }

    static func imageHash(_ raw: String) -> String? {
        let text = make(raw)?.absoluteString ?? raw
        guard let regex = try? NSRegularExpression(pattern: #"([0-9a-fA-F]{32,40})\.(?:jpg|jpeg|png|gif|webp)"#) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range), let hashRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[hashRange]).lowercased()
    }

    /// Forum avatars from the client API are often 120px signed thumbs. The same hash on imgsrc returns the large original.
    static func forumImageCandidates(_ raw: String) -> [URL] {
        var urls: [URL] = []
        if let hash = imageHash(raw), let large = URL(string: "https://imgsrc.baidu.com/forum/pic/item/\(hash).jpg") {
            urls.append(large)
        }
        if let original = make(raw), !urls.contains(original) {
            urls.append(original)
        }
        return urls
    }

    static func listImageCandidates(thumbnail: String, original: String) -> [URL] {
        var urls: [URL] = []
        for raw in [thumbnail, original] {
            guard let url = make(raw), !urls.contains(url) else { continue }
            urls.append(url)
        }
        return urls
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
