import XCTest

final class TiebaXUITests: XCTestCase {
    private let screenTimeout: TimeInterval = 20

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 180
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

        require(app.navigationBars["首页"], "首页没有出现")
        let homeThread = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'homeThread-'")).firstMatch
        require(homeThread, "首页没有帖子")
        attach(app, name: "home")

        tapTab(app, "热榜")
        require(app.navigationBars["热榜"], "热榜没有出现")
        require(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '热度'")).firstMatch, "热榜没有热度")
        attach(app, name: "hot")

        tapTab(app, "搜索")
        require(app.navigationBars["搜索"], "搜索页没有出现")
        require(app.textFields["searchField"], "搜索框没有出现")
        app.textFields["searchField"].tap()
        XCTAssertTrue(
            app.staticTexts["搜索历史"].waitForExistence(timeout: screenTimeout)
                || app.staticTexts["python"].waitForExistence(timeout: 2),
            "搜索历史没有显示"
        )
        attach(app, name: "search-history")

        tapTab(app, "首页")
        let thread = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'homeThread-'")).firstMatch
        require(thread, "首页帖子入口消失")
        thread.tap()
        require(app.descendants(matching: .any)["threadScreen"], "帖子页没有出现")
        attach(app, name: "thread")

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

        tapTab(app, "设置")
        require(app.navigationBars["设置"], "设置页没有出现")
        require(app.staticTexts["屏蔽贴吧"], "屏蔽设置没有出现")
        attach(app, name: "blocking-settings")
    }

    private func tapTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.tabBars.buttons[name]
        require(tab, "没有底栏 \(name)")
        tab.tap()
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
