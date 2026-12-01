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

    private func audit(_ screen: String, dark: Bool = false) {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        let app = XCUIApplication()
        app.launchEnvironment["OSVIA_SHOT"] = screen
        app.launchArguments = ["-AppleLanguages", "(zh-Hans-CN)", "-AppleLocale", "zh_CN"]
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        let page = screen + (dark ? "-dark" : "")
        var n = 0
        do {
            try app.performAccessibilityAudit { issue in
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
            print("A11Y|\(page)|error|\(error.localizedDescription.prefix(200))")
        }
        app.terminate()
    }

    func testAuditChat() { audit("chat"); audit("chat", dark: true); audit("empty"); audit("notif") }
    func testAuditDrawer() { audit("drawer"); audit("drawer", dark: true) }
    func testAuditPages() { for s in ["settings", "tools", "memory", "mcp", "mail"] { audit(s) } }
    func testAuditMorePages() { for s in ["kb", "tasks", "digest", "evolve", "translate"] { audit(s) } }
    func testAuditSheets() { audit("setup"); audit("report"); audit("settings", dark: true); audit("tools", dark: true) }
}
