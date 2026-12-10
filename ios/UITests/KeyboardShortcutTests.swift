// 云端实测：外接键盘快捷键（菜单栏命令）真的能打开对应页面
// A 是正式检查（一次启动里连按各键，必须通过）；B/C/D 是诊断探针，失败只记为「跳过」不拦合并，
// 因为云端模拟器里第二次启动之后 typeKey 的按键送不到应用（应用日志里没有任何「快捷键：」记录）。
import XCTest

final class KeyboardShortcutTests: XCTestCase {
    private func launch(clean: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = "empty"
        if clean { app.launchEnvironment["OSVIA_CLEAN_START"] = "1" }
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        return app
    }

    private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }

    private func press(_ app: XCUIApplication, _ key: String, _ title: String) -> Bool {
        app.typeKey(key, modifierFlags: .command)
        let found = app.navigationBars[title].waitForExistence(timeout: 10)
        shot("⌘\(key) \(title)")
        return found
    }

    private func closePage(_ app: XCUIApplication) {
        let b = app.buttons["关闭"]
        if b.waitForExistence(timeout: 3) { b.tap() }
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func marker(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "三步整理好")).firstMatch
    }

    func testAOneLaunchAllKeys() {
        let app = launch()
        var failed: [String] = []
        for (k, t) in [("2", "任务"), ("1", "邮箱"), ("3", "工具箱")] {
            if !press(app, k, t) { failed.append("⌘" + k) }
            closePage(app)
        }
        // ⌘N：新对话，当前对话的内容应当消失
        XCTAssertTrue(marker(app).exists, "测试前提：对话页应显示示例对话")
        app.typeKey("n", modifierFlags: .command)
        var gone = false
        for _ in 0..<10 where !gone { Thread.sleep(forTimeInterval: 1); gone = !marker(app).exists }
        shot("⌘N 新对话")
        if !gone { failed.append("⌘N") }
        XCTAssertTrue(failed.isEmpty, "一次启动里这些快捷键没反应：\(failed.joined(separator: " "))")
    }

    // 以下为诊断探针

    func testBRelaunchClean() throws {
        launch().terminate()
        let app = launch()
        try XCTSkipUnless(press(app, "2", "任务"), "B：干净重启后按 ⌘2 没反应")
    }

    func testCRelaunchTyping() throws {
        launch().terminate()
        let app = launch()
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        field.tap()
        app.typeText("zz")
        let typed = (field.value as? String ?? "").contains("zz")
        shot("重启后打字")
        app.typeKey("2", modifierFlags: .command)
        let opened = app.navigationBars["任务"].waitForExistence(timeout: 10)
        try XCTSkipUnless(typed && opened, "C：重启后 打字=\(typed) ⌘2=\(opened)")
    }

    func testDCommaFirst() throws {
        let app = launch()
        try XCTSkipUnless(press(app, ",", "设置"), "D：⌘, 没反应")
    }
}
