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
            item.thumbnailURL.contains("w%3D960") || item.thumbnailURL.contains("big_cdn") || item.thumbnailURL.contains("/pic/item/"),
            "列表图应使用大图地址，实际是 \(item.thumbnailURL)"
        )
        XCTAssertFalse(item.thumbnailURL.contains("w%3D720"), "列表图不应继续用 720 宽的缩略图")
        XCTAssertTrue(item.originalURL.contains("/pic/item/") || item.originalURL.contains("origin"), "查看器应使用原图地址")
    }

    func testSearchMediaPrefersBigPic() throws {
        let root = try loadFixture("search_threads")
        let data = JSONValue.object(root["data"])
        let items = JSONValue.dictionaries(data["post_list"]).compactMap { TiebaMapper.thread(from: $0) }
        let media = try XCTUnwrap(items.flatMap(\.media).first)
        XCTAssertTrue(media.thumbnailURL.contains("/pic/item/") || media.thumbnailURL == media.originalURL)
        XCTAssertFalse(media.thumbnailURL.contains("crop%3D115"), "搜索列表不应使用 small_pic 裁切图")
    }

    func testSizedURLRewritesBaiduWidth() {
        let raw = "https://tiebapic.baidu.com/forum/w%3D720%3Bq%3D60/sign=abc/photo.jpg"
        let sized = TiebaURL.sized(raw, width: 1170)
        XCTAssertTrue(sized.contains("w%3D1170"))
        XCTAssertFalse(sized.contains("w%3D720"))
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
