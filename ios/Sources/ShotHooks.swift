// 云端 CI 启动自检与截图用：只编进模拟器版本，正式 IPA 里没有这段代码
#if targetEnvironment(simulator)
import SwiftUI
import UIKit

enum ShotHooks {
    private static var done = false

    @MainActor static func apply() {
        guard !done, let screen = ProcessInfo.processInfo.environment["OSVIA_SHOT"] else { return }
        done = true
        let id = seed()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            switch screen {
            case "empty": break
            case "ntest":
                // 给界面测试用：走正式的发通知代码，一条很快到、一条等 App 关掉后到
                Sys.notify(id: "remind-test-warm", title: "热启动实测", body: "热启动正文", at: Date().addingTimeInterval(15))
                Sys.notify(id: "remind-test-cold", title: "冷启动实测", body: "冷启动正文", at: Date().addingTimeInterval(55))
            case "selftest": await selfTest(id)
            case "nmail":
                DB.shared.run("INSERT OR REPLACE INTO mail_triage(mkey,acct,uid,validity,from_name,from_addr,subject,ts,cat,summary,unread) VALUES(?,?,?,?,?,?,?,?,?,?,1)",
                              ["demo:42", 1, 42, 1, "张三", "zhangsan@example.com", "季度报告正文", Date().timeIntervalSince1970, "important", ""])
                Sys.notify(id: "mail.1.42", title: "邮件实测", body: "张三：季度报告", at: Date().addingTimeInterval(12))
            case "chat": Agent.shared.open(id)
            case "nomodel":
                ModelPref.hideSystemModel = true
                AppState.shared.modelTick += 1
            case "setup":
                ModelPref.hideSystemModel = true
                AppState.shared.modelSetup = true
            case "report":
                Agent.shared.open(id)
                AppState.shared.report = ReportRequest(content: "这是一条示例回答，用来检查举报页面的排版。")
            case "drawer":
                Agent.shared.open(id)
                AppState.shared.drawer = true
            case "notif":
                Agent.shared.open(id)
                NotifRouter.open(NotifItem(key: "remind-demo", title: "提醒", body: "下午三点和设计组过一遍**新版界面**。\n\n- 通知点开后能看到全文\n- 可以稍后提醒，或接着聊", date: Date()))
            default: AppState.shared.page = AppPage(rawValue: screen)
            }
        }
    }

    // 在模拟器里真实调用一遍工具，结果写到 Documents/selftest.txt 给 CI 检查
    @MainActor private static func selfTest(_ conv: Int) async {
        var lines: [String] = []
        let tr = Tracer(UUID())
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            lines.append((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " → " + detail.prefix(200)))
        }
        func run(_ name: String, _ args: [String: Any], expect: String, ok: Bool = true) async {
            let r = await AgentTools.run(ToolCall(name: name, args: args), trace: tr, cloud: true)
            check(name + " " + expect, r.ok == ok && r.text.contains(expect), r.text)
        }
        await run("calc", ["expr": "12*(3+4)"], expect: "84")
        await run("search_chats", ["q": "整理"], expect: "资料整理方法")
        await run("read_chat", ["id": conv], expect: "三步整理好")
        await run("save_to_kb", ["name": "自检", "content": "知识库自检内容"], expect: "自检")
        await run("save_to_kb", ["name": "自检", "content": "第二份"], expect: "自检 2")
        UIPasteboard.general.string = "剪贴板自检"
        await run("read_clipboard", [:], expect: "剪贴板自检")
        await run("download_file", ["url": "https://raw.githubusercontent.com/TSTZ-M/OSVIA/main/OSVIA-source.json"], expect: "已下载")
        await run("download_file", ["url": "https://127.0.0.1/a"], expect: "公网", ok: false)
        await run("cancel_alarm", ["q": "07:30"], expect: "没有闹钟")
        await run("cancel_reminder", ["q": "喝水"], expect: "没有待发提醒")
        await run("list_tasks", [:], expect: "没有定时任务")
        await run("download_file", ["url": "https://example.com/a.mp4"], expect: "不支持下载音视频", ok: false)
        check("音视频判定", Hands3.isMedia(ext: "", mime: "video/mp4") && !Hands3.isMedia(ext: "pdf", mime: "application/pdf"))
        let a = "深度学习模型可以先识别图片里的文字内容，再交给语言模型生成翻译，最后把结果排回原位置。"
        check("echo 相同", Echo.same(a, a + "。"))
        check("echo 不同", !Echo.same(a, "明天上午九点和设计组开会，记得带上新版界面的截图和评审意见清单，会后整理纪要。"))
        // 上架版关掉脚本和去水印；侧载版保留
        lines.append("FLAVOR " + (Flavor.appStore ? "appstore" : "sideload"))
        let doc = Hands.doc(local: false) + Toolkit.doc()
        check("版本开关-说明", doc.contains("run_js") == Flavor.scripting && doc.contains("remove_watermark") == Flavor.watermarkRemoval, Flavor.appStore ? "上架版" : "侧载版")
        check("版本开关-工具箱", ToolKind.available.contains(.wmImage) == Flavor.watermarkRemoval)
        let saved = ModelPref.mode
        ModelPref.mode = .local
        check("版本开关-本地模型", ModelMode.available.contains(.local) == Flavor.localModels && LocalLLM.models.isEmpty != Flavor.localModels && (Flavor.localModels || (ModelPref.mode == .auto && ModelPref.effective != .local)))
        ModelPref.mode = saved
        check("清理思考过程", LocalLLM.clean("<think>x</think> 好") == "好")
        let mode0 = ModelPref.mode
        ModelPref.mode = .auto
        ModelPref.hideSystemModel = true
        let none = ModelPref.needsModel
        ModelPref.hideSystemModel = false
        check("无模型引导", none == !(CloudLLM.ready || LocalLLM.shared.canUse) && (!ModelPref.systemOK || !ModelPref.needsModel))
        ModelPref.mode = mode0
        check("版本开关-脚本", Flavor.scripting || !Skills.runCode("function skill(i){return 'x'}", "").0)
        let rp = Report.payload(content: String(repeating: "长", count: 9000), reason: .wrong, note: " 说明 ", contact: "")
        check("举报内容截断", (rp["content"] as? String)?.count == Report.maxContent && rp["kind"] as? String == "report" && rp["note"] as? String == "说明")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? lines.joined(separator: "\n").appending("\nDONE\n").write(to: dir.appendingPathComponent("selftest.txt"), atomically: true, encoding: .utf8)
    }

    private static func seed() -> Int {
        let now = Date().timeIntervalSince1970
        func conv(_ title: String, _ ago: Double, pin: Int, _ msgs: [(String, String)]) -> Int {
            let c = Int(DB.shared.run("INSERT INTO conv(title,ts) VALUES(?,?)", [title, now - ago]))
            DB.shared.run("UPDATE conv SET pin=? WHERE id=?", [pin, c])
            for m in msgs {
                DB.shared.run("INSERT INTO msg(role,text,ts,conv,files,meta) VALUES(?,?,?,?,?,?)", [m.0, m.1, now - ago, c, "", ""])
            }
            return c
        }
        _ = conv("周末东京行程", 86_400 * 3, pin: 0, [("user", "帮我排一下周末东京的行程"), ("assistant", "好的。")])
        _ = conv("季度汇报提纲", 86_400, pin: 1, [("user", "写个季度汇报提纲"), ("assistant", "好的。")])
        let answer = """
        ## 三步整理好
        1. **收集**：把截图和文件发给我
        2. **整理**：自动识别文字并归类
        3. **提醒**：需要跟进的事项加到提醒事项

        | 项目 | 状态 |
        |---|---|
        | 识别 | 完成 |
        | 归类 | 进行中 |

        ```swift
        let greeting = "你好"
        print(greeting)
        ```
        > 需要我现在开始吗？
        """
        return conv("资料整理方法", 60, pin: 0, [("user", "怎么高效整理一堆截图和文件？给个步骤，再给一段示例代码。"), ("assistant", answer)])
    }
}
#endif
