// 云端实测：外接键盘快捷键（菜单栏命令）真的能打开对应页面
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

    private func press(_ key: String, _ title: String, _ why: String) {
        continueAfterFailure = false
        let app = launch()
        app.typeKey(key, modifierFlags: .command)
        let found = app.navigationBars[title].waitForExistence(timeout: 15)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "⌘\(key) \(title)"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(found, why)
    }

    func testCommandCommaOpensSettings() { press(",", "设置", "⌘, 没有打开设置页") }
    func testCommand1OpensMail() { press("1", "邮箱", "⌘1 没有打开邮箱") }
    func testCommand2OpensTasks() { press("2", "任务", "⌘2 没有打开任务页") }
}
