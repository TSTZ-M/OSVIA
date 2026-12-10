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

    // 名字带字母前缀，决定运行顺序：⌘2 排在 ⌘1 前面，这样能分清「第二次启动才失败」和「这个键失败」
    func testA2Tasks() { press("2", "任务", "⌘2 没有打开任务页") }
    func testB1Mail() { press("1", "邮箱", "⌘1 没有打开邮箱") }
    func testC3Tools() { press("3", "工具箱", "⌘3 没有打开工具箱") }
    func testDCommaSettings() { press(",", "设置", "⌘, 没有打开设置页") }
}
