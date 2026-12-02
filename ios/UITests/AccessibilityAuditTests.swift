// 云端无障碍体检：逐页跑系统自带的审计（对比度、点击区域、动态字体、文字截断、缺少说明等）
// 只记录不判失败，结果行以 A11Y| 开头
import XCTest

final class AccessibilityAuditTests: XCTestCase {
    private func name(_ t: XCUIAccessibilityAuditType) -> String {
        switch t {
        case .contrast: return "contrast"
        case .elementDetection: return "detection"
        case .hitRegion: return "hitRegion"
        case .sufficientElementDescription: return "description"
        case .dynamicType: return "dynamicType"
        case .textClipped: return "clipped"
        case .trait: return "trait"
        default: return "other"
        }
    }

    // 有些页面会弹系统权限框，不关掉后面所有页面都扫不了
    private func dismissSystemAlerts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<4 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 1) else { return }
            let deny = alert.buttons.matching(NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "不允许"])).firstMatch
            (deny.exists ? deny : alert.buttons.firstMatch).tap()
        }
    }

    private func audit(_ screen: String, dark: Bool = false, only: XCUIAccessibilityAuditType = .all, tag: String = "", retry: Bool = true) {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = screen
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        dismissSystemAlerts()
        let page = screen + (dark ? "-dark" : "") + tag
        guard app.state == .runningForeground else {
            print("A11Y|\(page)|error|App 没在前台，state=\(app.state.rawValue)")
            return
        }
        var n = 0
        do {
            try app.performAccessibilityAudit(for: only) { issue in
                n += 1
                var what = "?"
                if let e = issue.element, e.exists {
                    let f = e.frame
                    what = "\(e.elementType.rawValue) 「\(e.label.prefix(30))」 \(e.identifier.prefix(30)) \(Int(f.width))x\(Int(f.height))@\(Int(f.minX)),\(Int(f.minY))"
                }
                print("A11Y|\(page)|\(self.name(issue.auditType))|\(what)|\(issue.compactDescription)")
                return true
            }
            print("A11Y|\(page)|total|\(n)")
        } catch {
            dismissSystemAlerts()
            if retry {
                XCUIDevice.shared.press(.home)
                app.terminate()
                audit(screen, dark: dark, only: only, tag: tag, retry: false)
                return
            }
            print("A11Y|\(page)|error|\(error.localizedDescription.prefix(200))")
        }
        dismissSystemAlerts()
        // 先退到后台再结束：直接结束会被 App 记成闪退，下一屏就多出提示条
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        Thread.sleep(forTimeInterval: 1)
    }

    func testAuditChat() { audit("chat"); audit("chat", dark: true); audit("empty"); audit("notif") }
    func testAuditDrawer() { audit("drawer"); audit("drawer", dark: true) }
    func testAuditPages() { for s in ["settings", "tools", "memory", "mcp", "mail"] { audit(s) } }
    func testAuditMorePages() { for s in ["kb", "tasks", "digest", "evolve", "translate"] { audit(s) } }
    // 单独一轮：模拟器开着「增强对比度」时只查对比度
    func testHighContrast() {
        for s in ["chat", "drawer", "settings", "tools"] { audit(s, only: .contrast, tag: "-highcontrast") }
    }
    func testAuditSheets() { audit("setup"); audit("report"); audit("settings", dark: true); audit("tools", dark: true) }
}
