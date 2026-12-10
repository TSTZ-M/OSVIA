// 云端实测：外接键盘快捷键（菜单栏命令）真的能打开对应页面
// 已知限制：云端模拟器里，同一轮测试中应用第二次启动之后，typeKey 合成的按键送不到应用（应用日志里没有任何「快捷键：」记录，
// 干净启动、先点一下界面、改按别的键都一样，打字也同样失败），所以只测第一次启动，并且这个类要排在会重启应用的测试之前（类名按字母序先跑）。
import XCTest

final class KeyboardShortcutTests: XCTestCase {
    private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }

    private func closePage(_ app: XCUIApplication) {
        let b = app.buttons["关闭"]
        if b.waitForExistence(timeout: 3) { b.tap() }
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testAKeysOpenPages() {
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = "empty"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        var failed: [String] = []
        for (k, t) in [("2", "任务"), ("1", "邮箱"), ("3", "工具箱")] {
            app.typeKey(k, modifierFlags: .command)
            if !app.navigationBars[t].waitForExistence(timeout: 10) { failed.append("⌘" + k) }
            shot("⌘\(k) \(t)")
            closePage(app)
        }
        XCTAssertTrue(failed.isEmpty, "这些快捷键没有打开对应页面：\(failed.joined(separator: " "))")
    }
}
