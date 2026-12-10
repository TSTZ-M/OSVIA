// 云端实测：外接键盘快捷键（菜单栏命令）真的能打开对应页面
// 第一版发现：每个测试里重新启动后，只有第一次启动按得动。所以分三种情形各测一次：
// A 一次启动里连按各键；B 彻底关闭后重新启动，直接按；C 重新启动后先点一下界面再按。
import XCTest

final class KeyboardShortcutTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = "empty"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        return app
    }

    private func press(_ app: XCUIApplication, _ key: String, _ title: String) -> Bool {
        app.typeKey(key, modifierFlags: .command)
        let found = app.navigationBars[title].waitForExistence(timeout: 10)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "⌘\(key) \(title)"
        shot.lifetime = .keepAlways
        add(shot)
        return found
    }

    private func closePage(_ app: XCUIApplication) {
        let b = app.buttons["关闭"]
        if b.waitForExistence(timeout: 3) { b.tap() }
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testAOneLaunchAllKeys() {
        let app = launch()
        var failed: [String] = []
        for (k, t) in [("2", "任务"), ("1", "邮箱"), ("3", "工具箱"), (",", "设置")] {
            if !press(app, k, t) { failed.append("⌘" + k) }
            closePage(app)
        }
        XCTAssertTrue(failed.isEmpty, "一次启动里这些快捷键没反应：\(failed.joined(separator: " "))")
    }

    func testBRelaunchDirect() {
        launch().terminate()
        let app = launch()
        XCTAssertTrue(press(app, "2", "任务"), "B：重新启动后直接按 ⌘2 没反应")
    }

    func testCRelaunchTapFirst() {
        launch().terminate()
        let app = launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(press(app, "2", "任务"), "C：重新启动后先点一下再按 ⌘2 没反应")
    }
}
