import Foundation

enum PersonalizedCodec {
    static func request(page: Int, loadType: Int) -> Data {
        var common = Data()
        common += ProtoWire.intField(1, 2)
        common += ProtoWire.stringField(2, "12.52.1.0")
        common += ProtoWire.stringField(7, "tiebax")
        common += ProtoWire.intField(8, Int64(Date().timeIntervalSince1970 * 1000))
        common += ProtoWire.stringField(9, "iPhone")
        common += ProtoWire.intField(12, 1)
        common += ProtoWire.stringField(25, "18.0")
        common += ProtoWire.stringField(26, "Apple")

        var data = Data()
        data += ProtoWire.messageField(1, common)
        data += ProtoWire.uintField(4, UInt64(max(loadType, 1)))
        data += ProtoWire.uintField(5, 11)
        data += ProtoWire.uintField(6, UInt64(max(page, 1)))
        data += ProtoWire.intField(8, 1170)
        data += ProtoWire.intField(9, 2532)
        data += ProtoWire.doubleField(10, 3)
        data += ProtoWire.intField(11, 1)
        data += ProtoWire.uintField(23, 1)
        return ProtoWire.messageField(1, data)
    }

    static func decodeThreads(_ payload: Data) throws -> [ThreadSummary] {
        var reader = ProtoWire.Reader(data: payload)
        let top = try reader.fields()
        if let errorBytes = top.first(where: { $0.field == 1 })?.payload.bytesValue {
            var errorReader = ProtoWire.Reader(data: errorBytes)
            let errorFields = (try? errorReader.fields()) ?? []
            let code = errorFields.first(where: { $0.field == 1 })?.payload.intValue ?? 0
            if code != 0 {
                let message = errorFields.first(where: { $0.field == 2 })?.payload.stringValue ?? ""
                throw TiebaError.server(message)
            }
        }
        guard let dataBytes = top.first(where: { $0.field == 2 })?.payload.bytesValue else {
            return []
        }
        var dataReader = ProtoWire.Reader(data: dataBytes)
        let dataFields = try dataReader.fields()
        return dataFields.compactMap { item in
            guard item.field == 2, let bytes = item.payload.bytesValue else { return nil }
            return decodeThread(bytes)
        }
    }

    private static func decodeThread(_ payload: Data) -> ThreadSummary? {
        var reader = ProtoWire.Reader(data: payload)
        guard let fields = try? reader.fields() else { return nil }
        var id = ""
        var title = ""
        var forumID = ""
        var forumName = ""
        var reply = 0
        var like = 0
        var share = 0
        var view = 0
        var postID = ""
        var created: TimeInterval = 0
        var author = TiebaUser(id: "", name: "", displayName: "", portrait: "")
        var abstractParts: [String] = []
        var media: [MediaItem] = []
        var videoURL = ""
        var videoCover = ""

        for item in fields {
            switch item.field {
            case 1, 2:
                if id.isEmpty { id = String(item.payload.intValue) }
            case 3:
                title = item.payload.stringValue
            case 4:
                reply = Int(item.payload.intValue)
            case 5:
                view = Int(item.payload.intValue)
            case 40:
                postID = String(item.payload.intValue)
            case 18:
                if let bytes = item.payload.bytesValue { author = decodeUser(bytes) }
            case 21:
                if let bytes = item.payload.bytesValue {
                    let text = decodeAbstract(bytes)
                    if !text.isEmpty { abstractParts.append(text) }
                }
            case 22:
                if let bytes = item.payload.bytesValue, let mediaItem = decodeMedia(bytes) {
                    media.append(mediaItem)
                }
            case 27:
                forumID = String(item.payload.intValue)
            case 28:
                forumName = item.payload.stringValue
            case 45:
                created = TimeInterval(item.payload.intValue)
            case 79:
                if let bytes = item.payload.bytesValue {
                    let video = decodeVideo(bytes)
                    videoURL = video.url
                    videoCover = video.cover
                }
            case 124:
                like = Int(item.payload.intValue)
            case 126:
                if let bytes = item.payload.bytesValue {
                    let nested = decodeAgree(bytes)
                    if like == 0 { like = nested }
                }
            case 135:
                share = Int(item.payload.intValue)
            default:
                break
            }
        }
        guard !id.isEmpty, id != "0" else { return nil }
        if !videoURL.isEmpty {
            media.insert(
                MediaItem(
                    id: "video-\(id)",
                    kind: .video,
                    thumbnailURL: videoCover,
                    originalURL: videoCover,
                    videoURL: videoURL
                ),
                at: 0
            )
        }
        let cleanTitle = HTMLText.plain(title)
        return ThreadSummary(
            id: id,
            title: cleanTitle.isEmpty ? "无标题" : cleanTitle,
            abstract: HTMLText.plain(abstractParts.joined(separator: " ")),
            forumID: forumID,
            forumName: forumName,
            author: author,
            replyCount: reply,
            likeCount: like,
            createdAt: created,
            media: media,
            isVideo: !videoURL.isEmpty,
            shareCount: share,
            viewCount: view,
            postID: postID == "0" ? "" : postID
        )
    }

    private static func decodeAgree(_ payload: Data) -> Int {
        var reader = ProtoWire.Reader(data: payload)
        let fields = (try? reader.fields()) ?? []
        return Int(fields.first(where: { $0.field == 1 })?.payload.intValue ?? 0)
    }

    private static func decodeUser(_ payload: Data) -> TiebaUser {
        var reader = ProtoWire.Reader(data: payload)
        let fields = (try? reader.fields()) ?? []
        var id = ""
        var name = ""
        var display = ""
        var portrait = ""
        for item in fields {
            switch item.field {
            case 2: id = String(item.payload.intValue)
            case 3: name = item.payload.stringValue
            case 4: display = item.payload.stringValue
            case 5: portrait = item.payload.stringValue
            default: break
            }
        }
        return TiebaUser(id: id, name: name, displayName: display, portrait: portrait)
    }

    private static func decodeAbstract(_ payload: Data) -> String {
        var reader = ProtoWire.Reader(data: payload)
        let fields = (try? reader.fields()) ?? []
        return fields.first(where: { $0.field == 2 })?.payload.stringValue ?? ""
    }

    private static func decodeMedia(_ payload: Data) -> MediaItem? {
        var reader = ProtoWire.Reader(data: payload)
        let fields = (try? reader.fields()) ?? []
        var big = ""
        var src = ""
        var origin = ""
        var width = 0
        var height = 0
        var dynamic = ""
        for item in fields {
            switch item.field {
            case 3: big = item.payload.stringValue
            case 8: src = item.payload.stringValue
            case 10: width = Int(item.payload.intValue)
            case 11: height = Int(item.payload.intValue)
            case 15: origin = item.payload.stringValue
            case 18: dynamic = item.payload.stringValue
            default: break
            }
        }
        let original = [origin, big, src, dynamic].first { !$0.isEmpty } ?? ""
        let thumb = [big, src, origin].first { !$0.isEmpty } ?? original
        guard !original.isEmpty || !thumb.isEmpty else { return nil }
        let kind: MediaItem.Kind = original.lowercased().contains(".gif") || dynamic.lowercased().contains(".gif") ? .gif : .image
        return MediaItem(
            id: original.isEmpty ? thumb : original,
            kind: kind,
            thumbnailURL: thumb,
            originalURL: original.isEmpty ? thumb : original,
            width: width,
            height: height
        )
    }

    private static func decodeVideo(_ payload: Data) -> (url: String, cover: String) {
        var reader = ProtoWire.Reader(data: payload)
        let fields = (try? reader.fields()) ?? []
        let url = fields.first(where: { $0.field == 2 })?.payload.stringValue ?? ""
        let cover = fields.first(where: { $0.field == 6 })?.payload.stringValue ?? ""
        return (url, cover)
    }
}

private extension ProtoWire.FieldPayload {
    var bytesValue: Data? {
        if case .bytes(let data) = self { return data }
        return nil
    }

    var intValue: Int64 {
        if case .varint(let value) = self { return Int64(bitPattern: value) }
        return 0
    }

    var stringValue: String {
        guard let data = bytesValue else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
