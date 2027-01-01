import UIKit
import XCTest
@testable import TiebaX

@MainActor
final class TiebaXTests: XCTestCase {
    func testSearchThreadMediaIsMapped() throws {
        let root = try loadFixture("search_threads")
        let data = JSONValue.object(root["data"])
        let items = JSONValue.dictionaries(data["post_list"]).compactMap { TiebaMapper.thread(from: $0) }
        XCTAssertTrue(items.contains { !$0.media.isEmpty }, "搜索夹具里应有带图帖子")
    }

    func testLocalFollowSurvivesReload() {
        let defaults = UserDefaults(suiteName: "tiebax.tests.follow")!
        defaults.removePersistentDomain(forName: "tiebax.tests.follow")
        let store = FollowStore(defaults: defaults)
        store.followLocal(name: "python吧", id: "1", avatar: "")
        XCTAssertTrue(store.isFollowing("python"))
        let reloaded = FollowStore(defaults: defaults)
        XCTAssertTrue(reloaded.isFollowing("python吧"))
        reloaded.unfollowLocal("python")
        XCTAssertFalse(reloaded.isFollowing("python"))
    }

    func testRecentForumHistoryDedupesAndKeepsMetadata() {
        let defaults = UserDefaults(suiteName: "tiebax.tests.forums")!
        defaults.removePersistentDomain(forName: "tiebax.tests.forums")
        let store = SearchHistoryStore(defaults: defaults)
        store.rememberForum(name: "python吧", avatar: "https://example.com/a.png", memberCount: 12)
        store.rememberForum(name: "swift", avatar: "", memberCount: 3)
        store.rememberForum(name: "python", avatar: "", memberCount: 0)
        XCTAssertEqual(store.forums.map(\.name), ["python", "swift"])
        XCTAssertEqual(store.forums.first?.avatar, "https://example.com/a.png")
        XCTAssertEqual(store.forums.first?.memberCount, 12)
        store.clear()
        XCTAssertTrue(store.forums.isEmpty)
        XCTAssertTrue(store.items.isEmpty)
    }

    func testNestedReplyExtractsTargetName() {
        let content: [[String: Any]] = [
            ["type": 0, "text": "回复 "],
            ["type": 0, "text": "墨禾", "uid": 42],
            ["type": 0, "text": " :你好"]
        ]
        let parsed = TiebaMapper.nestedReplyTarget(from: content)
        XCTAssertEqual(parsed.target, "墨禾")
        XCTAssertEqual(parsed.body, "你好")
    }

    func testThreadDetailUsesForumObjectName() async throws {
        let thread = try loadFixture("thread_sample")
        let api = TiebaAPI(fixtures: FixtureStore(
            hotTopics: [:],
            searchThreads: [:],
            searchForums: [:],
            forum: [:],
            thread: thread,
            personalized: []
        ))
        let detail = try await api.thread(id: "1", page: 1)
        XCTAssertEqual(detail.thread.forumName, "咒术回战")
    }

    func testSearchHistoryDedupesAndOrdersMostRecentFirst() {
        let defaults = UserDefaults(suiteName: "tiebax.tests.history")!
        defaults.removePersistentDomain(forName: "tiebax.tests.history")
        let store = SearchHistoryStore(defaults: defaults)
        store.remember("python")
        store.remember("孙笑川")
        store.remember("Python")
        XCTAssertEqual(store.items, ["Python", "孙笑川"])
        store.remove("孙笑川")
        XCTAssertEqual(store.items, ["Python"])
        store.clear()
        XCTAssertTrue(store.items.isEmpty)
    }

    func testMalformedSearchPayloadDoesNotCrash() throws {
        let payload: [String: Any] = [
            "no": 0,
            "data": [
                "has_more": "1",
                "post_list": [
                    [
                        "tid": 11356025392,
                        "title": "<em>Python</em> 教程",
                        "content": NSNull(),
                        "media": NSNull(),
                        "user": ["user_id": "42", "show_nickname": "测试"],
                        "forum_name": "python",
                        "post_num": "3"
                    ],
                    [
                        "title": "没有 tid 的脏数据",
                        "media": "not-an-array"
                    ],
                    "not-a-dict"
                ]
            ]
        ]
        let data = JSONValue.object(payload["data"])
        let items = JSONValue.dictionaries(data["post_list"]).compactMap { TiebaMapper.thread(from: $0) }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.id, "11356025392")
        XCTAssertEqual(items.first?.title, "Python 教程")
        XCTAssertTrue(items.first?.media.isEmpty ?? false)
    }

    func testForumSearchAcceptsObjectExactMatchAndArrayFuzzyMatch() throws {
        let root = try loadFixture("search_forums")
        let data = JSONValue.object(root["data"])
        XCTAssertTrue(data["exactMatch"] is [String: Any] || data["exactMatch"] == nil || data["exact_match"] is [String: Any])
        let api = TiebaAPI(fixtures: FixtureStore(
            hotTopics: [:],
            searchThreads: [:],
            searchForums: root,
            forum: [:],
            thread: [:],
            personalized: []
        ))
        let expectation = expectation(description: "forums")
        Task {
            let forums = try await api.searchForums(keyword: "python")
            XCTAssertFalse(forums.isEmpty)
            XCTAssertFalse(forums[0].name.isEmpty)
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 2)
    }

    func testForumMediaPrefersLargeImageURL() throws {
        let root = try loadFixture("forum_python")
        let threads = JSONValue.dictionaries(root["thread_list"]).compactMap { TiebaMapper.thread(from: $0, forumName: "python") }
        let media = threads.flatMap(\.media).first { $0.kind == .image }
        let item = try XCTUnwrap(media)
        XCTAssertTrue(
            item.thumbnailURL.contains("src_pic") || item.thumbnailURL.contains("w%3D960") || item.thumbnailURL.contains("w%3D1920") || item.thumbnailURL.contains("/pic/item/"),
            "列表图应使用未改写的大图地址，实际是 \(item.thumbnailURL)"
        )
        XCTAssertFalse(item.thumbnailURL.contains("w%3D720"), "列表图不应继续用 720 宽的缩略图")
        XCTAssertFalse(item.thumbnailURL.contains("wh%3D"), "列表图不应使用裁切条")
        XCTAssertTrue(item.originalURL.contains("/pic/item/") || item.originalURL.contains("origin"), "查看器应使用原图地址")
        XCTAssertEqual(TiebaURL.sized(item.thumbnailURL, width: 1170), item.thumbnailURL)
    }

    func testSearchMediaPrefersBigPic() throws {
        let root = try loadFixture("search_threads")
        let data = JSONValue.object(root["data"])
        let items = JSONValue.dictionaries(data["post_list"]).compactMap { TiebaMapper.thread(from: $0) }
        let media = try XCTUnwrap(items.flatMap(\.media).first)
        XCTAssertTrue(media.thumbnailURL.contains("/pic/item/") || media.thumbnailURL == media.originalURL)
        XCTAssertFalse(media.thumbnailURL.contains("crop%3D115"), "搜索列表不应使用 small_pic 裁切图")
    }

    func testSignedImageURLIsNotRewritten() {
        let raw = "https://tiebapic.baidu.com/forum/w%3D720%3Bq%3D60/sign=abc/photo.jpg"
        XCTAssertEqual(TiebaURL.sized(raw, width: 1170), raw)
    }

    func testForumImagePrefersLargeImgsrcHash() {
        let raw = "https://tiebapic.baidu.com/forum/w%3D120%3Bh%3D120/sign=abc/38dbb6fd5266d0168873bd23d12bd40735fa3556.jpg?tbpicau=1"
        let urls = TiebaURL.forumImageCandidates(raw)
        XCTAssertEqual(urls.first?.host, "imgsrc.baidu.com")
        XCTAssertTrue(urls.first?.absoluteString.contains("38dbb6fd5266d0168873bd23d12bd40735fa3556") ?? false)
        XCTAssertEqual(urls.last?.absoluteString, raw.replacingOccurrences(of: "http://", with: "https://"))
    }

    func testSavedTimeUsesStoredDateAndMarksMissingOnes() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12, minute: 30))!
        XCTAssertEqual(SavedTime.phrase(prefix: "收藏于", timestamp: 0, now: now, calendar: calendar), "早于此版本")
        XCTAssertEqual(SavedTime.clock(now.timeIntervalSince1970 - 20, now: now, calendar: calendar), "刚刚")
        XCTAssertEqual(SavedTime.clock(now.timeIntervalSince1970 - 5 * 60, now: now, calendar: calendar), "5分钟前")
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12, minute: 30))!
        XCTAssertEqual(SavedTime.clock(yesterday.timeIntervalSince1970, now: now, calendar: calendar), "昨天 12:30")
        let older = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 9, minute: 5))!
        XCTAssertEqual(SavedTime.clock(older.timeIntervalSince1970, now: now, calendar: calendar), "2026年12月30日 09:05")
        XCTAssertEqual(SavedTime.dayTitle(now.timeIntervalSince1970, now: now, calendar: calendar), "今天")
        XCTAssertEqual(SavedTime.dayTitle(yesterday.timeIntervalSince1970, now: now, calendar: calendar), "昨天")
        XCTAssertEqual(SavedTime.dayTitle(older.timeIntervalSince1970, now: now, calendar: calendar), "2026年12月30日")

        let missing = """
        {"id":"1","title":"旧帖","forumName":"python"}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(HistoryRecord.self, from: missing)
        XCTAssertEqual(decoded.visitedAt, 0)
        XCTAssertEqual(SavedTime.phrase(prefix: "浏览于", timestamp: decoded.visitedAt), "早于此版本")

        let stored = HistoryRecord(id: "2", title: "新帖", forumName: "python", visitedAt: 1_800_000_000)
        let roundTrip = try JSONDecoder().decode(HistoryRecord.self, from: JSONEncoder().encode(stored))
        XCTAssertEqual(roundTrip.visitedAt, 1_800_000_000)
    }

    func testForumDirectoryHTMLParsesForumRows() {
        let html = """
        <div class="ba_info"><a href="/f?kw=lol" class="ba_href"><img class="ba_pic" src="https://example.com/lol.jpg"><div class="ba_content"><p class="ba_name">lol吧</p><p class="ba_num"><span class="ba_m_num">12</span><span class="ba_p_num">34</span></p><p class="ba_desc">召唤师峡谷</p></div></a></div>
        """
        let forums = ForumDirectory.forums(fromHTML: html)
        XCTAssertEqual(forums.count, 1)
        XCTAssertEqual(forums.first?.name, "lol")
        XCTAssertEqual(forums.first?.memberCount, 12)
        XCTAssertEqual(forums.first?.threadCount, 34)
    }

    func testClassicEmoticonNamesMapToBundledIDs() {
        XCTAssertEqual(EmoticonCatalog.id(forToken: "呵呵"), "image_emoticon1")
        XCTAssertEqual(EmoticonCatalog.id(forToken: "怒"), "image_emoticon6")
        XCTAssertEqual(EmoticonCatalog.id(forToken: "吐舌"), "image_emoticon3")
        XCTAssertEqual(EmoticonCatalog.normalizedID("image_emoticon"), "image_emoticon1")
        let pieces = EmoticonParser.pieces(in: "你好[怒]啊[未知表情]")
        XCTAssertEqual(pieces.count, 4)
        XCTAssertEqual(pieces[1], .emoticon(id: "image_emoticon6", fallback: "[怒]"))
        XCTAssertEqual(pieces[3], .text("[未知表情]"))
    }

    func testTextAndEmoticonStayInOneInlineRun() {
        let content: [[String: Any]] = [
            ["type": 0, "text": "前面"],
            ["type": 2, "text": "image_emoticon6", "c": "怒"],
            ["type": 0, "text": "后面"]
        ]
        let parsed = TiebaMapper.blocks(from: content)
        XCTAssertEqual(parsed.text, "前面[怒]后面")
        XCTAssertFalse(parsed.text.contains("\n"))
        XCTAssertEqual(parsed.blocks.count, 1)
        XCTAssertEqual(parsed.blocks.first?.kind, "text")
        XCTAssertEqual(ContentRuns.runs(from: parsed.blocks), [.inline("前面[怒]后面")])

        let image = MediaItem(id: "pic", kind: .image, thumbnailURL: "https://example.com/a.jpg", originalURL: "https://example.com/a.jpg")
        let mixed = parsed.blocks + [StoredBlock(kind: "image", text: "", media: image)] + [StoredBlock(kind: "text", text: "图后[呵呵]", media: nil)]
        XCTAssertEqual(ContentRuns.runs(from: mixed), [
            .inline("前面[怒]后面"),
            .media(StoredBlock(kind: "image", text: "", media: image)),
            .inline("图后[呵呵]")
        ])

        let images = emoticonImages(["image_emoticon6"])
        XCTAssertNotNil(images["image_emoticon6"], "测试需要能读到怒表情图片")
        let attributed = EmoticonLayout.attributedString(text: parsed.text, pointSize: 16, color: .label, images: images)
        XCTAssertFalse(attributed.string.contains("\n"))
        XCTAssertEqual(EmoticonLayout.attachmentCount(in: attributed), 1)
        let mixedHeight = EmoticonLayout.measuredHeight(text: parsed.text, pointSize: 16, width: 320, images: images)
        let line = EmoticonLayout.plainLineHeight(pointSize: 16, width: 320)
        XCTAssertLessThan(mixedHeight, line * 1.8, "文字和表情应排在同一行，而不是各占一行")
    }

    func testConsecutiveEmoticonsStayInline() {
        let tokens = ["呵呵", "怒", "吐舌", "哈哈", "滑稽"]
        let text = tokens.map { "[\($0)]" }.joined()
        let content: [[String: Any]] = tokens.map { ["type": 2, "text": $0, "c": $0] }
        let parsed = TiebaMapper.blocks(from: content)
        XCTAssertEqual(parsed.text, text)
        XCTAssertEqual(parsed.blocks.count, 1)
        XCTAssertEqual(ContentRuns.runs(from: parsed.blocks), [.inline(text)])

        let ids = tokens.compactMap { EmoticonCatalog.id(forToken: $0) }
        let images = emoticonImages(ids)
        XCTAssertEqual(images.count, ids.count, "测试需要能读到连续表情图片")
        let attributed = EmoticonLayout.attributedString(text: text, pointSize: 16, color: .label, images: images)
        XCTAssertFalse(attributed.string.contains("\n"))
        XCTAssertEqual(EmoticonLayout.attachmentCount(in: attributed), tokens.count)
        let height = EmoticonLayout.measuredHeight(text: text, pointSize: 16, width: 320, images: images)
        let line = EmoticonLayout.plainLineHeight(pointSize: 16, width: 320)
        XCTAssertLessThan(height, line * 1.8, "连续表情应排在同一行并自然换行")
    }

    func testThreadFixtureKeepsEmoticonTokensInline() throws {
        let threadRoot = try loadFixture("thread_sample")
        let floors = JSONValue.dictionaries(threadRoot["post_list"])
        let parsed = TiebaMapper.blocks(from: floors.first?["content"])
        XCTAssertTrue(parsed.text.contains("[呵呵]") || parsed.blocks.contains { $0.text.contains("[") })
        XCTAssertFalse(parsed.blocks.contains { $0.text == "image_emoticon" })
    }

    func testForumThreadMapsLikeShareAndViewCounts() throws {
        let root = try loadFixture("forum_python")
        let threads = JSONValue.dictionaries(root["thread_list"]).compactMap { TiebaMapper.thread(from: $0, forumName: "python") }
        let liked = try XCTUnwrap(threads.first { $0.likeCount > 0 })
        XCTAssertGreaterThan(liked.likeCount, 0)
        XCTAssertTrue(threads.contains { $0.shareCount > 0 }, "吧页夹具里应有转发数")
        XCTAssertTrue(threads.contains { $0.viewCount > 0 }, "吧页夹具里应有浏览数")
    }

    func testSearchThreadMapsLikeAndShareCounts() throws {
        let root = try loadFixture("search_threads")
        let data = JSONValue.object(root["data"])
        let items = JSONValue.dictionaries(data["post_list"]).compactMap { TiebaMapper.thread(from: $0) }
        XCTAssertTrue(items.contains { $0.likeCount >= 0 && $0.shareCount >= 0 })
        let raw = try XCTUnwrap(JSONValue.dictionaries(data["post_list"]).first)
        let mapped = try XCTUnwrap(TiebaMapper.thread(from: raw))
        XCTAssertEqual(mapped.likeCount, JSONValue.int(raw["like_num"]))
        XCTAssertEqual(mapped.shareCount, JSONValue.int(raw["share_num"]))
    }

    func testFixtureThreadAndHotListDecode() throws {
        let threadRoot = try loadFixture("thread_sample")
        let floors = JSONValue.dictionaries(threadRoot["post_list"])
        XCTAssertFalse(floors.isEmpty)
        let parsed = TiebaMapper.blocks(from: floors.first?["content"])
        XCTAssertFalse(parsed.blocks.isEmpty)

        let hot = try loadFixture("hot_topics")
        let list = JSONValue.dictionaries(JSONValue.object(JSONValue.object(hot["data"])["bang_topic"])["topic_list"])
        XCTAssertGreaterThan(list.count, 5)
        XCTAssertFalse(JSONValue.string(list.first?["topic_name"]).isEmpty)
    }

    func testBlockingMatchesForumKeywordAndUser() {
        let defaults = UserDefaults(suiteName: "tiebax.tests.blocks")!
        defaults.removePersistentDomain(forName: "tiebax.tests.blocks")
        let store = BlocklistStore(defaults: defaults)
        store.addForum("python吧")
        store.addKeyword("广告")
        store.addUser(id: "42", name: "路人")
        let blockedForum = ThreadSummary(
            id: "1", title: "普通帖", abstract: "", forumID: "", forumName: "python",
            author: TiebaUser(id: "1", name: "a", displayName: "a", portrait: ""),
            replyCount: 0, likeCount: 0, createdAt: 0, media: [], isVideo: false
        )
        let blockedKeyword = ThreadSummary(
            id: "2", title: "这是广告帖", abstract: "", forumID: "", forumName: "swift",
            author: TiebaUser(id: "1", name: "a", displayName: "a", portrait: ""),
            replyCount: 0, likeCount: 0, createdAt: 0, media: [], isVideo: false
        )
        let blockedUser = ThreadSummary(
            id: "3", title: "普通帖", abstract: "", forumID: "", forumName: "swift",
            author: TiebaUser(id: "42", name: "x", displayName: "路人", portrait: ""),
            replyCount: 0, likeCount: 0, createdAt: 0, media: [], isVideo: false
        )
        XCTAssertTrue(store.blocks(thread: blockedForum))
        XCTAssertTrue(store.blocks(thread: blockedKeyword))
        XCTAssertTrue(store.blocks(thread: blockedUser))
    }

    func testThreadFixtureMapsFloorLikesAndQuote() throws {
        let root = try loadFixture("thread_sample")
        let floors = JSONValue.dictionaries(root["post_list"])
        let liked = try XCTUnwrap(floors.first { TiebaMapper.likeCount(from: $0) > 0 })
        XCTAssertGreaterThan(TiebaMapper.likeCount(from: liked), 0)
        let thread = JSONValue.object(root["thread"])
        let quote = try XCTUnwrap(TiebaMapper.quote(from: thread))
        XCTAssertFalse(quote.tid.isEmpty)
        XCTAssertFalse(quote.title.isEmpty)
    }

    func testForumFixtureReportsHotSort() async throws {
        let forum = try loadFixture("forum_python")
        let api = TiebaAPI(fixtures: FixtureStore(
            hotTopics: [:],
            searchThreads: [:],
            searchForums: [:],
            forum: forum,
            thread: [:],
            personalized: []
        ))
        let page = try await api.forum(name: "python", page: 1, sortType: 3)
        XCTAssertEqual(page.appliedSort, 3)
        XCTAssertFalse(page.threads.isEmpty)
    }

    func testForumFixtureMapsPinnedThreads() throws {
        let root = try loadFixture("forum_python")
        let threads = JSONValue.dictionaries(root["thread_list"]).compactMap { TiebaMapper.thread(from: $0, forumName: "python") }
        XCTAssertTrue(threads.contains { $0.isTop }, "吧页夹具里应有置顶帖")
        XCTAssertTrue(threads.contains { !$0.isTop }, "吧页夹具里应有普通帖")
    }

    func testBlockingRulesCanBeRenamed() {
        let defaults = UserDefaults(suiteName: "tiebax.tests.blocks.rename")!
        defaults.removePersistentDomain(forName: "tiebax.tests.blocks.rename")
        let store = BlocklistStore(defaults: defaults)
        store.addForum("python")
        store.addKeyword("广告")
        store.addUser(id: "42", name: "路人")
        store.renameForum("python", to: "swift")
        store.renameKeyword("广告", to: "推广")
        store.updateUser(store.rules.users[0], id: "42", name: "新人")
        XCTAssertEqual(store.rules.forums, ["swift"])
        XCTAssertEqual(store.rules.keywords, ["推广"])
        XCTAssertEqual(store.rules.users.first?.name, "新人")
    }

    func testMediaCacheClearLeavesOtherFolders() throws {
        let remote = URL(string: "https://example.com/cache-test.jpg")!
        MediaCache.store(Data("cached-image".utf8), for: remote)
        XCTAssertNotNil(MediaCache.data(for: remote))
        let archives = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Archives", isDirectory: true)
        try FileManager.default.createDirectory(at: archives, withIntermediateDirectories: true)
        let marker = archives.appendingPathComponent("keep.txt")
        try Data("keep".utf8).write(to: marker)
        MediaCache.clear()
        XCTAssertNil(MediaCache.data(for: remote))
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        try? FileManager.default.removeItem(at: marker)
    }

    func testPrivateMessagePacketRoundTrip() throws {
        let secret = TiebaIMCrypto.randomSecret()
        let payload = ProtoWire.stringField(1, "你好")
        let packet = try TiebaIMCrypto.pack(payload: payload, cmd: 205001, requestID: 42, secret: secret, encrypt: true, compress: false)
        XCTAssertEqual(packet[0], 0x88)
        let unpacked = try TiebaIMCrypto.unpack(packet, secret: secret)
        XCTAssertEqual(unpacked.cmd, 205001)
        XCTAssertEqual(unpacked.requestID, 42)
        XCTAssertEqual(unpacked.payload, payload)
        let encrypted = try TiebaIMCrypto.rsaEncrypt(secret: secret)
        XCTAssertEqual(encrypted.count, 256)
    }

    func testLiveForumAndPostSearchDoesNotCrash() async throws {
        let api = TiebaAPI.live
        let forums = try await api.searchForums(keyword: "python")
        XCTAssertFalse(forums.isEmpty, "搜索吧名应返回结果")
        let posts = try await api.searchThreads(keyword: "Swift", page: 1)
        XCTAssertFalse(posts.items.isEmpty, "搜索帖子关键词应返回结果")
        for item in posts.items {
            XCTAssertFalse(item.id.isEmpty)
        }
    }

    private func emoticonImages(_ ids: [String]) -> [String: UIImage] {
        var images: [String: UIImage] = [:]
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("TiebaX/Resources/Emoticons")
        for id in ids {
            if let bundled = EmoticonCatalog.bundledImage(id: id) {
                images[id] = bundled
            } else if let image = UIImage(contentsOfFile: root.appendingPathComponent("\(id).png").path) {
                images[id] = image
            }
        }
        return images
    }

    private func loadFixture(_ name: String) throws -> [String: Any] {
        let bundle = Bundle(for: TiebaXTests.self)
        let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "json")
            ?? Bundle.main.url(forResource: name, withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url) else {
            // Unit test bundle may not copy app fixtures; fall back to source tree in CI checkout.
            let fallback = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("TiebaX/Resources/Fixtures/\(name).json")
            let data = try Data(contentsOf: fallback)
            return try TiebaClient.decodeObject(data)
        }
        return try TiebaClient.decodeObject(data)
    }
}
