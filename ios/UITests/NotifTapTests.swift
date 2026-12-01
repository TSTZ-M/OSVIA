// 云端实测：真的发一条本地通知，在系统通知横幅上点一下，确认 App 打开了对应内容（后台与彻底关闭两种情况）
import XCTest

final class NotifTapTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func testTapNotificationWarmAndCold() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = "ntest"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()

        // 第一次发通知时系统才询问权限
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "允许"])).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 20), "没有出现通知权限询问")
        allow.tap()
        Thread.sleep(forTimeInterval: 1)

        XCUIDevice.shared.press(.home)
        tapBanner("热启动实测", timeout: 60)
        expect(app, "热启动正文", "后台时点通知没有打开内容")

        app.terminate()
        tapBanner("冷启动实测", timeout: 120)
        expect(app, "冷启动正文", "彻底关闭后点通知没有打开内容")
    }

    // 名字里的 Z 保证排在上一个之后跑（上一个要验证首次授权弹窗）
    func testZTapMailNotificationOpensThatMail() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = "nmail"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "允许"])).firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.press(.home)
        tapBanner("邮件实测", timeout: 60)
        expect(app, "季度报告正文", "点邮件通知没有打开那封邮件")
    }

    // 没有任何可用模型时：输入框上方出现提示条，点开是设置页
    func testZZModelGuideOpensSetup() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = "nomodel"
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        let bar = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "还没有可用的 AI 模型")).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20), "没有出现接模型的提示条")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "提示条"
        shot.lifetime = .keepAlways
        add(shot)
        bar.tap()
        expect(app, "不支持 Apple 智能", "点提示条没有打开设置页")
    }

    private func tapBanner(_ title: String, timeout: TimeInterval) {
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: timeout), "没有收到通知：\(title)")
        banner.tap()
    }

    private func expect(_ app: XCUIApplication, _ text: String, _ why: String) {
        let found = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: 30)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = text
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(found, why)
    }
}
