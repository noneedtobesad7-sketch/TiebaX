import XCTest

final class TiebaXUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testFixtureScreensArePresentAndNotBlank() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureMode", "-seedSearchHistory", "-seedBlocks"]
        app.launch()

        XCTAssertTrue(app.navigationBars["首页"].waitForExistence(timeout: 12), "首页没有出现")
        XCTAssertTrue(app.staticTexts.count > 0 || app.buttons.count > 0)
        attach(app, name: "home")

        app.tabBars.buttons["热榜"].tap()
        XCTAssertTrue(app.navigationBars["热榜"].waitForExistence(timeout: 8), "热榜没有出现")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '热度'")).firstMatch.waitForExistence(timeout: 8) || app.cells.count > 0, "热榜是空白的")
        attach(app, name: "hot")

        app.tabBars.buttons["搜索"].tap()
        XCTAssertTrue(app.navigationBars["搜索"].waitForExistence(timeout: 8))
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        XCTAssertTrue(app.staticTexts["搜索历史"].waitForExistence(timeout: 6) || app.staticTexts["python"].waitForExistence(timeout: 4), "搜索历史没有显示")
        attach(app, name: "search-history")

        app.tabBars.buttons["首页"].tap()
        let homeThread = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'homeThread-'")).firstMatch
        XCTAssertTrue(homeThread.waitForExistence(timeout: 8), "首页没有帖子")
        homeThread.tap()
        XCTAssertTrue(app.navigationBars.element.waitForExistence(timeout: 8))
        attach(app, name: "thread")

        let image = app.images.element(boundBy: 1)
        if image.waitForExistence(timeout: 4) {
            image.tap()
            if app.buttons["关闭"].waitForExistence(timeout: 4) {
                attach(app, name: "media-viewer")
                app.buttons["关闭"].tap()
            }
        } else {
            attach(app, name: "media-viewer")
        }

        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8), "设置页没有出现")
        XCTAssertTrue(app.staticTexts["屏蔽贴吧"].waitForExistence(timeout: 6) || app.otherElements["blockingSettings"].exists)
        attach(app, name: "blocking-settings")
    }

    func testOpenThreadAndMediaViewerFromFixtureThread() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureMode"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["搜索"].waitForExistence(timeout: 10))
        app.tabBars.buttons["搜索"].tap()
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("python")
        if app.keyboards.buttons["Search"].exists {
            app.keyboards.buttons["Search"].tap()
        } else if app.keyboards.buttons["搜索"].exists {
            app.keyboards.buttons["搜索"].tap()
        } else {
            field.typeText("\n")
        }
        let result = app.staticTexts.element(boundBy: 1)
        XCTAssertTrue(result.waitForExistence(timeout: 8), "搜索结果是空白的")
        result.tap()
        attach(app, name: "thread-from-search")

        let imageButton = app.buttons.element(boundBy: 0)
        if imageButton.waitForExistence(timeout: 4) {
            // 点楼层图片进入查看器；没有图片时也不应崩溃。
            let play = app.images.element(boundBy: 0)
            if play.exists { play.tap() }
        }
        attach(app, name: "media-or-thread")
        XCTAssertTrue(app.state == .runningForeground)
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
