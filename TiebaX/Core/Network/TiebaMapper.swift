import Foundation

enum TiebaMapper {
    static func user(from raw: Any?) -> TiebaUser {
        let object = JSONValue.object(raw)
        let id = JSONValue.firstString(object, ["id", "user_id", "uid", "author_id"])
        let name = JSONValue.firstString(object, ["name", "user_name", "un"])
        let display = JSONValue.firstString(object, ["name_show", "nameShow", "show_nickname", "user_nickname"])
        let portrait = JSONValue.firstString(object, ["portrait", "user_portrait", "portraith"])
        return TiebaUser(
            id: id,
            name: name,
            displayName: display,
            portrait: portrait,
            intro: HTMLText.plain(JSONValue.firstString(object, ["intro", "display_intro"])),
            fans: JSONValue.int(object["fans_num"]),
            tiebaAge: JSONValue.string(object["tb_age"])
        )
    }

    static func mediaItems(from raw: Any?) -> [MediaItem] {
        JSONValue.dictionaries(raw).compactMap { item in
            let type = JSONValue.string(item["type"]).lowercased()
            if type == "video" || type == "flash" {
                let video = JSONValue.firstString(item, ["vhsrc", "vsrc", "video_url"])
                let cover = JSONValue.firstString(item, ["vpic", "big_pic", "small_pic", "src"])
                guard !video.isEmpty || !cover.isEmpty else { return nil }
                return MediaItem(
                    id: video.isEmpty ? cover : video,
                    kind: .video,
                    thumbnailURL: cover,
                    originalURL: cover,
                    videoURL: video,
                    width: JSONValue.int(item["width"]),
                    height: JSONValue.int(item["height"])
                )
            }
            let original = JSONValue.firstString(item, ["origin_src", "originSrc", "origin_pic", "big_pic", "big_cdn_src", "src", "water_pic", "small_pic", "url"])
            let large = JSONValue.firstString(item, ["big_cdn_src", "bigCdnSrc", "big_pic", "origin_src", "originSrc", "cdn_src", "src", "small_pic", "url"])
            guard !original.isEmpty || !large.isEmpty else { return nil }
            let url = original.isEmpty ? large : original
            let kind: MediaItem.Kind = url.lowercased().contains(".gif") ? .gif : .image
            return MediaItem(
                id: url,
                kind: kind,
                thumbnailURL: large.isEmpty ? url : large,
                originalURL: url,
                width: JSONValue.int(item["width"]),
                height: JSONValue.int(item["height"])
            )
        }
    }

    static func thread(from raw: [String: Any], forumName fallbackForum: String = "") -> ThreadSummary? {
        let id = JSONValue.firstString(raw, ["tid", "id", "thread_id"])
        guard !id.isEmpty, id != "0" else { return nil }
        let title = HTMLText.plain(JSONValue.firstString(raw, ["title"]))
        let abstract = abstractText(raw["abstract"] ?? raw["content"])
        let forumName = JSONValue.firstString(raw, ["fname", "forum_name", "forumName"]).ifEmpty(fallbackForum)
        let authorObject = raw["author"] ?? raw["user"]
        var author = user(from: authorObject)
        if author.id.isEmpty {
            author.id = JSONValue.firstString(raw, ["author_id", "user_id"])
        }
        if author.name.isEmpty {
            author.name = JSONValue.firstString(raw, ["author_name", "user_name"])
        }
        var media = mediaItems(from: raw["media"])
        if media.isEmpty { media = mediaItems(from: raw["imgs"] ?? raw["pic_list"] ?? raw["image_list"]) }
        let video = JSONValue.object(raw["video_info"])
        let videoURL = JSONValue.firstString(video, ["video_url", "videoUrl"])
        if !videoURL.isEmpty {
            let cover = JSONValue.firstString(video, ["thumbnail_url", "thumbnailUrl"])
            media.insert(
                MediaItem(id: "video-\(id)", kind: .video, thumbnailURL: cover, originalURL: cover, videoURL: videoURL),
                at: 0
            )
        }
        let created = JSONValue.double(raw["create_time"] ?? raw["time"] ?? raw["last_time_int"])
        return ThreadSummary(
            id: id,
            title: title.isEmpty ? (abstract.isEmpty ? "无标题" : abstract) : title,
            abstract: abstract,
            forumID: JSONValue.firstString(raw, ["fid", "forum_id"]),
            forumName: forumName,
            author: author,
            replyCount: JSONValue.int(raw["reply_num"] ?? raw["post_num"]),
            likeCount: JSONValue.int(raw["agree_num"] ?? raw["like_num"]),
            createdAt: created,
            media: media,
            isVideo: !videoURL.isEmpty || media.contains { $0.kind == .video }
        )
    }

    static func abstractText(_ raw: Any?) -> String {
        if let text = raw as? String { return HTMLText.plain(text) }
        let parts = JSONValue.dictionaries(raw).compactMap { item -> String? in
            let text = JSONValue.string(item["text"])
            return text.isEmpty ? nil : text
        }
        return HTMLText.plain(parts.joined(separator: " "))
    }

    static func blocks(from content: Any?) -> (text: String, blocks: [StoredBlock], media: [MediaItem]) {
        var textParts: [String] = []
        var blocks: [StoredBlock] = []
        var media: [MediaItem] = []
        if let plain = content as? String {
            let text = HTMLText.plain(plain)
            return (text, [StoredBlock(kind: "text", text: text, media: nil)], [])
        }
        for item in JSONValue.dictionaries(content) {
            let type = JSONValue.int(item["type"])
            switch type {
            case 0, 9, 18, 27:
                let text = JSONValue.string(item["text"])
                if !text.isEmpty {
                    textParts.append(text)
                    blocks.append(StoredBlock(kind: "text", text: text, media: nil))
                }
            case 1:
                let title = JSONValue.firstString(item, ["text", "link"])
                let url = JSONValue.string(item["link"])
                blocks.append(StoredBlock(kind: "link", text: title.isEmpty ? url : title, media: nil))
                if !title.isEmpty { textParts.append(title) }
            case 2:
                let name = JSONValue.string(item["c"]).ifEmpty(JSONValue.string(item["text"]))
                let token = name.isEmpty ? "[表情]" : "[\(name)]"
                textParts.append(token)
                blocks.append(StoredBlock(kind: "text", text: token, media: nil))
            case 3, 20:
                let original = JSONValue.firstString(item, ["origin_src", "originSrc", "big_cdn_src", "bigCdnSrc", "cdn_src", "src"])
                let thumb = JSONValue.firstString(item, ["big_cdn_src", "bigCdnSrc", "origin_src", "cdn_src", "src"])
                guard !original.isEmpty else { continue }
                let size = parseSize(JSONValue.string(item["bsize"]))
                let mediaItem = MediaItem(
                    id: original,
                    kind: original.lowercased().contains(".gif") ? .gif : .image,
                    thumbnailURL: thumb.isEmpty ? original : thumb,
                    originalURL: original,
                    width: size.0,
                    height: size.1
                )
                media.append(mediaItem)
                blocks.append(StoredBlock(kind: "image", text: "", media: mediaItem))
            case 5:
                let video = JSONValue.firstString(item, ["vhsrc", "vsrc", "text", "src"])
                let cover = JSONValue.firstString(item, ["vpic", "origin_src", "big_cdn_src"])
                let mediaItem = MediaItem(
                    id: video.isEmpty ? cover : video,
                    kind: .video,
                    thumbnailURL: cover,
                    originalURL: cover,
                    videoURL: video
                )
                media.append(mediaItem)
                blocks.append(StoredBlock(kind: "video", text: "", media: mediaItem))
            default:
                let text = JSONValue.string(item["text"])
                if !text.isEmpty {
                    textParts.append(text)
                    blocks.append(StoredBlock(kind: "text", text: text, media: nil))
                }
            }
        }
        return (textParts.joined(separator: "\n"), blocks, media)
    }

    static func nestedReplies(from raw: Any?, users: [String: TiebaUser]) -> [NestedReply] {
        let list: [[String: Any]]
        if let dict = raw as? [String: Any] {
            list = JSONValue.dictionaries(dict["sub_post_list"])
        } else {
            list = JSONValue.dictionaries(raw)
        }
        return list.compactMap { item in
            let id = JSONValue.firstString(item, ["id", "spid"])
            let parsed = blocks(from: item["content"])
            var author = user(from: item["author"])
            if author.id.isEmpty {
                let uid = JSONValue.firstString(item, ["author_id"])
                author = users[uid] ?? TiebaUser(id: uid, name: "", displayName: "", portrait: "")
            }
            guard !id.isEmpty || !parsed.text.isEmpty else { return nil }
            let reply = nestedReplyTarget(from: item["content"])
            return NestedReply(
                id: id.isEmpty ? UUID().uuidString : id,
                author: author,
                text: reply.body.isEmpty ? parsed.text : reply.body,
                createdAt: JSONValue.double(item["time"]),
                replyToName: reply.target
            )
        }
    }

    static func nestedReplyTarget(from content: Any?) -> (target: String, body: String) {
        let parts = JSONValue.dictionaries(content)
        guard parts.count >= 2 else { return ("", "") }
        let first = JSONValue.string(parts[0]["text"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let second = parts[1]
        let target = JSONValue.string(second["text"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let hasUID = !JSONValue.firstString(second, ["uid", "user_id"]).isEmpty
        guard first == "回复" || first.hasPrefix("回复"), !target.isEmpty, hasUID || parts.count >= 3 else {
            return ("", "")
        }
        let rest = parts.dropFirst(2).compactMap { item -> String? in
            let type = JSONValue.int(item["type"])
            if type == 2 {
                let name = JSONValue.string(item["c"]).ifEmpty(JSONValue.string(item["text"]))
                return name.isEmpty ? "[表情]" : "[\(name)]"
            }
            let text = JSONValue.string(item["text"])
            return text.isEmpty ? nil : text
        }.joined()
        let body = HTMLText.plain(rest).trimmingCharacters(in: CharacterSet(charactersIn: " :："))
        return (target, body)
    }

    static func usersByID(_ raw: Any?) -> [String: TiebaUser] {
        var map: [String: TiebaUser] = [:]
        for item in JSONValue.dictionaries(raw) {
            let user = user(from: item)
            if !user.id.isEmpty { map[user.id] = user }
        }
        return map
    }

    private static func parseSize(_ raw: String) -> (Int, Int) {
        let parts = raw.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
        if parts.count >= 2 { return (parts[0], parts[1]) }
        return (0, 0)
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : self
    }
}
