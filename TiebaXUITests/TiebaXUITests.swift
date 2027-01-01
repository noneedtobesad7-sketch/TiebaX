import XCTest

final class TiebaXUITests: XCTestCase {
    private let screenTimeout: TimeInterval = 20

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 240
    }

    func testFixtureScreensRenderInOneLaunch() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-fixtureMode",
            "-disableAnimations",
            "-seedSearchHistory",
            "-seedBlocks"
        ]
        app.launch()

        require(app.buttons["推荐"], "首页推荐没有出现")
        require(app.buttons["composeFAB"], "首页没有发帖按钮")
        XCTAssertFalse(app.buttons["forumRefresh"].exists, "首页不应显示吧页刷新按钮")
        let homeThread = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'homeThread-'")).firstMatch
        require(homeThread, "首页没有帖子")
        attach(app, name: "home-timeline")

        let replyAction = app.buttons["replyAction"].firstMatch
        require(replyAction, "首页没有评论按钮")
        replyAction.tap()
        require(app.descendants(matching: .any)["replyComposer"], "评论没有打开回复页")
        XCTAssertFalse(app.descendants(matching: .any)["threadScreen"].exists, "点评论不应进入帖子")
        require(app.buttons["replyComposerClose"], "回复页没有关闭按钮")
        app.buttons["replyComposerClose"].tap()
        require(app.buttons["推荐"], "关闭回复页后没有回到首页")

        let titleLink = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'threadLink-'")).firstMatch
        if titleLink.waitForExistence(timeout: 4) {
            titleLink.tap()
        } else {
            homeThread.tap()
        }
        require(app.descendants(matching: .any)["threadScreen"], "帖子页没有出现")
        require(app.descendants(matching: .any)["replyBar"], "帖子页没有回复栏")
        XCTAssertFalse(app.buttons["composeFAB"].exists, "帖子页不应显示发帖按钮")
        XCTAssertFalse(app.buttons["forumRefresh"].exists, "帖子页不应显示刷新按钮")
        require(app.staticTexts["楼主"], "帖子页没有楼主标记")
        require(app.descendants(matching: .any)["quoteCard"], "帖子页没有引用卡片")
        attach(app, name: "thread-op")
        app.swipeUp()
        require(app.descendants(matching: .any)["floorLike"], "楼层没有点赞数")
        attach(app, name: "thread-floors")
        let replyCount = app.buttons["floorReplyCount"].firstMatch
        require(replyCount, "楼层没有回复数")
        replyCount.tap()
        require(app.descendants(matching: .any)["floorDetailScreen"], "楼层详情没有出现")
        require(app.descendants(matching: .any)["floorReplyBar"], "楼层详情没有回复栏")
        XCTAssertFalse(app.buttons["composeFAB"].exists, "楼层详情不应显示发帖按钮")
        attach(app, name: "floor-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        require(app.descendants(matching: .any)["threadScreen"], "返回后帖子页没有出现")

        let media = app.buttons["floorMedia"].firstMatch
        let thumb = app.buttons["mediaThumb"].firstMatch
        if media.waitForExistence(timeout: 4) {
            media.tap()
        } else if thumb.waitForExistence(timeout: 2) {
            thumb.tap()
        } else {
            XCTFail("帖子页没有可打开的图片")
        }
        require(app.buttons["关闭"], "媒体查看器没有出现")
        attach(app, name: "media-viewer")
        app.buttons["关闭"].tap()

        let forumLink = app.buttons.matching(NSPredicate(format: "label ENDSWITH '吧'")).firstMatch
        if forumLink.waitForExistence(timeout: 4) {
            forumLink.tap()
            require(app.buttons["followForum"], "吧页没有关注按钮")
            require(app.buttons["forumRefresh"], "吧页没有刷新按钮")
            XCTAssertFalse(app.buttons["composeFAB"].exists, "吧页不应显示发帖按钮")
            attach(app, name: "forum-profile")
            tapLabeled(app, "我的")
            XCTAssertFalse(app.buttons["forumRefresh"].exists, "我的页不应显示吧页刷新按钮")
            attach(app, name: "forum-refresh-hidden")
            tapLabeled(app, "首页")
            require(app.buttons["forumBack"], "吧页没有返回按钮")
            app.buttons["forumBack"].tap()
        } else {
            XCTFail("帖子页没有进入吧页的入口")
        }

        app.navigationBars.buttons.element(boundBy: 0).tap()
        tapLabeled(app, "搜索")
        require(app.descendants(matching: .any)["exploreScreen"], "搜索页没有出现")
        require(app.buttons["openDrawer"], "搜索左上角没有头像")
        require(app.buttons["searchField"], "搜索框没有出现")
        require(app.buttons["热议"], "搜索页没有热议标签")
        XCTAssertFalse(app.buttons["composeFAB"].exists, "搜索页不应显示发帖按钮")
        XCTAssertFalse(app.buttons["forumRefresh"].exists, "搜索页不应显示刷新按钮")
        attach(app, name: "explore")
        app.buttons["searchField"].tap()
        require(app.textFields["searchField"], "搜索页没有输入框")
        require(app.buttons["searchBack"], "搜索页没有返回按钮")
        XCTAssertTrue(
            app.staticTexts["最近搜索"].waitForExistence(timeout: screenTimeout)
                || app.staticTexts["python"].waitForExistence(timeout: 2),
            "最近搜索没有显示"
        )
        attach(app, name: "search-history")
        app.textFields["searchField"].typeText("python")
        if app.keyboards.buttons["Search"].waitForExistence(timeout: 2) {
            app.keyboards.buttons["Search"].tap()
        } else if app.keyboards.buttons["搜索"].waitForExistence(timeout: 2) {
            app.keyboards.buttons["搜索"].tap()
        } else {
            app.textFields["searchField"].typeText("\n")
        }
        let searchThread = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'searchThread-'")).firstMatch
        require(searchThread, "搜索帖子结果没有出现")
        attach(app, name: "search-posts")
        app.buttons["searchBack"].tap()

        tapLabeled(app, "通知")
        require(app.descendants(matching: .any)["notificationsScreen"], "通知页没有出现")
        require(app.buttons["openDrawer"], "通知左上角没有头像")
        require(app.staticTexts["通知"], "通知标题没有出现")
        XCTAssertFalse(app.buttons["composeFAB"].exists, "通知页不应显示发帖按钮")
        attach(app, name: "notifications")

        tapLabeled(app, "私信")
        require(app.descendants(matching: .any)["messagesScreen"], "私信页没有出现")
        require(app.buttons["openDrawer"], "私信左上角没有头像")
        require(app.staticTexts["林间"], "私信列表没有会话")
        XCTAssertFalse(app.buttons["composeFAB"].exists, "私信页不应显示发帖按钮")
        XCTAssertFalse(app.buttons["forumRefresh"].exists, "私信页不应显示刷新按钮")
        attach(app, name: "messages-list")
        app.staticTexts["林间"].tap()
        require(app.descendants(matching: .any)["chatScreen"], "私信对话没有出现")
        require(app.textFields["chatInput"], "私信输入栏没有出现")
        attach(app, name: "messages-chat")
        require(app.buttons["chatBack"], "私信对话没有返回按钮")
        app.buttons["chatBack"].tap()
        require(app.descendants(matching: .any)["messagesScreen"], "返回后私信列表没有出现")

        tapLabeled(app, "我的")
        require(app.descendants(matching: .any)["accountScreen"], "我的页没有出现")
        XCTAssertFalse(app.buttons["composeFAB"].exists, "我的页不应显示发帖按钮")
        XCTAssertFalse(app.buttons["forumRefresh"].exists, "我的页不应显示刷新按钮")
        require(app.staticTexts["跟随系统"], "我的页没有外观设置")
        require(app.switches["不看视频帖"], "我的页没有不看视频帖开关")
        require(app.buttons["clearCache"], "我的页没有清理缓存")
        attach(app, name: "account-settings")
        require(app.staticTexts["我的收藏"], "我的页没有我的收藏")
        require(app.staticTexts["我的时间线"], "我的页没有我的时间线")
        XCTAssertFalse(app.staticTexts["浏览历史"].exists, "我的页不应再把收藏和历史合成一项")
        app.staticTexts["我的收藏"].tap()
        require(app.navigationBars["我的收藏"], "我的收藏页没有出现")
        require(app.buttons["clearFavorites"], "我的收藏页顶部没有清空按钮")
        attach(app, name: "my-favorites")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.staticTexts["我的时间线"].tap()
        require(app.navigationBars["我的时间线"], "我的时间线页没有出现")
        require(app.buttons["clearHistory"], "我的时间线页顶部没有清空按钮")
        XCTAssertFalse(app.buttons["清空阅读历史"].exists, "阅读历史底部不应再放清空按钮")
        attach(app, name: "my-timeline")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        require(app.staticTexts["屏蔽管理"], "我的页没有屏蔽管理")
        app.staticTexts["屏蔽管理"].tap()
        require(app.navigationBars["屏蔽"], "屏蔽页标题不是屏蔽")
        require(app.staticTexts["示例吧"], "屏蔽页没有已保存的贴吧规则")
        require(app.staticTexts["广告"], "屏蔽页没有已保存的关键词规则")
        attach(app, name: "blocking-settings")
    }

    func testMessagesLoggedOutState() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureMode", "-disableAnimations", "-snapshotMessagesLoggedOut"]
        app.launch()
        require(app.descendants(matching: .any)["messagesScreen"], "未登录私信页没有出现")
        require(app.buttons["openDrawer"], "未登录私信页左上角没有头像")
        require(app.buttons["messageFilter"], "未登录私信页没有筛选")
        require(app.textFields["messageSearch"], "未登录私信页没有搜索框")
        require(app.buttons["messageLogin"], "未登录私信页没有登录按钮")
        require(app.staticTexts["你的收件箱为空"], "未登录私信页没有空收件箱")
        require(app.staticTexts["示例对话"], "未登录私信页没有示例对话")
        attach(app, name: "messages-logged-out")
        app.staticTexts["示例对话"].firstMatch.tap()
        require(app.descendants(matching: .any)["chatScreen"], "示例对话没有打开聊天页")
        require(app.textFields["chatInput"], "示例对话没有输入栏")
        attach(app, name: "messages-example-chat")
    }

    func testHomeNewPostsPill() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureMode", "-disableAnimations", "-seedNewPosts"]
        app.launch()
        require(app.buttons["composeFAB"], "首页没有发帖按钮")
        require(app.buttons["newPostsPill"], "首页没有新帖胶囊")
        attach(app, name: "home-new-posts")
    }

    func testDarkThreadAndForumChrome() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureMode", "-disableAnimations", "-snapshotDark"]
        app.launch()
        require(app.buttons["推荐"], "深色首页没有出现")
        let titleLink = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'threadLink-'")).firstMatch
        require(titleLink, "深色首页没有帖子")
        titleLink.tap()
        require(app.descendants(matching: .any)["threadScreen"], "深色帖子页没有出现")
        attach(app, name: "thread-dark")
        app.swipeUp()
        require(app.descendants(matching: .any)["floorLike"], "深色楼层没有点赞数")
        attach(app, name: "thread-floors-dark")
    }

    private func tapLabeled(_ app: XCUIApplication, _ name: String) {
        let button = app.buttons[name]
        require(button, "没有找到 \(name)")
        button.tap()
    }

    private func require(_ element: XCUIElement, _ message: String) {
        XCTAssertTrue(element.waitForExistence(timeout: screenTimeout), message)
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertGreaterThan(shot.pngRepresentation.count, 8_000, "\(name) 截图像是空白页")
    }
}
