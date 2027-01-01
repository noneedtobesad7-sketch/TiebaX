import Foundation

struct TiebaAPI {
    var client: TiebaClient = .shared
    var fixtures: FixtureStore?

    static let live = TiebaAPI()

    func personalized(page: Int) async throws -> [ThreadSummary] {
        if let fixtures { return fixtures.personalized }
        let url = URL(string: "https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264")!
        let payload = try await client.postProtobuf(url: url, payload: PersonalizedCodec.request(page: page, loadType: page <= 1 ? 1 : 2))
        return try PersonalizedCodec.decodeThreads(payload)
    }

    func hotTopics() async throws -> [HotTopic] {
        let root: [String: Any]
        if let fixtures {
            root = fixtures.hotTopics
        } else {
            let url = URL(string: "https://tieba.baidu.com/hottopic/browse/topicList")!
            root = try await client.getJSON(url: url, headers: [
                "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)"
            ])
        }
        let data = JSONValue.object(root["data"])
        let list = JSONValue.dictionaries(JSONValue.object(data["bang_topic"])["topic_list"])
        return list.enumerated().compactMap { index, item in
            let id = JSONValue.firstString(item, ["topic_id", "id"])
            let title = JSONValue.firstString(item, ["topic_name", "title"])
            guard !id.isEmpty, !title.isEmpty else { return nil }
            let rank = JSONValue.int(item["idx_num"])
            return HotTopic(
                id: id,
                rank: rank > 0 ? rank : index + 1,
                title: title,
                heat: JSONValue.int(item["discuss_num"]),
                tag: Self.hotTag(JSONValue.int(item["tag"])),
                thumbnail: JSONValue.firstString(item, ["topic_avatar", "topic_pic"]),
                summary: HTMLText.plain(JSONValue.firstString(item, ["topic_desc", "abstract"]))
            )
        }
    }

    func recommendedForums() async throws -> [ExploreForum] {
        if fixtures != nil {
            return [
                ExploreForum(name: "python", avatar: "", memberCount: 120000, threadCount: 800000, summary: "夹具推荐吧", heat: 3200)
            ]
        }
        let url = URL(string: "https://tieba.baidu.com/mg/o/getForumHome?pn=1&rn=20")!
        let root = try await client.getJSON(url: url, headers: [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)"
        ])
        let list = JSONValue.dictionaries(JSONValue.object(root["data"])["recomm_forum"])
        return list.compactMap { item in
            let name = JSONValue.string(item["forum_name"])
            guard !name.isEmpty else { return nil }
            return ExploreForum(
                name: name,
                avatar: JSONValue.string(item["avatar"]),
                memberCount: 0,
                threadCount: 0,
                summary: JSONValue.string(item["info"]),
                heat: JSONValue.int(item["hot_num"])
            )
        }
    }

    func categoryForums(_ category: ForumDirectory.Category) async throws -> [ExploreForum] {
        if fixtures != nil {
            return [
                ExploreForum(name: "python", avatar: "", memberCount: 120000, threadCount: 800000, summary: category.title)
            ]
        }
        var components = URLComponents(string: "https://tieba.baidu.com/f/index/forumpark")!
        components.queryItems = [
            URLQueryItem(name: "pcn", value: category.name),
            URLQueryItem(name: "pci", value: category.pci),
            URLQueryItem(name: "ct", value: category.ct),
            URLQueryItem(name: "rn", value: "20"),
            URLQueryItem(name: "pn", value: "1")
        ]
        guard let url = components.url else { throw TiebaError.network("吧分类地址无效") }
        let html = try await client.getText(url: url, headers: [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)"
        ])
        return ForumDirectory.forums(fromHTML: html)
    }

    func topicThreads(id: String, name: String, page: Int, cursor: String) async throws -> (threads: [ThreadSummary], cursor: String, hasMore: Bool) {
        if let fixtures {
            return (fixtures.personalized, "", false)
        }
        var components = URLComponents(string: "https://tieba.baidu.com/mo/q/newtopic/topicDetail")!
        components.queryItems = [
            URLQueryItem(name: "topic_id", value: id),
            URLQueryItem(name: "topic_name", value: name),
            URLQueryItem(name: "is_new", value: "1"),
            URLQueryItem(name: "is_share", value: "1"),
            URLQueryItem(name: "pn", value: String(max(page, 1))),
            URLQueryItem(name: "rn", value: "20"),
            URLQueryItem(name: "offset", value: String(max(page - 1, 0) * 20)),
            URLQueryItem(name: "last_id", value: cursor)
        ]
        guard let url = components.url else { throw TiebaError.network("话题地址无效") }
        let root = try await client.getJSON(url: url, headers: [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)"
        ])
        let code = JSONValue.int(root["no"])
        if code != 0 {
            throw TiebaError.server(JSONValue.string(root["error"]))
        }
        let data = JSONValue.object(root["data"])
        let list = JSONValue.dictionaries(JSONValue.object(data["relate_thread"])["thread_list"])
        let threads = list.compactMap { item -> ThreadSummary? in
            let info = JSONValue.object(item["thread_info"]).isEmpty ? item : JSONValue.object(item["thread_info"])
            return TiebaMapper.thread(from: info)
        }
        let next = threads.last?.id ?? cursor
        let hasMore = JSONValue.bool(data["has_more"]) && !threads.isEmpty
        return (threads, next, hasMore)
    }

    func forum(name: String, page: Int, goodOnly: Bool = false, sortType: Int? = nil) async throws -> (forum: ForumInfo, threads: [ThreadSummary], hasMore: Bool, appliedSort: Int) {
        let root: [String: Any]
        if let fixtures {
            root = fixtures.forum
        } else {
            let url = URL(string: "https://c.tieba.baidu.com/c/f/frs/page")!
            var extra = [
                "kw": name,
                "pn": String(max(page, 1)),
                "rn": "20",
                "q_type": "2"
            ]
            if goodOnly { extra["is_good"] = "1" }
            if let sortType { extra["sort_type"] = String(sortType) }
            root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: extra))
        }
        let forumObject = JSONValue.object(root["forum"])
        let forum = ForumInfo(
            id: JSONValue.firstString(forumObject, ["id"]),
            name: JSONValue.firstString(forumObject, ["name"]).isEmpty ? name : JSONValue.firstString(forumObject, ["name"]),
            avatar: JSONValue.string(forumObject["avatar"]),
            memberCount: JSONValue.int(forumObject["member_num"]),
            threadCount: JSONValue.int(forumObject["post_num"]),
            slogan: HTMLText.plain(JSONValue.string(forumObject["slogan"])),
            banner: JSONValue.firstString(forumObject, ["f_share_img", "banner", "banner_url", "slogan_img"])
        )
        let users = TiebaMapper.usersByID(root["user_list"])
        let threads = JSONValue.dictionaries(root["thread_list"]).compactMap { item -> ThreadSummary? in
            var thread = TiebaMapper.thread(from: item, forumName: forum.name)
            if var value = thread, value.author.shownName == "吧友" || value.author.portrait.isEmpty {
                let uid = JSONValue.firstString(item, ["author_id"])
                if let user = users[uid] { value.author = user }
                thread = value
            }
            return thread
        }
        let hasMore = threads.count >= 10
        return (forum, threads, hasMore, JSONValue.int(root["sort_type"]))
    }

    func thread(id: String, page: Int, sort: ThreadFloorSort = .floor) async throws -> ThreadDetail {
        let root: [String: Any]
        if let fixtures {
            root = fixtures.thread
        } else {
            let url = URL(string: "https://c.tieba.baidu.com/c/f/pb/page")!
            root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
                "kz": id,
                "pn": String(max(page, 1)),
                "rn": "20",
                "with_floor": "1",
                "floor_rn": "4",
                "r": sort.apiReverse,
                "lp": sort == .likes ? "1" : "0"
            ]))
        }
        let users = TiebaMapper.usersByID(root["user_list"])
        let threadObject = JSONValue.object(root["thread"])
        let forumObject = JSONValue.object(root["forum"])
        let forumName = JSONValue.firstString(forumObject, ["name", "fname", "forum_name"])
        let forumID = JSONValue.firstString(forumObject, ["id", "fid"])
        var summary = TiebaMapper.thread(from: threadObject, forumName: forumName) ?? ThreadSummary(
            id: id, title: "帖子", abstract: "", forumID: forumID, forumName: forumName,
            author: TiebaUser(id: "", name: "", displayName: "", portrait: ""),
            replyCount: 0, likeCount: 0, createdAt: 0, media: [], isVideo: false
        )
        if summary.forumName.isEmpty { summary.forumName = forumName }
        if summary.forumID.isEmpty { summary.forumID = forumID }
        if summary.postID.isEmpty {
            summary.postID = JSONValue.firstString(threadObject, ["post_id", "first_post_id"])
        }
        if summary.author.portrait.isEmpty {
            let authorID = JSONValue.firstString(threadObject, ["author_id"])
            if let user = users[authorID] { summary.author = user }
        }
        let floors = JSONValue.dictionaries(root["post_list"]).compactMap { item -> FloorPost? in
            floor(from: item, users: users)
        }
        if summary.media.isEmpty, let first = floors.first {
            summary.media = first.blocks.compactMap(\.media)
            if summary.abstract.isEmpty { summary.abstract = first.text }
        }
        let pageObject = JSONValue.object(root["page"])
        let hasMore = JSONValue.bool(pageObject["has_more"]) || floors.count >= 20
        return ThreadDetail(thread: summary, floors: floors, page: page, hasMore: hasMore)
    }

    func nestedReplies(threadID: String, postID: String, page: Int) async throws -> (items: [NestedReply], hasMore: Bool) {
        if fixtures != nil {
            let detail = try await thread(id: threadID, page: 1)
            let items = detail.floors.first(where: { $0.id == postID })?.nested ?? []
            return (items, false)
        }
        let url = URL(string: "https://c.tieba.baidu.com/c/f/pb/floor")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "kz": threadID,
            "pid": postID,
            "pn": String(max(page, 1))
        ]))
        let users = TiebaMapper.usersByID(root["user_list"])
        let post = JSONValue.object(root["post"])
        let items = TiebaMapper.nestedReplies(from: post["sub_post_list"] ?? root["sub_post_list"], users: users)
        let pageObject = JSONValue.object(root["page"])
        let totalPage = JSONValue.int(pageObject["total_page"])
        let current = JSONValue.int(pageObject["current_page"] ?? pageObject["page_no"])
        let hasMore = JSONValue.bool(pageObject["has_more"])
            || (totalPage > 0 && max(current, page) < totalPage)
            || items.count >= 10
        return (items, hasMore && !items.isEmpty)
    }

    func searchThreads(keyword: String, page: Int) async throws -> (items: [ThreadSummary], hasMore: Bool) {
        let root: [String: Any]
        if let fixtures {
            root = fixtures.searchThreads
        } else {
            root = try await searchJSON(path: "/mo/q/search/thread", query: [
                "word": keyword,
                "pn": String(max(page, 1)),
                "st": "5",
                "tt": "1",
                "rn": "20",
                "ct": "1",
                "cv": "99.9.101"
            ], keyword: keyword)
        }
        let data = JSONValue.object(root["data"])
        let items = JSONValue.dictionaries(data["post_list"]).compactMap { TiebaMapper.thread(from: $0) }
        let hasMore = JSONValue.int(data["has_more"]) == 1 || items.count >= 20
        return (items, hasMore)
    }

    func searchForums(keyword: String) async throws -> [ForumHit] {
        let root: [String: Any]
        if let fixtures {
            root = fixtures.searchForums
        } else {
            root = try await searchJSON(path: "/mo/q/search/forum", query: ["word": keyword], keyword: keyword)
        }
        let data = JSONValue.object(root["data"])
        var items: [[String: Any]] = []
        let exact = data["exactMatch"] ?? data["exact_match"]
        if let dict = exact as? [String: Any], !JSONValue.firstString(dict, ["forum_name", "forum_name_show"]).isEmpty {
            items.append(dict)
        }
        items.append(contentsOf: JSONValue.dictionaries(data["fuzzyMatch"] ?? data["fuzzy_match"]))
        var seen = Set<String>()
        return items.compactMap { item in
            let name = JSONValue.firstString(item, ["forum_name", "forum_name_show", "name"])
            guard !name.isEmpty, seen.insert(name).inserted else { return nil }
            return ForumHit(
                name: name,
                avatar: JSONValue.string(item["avatar"]),
                memberCount: JSONValue.int(item["concern_num_ori"] ?? item["concern_num"]),
                threadCount: JSONValue.int(item["post_num_ori"] ?? item["post_num"]),
                intro: HTMLText.plain(JSONValue.firstString(item, ["intro", "slogan"]))
            )
        }
    }

    func profile(uid: String, page: Int = 1) async throws -> UserProfile {
        if fixtures != nil {
            let sample = fixtures?.personalized.first
            let user = sample?.author ?? TiebaUser(id: uid, name: "吧友", displayName: "吧友", portrait: "")
            return UserProfile(
                user: user,
                threads: page <= 1 ? (fixtures?.personalized ?? []) : [],
                sex: 1,
                tiebaUID: "fixture",
                ipAddress: "北京",
                followingCount: 12,
                fansCount: 3400,
                agreeCount: 5700,
                hasMorePosts: false
            )
        }
        let url = URL(string: "https://c.tieba.baidu.com/c/u/user/profile")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "uid": uid,
            "need_post_count": "1",
            "pn": String(max(page, 1))
        ]))
        let rawUser = JSONValue.object(root["user"])
        var user = TiebaMapper.user(from: rawUser)
        if user.id.isEmpty { user.id = uid }
        let threads = JSONValue.dictionaries(root["post_list"]).compactMap { item -> ThreadSummary? in
            profileThread(from: item, author: user)
        }
        let postCount = JSONValue.int(rawUser["post_num"] ?? rawUser["thread_num"])
        let postsHidden = threads.isEmpty && page <= 1 && (postCount > 0 || JSONValue.int(rawUser["is_mask"]) == 1)
        return UserProfile(
            user: user,
            threads: threads,
            sex: JSONValue.int(rawUser["sex"]),
            tiebaUID: JSONValue.firstString(rawUser, ["tieba_uid", "id"]),
            ipAddress: JSONValue.string(rawUser["ip_address"]),
            followingCount: JSONValue.int(rawUser["concern_num"]),
            fansCount: JSONValue.int(rawUser["fans_num"]),
            agreeCount: JSONValue.int(rawUser["total_agree_num"]),
            postsHidden: postsHidden,
            forumsHidden: false,
            hasMorePosts: !threads.isEmpty
        )
    }

    func followedForums(uid: String, page: Int = 1) async throws -> (items: [FollowedForumRow], hasMore: Bool) {
        if fixtures != nil {
            return ([FollowedForumRow(id: "1", name: "python", avatar: "", level: 8)], false)
        }
        let url = URL(string: "https://c.tieba.baidu.com/c/f/forum/like")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "friend_uid": uid,
            "page_no": String(max(page, 1)),
            "page_size": "50"
        ]))
        let list = JSONValue.object(root["forum_list"])
        let raw = JSONValue.dictionaries(list["non-gconforum"]) + JSONValue.dictionaries(list["gconforum"])
        let items = raw.compactMap { item -> FollowedForumRow? in
            let name = JSONValue.firstString(item, ["name", "forum_name"])
            guard !name.isEmpty else { return nil }
            return FollowedForumRow(
                id: JSONValue.firstString(item, ["id", "forum_id"]).ifEmpty(name),
                name: name,
                avatar: JSONValue.firstString(item, ["avatar", "forum_avatar"]),
                level: JSONValue.int(item["level_id"] ?? item["level"])
            )
        }
        return (items, JSONValue.bool(root["has_more"]) && !items.isEmpty)
    }

    private func profileThread(from item: [String: Any], author: TiebaUser) -> ThreadSummary? {
        var mapped = TiebaMapper.thread(from: item)
        let content = item["first_post_content"] ?? item["content"] ?? item["rich_abstract"]
        let parsed = TiebaMapper.blocks(from: content)
        if mapped == nil {
            let tid = JSONValue.firstString(item, ["thread_id", "tid"])
            guard !tid.isEmpty else { return nil }
            mapped = ThreadSummary(
                id: tid,
                title: HTMLText.plain(JSONValue.firstString(item, ["title"])).ifEmpty("无标题"),
                abstract: parsed.text.isEmpty ? TiebaMapper.abstractText(item["abstract"] ?? content) : parsed.text,
                forumID: JSONValue.string(item["forum_id"]),
                forumName: JSONValue.string(item["forum_name"]),
                author: author,
                replyCount: JSONValue.int(item["reply_num"]),
                likeCount: TiebaMapper.likeCount(from: item),
                createdAt: JSONValue.double(item["create_time"] ?? item["time"]),
                media: parsed.media,
                isVideo: parsed.media.contains { $0.kind == .video }
            )
        }
        guard var thread = mapped else { return nil }
        if thread.author.id.isEmpty { thread.author = author }
        if thread.author.portrait.isEmpty { thread.author.portrait = author.portrait }
        if thread.author.name.isEmpty { thread.author.name = author.name }
        if thread.author.displayName.isEmpty { thread.author.displayName = author.displayName }
        if thread.media.isEmpty { thread.media = parsed.media }
        if thread.abstract.isEmpty { thread.abstract = parsed.text }
        if thread.likeCount == 0 { thread.likeCount = TiebaMapper.likeCount(from: item) }
        return thread
    }

    func loginProfile() async throws -> (name: String, portrait: String, uid: String, tbs: String) {
        if fixtures != nil {
            return ("夹具用户", "", "1", "fixture-tbs")
        }
        let url = URL(string: "https://tieba.baidu.com/dc/common/tbs")!
        let root = try await client.getJSON(url: url, headers: [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)"
        ])
        let tbs = JSONValue.string(root["tbs"])
        let loginURL = URL(string: "https://c.tieba.baidu.com/c/s/login")!
        let login = try await client.postForm(url: loginURL, fields: TiebaClient.clientFields(extra: [
            "bdusstoken": SessionCookie.header.isEmpty ? "" : (TiebaClient.cookieValue(SessionCookie.header, name: "BDUSS") ?? "")
        ]))
        let user = JSONValue.object(login["user"])
        let anti = JSONValue.object(login["anti"])
        return (
            JSONValue.firstString(user, ["name_show", "name"]),
            JSONValue.string(user["portrait"]),
            JSONValue.firstString(user, ["id", "uid"]),
            tbs.isEmpty ? JSONValue.string(anti["tbs"]) : tbs
        )
    }

    func likedForums() async throws -> [FollowedForum] {
        if fixtures != nil { return [] }
        let url = URL(string: "https://c.tieba.baidu.com/c/f/forum/like")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields())
        let list = JSONValue.object(root["forum_list"])
        let groups = ["non-gconforum", "gconforum", "forum_list"]
        var items: [[String: Any]] = []
        for key in groups {
            items.append(contentsOf: JSONValue.dictionaries(list[key]))
        }
        if items.isEmpty {
            items = JSONValue.dictionaries(root["forum_list"])
        }
        return items.compactMap { item in
            let name = JSONValue.firstString(item, ["name", "forum_name"])
            guard !name.isEmpty else { return nil }
            return FollowedForum(
                id: JSONValue.firstString(item, ["id", "forum_id"]),
                name: name,
                avatar: JSONValue.firstString(item, ["avatar", "forum_avatar"]),
                synced: true
            )
        }
    }

    func addThread(forumName: String, forumID: String, title: String, content: String, tbs: String) async throws -> String {
        if fixtures != nil { return "fixture-new-thread" }
        let url = URL(string: "https://c.tieba.baidu.com/c/c/thread/add")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "kw": forumName,
            "fid": forumID,
            "title": title,
            "content": content,
            "tbs": tbs,
            "anonymous": "0",
            "is_feedback": "0",
            "takephoto_num": "0",
            "entrance_type": "1"
        ]))
        let tid = JSONValue.firstString(root, ["tid", "thread_id"])
        return tid
    }

    func addReply(
        forumName: String,
        forumID: String,
        threadID: String,
        content: String,
        tbs: String,
        floorNumber: Int? = nil,
        quoteID: String? = nil
    ) async throws -> String {
        if fixtures != nil { return "fixture-reply" }
        let url = URL(string: "https://c.tieba.baidu.com/c/c/post/add")!
        var extra = [
            "kw": forumName,
            "fid": forumID,
            "tid": threadID,
            "content": content,
            "tbs": tbs,
            "anonymous": "0",
            "title": ""
        ]
        if let floorNumber { extra["floor_num"] = String(floorNumber) }
        if let quoteID, !quoteID.isEmpty {
            extra["quote_id"] = quoteID
            extra["repostid"] = quoteID
        }
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: extra))
        return JSONValue.firstString(root, ["pid", "post_id"])
    }

    func agreeThread(threadID: String, postID: String, agree: Bool, tbs: String) async throws {
        if fixtures != nil { return }
        let url = URL(string: "https://c.tieba.baidu.com/c/c/agree/opAgree")!
        var extra = [
            "thread_id": threadID,
            "obj_type": "3",
            "agree_type": "2",
            "op_type": agree ? "0" : "1",
            "tbs": tbs
        ]
        if !postID.isEmpty { extra["post_id"] = postID }
        _ = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: extra))
    }

    func setForumFollowed(name: String, forumID: String, follow: Bool, tbs: String) async throws {
        if fixtures != nil { return }
        let path = follow ? "https://c.tieba.baidu.com/c/c/forum/like" : "https://c.tieba.baidu.com/c/c/forum/unfavolike"
        let url = URL(string: path)!
        _ = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "kw": name,
            "fid": forumID,
            "tbs": tbs
        ]))
    }

    func signForum(name: String, tbs: String) async throws -> String {
        if fixtures != nil { return "夹具模式不签到" }
        let url = URL(string: "https://c.tieba.baidu.com/c/c/forum/sign")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "kw": name,
            "tbs": tbs
        ]))
        let info = JSONValue.object(root["user_info"])
        let rank = JSONValue.string(info["user_sign_rank"])
        return rank.isEmpty ? "签到成功" : "签到成功，第 \(rank) 个"
    }

    func replyNotifications(page: Int = 1) async throws -> [TiebaNotification] {
        if fixtures != nil { return NotificationFixtures.replies }
        let url = URL(string: "https://c.tieba.baidu.com/c/u/feed/replyme")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: ["pn": String(max(page, 1))]))
        return JSONValue.dictionaries(root["reply_list"] ?? root["post_list"]).compactMap { item in
            notification(from: item, kind: .reply, actorKeys: ["replyer", "author"])
        }
    }

    func mentionNotifications(page: Int = 1) async throws -> [TiebaNotification] {
        if fixtures != nil { return NotificationFixtures.mentions }
        let url = URL(string: "https://c.tieba.baidu.com/c/u/feed/atme")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: ["pn": String(max(page, 1))]))
        return JSONValue.dictionaries(root["at_list"] ?? root["reply_list"]).compactMap { item in
            notification(from: item, kind: .mention, actorKeys: ["replyer", "author"])
        }
    }

    func agreeNotifications(lastAgreeID: String = "0") async throws -> (items: [TiebaNotification], hasMore: Bool) {
        if fixtures != nil { return (NotificationFixtures.agrees, false) }
        let url = URL(string: "https://c.tieba.baidu.com/c/u/feed/agreeme")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "id": lastAgreeID.isEmpty ? "0" : lastAgreeID,
            "rn": "20"
        ]))
        let items = JSONValue.dictionaries(root["agree_list"]).compactMap { item -> TiebaNotification? in
            let thread = JSONValue.object(item["thread_info"])
            let post = JSONValue.object(item["post_info"])
            let actor = TiebaMapper.user(from: item["agreeer"] ?? item["user"])
            let tid = JSONValue.firstString(thread, ["id", "thread_id"])
            let agreeID = JSONValue.firstString(item, ["id", "agree_id"])
            guard !tid.isEmpty || !agreeID.isEmpty else { return nil }
            let postText = agreePostText(post["content"])
            let title = HTMLText.plain(JSONValue.string(thread["title"]))
            let snippet = postText.isEmpty ? title : postText
            let name = actor.shownName
            return TiebaNotification(
                id: "agree-\(agreeID.isEmpty ? tid : agreeID)",
                kind: .agree,
                actor: actor,
                text: "\(name) 赞了你的\(post.isEmpty ? "帖子" : "回复")",
                snippet: snippet,
                forumName: JSONValue.string(thread["fname"]),
                threadID: tid,
                postID: JSONValue.firstString(post, ["id", "post_id"]),
                createdAt: JSONValue.double(item["time"]),
                agreeID: agreeID
            )
        }
        return (items, JSONValue.bool(root["has_more"]) && !items.isEmpty)
    }

    func fanNotifications(uid: String, page: Int = 1) async throws -> [TiebaNotification] {
        if fixtures != nil { return NotificationFixtures.fans }
        let url = URL(string: "https://c.tieba.baidu.com/c/u/fans/page")!
        let root = try await client.postForm(url: url, fields: TiebaClient.clientFields(extra: [
            "pn": String(max(page, 1)),
            "uid": uid
        ]))
        return JSONValue.dictionaries(root["user_list"]).compactMap { item in
            let actor = TiebaMapper.user(from: item)
            guard !actor.id.isEmpty || !actor.shownName.isEmpty else { return nil }
            return TiebaNotification(
                id: "fan-\(actor.id.isEmpty ? actor.shownName : actor.id)",
                kind: .fan,
                actor: actor,
                text: "\(actor.shownName) 关注了你",
                snippet: "",
                forumName: "",
                threadID: "",
                postID: "",
                createdAt: JSONValue.double(item["time"] ?? item["follow_time"])
            )
        }
    }

    private func notification(from item: [String: Any], kind: NotificationKind, actorKeys: [String]) -> TiebaNotification? {
        let actorRaw = actorKeys.compactMap { item[$0] }.first
        let actor = TiebaMapper.user(from: actorRaw)
        let tid = JSONValue.firstString(item, ["thread_id", "tid"])
        let pid = JSONValue.firstString(item, ["post_id", "pid"])
        guard !tid.isEmpty || !pid.isEmpty else { return nil }
        let content = HTMLText.plain(JSONValue.firstString(item, ["content", "quote_content"]))
        let title = HTMLText.plain(JSONValue.firstString(item, ["title", "thread_title"]))
        let verb = kind == .mention ? "提到了你" : "回复了你"
        return TiebaNotification(
            id: "\(kind.rawValue)-\(pid.isEmpty ? tid : pid)",
            kind: kind,
            actor: actor,
            text: "\(actor.shownName) \(verb)",
            snippet: content.isEmpty ? title : content,
            forumName: JSONValue.firstString(item, ["fname", "forum_name"]),
            threadID: tid,
            postID: pid,
            createdAt: JSONValue.double(item["time"])
        )
    }

    private func agreePostText(_ raw: Any?) -> String {
        if let text = raw as? String { return HTMLText.plain(text) }
        let parts = JSONValue.dictionaries(raw).map { JSONValue.string($0["text"]) }.filter { !$0.isEmpty }
        return HTMLText.plain(parts.joined())
    }

    private func searchJSON(path: String, query: [String: String], keyword: String) async throws -> [String: Any] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "tieba.baidu.com"
        components.path = path
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw TiebaError.network("搜索地址无效") }
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let root = try await client.getJSON(url: url, headers: [
            "User-Agent": "tieba/12.52.1.0 skin/default",
            "Referer": "https://tieba.baidu.com/mo/q/hybrid/search?keyword=\(encoded)",
            "X-Requested-With": "com.baidu.tieba"
        ])
        let code = JSONValue.int(root["no"] ?? root["error_code"])
        if code != 0 {
            throw TiebaError.server(JSONValue.firstString(root, ["error", "error_msg"]))
        }
        return root
    }

    private func floor(from item: [String: Any], users: [String: TiebaUser]) -> FloorPost? {
        let id = JSONValue.firstString(item, ["id", "pid"])
        guard !id.isEmpty else { return nil }
        let parsed = TiebaMapper.blocks(from: item["content"])
        var author = TiebaMapper.user(from: item["author"])
        let authorID = JSONValue.firstString(item, ["author_id"])
        if author.id.isEmpty { author.id = authorID }
        if let known = users[author.id.isEmpty ? authorID : author.id] {
            if author.name.isEmpty { author.name = known.name }
            if author.displayName.isEmpty { author.displayName = known.displayName }
            if author.portrait.isEmpty { author.portrait = known.portrait }
            if author.id.isEmpty { author.id = known.id }
        }
        return FloorPost(
            id: id,
            floor: JSONValue.int(item["floor"]),
            author: author,
            createdAt: JSONValue.double(item["time"]),
            text: parsed.text,
            blocks: parsed.blocks,
            nestedCount: JSONValue.int(item["sub_post_number"]),
            nested: TiebaMapper.nestedReplies(from: item["sub_post_list"], users: users),
            likeCount: TiebaMapper.likeCount(from: item)
        )
    }

    static func hotTag(_ tag: Int) -> String {
        switch tag {
        case 1: return "新"
        case 2: return "热"
        case 3: return "爆"
        default: return ""
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : self
    }
}

struct FixtureStore {
    var hotTopics: [String: Any]
    var searchThreads: [String: Any]
    var searchForums: [String: Any]
    var forum: [String: Any]
    var thread: [String: Any]
    var personalized: [ThreadSummary]

    static func load() -> FixtureStore? {
        func object(_ name: String) -> [String: Any]? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
                    ?? Bundle.main.url(forResource: name, withExtension: "json") else { return nil }
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? TiebaClient.decodeObject(data)
        }
        guard
            let hot = object("hot_topics"),
            let searchThreads = object("search_threads"),
            let searchForums = object("search_forums"),
            let forum = object("forum_python"),
            let thread = object("thread_sample")
        else { return nil }
        let forumThreads = JSONValue.dictionaries(forum["thread_list"]).compactMap { TiebaMapper.thread(from: $0, forumName: "python") }
        return FixtureStore(
            hotTopics: hot,
            searchThreads: searchThreads,
            searchForums: searchForums,
            forum: forum,
            thread: thread,
            personalized: forumThreads
        )
    }
}

enum NotificationFixtures {
    private static let actor = TiebaUser(id: "42", name: "林间", displayName: "林间", portrait: "")

    static let replies = [
        TiebaNotification(
            id: "reply-fixture",
            kind: .reply,
            actor: actor,
            text: "林间 回复了你",
            snippet: "这层说得很清楚",
            forumName: "python",
            threadID: "1",
            postID: "2",
            createdAt: Date().timeIntervalSince1970 - 3600
        )
    ]

    static let mentions = [
        TiebaNotification(
            id: "mention-fixture",
            kind: .mention,
            actor: actor,
            text: "林间 提到了你",
            snippet: "来看这帖",
            forumName: "python",
            threadID: "1",
            postID: "3",
            createdAt: Date().timeIntervalSince1970 - 7200
        )
    ]

    static let agrees = [
        TiebaNotification(
            id: "agree-fixture",
            kind: .agree,
            actor: actor,
            text: "林间 赞了你的回复",
            snippet: "夹具帖子",
            forumName: "python",
            threadID: "1",
            postID: "2",
            createdAt: Date().timeIntervalSince1970 - 1800,
            agreeID: "9"
        )
    ]

    static let fans = [
        TiebaNotification(
            id: "fan-fixture",
            kind: .fan,
            actor: actor,
            text: "林间 关注了你",
            snippet: "",
            forumName: "",
            threadID: "",
            postID: "",
            createdAt: Date().timeIntervalSince1970 - 900
        )
    ]
}
