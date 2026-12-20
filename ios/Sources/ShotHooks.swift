// 云端 CI 启动自检与截图用：只编进模拟器版本，正式 IPA 里没有这段代码
#if targetEnvironment(simulator)
import SwiftUI
import UIKit

enum ShotHooks {
    private static var done = false

    @MainActor static func apply() {
        guard !done, let screen = ProcessInfo.processInfo.environment["OSVIA_SHOT"] else { return }
        done = true
        if screen.hasPrefix("store-") { store(String(screen.dropFirst(6))); return }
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
            case "table":
                // 宽表格：检查放不下时能横向滚动
                Agent.shared.open(conv("宽表格", 10, pin: 0, [("user", "对比一下三个方案"), ("assistant", """
                | 方案 | 适合场景 | 主要优点 | 主要风险 | 预计周期 |
                |---|---|---|---|---|
                | 甲 | 先上线再迭代 | 见效快、投入小 | 后期返工较多 | 两周 |
                | 乙 | 一次做完整 | 结构清楚好维护 | 周期长 | 两个月 |

                | 项目 | 状态 |
                |---|---|
                | 评审 | 通过 |
                """)]))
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
        let outURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest.txt")
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            lines.append((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " → " + detail.prefix(200)))
            // 每项做完先写一份「没跑完」的进度：万一中途卡住，CI 能看到最后做完的是哪一项（全部做完才会写成带 DONE 的正式结果）
            try? (lines.joined(separator: "\n") + "\nFAIL 自检没有跑完，最后完成的一项：" + name + "\n").write(to: outURL, atomically: true, encoding: .utf8)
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
        // 联网的一项偶尔超时（云端网络抖动），最多试三次，只有每次都失败才算失败
        for attempt in 1...3 {
            let r = await AgentTools.run(ToolCall(name: "download_file", args: ["url": "https://raw.githubusercontent.com/TSTZ-M/OSVIA/main/OSVIA-source.json"]), trace: tr, cloud: true)
            if r.ok && r.text.contains("已下载") || attempt == 3 {
                check("download_file 已下载", r.ok && r.text.contains("已下载"), r.text)
                break
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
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
        // 系统搜索索引项：标识互转、摘要取最新一条、正文按时间顺序、长度受限、不过期
        check("系统搜索-标识", SpotlightIndex.convId(SpotlightIndex.identifier(42)) == 42 && SpotlightIndex.convId("other.7") == nil && SpotlightIndex.convId("osvia.conv.x") == nil)
        let sa = SpotlightIndex.attributes(title: " 周报 ", texts: ["最新回答\n第二行", "", "较早的提问"] + [String(repeating: "长", count: 5000)], ts: 100)
        check("系统搜索-内容", sa.title == "周报" && sa.contentDescription == "最新回答 第二行" && (sa.textContent ?? "").count == SpotlightIndex.maxText && (sa.textContent ?? "").hasSuffix("最新回答\n第二行") && (sa.textContent ?? "").hasPrefix("长"), "\(sa.title ?? "-") | \(sa.contentDescription ?? "-") | \((sa.textContent ?? "").count)")
        check("系统搜索-空标题", SpotlightIndex.attributes(title: "  ", texts: [], ts: 0).title == "OSVIA")
        // 脚本引擎：预置的网页/订阅/URL/JSON 解析函数、片段模式（agent 的 run_js）、报错行号
        func js(_ code: String) -> String { ScriptEngine.run(code: code, input: "", name: "~selftest").output }
        let jsHTML = js(##"function(){return JSON.stringify([htmlText('<p>Hi &amp; <b>you</b></p><script>x()</script>'),htmlLinks('<a href="/a?x=1">甲 乙</a><a href="#top">t</a><a href="https://z.com/b">B</a><a href="/a?x=1">dup</a>','https://h.com/p/q')])}"##)
        check("脚本-网页解析", jsHTML == ##"["Hi & you",[{"text":"甲 乙","href":"https://h.com/a?x=1"},{"text":"B","href":"https://z.com/b"}]]"##, jsHTML)
        let jsFeed = js(##"function(){var r=parseFeed('<rss><channel><item><title><![CDATA[A &amp; B]]></title><link>https://x.com/1</link><pubDate>Wed, 02 Oct 2002 13:00:00 GMT</pubDate><description>&lt;p&gt;摘要&lt;/p&gt;</description></item></channel></rss>');var a=parseFeed('<feed><entry><title>T2</title><link href="https://x.com/2"/><updated>2024-01-02T03:04:05Z</updated><summary>S2</summary></entry></feed>');return JSON.stringify([r[0].title,r[0].link,r[0].date,r[0].summary,a[0].title,a[0].link,a[0].date,a[0].summary])}"##)
        check("脚本-订阅解析", jsFeed == ##"["A & B","https://x.com/1",1033563600000,"摘要","T2","https://x.com/2",1704164645000,"S2"]"##, jsFeed)
        let jsURL = js(##"function(){var u=new URL('https://Ex.com:8080/a/b?k=v&k2=%E4%B8%AD#h');var r=new URL('../c?z=1','https://ex.com/a/b/d');var p=new URLSearchParams({a:'1 2',b:'x&y'});return JSON.stringify([u.hostname,u.port,u.pathname,u.hash,u.searchParams.get('k2'),r.href,p.toString(),atob(btoa('héllo')),parseJSON('```json\n{"a":1}\n```').a,parseJSON('结果：{"b":2} 完').b,parseJSON('没有')])}"##)
        check("脚本-URL与JSON", jsURL == ##"["ex.com","8080","/a/b","#h","中","https://ex.com/a/c?z=1","a=1%202&b=x%26y","héllo",1,2,null]"##, jsURL)
        let jsTime = js(##"function(){var r=parseTime('30分钟后提醒我喝水');return JSON.stringify([!!r,r&&Math.round((r.ts-Date.now())/60000),r&&r.repeat,parseTime('没有时间')])}"##)
        check("脚本-自然语言时间", jsTime == "[true,30,0,null]", jsTime)
        let jsFetch = js(#"async function(){var a;try{await fetch('http://127.0.0.1/x');a='no'}catch(e){a='rejected:'+(e instanceof TypeError)}return JSON.stringify([a,typeof performance.now(),/^[0-9a-f-]{36}$/i.test(crypto.randomUUID()),localStorage.getItem('zz-none-key')])}"#)
        check("脚本-浏览器兼容", jsFetch == #"["rejected:true","number",true,null]"#, jsFetch)
        let sn = ScriptEngine.runSnippet("const store = 3; const params = [1,2]; console.log('hi', params.length);\n[1,2,3].map(x => x * 2)")
        check("脚本-片段模式", sn.ok && sn.output == "hi 2\n返回值：[2,4,6]", sn.output)
        let sr = ScriptEngine.runSnippet("return 7*6")
        check("脚本-片段顶层return", sr.ok && sr.output == "返回值：42", sr.output)
        let sAwait = ScriptEngine.runSnippet("const r = await fetch('http://127.0.0.1/x').catch(e => 'blocked');\nconsole.log(r);\nreturn 1")
        check("脚本-片段顶层await", sAwait.ok && sAwait.output == "blocked\n返回值：1", sAwait.output)
        // 脚本增强：CSS 选择器抓网页、表格/元信息、技能互调、运行环境、新模板能跑、模型回复取代码
        let jsSel = js(##"function(){var h='<ul class="l"><li class="i"><a href="/a?x=1&amp;y=2">甲</a><li class="i hot"><a href="b.html">乙</a><li class="i"><a href="https://o.com/c">丙</a></ul><p>段一<p>段二<table><tr><th>名<th>量<tr><td>苹果<td>3</table>';return JSON.stringify([htmlSelect(h,'li.i a','https://ex.com/p/').map(function(e){return e.href}),htmlSelect(h,'li:not(.hot):last-child')[0].text,htmlSelect(h,'ul > li:nth-child(2) a')[0].text,htmlSelect(h,'a:contains("丙")').length,htmlSelect(h,'p').length,htmlTables(h),htmlFirst(h,'.none'),htmlMeta('<html lang=en><head><title>T &amp; U</title><meta property="og:image" content="/x.png"><meta name=description content=D></head></html>')])}"##)
        check("脚本-选择器", jsSel == ##"[["https://ex.com/a?x=1&y=2","https://ex.com/p/b.html","https://o.com/c"],"丙","乙",1,2,[[["名","量"],["苹果","3"]]],null,{"title":"T & U","description":"D","image":"/x.png","url":"","site":"","type":"","lang":"en","author":""}]"##, jsSel)
        let jsSelBad = js("function(){try{htmlSelect('<a></a>','a[');return 'noerr'}catch(e){return e.name+'|'+e.message}}")
        check("脚本-选择器报错", jsSelBad.hasPrefix("SyntaxError|"), jsSelBad)
        let jsEnv = js("function(){return JSON.stringify([typeof env.lang, env.skill, env.platform, env.depth, env.now > 1e12])}")
        check("脚本-运行环境", jsEnv == ##"["string","~selftest","iOS",0,true]"##, jsEnv)
        Skills.save("自测被调", "临时", "function(input){ return input.toUpperCase() + '!' }")
        Skills.save("自测甲", "临时", "function(){ return '甲>' + runSkill('自测乙', '') }")
        Skills.save("自测乙", "临时", "function(){ try { return runSkill('自测丙', '') } catch (e) { return 'E:' + e.message } }")
        Skills.save("自测丙", "临时", "function(){ return '丙' }")
        let subOK = js("function(){return runSkill('自测被调', 'ab') + '|' + runSkill('自测被调', {k:1})}")
        let subMissing = js("function(){try{runSkill('不存在的技能','');return 'noerr'}catch(e){return e.message}}")
        let subSelf = ScriptEngine.run(code: "function(){try{runSkill('自测被调','');return 'noerr'}catch(e){return e.message}}", input: "", name: "自测被调").output
        let subDeep = js("function(){return runSkill('自测甲', '')}")
        let subTilde = js("function(){try{runSkill('~test','');return 'noerr'}catch(e){return e.message}}")
        for n in ["自测被调", "自测甲", "自测乙", "自测丙"] { Skills.remove(n) }
        check("脚本-技能互调", !Flavor.scripting || subOK == ##"AB!|{"K":1}!"## && subMissing == "找不到技能「不存在的技能」" && subSelf == "技能不能调用自己"
              && subDeep == "甲>E:技能嵌套太深（最多 2 层）" && subTilde == "找不到技能「~test」", "\(subOK) | \(subMissing) | \(subSelf) | \(subDeep) | \(subTilde)")
        #if !APPSTORE
        // 快捷指令：技能选择器能列出/按 id 取到已保存的技能；运行成功返回输出，脚本出错时抛错
        Skills.save("自测意图", "临时用途", "function(i){ return '好' + i }")
        Skills.save("自测意图错", "临时用途", "function(){ throw new Error('炸了') }")
        let qAll = ((try? await SkillQuery().suggestedEntities()) ?? []).map { $0.id }
        let qGet = (try? await SkillQuery().entities(for: ["自测意图", "不存在的技能"])) ?? []
        var pickOK = RunSkillPickIntent(); pickOK.skill = SkillEntity(id: "自测意图", desc: ""); pickOK.input = "啊"
        var pickBad = RunSkillPickIntent(); pickBad.skill = SkillEntity(id: "自测意图错", desc: ""); pickBad.input = ""
        let pickOut = (try? await pickOK.perform().value) ?? "∅"
        var pickErr = "noerr"
        do { _ = try await pickBad.perform() } catch { pickErr = error.localizedDescription }
        for n in ["自测意图", "自测意图错"] { Skills.remove(n) }
        check("脚本-快捷指令", !Flavor.scripting || (qAll.contains("自测意图") && qGet.count == 1 && qGet.first?.desc == "临时用途"
              && pickOut == "好啊" && pickErr.contains("炸了")), "\(qAll.count) | \(qGet.count) | \(pickOut) | \(pickErr)")
        #endif
        // 一句话生成脚本：输出体检、提示词带上次的错误、分段格式能解析并跑通、聊天里哪些说法算「要脚本」
        let gnBroken = [Skills.brokenReason(""), Skills.brokenReason("undefined"), Skills.brokenReason("价格：undefined"), Skills.brokenReason("[object Object]"), Skills.brokenReason("结果：3 条")]
        let gnPrompt = Skills.draftPrompt("把文字倒过来", last: "function(i){return 1}", err: "ReferenceError")
        let gnFirst = Skills.draftPrompt("把文字倒过来", last: "", err: "")
        let gnDraft = Skills.parseDraft("NAME: 文字倒序\nDESC: 把输入倒过来\nSAMPLE: abc\nCODE:\n```js\nfunction(input){ return input.split('').reverse().join('') }\n```")
        let gnCode = gnDraft.map { Skills.clean($0.code.contains("```") ? Skills.extractCode($0.code) : $0.code) } ?? ""
        let gnRun = await Skills.testAsync(gnCode, gnDraft?.sample ?? "", timeout: 20)
        let gnWant = ["帮我写个脚本把文字倒过来", "做一个能查汇率的小工具", "make a script that counts words", "帮我生成一个每天提醒喝水的技能"].map { Agent.wantsScript($0) }
        let gnNot = ["帮我写个python脚本", "什么是脚本", "写个油猴脚本去广告", "把这段话润色一下"].map { Agent.wantsScript($0) }
        check("脚本-一句话生成", !Flavor.scripting || (gnBroken.map { $0 != nil } == [true, true, true, true, false] && gnPrompt.contains("ReferenceError") && gnPrompt.contains("上次的代码")
              && !gnFirst.contains("上次的代码") && gnDraft?.name == "文字倒序" && gnRun.ok && gnRun.output == "cba" && !gnWant.contains(false) && !gnNot.contains(true)),
              "\(gnBroken.map { $0 != nil }) | \(gnDraft?.name ?? "nil") | \(gnRun.output) | \(gnWant) | \(gnNot)")
        // 脚本生成加强：网页真实内容精简（保留类名、去脚本样式、未闭合标签不卡死、脚本渲染页有提示）、需求里的网址与时间
        let dgHTML = "<html><head><title>T</title><style>.a{color:red}</style><script>var x=1;</script></head><body><div class=\"item\"><a href=\"/x\">标题一</a></div><!-- 注释 --></body></html>"
        let dg1 = Skills.digest(dgHTML)
        let dgT0 = Date()
        let dgBad = Skills.digest(String(repeating: "<script ", count: 50000) + "x")
        let dgBadMs = Int(Date().timeIntervalSince(dgT0) * 1000)
        let dgSpa = Skills.digest("<html><body><div id=app></div>" + String(repeating: "<link rel=x href=y>", count: 200) + "</body></html>")
        let dgJSON = Skills.digest("{\"a\":1}")
        let dgCut = Skills.digest("<p>" + String(repeating: "字", count: 5000) + "</p>", limit: 100)
        let ur1 = Skills.urls(in: "抓取 https://example.com/news?id=1。再看看（https://a.org/x），别的 http://no.com 不要")
        let spNow = Date()
        let sp1 = Skills.schedulePlan("每天早上8点帮我查天气", now: spNow)
        let sp2 = Skills.schedulePlan("每天早上告诉我天气", now: spNow)
        let sp3 = Skills.schedulePlan("统计输入文字的字数", now: spNow)
        let sp4 = Skills.schedulePlan("明早9点查一下汇率", now: spNow)
        var rtScript: String?
        if Flavor.scripting { rtScript = await Router.handle("每天8点帮我做个脚本告诉我天气") }   // 不是脚本版时会真的建任务，所以不调
        check("脚本-真实内容与定时", dg1.contains("class=\"item\"") && dg1.contains("标题一") && !dg1.contains("color:red") && !dg1.contains("var x=1") && !dg1.contains("注释")
              && dgBad.count < 400 && dgBadMs < 3000 && dgSpa.contains("浏览器里的脚本渲染") && dgJSON == "{\"a\":1}" && dgCut.count == 100
              && ur1 == ["https://example.com/news?id=1", "https://a.org/x"]
              && sp1?.rep == 1 && sp1?.auto == true && sp2?.rep == 1 && sp2?.auto == false && sp3 == nil && sp4?.rep == 0 && sp4?.auto == false
              && rtScript == nil || !Flavor.scripting,
              "\(dg1.count) | \(dgBad.count) \(dgBadMs)ms | \(dgCut.count) | \(ur1) | \(String(describing: sp1?.auto)) \(String(describing: sp2?.auto)) \(sp3 == nil) \(String(describing: sp4?.rep)) | \(rtScript ?? "nil")")
        // 对话里改/修/撤销脚本：认得出是哪个技能、改还是修还是撤销；改动可撤销（再撤销就是重做）；运行正常的脚本不会被「修复」动
        let edNames = ["天气播报", "字数统计"]
        let ed1 = Skills.editTarget("把天气播报改成只显示明天", names: edNames)
        let ed2 = Skills.editTarget("字数统计脚本不好用了，修一下", names: edNames)
        let ed3 = Skills.editTarget("撤销对天气播报脚本的修改", names: edNames)
        let ed4 = Skills.editTarget("把刚才的脚本改成输出更短", names: edNames)
        let edNo = ["运行天气播报", "帮我写个脚本统计字数", "做一个比天气播报更好的脚本", "把这段话改成英文", "天气怎么样"].map { Skills.editTarget($0, names: edNames) == nil }
        var edFlow = "skip"
        var edRepair = "skip"
        if Flavor.scripting {
            Skills.save("自测改动", "临时", "function(i){ return 'v1' }")
            Skills.apply("自测改动", code: "function(i){ return 'v2' }")
            let c2 = Skills.get("自测改动")?.s("code") ?? ""
            let hp = Skills.hasPrevious("自测改动")
            Skills.undo("自测改动")
            let c1 = Skills.get("自测改动")?.s("code") ?? ""
            Skills.undo("自测改动")
            let c3 = Skills.get("自测改动")?.s("code") ?? ""
            Skills.remove("自测改动")
            edFlow = (c2.contains("v2") && hp && c1.contains("v1") && c3.contains("v2") && !Skills.hasPrevious("自测改动")) ? "ok" : "bad \(c2.count) \(hp) \(c1.count) \(c3.count)"
            Skills.save("自测修复", "临时", "function(i){ return 'fine' }")
            let rp = await Skills.repair("自测修复", input: "") { _ in }
            let after = Skills.get("自测修复")?.s("code") ?? ""
            Skills.remove("自测修复")
            edRepair = (rp.ok && !rp.changed && rp.out == "fine" && after.contains("fine")) ? "ok" : "bad \(rp.ok) \(rp.changed) \(rp.out)"
        }
        check("脚本-对话改与修复", ed1?.name == "天气播报" && ed1?.kind == 0 && ed2?.name == "字数统计" && ed2?.kind == 1 && ed3?.name == "天气播报" && ed3?.kind == 2
              && ed4?.name == "天气播报" && ed4?.kind == 0 && !edNo.contains(false) && edFlow != "bad" && !edFlow.hasPrefix("bad") && !edRepair.hasPrefix("bad"),
              "\(String(describing: ed1)) \(String(describing: ed2)) \(String(describing: ed3)) \(String(describing: ed4)) | \(edNo) | \(edFlow) | \(edRepair)")
        // 定时脚本自愈：每天最多一次的节流（删技能后清掉）、没有云端时失败说明里带脚本名、正常脚本原样返回
        var hlFlow = "skip"
        if Flavor.scripting {
            Skills.save("自测定时", "临时", "function(i){ return '结果' + i }")
            let hlOk = await Skills.runTask("skill:自测定时|甲")
            Skills.save("自测定时坏", "临时", "function(){ throw new Error('炸') }")
            let hlBad = await Skills.runTask("skill:自测定时坏|")
            let hlT0 = Date()
            let hlDue0 = Skills.healDue("自测定时坏", now: hlT0)
            Skills.markHeal("自测定时坏", now: hlT0)
            let hlDue1 = Skills.healDue("自测定时坏", now: hlT0.addingTimeInterval(3600))
            let hlDue2 = Skills.healDue("自测定时坏", now: hlT0.addingTimeInterval(21 * 3600))
            let hlLast = Skills.lastRun("自测定时坏")?.ok == false
            Skills.remove("自测定时")
            Skills.remove("自测定时坏")
            let hlDue3 = Skills.healDue("自测定时坏")
            hlFlow = (hlOk == "结果甲" && hlBad.contains("自测定时坏") && hlDue0 && !hlDue1 && hlDue2 && hlLast && hlDue3 && Skills.autoHeal) ? "ok"
                : "bad \(hlOk) | \(hlBad.prefix(60)) | \(hlDue0) \(hlDue1) \(hlDue2) \(hlLast) \(hlDue3)"
        }
        check("脚本-定时自愈", !hlFlow.hasPrefix("bad"), hlFlow)
        // 脚本工坊：平台识别、语法与平台写法检查、格式解析、保存导出
        if Flavor.scripting {
            do {
                let wsSw = ScriptStudio.target(in: "帮我写个 Scriptable 脚本，把剪贴板里的链接去掉跟踪参数")
                let wsPy = ScriptStudio.target(in: "写个python脚本批量重命名图片")
                let wsUs = ScriptStudio.target(in: "做一个油猴脚本去掉页面广告")
                let wsNone = ScriptStudio.target(in: "做一个能查汇率的小工具")
                let wsUi = ScriptStudio.target(in: "写个 SwiftUI 小工具")
                let wsYes = ["帮我写个 Scriptable 脚本查天气", "写个python脚本批量重命名", "生成一个油猴脚本隐藏评论区", "make a bash script that backs up a folder"].map { ScriptStudio.wantsTarget($0) != nil }
                let wsNo = ["解释一下这段 python 代码", "什么是 scriptable", "写个脚本把文字倒过来", "python 和 swift 哪个好", "为什么我的 Scriptable 脚本报错"].map { ScriptStudio.wantsTarget($0) != nil }
                let wsRef = ScriptStudio.refusal("写个脚本刷赞") != nil && ScriptStudio.refusal("写个脚本整理照片") == nil
                let wsIdOK: Bool = wsSw?.id == "scriptable" && wsPy?.id == "python" && wsUs?.id == "userscript"
                let wsNilOK: Bool = wsNone == nil && wsUi == nil
                let wsListOK: Bool = !wsYes.contains(false) && !wsNo.contains(true)
                check("脚本工坊-平台识别", wsIdOK && wsNilOK && wsListOK && wsRef,
                      "\(wsSw?.id ?? "-") \(wsPy?.id ?? "-") \(wsUs?.id ?? "-") \(wsNone?.id ?? "-") \(wsUi?.id ?? "-") yes=\(wsYes) no=\(wsNo) ref=\(wsRef)")

                let wsGood = ScriptStudio.jsSyntaxError("const r = new Request('https://a.b'); const j = await r.loadJSON(); return j.x")
                let wsBad = ScriptStudio.jsSyntaxError("const a = (1 + ;\nreturn a") ?? ""
                let wsEsm = ScriptStudio.jsSyntaxError("import fs from 'fs'\nconsole.log(1)")
                let wsShebang = ScriptStudio.jsSyntaxError("#!/usr/bin/env node\nconsole.log(1)")
                let wsSynOK: Bool = wsGood == nil && wsBad.contains("第 1 行")
                let wsSynOK2: Bool = wsEsm != nil && wsShebang == nil
                check("脚本工坊-语法检查", wsSynOK && wsSynOK2, "good=\(wsGood ?? "nil") bad=\(wsBad) esm=\(wsEsm ?? "nil") sheb=\(wsShebang ?? "nil")")

                let wsT = ScriptStudio.targets
                let wsSc = ScriptStudio.target(id: "scriptable")!
                let wsUsT = ScriptStudio.target(id: "userscript")!
                let wsPyT = ScriptStudio.target(id: "python")!
                let wsNodeT = ScriptStudio.target(id: "node")!
                let wsFetch = ScriptStudio.check(wsSc, "const r = await fetch('https://a.b')\nreturn r").issues
                let wsScOK = ScriptStudio.check(wsSc, "// fetch 只是注释里的词\nconst r = new Request('https://a.b')\nconst j = await r.loadJSON()\nScript.setShortcutOutput(j.x)\nScript.complete()").issues
                let wsUsBad = ScriptStudio.check(wsUsT, "(function(){ GM_setValue('a',1) })()").issues
                let wsUsGood = ScriptStudio.check(wsUsT, "// ==UserScript==\n// @name T\n// @match https://example.com/*\n// @grant GM_setValue\n// ==/UserScript==\n(function(){ GM_setValue('a',1) })()").issues
                let wsUsNone = ScriptStudio.check(wsUsT, "// ==UserScript==\n// @name T\n// @match https://example.com/*\n// @grant none\n// ==/UserScript==\n(function(){ GM_setValue('a',1) })()").issues
                let wsPyChk = ScriptStudio.check(wsPyT, "import requests\nfrom bs4 import BeautifulSoup\nimport json\nprint('x')\n")
                let wsPy2 = ScriptStudio.check(wsPyT, "print 'hello'\n").issues
                let wsNodeChk = ScriptStudio.check(wsNodeT, "const fs = require('fs')\nconst ax = require('axios')\nconst y = require('@scope/pkg/sub')\n")
                let wsNodeEsm = ScriptStudio.check(wsNodeT, "import fs from 'fs'\nconsole.log(1)\n").issues
                let wsPipNote: String = wsPyChk.notes.first ?? ""
                let wsNpmNote: String = wsNodeChk.notes.first ?? ""
                let wsLintA: Bool = wsT.count >= 8 && wsFetch.count == 1 && wsScOK.isEmpty
                let wsLintB: Bool = wsUsBad.count == 1 && wsUsGood.isEmpty && wsUsNone.count == 1
                let wsLintC: Bool = wsPyChk.issues.isEmpty && wsPipNote == "需要先安装依赖：pip install beautifulsoup4 requests" && wsPy2.count == 1
                let wsLintD: Bool = wsNodeChk.issues.isEmpty && wsNpmNote == "需要先安装依赖：npm install @scope/pkg axios" && !wsNodeEsm.isEmpty
                check("脚本工坊-平台写法检查", wsLintA && wsLintB && wsLintC && wsLintD,
                      "fetch=\(wsFetch) scOK=\(wsScOK) usBad=\(wsUsBad) usGood=\(wsUsGood) usNone=\(wsUsNone) py=\(wsPyChk) py2=\(wsPy2) node=\(wsNodeChk) esm=\(wsNodeEsm)")

                let wsDraft = ScriptStudio.parse("NAME: 去跟踪链接\nDESC: 去掉链接里的跟踪参数\nUSAGE: 在快捷指令里运行\n第二行说明\nCODE:\n```javascript\nconst a = 1\n```\n")
                let wsDraft2 = ScriptStudio.parse("**NAME:** 备份\nDESC: 备份文件夹\nCODE:\nset -e\necho hi")
                let wsFin = ScriptStudio.finalize(wsPyT, "print('x')")
                let wsFin2 = ScriptStudio.finalize(wsPyT, "#!/usr/bin/python3\r\nprint('x')")
                let wsPrompt = ScriptStudio.prompt("加上重试", wsSc, base: "const a = 1", facts: "", last: "", issues: ["缺少 Script.complete()"])
                let wsD1Name: String = wsDraft?.name ?? ""
                let wsD1Code: String = wsDraft?.code ?? ""
                let wsD1Usage: String = wsDraft?.usage ?? ""
                let wsD2Name: String = wsDraft2?.name ?? ""
                let wsD2Code: String = wsDraft2?.code ?? ""
                let wsParseA: Bool = wsD1Name == "去跟踪链接" && wsD1Code == "const a = 1" && wsD1Usage == "在快捷指令里运行\n第二行说明"
                let wsParseB: Bool = wsD2Name == "备份" && wsD2Code.hasPrefix("set -e") && ScriptStudio.parse("没有代码段") == nil
                let wsParseC: Bool = wsFin == "#!/usr/bin/env python3\nprint('x')\n" && wsFin2 == "#!/usr/bin/python3\nprint('x')\n"
                let wsParseD: Bool = wsPrompt.contains("现有脚本") && wsPrompt.contains("缺少 Script.complete()")
                check("脚本工坊-格式解析", wsParseA && wsParseB && wsParseC && wsParseD, "\(wsD1Name)|\(wsD1Code)|\(wsD1Usage) | \(wsD2Code) | \(wsFin) | \(wsFin2)")

                var wsItem = ScriptStudio.Item()
                wsItem.name = "自测 脚本/工坊?"
                wsItem.target = "python"
                wsItem.code = "print('x')\n"
                ScriptStudio.save(wsItem)
                let wsGot = ScriptStudio.item(wsItem.id)
                let wsURL = ScriptStudio.exportURL(wsItem)
                let wsFile = wsURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                var wsRev = wsItem
                wsRev.code = "print('y')\n"
                wsRev.prev = wsItem.code
                ScriptStudio.save(wsRev)
                let wsUndo = ScriptStudio.undo(wsItem.id)
                let wsAfter = ScriptStudio.item(wsItem.id)
                ScriptStudio.remove(wsItem.id)
                let wsGone = ScriptStudio.item(wsItem.id) == nil
                let wsReply = ScriptStudio.chatReply(ScriptStudio.Made(item: wsGot, ok: true, out: ""), target: wsPyT)
                if let u = wsURL { try? FileManager.default.removeItem(at: u) }
                let wsFileName: String = wsURL?.lastPathComponent ?? ""
                let wsFileText: String = wsFile ?? ""
                let wsAfterCode: String = wsAfter?.code ?? ""
                let wsAfterPrev: String = wsAfter?.prev ?? ""
                let wsSaveA: Bool = wsGot?.name == wsItem.name && wsFileName == "自测 脚本-工坊.py" && wsFileText == "print('x')\n"
                let wsSaveB: Bool = wsUndo && wsAfterCode == "print('x')\n" && wsAfterPrev == "print('y')\n" && wsGone
                let wsSaveC: Bool = wsReply.contains("```python\nprint('x')\n```")
                check("脚本工坊-保存导出与回复", wsSaveA && wsSaveB && wsSaveC, "\(wsFileName) undo=\(wsUndo) after=\(wsAfterCode) gone=\(wsGone)")
            }
        }
        // 脚本工坊·模拟运行：官方 API 声明沙盒抓编造的 API；油猴接口校验；对话里的跟进修改识别
        if Flavor.scripting {
            do {
                let wsGoodCode = """
                const w = new ListWidget(); w.backgroundColor = new Color("#1c1c1e")
                const t = w.addText("hi"); t.textColor = Color.white(); t.font = Font.boldSystemFont(14)
                const r = new Request("https://a.b/x.json"); const j = await r.loadJSON(); const items = j.items || []
                for (const it of items) { const s = w.addStack(); s.addText(String(it.name)) }
                if (config.runsInWidget) { Script.setWidget(w) } else { await w.presentSmall() }
                const a = new Alert(); a.title = "x"; a.addAction("ok"); a.addTextField("p"); const i = await a.presentAlert(); const v = a.textFieldValue(0)
                const fm = FileManager.local(); const p = fm.joinPath(fm.documentsDirectory(), "a.txt"); if (fm.fileExists(p)) { fm.readString(p) } else { fm.writeString(p, "x") }
                Pasteboard.copyString("x"); const q = Pasteboard.paste(); const img = await new Request("https://x").loadImage(); QuickLook.present(img)
                Script.setShortcutOutput(args.shortcutParameter ?? args.plainTexts[0]); Script.complete()
                console.log("done"); const d = new DateFormatter(); d.dateFormat = "yyyy"; d.string(new Date()); Keychain.set("a", "b")
                const n = new Notification(); n.title = "t"; n.body = "b"; await n.schedule()
                module.exports = { a: 1 }
                """
                let wsSimGood = ScriptableSim.dryRun(wsGoodCode)
                let wsSimPaste = ScriptableSim.dryRun("Pasteboard.copyText(\"x\")").issues.joined(separator: "|")
                let wsSimTF = ScriptableSim.dryRun("const a = new Alert(); a.addTextField(\"x\"); await a.presentAlert(); const v = a.getTextFieldValue(0)").issues.joined(separator: "|")
                let wsSimFM = ScriptableSim.dryRun("const fm = new FileManager(); fm.readString(\"x\")").issues.joined(separator: "|")
                let wsSimRef = ScriptableSim.dryRun("Clipboard.copy(\"x\")").issues.joined(separator: "|")
                let wsSimSet = ScriptableSim.dryRun("const w = new ListWidget(); w.backgroundColour = new Color(\"#000\"); Script.setWidget(w)").issues.joined(separator: "|")
                let wsSimErr = ScriptableSim.dryRun("throw new Error(\"需要先填密钥\")")
                let wsSimPend = ScriptableSim.dryRun("await new Promise(function (r) {})")
                let wsSimBranch = ScriptableSim.dryRun("const w = new ListWidget(); if (config.runsInWidget) { Script.setWidget(w) } else { w.presentMedium() }")
                let wsLoopT0 = Date()
                let wsSimLoop = await ScriptableSim.simulate("let n = 0; while (true) { n += 1 }")
                let wsLoopSec = Date().timeIntervalSince(wsLoopT0)
                let wsSimA: Bool = wsSimGood.issues.isEmpty && wsSimGood.completed && wsSimBranch.issues.isEmpty && wsSimBranch.completed
                let wsSimB: Bool = wsSimPaste.contains("copyText") && wsSimTF.contains("getTextFieldValue") && wsSimFM.contains("FileManager")
                let wsSimC: Bool = wsSimRef.contains("Clipboard") && wsSimSet.contains("ListWidget.backgroundColour")
                let wsSimD: Bool = wsSimErr.issues.isEmpty && !wsSimErr.completed && wsSimPend.issues.isEmpty && !wsSimPend.completed
                let wsSimE: Bool = wsSimLoop.issues.isEmpty && !wsSimLoop.completed && wsLoopSec < 11
                check("脚本工坊-模拟运行", wsSimA && wsSimB && wsSimC && wsSimD && wsSimE,
                      "good=\(wsSimGood.issues) \(wsSimGood.completed) paste=\(wsSimPaste) tf=\(wsSimTF) fm=\(wsSimFM) ref=\(wsSimRef) set=\(wsSimSet) err=\(wsSimErr.completed) pend=\(wsSimPend.completed) branch=\(wsSimBranch.issues) loop=\(wsSimLoop.completed) \(wsLoopSec)s")

                let wsUsT2 = ScriptStudio.target(id: "userscript")!
                let wsHead = "// ==UserScript==\n// @name T\n// @match https://example.com/*\n// @grant GM_setValue\n// ==/UserScript==\n"
                let wsGMUnknown = ScriptStudio.check(wsUsT2, wsHead + "(function(){ GM_fooBar('a') })()").issues.joined(separator: "|")
                let wsGMMissing = ScriptStudio.check(wsUsT2, wsHead + "(function(){ GM_setValue('a', 1); GM_getValue('a') })()").issues.joined(separator: "|")
                let wsGMDot = ScriptStudio.check(wsUsT2, "// ==UserScript==\n// @name T\n// @match https://example.com/*\n// @grant GM.xmlHttpRequest\n// @connect a.b\n// ==/UserScript==\nGM.xmlHttpRequest({ url: 'https://a.b' })").issues
                check("脚本工坊-油猴接口校验", wsGMUnknown.contains("GM_fooBar") && wsGMMissing.contains("GM_getValue") && !wsGMMissing.contains("GM_setValue") && wsGMDot.isEmpty, "unknown=\(wsGMUnknown) missing=\(wsGMMissing) dot=\(wsGMDot)")

                let wsYes2 = ["给我一个 Python 脚本，统计目录大小", "生成 Scriptable 脚本显示电量", "想要一个油猴脚本隐藏广告"].map { ScriptStudio.wantsTarget($0) != nil }
                let wsNo2 = ["帮我看看这个 python 脚本哪里写错了", "怎么写一个 python 脚本", "python 脚本生成的日志怎么看"].map { ScriptStudio.wantsTarget($0) != nil }
                let wsFollowYes = ["给它加上失败重试", "把输出改成英文", "这个脚本报错了", "去掉脚本里的最后一行"].map { ScriptStudio.isFollowUp($0) }
                let wsFollowNo = ["为什么这个脚本报错", "今天天气怎么样", "帮我写个 Python 脚本加上日志", "把明天的会议改成下午三点"].map { ScriptStudio.isFollowUp($0) }
                let wsUndoYes = ScriptStudio.isUndo("撤销") && ScriptStudio.isUndo("撤销修改") && ScriptStudio.isUndo("改回去")
                let wsUndoNo = !ScriptStudio.isUndo("撤销提醒") && !ScriptStudio.isUndo(String(repeating: "很长", count: 40) + "撤销")
                check("脚本工坊-跟进修改识别", !wsYes2.contains(false) && !wsNo2.contains(true) && !wsFollowYes.contains(false) && !wsFollowNo.contains(true) && wsUndoYes && wsUndoNo,
                      "yes2=\(wsYes2) no2=\(wsNo2) fy=\(wsFollowYes) fn=\(wsFollowNo) undo=\(wsUndoYes) \(wsUndoNo)")

                // 油猴网页试运行：网址匹配、结果解释（纯逻辑），再在真正的网页引擎里跑几份脚本
                func wsURL(_ s: String) -> URL { URL(string: s)! }
                let wsCov1: Bool = UserscriptSim.covers(["https://example.com/*"], wsURL("https://example.com/a?b=1#c"))
                let wsCov2: Bool = UserscriptSim.covers(["*://*.example.com/*"], wsURL("http://news.example.com/x")) && UserscriptSim.covers(["*://*.example.com/*"], wsURL("https://example.com/"))
                let wsCov3: Bool = !UserscriptSim.covers(["*://*.example.com/*"], wsURL("https://evilexample.com/")) && !UserscriptSim.covers(["https://example.com/path/*"], wsURL("https://example.com/other"))
                let wsCov4: Bool = UserscriptSim.covers(["https://example.com/"], wsURL("https://example.com")) && UserscriptSim.covers(["<all_urls>"], wsURL("https://a.b/c"))
                let wsPU1 = UserscriptSim.pageURL(spec: "给 https://example.com/list 加个按钮", code: "")?.absoluteString ?? "nil"
                let wsPU2 = UserscriptSim.pageURL(spec: "加按钮", code: "// ==UserScript==\n// @match https://*.zhihu.com/question/*\n// ==/UserScript==")?.absoluteString ?? "nil"
                let wsPU3 = UserscriptSim.pageURL(spec: "", code: "// @match *://news.ycombinator.com/*")?.absoluteString ?? "nil"
                let wsPU4 = UserscriptSim.pageURL(spec: "看 http://10.0.0.1/ 和 https://192.168.1.1/x", code: "// @match http://localhost:8080/*\n// @match https://localhost/*")
                let wsPUOK: Bool = wsPU1 == "https://example.com/list" && wsPU2 == "https://zhihu.com/question/" && wsPU3 == "https://news.ycombinator.com/" && wsPU4 == nil
                check("脚本工坊-油猴网址匹配", wsCov1 && wsCov2 && wsCov3 && wsCov4 && wsPUOK, "cov=\(wsCov1) \(wsCov2) \(wsCov3) \(wsCov4) pu=\(wsPU1) \(wsPU2) \(wsPU3) \(String(describing: wsPU4))")

                let wsJ1 = "{\"errs\":[{\"k\":\"sync\",\"n\":\"ReferenceError\",\"m\":\"Can't find variable: foo\",\"f\":\"\"}],\"els\":100,\"ran\":1}"
                let wsJ2 = "{\"errs\":[{\"k\":\"async\",\"n\":\"ReferenceError\",\"m\":\"Can't find variable: pageBug\",\"f\":\"https://example.com/p.js\"}],\"els\":100,\"ran\":1}"
                let wsJ3 = "{\"errs\":[],\"sel\":{\".a-b\":[0,2]},\"hint\":{\".a-b\":[\".a-title\"]},\"els\":100,\"ran\":1,\"muts\":3}"
                let wsJ4 = "{\"errs\":[{\"k\":\"sync\",\"n\":\"TypeError\",\"m\":\"null is not an object (evaluating 'x.y')\",\"f\":\"\"}],\"els\":100,\"ran\":1}"
                let wsJ5 = "{\"errs\":[{\"k\":\"sync\",\"n\":\"ReferenceError\",\"m\":\"Can't find variable: $\",\"f\":\"\"}],\"els\":100,\"ran\":1}"
                let wsJ6 = "{\"errs\":[{\"k\":\"sync\",\"n\":\"Error\",\"m\":\"脚本循环太久，已中止（可能有死循环）\",\"f\":\"\"}],\"els\":100,\"ran\":1}"
                let wsI1 = UserscriptSim.interpret(wsJ1, code: "foo()", blank: false)
                let wsI2 = UserscriptSim.interpret(wsJ2, code: "doIt()", blank: false)
                let wsI3 = UserscriptSim.interpret(wsJ3, code: "q('.a-b')", blank: false)
                let wsI3b = UserscriptSim.interpret(wsJ3, code: "q('.a-b')", blank: true)
                let wsI4 = UserscriptSim.interpret(wsJ4, code: "x.y", blank: false)
                let wsI4b = UserscriptSim.interpret(wsJ4, code: "x.y", blank: true)
                let wsI5 = UserscriptSim.interpret(wsJ5, code: "$('a')", blank: false)
                let wsI5b = UserscriptSim.interpret(wsJ5, code: "// @require https://x/jquery.js\n$('a')", blank: false)
                let wsI5c = UserscriptSim.interpret(wsJ5, code: "$('a')", blank: true)
                let wsI6 = UserscriptSim.interpret(wsJ6, code: "while(1){}", blank: false)
                let wsI7 = UserscriptSim.interpret("null", code: "x", blank: false)
                let wsI8 = UserscriptSim.interpret("{\"errs\":[],\"els\":100,\"ran\":1,\"muts\":0,\"net\":[\"https://api.a.b/x\"]}", code: "x", blocked: 1, blank: false)
                let wsIA: Bool = wsI1.issues.joined().contains("foo") && wsI2.issues.isEmpty && wsI2.soft.isEmpty
                let wsIB: Bool = wsI3.issues.isEmpty && wsI3.soft.joined().contains(".a-title") && wsI3b.soft.isEmpty
                let wsIC: Bool = wsI4.issues.joined().contains("TypeError") && wsI4b.issues.isEmpty
                let wsID: Bool = wsI5.issues.joined().contains("@require") && wsI5b.issues.isEmpty && wsI5c.issues.isEmpty && !wsI5c.soft.isEmpty
                let wsIE: Bool = wsI6.issues.joined().contains("死循环") && !wsI7.issues.isEmpty
                let wsIF: Bool = wsI8.notes.joined().contains("api.a.b") && wsI8.notes.joined().contains("跳转")
                check("脚本工坊-油猴试运行解析", wsIA && wsIB && wsIC && wsID && wsIE && wsIF,
                      "i1=\(wsI1.issues) i2=\(wsI2.issues) i3=\(wsI3.issues)/\(wsI3.soft)/\(wsI3b.soft) i4=\(wsI4.issues)/\(wsI4b.issues) i5=\(wsI5.issues)/\(wsI5b.issues)/\(wsI5c.soft) i6=\(wsI6.issues) i7=\(wsI7.issues) i8=\(wsI8.notes)")

                let wsRows = (1...80).map { "<li class=\"item-title\">T\($0)</li>" }.joined()
                let wsPage = "<!doctype html><html><head><title>t</title></head><body><ul id=\"list\">\(wsRows)</ul><script>setTimeout(function(){ pageBugFn() }, 250)</script></body></html>"
                let wsHeadU = "// ==UserScript==\n// @name T\n// @match https://example.com/*\n// @grant GM_addStyle\n// @grant GM_setValue\n// @grant GM_getValue\n// ==/UserScript==\n"
                func wsSimU(_ body: String) async -> UserscriptSim.Report {
                    await UserscriptSim.simulate(wsHeadU + "(function(){'use strict';" + body + "})();", spec: "", html: wsPage, base: wsURL("https://example.com/list"), settle: 0.8)
                }
                // 六份脚本同时跑（各自一个网页引擎），整体耗时只算最慢的一份
                async let wsGoodT = wsSimU("GM_addStyle('.item-title{color:red}'); document.querySelectorAll('.item-title').forEach(function(e){ e.textContent += '!'; }); GM_setValue('a', 1); GM_getValue('a');")
                async let wsRefT = wsSimU("undefinedFn();")
                async let wsNullT = wsSimU("document.querySelector('.nope').textContent = 'x';")
                async let wsAsyncT = wsSimU("setTimeout(function(){ laterUndefinedFn(); }, 50);")
                async let wsMissT = wsSimU("document.querySelectorAll('.item-name').forEach(function(e){});")
                async let wsLoopT = wsSimU("while (true) { var z = 1; }")
                async let wsDlgT = wsSimU("alert('x'); confirm('y'); prompt('z'); GM_setValue('a', 1); setTimeout(function(){ location.href = 'https://example.org/'; }, 30);")
                let wsWGood = await wsGoodT
                let wsWRef = await wsRefT
                let wsWNull = await wsNullT
                let wsWAsync = await wsAsyncT
                let wsWMiss = await wsMissT
                let wsWLoop = await wsLoopT
                let wsWDlg = await wsDlgT
                let wsWA: Bool = wsWGood.issues.isEmpty && wsWGood.soft.isEmpty && wsWGood.ran && wsWGood.real
                let wsWB: Bool = wsWRef.issues.joined().contains("undefinedFn") && wsWNull.issues.joined().contains("TypeError")
                let wsWC: Bool = wsWAsync.issues.joined().contains("laterUndefinedFn")
                let wsWD: Bool = wsWMiss.issues.isEmpty && wsWMiss.soft.joined().contains(".item-title")
                let wsWE: Bool = wsWLoop.issues.joined().contains("死循环")
                check("脚本工坊-油猴网页-正常与报错", wsWA && wsWB, "good=\(wsWGood.issues)/\(wsWGood.soft) ran=\(wsWGood.ran) real=\(wsWGood.real) ref=\(wsWRef.issues.count) null=\(wsWNull.issues.count)")
                check("脚本工坊-油猴网页-异步报错", wsWC, "issues=\(wsWAsync.issues) raw=\(wsWAsync.raw.prefix(150))")
                check("脚本工坊-油猴网页-选择器提示", wsWD, "issues=\(wsWMiss.issues) soft=\(wsWMiss.soft) raw=\(wsWMiss.raw.prefix(120))")
                check("脚本工坊-油猴网页-死循环", wsWE, "issues=\(wsWLoop.issues) raw=\(wsWLoop.raw.prefix(150))")
                check("脚本工坊-油猴弹窗与跳转", wsWDlg.issues.isEmpty && wsWDlg.ran && wsWDlg.notes.joined().contains("跳转"), "issues=\(wsWDlg.issues) ran=\(wsWDlg.ran) notes=\(wsWDlg.notes)")

                // 油猴接口数据试跑：GM_xmlhttpRequest / GM.xmlHttpRequest 的 GET 请求取回真实数据（这里用桩）再触发回调；回调里字段路径写错会被抓出来
                let wsNStub: ScriptableSim.Fetcher = { u in
                    if u.hasPrefix("https://api.stub.dev/ok") { return ScriptableSim.Resp(status: 200, text: "{\"items\":[{\"title\":\"a\"}],\"total\":1}") }
                    if u.hasPrefix("https://api.stub.dev/gone") { return ScriptableSim.Resp(status: 404, text: "{}") }
                    return nil
                }
                let wsNHead = "// ==UserScript==\n// @name N\n// @match https://example.com/*\n// @grant GM_xmlhttpRequest\n// @grant GM.xmlHttpRequest\n// @connect api.stub.dev\n// ==/UserScript==\n"
                func wsSimN(_ body: String) async -> UserscriptSim.Report {
                    await UserscriptSim.simulate(wsNHead + "(function(){'use strict';" + body + "})();", spec: "", html: wsPage, base: wsURL("https://example.com/list"), settle: 0.8, fetch: wsNStub)
                }
                async let wsNGoodT = wsSimN("GM_xmlhttpRequest({method: 'GET', url: 'https://api.stub.dev/ok?q=1', onload: function (r) { var d = JSON.parse(r.responseText); document.body.setAttribute('data-n', String(d.items.length)); }});")
                async let wsNPromT = wsSimN("GM.xmlHttpRequest({url: 'https://api.stub.dev/ok', responseType: 'json'}).then(function (r) { document.body.setAttribute('data-t', r.response.items[0].title); });")
                async let wsNBadT = wsSimN("GM_xmlhttpRequest({url: 'https://api.stub.dev/ok', onload: function (r) { var d = JSON.parse(r.responseText); document.body.setAttribute('data-n', String(d.data.items.length)); }});")
                async let wsNNoneT = wsSimN("var cb = function (r) { JSON.parse(r.responseText).zz.yy; }; GM_xmlhttpRequest({method: 'POST', url: 'https://api.stub.dev/ok', data: 'x', onload: cb}); GM_xmlhttpRequest({url: 'https://api.stub.dev/gone', onload: cb}); GM_xmlhttpRequest({url: 'https://api.stub.dev/ok', headers: {Authorization: 'Bearer x'}, onload: cb});")
                let wsNGood = await wsNGoodT
                let wsNProm = await wsNPromT
                let wsNBad = await wsNBadT
                let wsNNone = await wsNNoneT
                let wsNA: Bool = wsNGood.issues.isEmpty && wsNGood.soft.isEmpty && wsNGood.netOK && wsNGood.fetched == ["https://api.stub.dev/ok"]
                let wsNB: Bool = wsNProm.issues.isEmpty && wsNProm.soft.isEmpty && wsNProm.netOK
                let wsNBSoft: String = wsNBad.soft.joined()
                let wsNC1: Bool = wsNBad.issues.isEmpty && !wsNBad.netOK
                let wsNC2: Bool = wsNBSoft.contains("接口回调里报错") && wsNBSoft.contains("items")
                let wsND: Bool = wsNNone.issues.isEmpty && wsNNone.soft.isEmpty && wsNNone.fetched.isEmpty && !wsNNone.netOK
                check("脚本工坊-油猴接口数据试跑", wsNA && wsNB && wsNC1 && wsNC2 && wsND,
                      "good=\(wsNGood.issues)/\(wsNGood.soft)/\(wsNGood.netOK)/\(wsNGood.fetched) prom=\(wsNProm.issues)/\(wsNProm.soft)/\(wsNProm.netOK) bad=\(wsNBad.issues)/\(wsNBSoft.prefix(100))/\(wsNBad.netOK) none=\(wsNNone.issues)/\(wsNNone.soft)/\(wsNNone.fetched) raw=\(wsNGood.raw.prefix(120))")

                // 接口地址可达性：取网址（跳过注释、占位、命名空间、用户自己给的网址）+ 判定（用桩，不依赖网络）
                let wsLCode = """
                // 文档见 https://docs.real-api.dev/guide
                const A = "https://api.open-meteo.com/v1/forecast?latitude=1"
                const B = `https://nohost-xyz-123.dev/v1/items/${id}`
                url = "https://api.fake-thing.io/v2/list"
                ns = "http://www.w3.org/2000/svg"
                const E = "https://example.com/x"
                const F = "https://your-api.com/x"
                const G = "https://user-supplied.org/page"
                """
                let wsLC = ScriptLinks.extract(wsLCode, spec: "看看 https://user-supplied.org/page")
                let wsLHosts = wsLC.map { $0.url.host ?? "" }
                let wsLFull = wsLC.map { $0.full }
                let wsLExtract: Bool = wsLHosts == ["api.open-meteo.com", "nohost-xyz-123.dev", "api.fake-thing.io"] && wsLFull == [true, false, true]
                let wsLStub: @Sendable (URL) async -> ScriptLinks.Probe = { u in
                    if u.host == "nohost-xyz-123.dev" { return .noHost }
                    if u.host == "api.fake-thing.io" { return .status(404) }
                    return .status(200)
                }
                let wsLR = await ScriptLinks.check(wsLCode, spec: "看看 https://user-supplied.org/page", probe: wsLStub)
                let wsLRPost = await ScriptLinks.check(wsLCode + "\nfetch(u, {method: 'POST'})", spec: "看看 https://user-supplied.org/page", probe: wsLStub)
                let wsLOffline = await ScriptLinks.check(wsLCode, spec: "", probe: { _ in .unknown })
                let wsLAll = await ScriptLinks.check("const A = \"https://api.open-meteo.com/v1/forecast\"", spec: "", probe: { _ in .status(200) })
                let wsLJudge: Bool = wsLR.issues.count == 1 && wsLR.issues.joined().contains("nohost-xyz-123.dev") && wsLR.soft.count == 1 && wsLR.soft.joined().contains("404") && !wsLR.allOK
                let wsLPost: Bool = wsLRPost.issues.count == 1 && wsLRPost.soft.isEmpty
                let wsLNet: Bool = wsLOffline.issues.isEmpty && wsLOffline.soft.isEmpty && wsLOffline.conclusive == 0 && wsLAll.allOK
                let wsLWrite: Bool = ScriptLinks.writesData("curl -X POST https://a.b/c -d x") && !ScriptLinks.writesData("curl -s https://a.b/c | jq .")
                check("脚本工坊-接口地址检查", wsLExtract && wsLJudge && wsLPost && wsLNet && wsLWrite,
                      "hosts=\(wsLHosts) full=\(wsLFull) issues=\(wsLR.issues.count) soft=\(wsLR.soft.count) post=\(wsLRPost.issues.count)/\(wsLRPost.soft.count) off=\(wsLOffline.conclusive) all=\(wsLAll.allOK) w=\(wsLWrite)")

                // 真实数据试跑：Request 接到真实接口（这里用桩，不联网）。字段路径写错会被抓出来；404、POST、带凭据、没有 Request 都退回占位，不误报
                let wsRStub: ScriptableSim.Fetcher = { u in
                    if u.hasPrefix("https://api.stub.dev/ok") { return ScriptableSim.Resp(status: 200, text: "{\"items\":[{\"title\":\"a\",\"id\":1}],\"total\":1}") }
                    if u.hasPrefix("https://api.stub.dev/gone") { return ScriptableSim.Resp(status: 404, text: "{}") }
                    return nil
                }
                let wsRHead: String = "const r = new Request(\"https://api.stub.dev/ok\"); "
                let wsRGood = ScriptableSim.dryRun(wsRHead + "const d = await r.loadJSON(); if (r.response.statusCode !== 200) { const z = d.none.x }; const t = d.items.map(function (i) { return i.title }); const w = new ListWidget(); w.addText(String(d.total)); Script.setWidget(w)", fetch: wsRStub)
                let wsRBadCode: String = wsRHead + "const d = await r.loadJSON(); const t = d.data.items.map(function (i) { return i.title })"
                let wsRBad = ScriptableSim.dryRun(wsRBadCode, fetch: wsRStub)
                let wsRStr = ScriptableSim.dryRun(wsRHead + "const s = await r.loadString(); const d = JSON.parse(s); const t = d.list[0].title", fetch: wsRStub)
                let wsR404 = ScriptableSim.dryRun("const r = new Request(\"https://api.stub.dev/gone\"); const d = await r.loadJSON(); const t = d.data.items.length", fetch: wsRStub)
                let wsRPost = ScriptableSim.dryRun(wsRHead + "r.method = \"POST\"; const d = await r.loadJSON(); const t = d.data.items.length", fetch: wsRStub)
                let wsRAuth = ScriptableSim.dryRun(wsRHead + "r.headers = { Authorization: \"Bearer x\" }; const d = await r.loadJSON(); const t = d.data.items.length", fetch: wsRStub)
                let wsRNone = ScriptableSim.dryRun("const d = { a: 1 }; const t = d.b.c", fetch: wsRStub)
                let wsROff = ScriptableSim.dryRun(wsRBadCode)
                let wsRA: Bool = wsRGood.issues.isEmpty && wsRGood.soft.isEmpty && wsRGood.verified && wsRGood.real == ["https://api.stub.dev/ok"]
                let wsRBSoft: String = wsRBad.soft.joined()
                let wsRB: Bool = wsRBad.issues.isEmpty && wsRBad.soft.count == 1 && wsRBSoft.contains("真实接口") && wsRBSoft.contains("items") && !wsRBad.verified
                let wsRC: Bool = wsRStr.soft.count == 1 && wsRStr.real.count == 1 && !wsRStr.verified
                let wsRD1: Bool = wsR404.soft.isEmpty && wsR404.real.isEmpty && !wsR404.verified
                let wsRD2: Bool = wsRPost.soft.isEmpty && wsRPost.real.isEmpty && wsRAuth.soft.isEmpty && wsRAuth.real.isEmpty
                let wsRD3: Bool = wsRNone.soft.isEmpty && wsRNone.real.isEmpty && wsROff.soft.isEmpty && wsROff.real.isEmpty
                check("脚本工坊-真实数据试跑", wsRA && wsRB && wsRC && wsRD1 && wsRD2 && wsRD3,
                      "good=\(wsRGood.soft)/\(wsRGood.verified)/\(wsRGood.real) bad=\(wsRBad.soft.count)/\(wsRBSoft.prefix(120)) str=\(wsRStr.soft.count)/\(wsRStr.real.count) 404=\(wsR404.soft.count)/\(wsR404.real.count) post=\(wsRPost.real.count) auth=\(wsRAuth.real.count) none=\(wsRNone.real.count) off=\(wsROff.real.count)")
                let wsRK1: Bool = ScriptableSim.hasSecretParam(URL(string: "https://a.b/x?apikey=1")!) && ScriptableSim.hasSecretParam(URL(string: "https://a.b/x?access_token=z")!)
                let wsRK2: Bool = !ScriptableSim.hasSecretParam(URL(string: "https://a.b/x?q=1&keyword=x&lat=2")!)
                let wsRL1: Bool = ScriptableSim.liveFetch("http://api.real-thing.dev/x") == nil && ScriptableSim.liveFetch("https://localhost/x") == nil
                let wsRL2: Bool = ScriptableSim.liveFetch("https://your-api.com/x") == nil && ScriptableSim.liveFetch("https://api.real-thing.dev/x?key=1") == nil
                check("脚本工坊-真实取数规则", wsRK1 && wsRK2 && wsRL1 && wsRL2, "k=\(wsRK1)/\(wsRK2) l=\(wsRL1)/\(wsRL2)")
            }
        }
        // 邮箱整理：主题收纳 + 整理建议（纯本机规则，星标/重要联系人/待处理的永远不进建议）
        do {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            func mrow(_ id: Int, _ addr: String, _ subject: String, cat: String = "info", unread: Int = 0, flagged: Int = 0, days: Double = 0, snippet: String = "") -> Row {
                var r: Row = [:]
                r["id"] = Int64(id)
                r["from_addr"] = addr
                r["from_name"] = ""
                r["subject"] = subject
                r["snippet"] = snippet
                r["cat"] = cat
                r["unread"] = Int64(unread)
                r["flagged"] = Int64(flagged)
                r["ts"] = now.timeIntervalSince1970 - days * 86_400
                return r
            }
            var mrows: [Row] = []
            for i in 1...3 { mrows.append(mrow(i, "news@a.com", "本周特惠 \(i)", cat: "promo", unread: 1, days: 2)) }
            mrows.append(mrow(4, "sms@bank.com", "登录提醒", cat: "notice", days: 3, snippet: "您的验证码：482913，5分钟内有效"))
            mrows.append(mrow(5, "sms@bank.com", "Your verification code is 111222", cat: "notice", days: 0))
            mrows.append(mrow(6, "sys@b.com", "系统通知 A", cat: "notice", days: 10))
            mrows.append(mrow(7, "sys@b.com", "系统通知 B", cat: "notice", days: 12))
            for i in 8...10 { mrows.append(mrow(i, "old\(i)@x.com", "往年的信 \(i)", days: 40)) }
            for i in 11...14 { mrows.append(mrow(i, "digest@c.com", "每日摘要 \(i)", unread: 1, days: 1)) }
            mrows.append(mrow(15, "news@a.com", "星标的优惠", cat: "promo", flagged: 1, days: 2))
            mrows.append(mrow(16, "vip@d.com", "重要联系人的广告", cat: "promo", days: 2))
            mrows.append(mrow(17, "boss@e.com", "马上回复", cat: "urgent", unread: 1, days: 50))
            mrows.append(mrow(18, "boss@e.com", "上次的事", cat: "reply", days: 60))
            let tdSg = MailTidy.suggestions(mrows, vips: ["vip@d.com"], now: now)
            func tdIDs(_ k: MailTidy.Suggestion.Kind) -> [Int]? { tdSg.first(where: { $0.kind == k })?.ids.sorted() }
            let tdA: Bool = tdSg.map { $0.kind.rawValue } == ["promo", "code", "notice", "old", "sender"]
            let tdB1: Bool = tdIDs(.promo) == [1, 2, 3]
            let tdB2: Bool = tdIDs(.code) == [4]
            let tdB3: Bool = tdIDs(.notice) == [6, 7]
            let tdC1: Bool = tdIDs(.old) == [8, 9, 10]
            let tdC2: Bool = tdIDs(.sender) == [11, 12, 13, 14]
            let tdD1: Bool = tdSg.first(where: { $0.kind == .sender })?.sender == "digest@c.com"
            let tdD2: Bool = MailTidy.total(tdSg) == 13
            let tdE1: Bool = MailTidy.bulkIDs(tdSg).sorted() == [1, 2, 3, 6, 7, 8, 9, 10]
            let tdE2: Bool = tdSg.first(where: { $0.kind == .code })?.action == "trash"
            let tdAll = Set(tdSg.flatMap { $0.ids })
            let tdF: Bool = tdAll.isDisjoint(with: [5, 15, 16, 17, 18])
            let tdB: Bool = tdB1 && tdB2 && tdB3
            let tdC: Bool = tdC1 && tdC2
            let tdD: Bool = tdD1 && tdD2
            let tdE: Bool = tdE1 && tdE2
            check("邮箱整理-建议", tdA && tdB && tdC && tdD && tdE && tdF, "kinds=\(tdSg.map { $0.kind.rawValue }) total=\(MailTidy.total(tdSg)) bulk=\(MailTidy.bulkIDs(tdSg).sorted()) safe=\(tdF)")

            func tpc(_ subject: String, _ snippet: String = "") -> MailTidy.Topic? { MailTidy.topic(subject: subject, snippet: snippet) }
            let tp1a: Bool = tpc("您的快递已签收") == .parcel
            let tp1b: Bool = tpc("您的订单已发货") == .parcel
            let tp1: Bool = tp1a && tp1b
            let tp2a: Bool = tpc("Invoice #123 for December") == .bill
            let tp2b: Bool = tpc("酒店订单确认") == .trip
            let tp2: Bool = tp2a && tp2b
            let tp3a: Bool = tpc("Your flight itinerary to Tokyo") == .trip
            let tp3b: Bool = tpc("Invitation: Weekly sync @ Mon") == .meeting
            let tp3: Bool = tp3a && tp3b
            let tp4a: Bool = tpc("Your verification code is 482913") == .code
            let tp4b: Bool = tpc("登录提醒", "您的验证码：123456") == .code
            let tp4: Bool = tp4a && tp4b
            let tp5a: Bool = tpc("Weekly update", "just some news") == nil
            let tp5b: Bool = MailTidy.topic(mrow(99, "a@b.com", "酒店特惠", cat: "promo")) == nil
            let tp5: Bool = tp5a && tp5b
            check("邮箱整理-主题收纳", tp1 && tp2 && tp3 && tp4 && tp5, "p=\(tp1)/\(tp2)/\(tp3)/\(tp4)/\(tp5)")

            Mail.setAutoArchive("Auto@Test.com", true)
            let auOn: Bool = Mail.isAutoArchive("auto@test.com") && Mail.autoArchive.contains("auto@test.com")
            Mail.setAutoArchive("auto@test.com", false)
            let auOff: Bool = !Mail.isAutoArchive("AUTO@test.com")
            check("邮箱整理-自动归档名单", auOn && auOff, "on=\(auOn) off=\(auOff)")

            // 内容分类：安全提醒 / 开发协作 / 社交 / 金融 + 发件人域名；topicKey 与存库的主题优先
            func tpf(_ subject: String, _ from: String, _ snippet: String = "") -> MailTidy.Topic? { MailTidy.topic(subject: subject, snippet: snippet, from: from) }
            let ct1: Bool = tpf("Security alert: new sign-in to your account", "no-reply@accounts.example.com") == .security
            let ct2: Bool = tpf("[repo] Run failed: CI", "noreply@github.com") == .dev
            let ct3: Bool = tpf("Alice 关注了你", "x@mail.weibo.com") == .social
            let ct4: Bool = tpf("您的信用卡交易提醒", "service@example.com") == .finance
            let ct5: Bool = tpf("Hello", "service@paypal.com") == .finance
            let ct6: Bool = tpf("Hello", "someone@example.com") == nil
            var ctRow: Row = mrow(97, "a@b.com", "Hello", cat: "info")
            let ct7: Bool = MailTidy.topic(ctRow) == nil
            ctRow["topic"] = "dev"
            let ct8: Bool = MailTidy.topic(ctRow) == .dev
            let ct9: Bool = MailTidy.topicKey(subject: "快递到了", snippet: "") == "parcel" && MailTidy.topicKey(subject: "Weekly update", snippet: "") == "-"
            let ct10: Bool = MailTidy.Topic.byKey("security") == .security && MailTidy.Topic.byKey("-") == nil
            let ct11: Bool = MailTidy.Topic.allCases.allSatisfy { $0.rawValue >= 5 && $0.rawValue < MailGroups.tagBase }
            check("邮箱-内容分类", ct1 && ct2 && ct3 && ct4 && ct5 && ct6 && ct7 && ct8 && ct9 && ct10 && ct11,
                  "\(ct1)/\(ct2)/\(ct3)/\(ct4)/\(ct5)/\(ct6)/\(ct7)/\(ct8)/\(ct9)/\(ct10)/\(ct11)")

            // 正文里的退订链接
            let ul1: Bool = MailMIME.unsubLink(htmls: ["<p>Hi</p><a href=\"https://news.example.com/u/abc\">Unsubscribe</a>"], texts: []) == "https://news.example.com/u/abc"
            let ul2: Bool = MailMIME.unsubLink(htmls: ["<a href=\"https://x.example.com/home\">Home</a>"], texts: []).isEmpty
            let ul3: Bool = MailMIME.unsubLink(htmls: ["<a href=\"http://x.example.com/unsub\">取消订阅</a>"], texts: []).isEmpty
            let ul4: Bool = MailMIME.unsubLink(htmls: ["<a href=\"https://x.example.com/p?id=1\"><b>退订</b></a>"], texts: []) == "https://x.example.com/p?id=1"
            let ul5: Bool = MailMIME.unsubLink(htmls: [], texts: ["Hello\nTo unsubscribe click https://x.example.com/out?id=9\nBye"]) == "https://x.example.com/out?id=9"
            check("邮箱-正文退订链接", ul1 && ul2 && ul3 && ul4 && ul5, "\(ul1)/\(ul2)/\(ul3)/\(ul4)/\(ul5)")

            // 退订方式与安全：一键退订只发给公网 https；验证失败的发件人不退订
            let us1: Bool = MailSubs.authBad("mx; dkim=fail header.d=x.com; spf=pass") && !MailSubs.authBad("dkim=pass; spf=pass; dmarc=pass") && !MailSubs.authBad("")
            let us2: Bool = MailSubs.safeHost(URL(string: "https://u.example.com/unsub?id=1")!) && !MailSubs.safeHost(URL(string: "http://example.com/u")!)
            let us3: Bool = !MailSubs.safeHost(URL(string: "https://localhost/x")!) && !MailSubs.safeHost(URL(string: "https://192.168.1.1/x")!) && !MailSubs.safeHost(URL(string: "https://intranet/x")!)
            let us4: Bool = !MailSubs.safeHost(URL(string: "https://example.com:8443/x")!) && !MailSubs.safeHost(URL(string: "https://user:pw@example.com/x")!)
            let hdr = "<https://u.example.com/unsub?id=1>, <mailto:unsub@example.com?subject=remove>"
            let ut = Mail.unsubTarget(header: hdr, post: true)
            let us5a: Bool = ut?.https?.host == "u.example.com"
            let us5b: Bool = ut?.mail == "unsub@example.com"
            let us5c: Bool = ut?.subject == "remove"
            let us5d: Bool = ut?.oneClick == true
            let us5: Bool = us5a && us5b && us5c && us5d
            let us6: Bool = MailSubs.methodOf(header: hdr, post: true, link: "") == "oneclick"
            let us7: Bool = MailSubs.methodOf(header: "<mailto:a@b.com>", post: false, link: "") == "mail"
            let us8: Bool = MailSubs.methodOf(header: "", post: false, link: "https://x.example.com/u") == "web"
            let us9: Bool = MailSubs.methodOf(header: "", post: false, link: "") == "none"
            let us10: Bool = MailSubs.methodOf(header: "<https://127.0.0.1/u>", post: true, link: "") == "web"
            check("邮箱-退订安全", us1 && us2 && us3 && us4 && us5 && us6 && us7 && us8 && us9 && us10,
                  "\(us1)/\(us2)/\(us3)/\(us4)/\(us5)/\(us6)/\(us7)/\(us8)/\(us9)/\(us10)")

            // 订阅管理：按发件人合并，排除重要联系人，退订满一周后仍来信的标出来
            func srow(_ id: Int, _ addr: String, cat: String = "promo", days: Double, unsub: String = "") -> Row {
                var r = mrow(id, addr, "特惠 \(id)", cat: cat, days: days)
                r["unsub"] = unsub
                r["unsub_post"] = Int64(0)
                r["body_link"] = ""
                r["authbad"] = Int64(0)
                return r
            }
            var sbRows: [Row] = []
            for i in 1...3 { sbRows.append(srow(i, "shop@a.com", days: Double(i), unsub: "<mailto:u@a.com>")) }
            sbRows.append(srow(4, "vip@d.com", days: 1))
            sbRows.append(srow(5, "plain@e.com", cat: "info", days: 1))
            sbRows.append(srow(6, "news@f.com", cat: "info", days: 2, unsub: "<https://f.com/u>"))
            let sbList = MailSubs.senders(sbRows, vips: ["vip@d.com"], now: now)
            let sb1: Bool = sbList.map { $0.addr } == ["shop@a.com", "news@f.com"]
            let sb2a: Bool = sbList.first?.ids.count == 3
            let sb2b: Bool = sbList.first?.recent == 3
            let sb2c: Bool = sbList.first?.method == "mail"
            let sb2: Bool = sb2a && sb2b && sb2c
            let sb3: Bool = sbList.last?.method == "web"
            var spRows: [Row] = []
            for i in 7...9 {
                var r = srow(i, "spam@g.com", days: Double(i - 6), unsub: "<mailto:u@g.com>")
                r["unread"] = Int64(1)
                spRows.append(r)
            }
            let spList = MailSubs.senders(spRows, vips: [], now: now)
            let sb4: Bool = spList.first?.neverRead == true && sbList.first?.neverRead == false
            let sbDesc: String = sbList.map { $0.addr + ":" + $0.method }.joined(separator: ",")
            check("邮箱-订阅管理", sb1 && sb2 && sb3 && sb4, sbDesc + " never=\(sb4)")

            // 可疑链接：显示的网址和实际指向不一致才算；「点击这里」、同一网站的追踪域名、常见投递服务不算
            func lk(_ href: String, _ label: String) -> [String] { MailMIME.suspiciousLinks(htmls: ["<p><a href=\"\(href)\">\(label)</a></p>"]) }
            let lw1: Bool = lk("https://evil.xyz/login", "https://www.paypal.com/security") == ["www.paypal.com → evil.xyz"]
            let lw2: Bool = lk("https://click.paypal.com/x", "www.paypal.com").isEmpty
            let lw3: Bool = lk("https://x.list-manage.com/track?u=1", "www.brand.com").isEmpty
            let lw4: Bool = lk("https://x.example.com/a", "点击这里").isEmpty && lk("https://x.example.com/a", "View in browser").isEmpty
            let lw5: Bool = lk("http://192.168.4.5/login", "www.bank.com/login").count == 1
            let lw6: Bool = lk("https://paypal.com@evil.xyz/x", "paypal.com") == ["paypal.com → evil.xyz"]
            let lw7: Bool = lk("https://shop.example.co.uk/x", "example.co.uk").isEmpty
            let lw8: Bool = MailMIME.regDomain("a.b.example.co.uk") == "example.co.uk" && MailMIME.regDomain("mail.google.com") == "google.com"
            check("邮箱-可疑链接", lw1 && lw2 && lw3 && lw4 && lw5 && lw6 && lw7 && lw8, "\(lw1)/\(lw2)/\(lw3)/\(lw4)/\(lw5)/\(lw6)/\(lw7)/\(lw8)")

            // 自定义分组：规则与优先级
            let gdA = MailGroupDef(id: 1, name: "工作", icon: "briefcase", kws: ["合同"], senders: ["boss@corp.com", "@partner.com"], hint: "")
            let gdB = MailGroupDef(id: 2, name: "学习", icon: "graduationcap", kws: ["课程", "exam"], senders: [], hint: "")
            let gds = [gdA, gdB]
            let gm1: Bool = MailGroups.match(gds, addr: "boss@corp.com", name: "", subject: "课程表", body: "") == 1
            let gm2: Bool = MailGroups.match(gds, addr: "x@y.com", name: "", subject: "课程安排", body: "") == 2
            let gm3: Bool = MailGroups.match(gds, addr: "x@y.com", name: "", subject: "hi", body: "请查看合同") == 1
            let gm4: Bool = MailGroups.match(gds, addr: "x@y.com", name: "", subject: "hi", body: "nothing") == 0
            let gm5: Bool = MailGroups.match(gds, addr: "a@mail.partner.com", name: "", subject: "hi", body: "") == 1
            let gm6: Bool = MailGroups.match(gds, addr: "a@notpartner.com", name: "", subject: "hi", body: "") == 0
            let gm7: Bool = MailGroups.match(gds, addr: "x@y.com", name: "", subject: "Final EXAM date", body: "") == 2
            let gm8: Bool = MailGroups.match([], addr: "boss@corp.com", name: "", subject: "合同", body: "") == 0
            let gn1: Bool = MailGroups.normSender("Bob <Bob@Corp.com>") == "bob@corp.com" && MailGroups.normSender("@Corp.com") == "@corp.com"
            let gn2: Bool = MailGroups.normSender("corp.com") == "@corp.com" && MailGroups.normSender("hello").isEmpty && MailGroups.normSender("a b@c.com").isEmpty
            let gk: Bool = MailGroups.cleanKeywords(["项目", "项目", " a ", "Deadline", "deadline"]) == ["项目", "Deadline"]
            check("邮箱-分组规则", gm1 && gm2 && gm3 && gm4 && gm5 && gm6 && gm7 && gm8 && gn1 && gn2 && gk,
                  "\(gm1)/\(gm2)/\(gm3)/\(gm4)/\(gm5)/\(gm6)/\(gm7)/\(gm8)/\(gn1)/\(gn2)/\(gk)")

            // 自定义分组：存取、手动放入（记住发件人）、规则不覆盖手动、删除分组后邮件回到收件箱
            let gid = MailGroups.save(MailGroupDef(id: 0, name: "自测分组", icon: "star", kws: ["自测关键词"], senders: [], hint: ""))
            let gSaved: MailGroupDef? = MailGroups.all().first { $0.id == gid }
            let gdb1a: Bool = gSaved?.name == "自测分组"
            let gdb1b: Bool = gSaved?.kws == ["自测关键词"]
            let gdb1: Bool = gid > 0 && gdb1a && gdb1b
            let rid = Int(DB.shared.run("INSERT INTO mail_triage(mkey,acct,uid,validity,from_name,from_addr,subject,ts,cat,summary,act,snippet,unread) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",
                                        ["selftest-grp-1", -77, 1, 1, "", "grp.tester@example.com", "无关的主题", Date().timeIntervalSince1970, "info", "", "", "", 0]))
            MailGroups.move([rid], to: gid, learnSender: true)
            let gr1 = Mail.row(rid)
            let gdb2a: Bool = gr1?.i("grp") == gid
            let gdb2b: Bool = gr1?.s("grp_src") == "manual"
            let gdb2: Bool = gdb2a && gdb2b
            let gSenders: [String] = MailGroups.all().first { $0.id == gid }?.senders ?? []
            let gdb3: Bool = gSenders.contains("grp.tester@example.com")
            _ = MailGroups.applyRules()
            let gdb4: Bool = Mail.row(rid)?.i("grp") == gid
            MailGroups.remove(gid)
            let gLeft: Bool = MailGroups.all().contains { $0.id == gid }
            let gdb5: Bool = Mail.row(rid)?.i("grp") == 0 && !gLeft
            DB.shared.run("DELETE FROM mail_triage WHERE id=?", [rid])
            check("邮箱-分组存取", gdb1 && gdb2 && gdb3 && gdb4 && gdb5, "\(gdb1)/\(gdb2)/\(gdb3)/\(gdb4)/\(gdb5)")

            // 跟进提醒：References / In-Reply-To 里带着发出的 Message-ID，或收件人回了同一个主题，就算收到回复
            let fm1: Bool = MailFollow.baseSubject("Re: RE：回复： 合同确认 ") == "合同确认"
            let fm2: Bool = MailFollow.cleanID("<ABC@x.com>") == "abc@x.com"
            let fm3: Bool = MailFollow.isReply(refs: "<o@x> <abc@x.com>", from: "z@z.com", subject: "x", ts: 200, msgid: "<abc@x.com>", to: ["bob@b.com"], sentSubject: "s", sentTs: 100)
            let fm4: Bool = !MailFollow.isReply(refs: "<o@x>", from: "z@z.com", subject: "Re: s", ts: 200, msgid: "<abc@x.com>", to: ["bob@b.com"], sentSubject: "s", sentTs: 100)
            let fm5: Bool = MailFollow.isReply(refs: "", from: "Bob@B.com", subject: "回复: 报价单", ts: 200, msgid: "<abc@x.com>", to: ["bob@b.com"], sentSubject: "报价单", sentTs: 100)
            let fm6: Bool = !MailFollow.isReply(refs: "<abc@x.com>", from: "bob@b.com", subject: "Re: s", ts: 10, msgid: "<abc@x.com>", to: ["bob@b.com"], sentSubject: "s", sentTs: 100)
            let fd = MailFollow.dueDate(from: Date(timeIntervalSince1970: 1_800_000_000), days: 3)
            let fmGap: Double = fd.timeIntervalSince1970 - 1_800_000_000
            let fm7: Bool = fmGap > 2.2 * 86400 && fmGap < 3.8 * 86400 && Calendar.current.component(.hour, from: fd) == 9
            func frow(_ k: String, _ from: String, _ subject: String, refs: String, ts: Double) {
                DB.shared.run("INSERT INTO mail_triage(mkey,acct,uid,validity,from_name,from_addr,subject,ts,cat,summary,act,snippet,refs,unread) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                              [k, -77, 2, 1, "", from, subject, ts, "info", "", "", "", refs, 0])
            }
            let fnow = Date().timeIntervalSince1970
            let fAid = MailFollow.add(acct: -77, msgid: "<follow-a@osvia.test>", to: ["bob@example.com"], subject: "合同确认", days: 3)
            let fBid = MailFollow.add(acct: -77, msgid: "<follow-b@osvia.test>", to: ["bob@example.com", "amy@example.com"], subject: "报价单", days: 2)
            let fCid = MailFollow.add(acct: -77, msgid: "<follow-c@osvia.test>", to: ["carl@example.com"], subject: "日程", days: 7)
            let fDid = MailFollow.add(acct: -77, msgid: "<follow-d@osvia.test>", to: ["dan@example.com"], subject: "无关", days: 0)
            let fl1: Bool = fAid > 0 && fBid > 0 && fCid > 0 && fDid == 0
            frow("selftest-fl-1", "someone@example.com", "Re: 合同确认", refs: "", ts: fnow + 5)      // 别人回的同主题：不算
            frow("selftest-fl-2", "bob@example.com", "无关的主题", refs: "", ts: fnow + 6)            // 收件人但主题不同：不算
            MailFollow.check()
            let fl2: Bool = MailFollow.pending().filter { $0.acct == -77 }.count == 3
            frow("selftest-fl-3", "dan@example.com", "Re: x", refs: "<o@x> <follow-a@osvia.test>", ts: fnow + 10)   // References 命中
            frow("selftest-fl-4", "Amy@Example.com", "回复：报价单", refs: "", ts: fnow + 20)                          // 收件人回了同主题
            let fFound = MailFollow.check()
            let fPending: [MailFollow.Item] = MailFollow.pending().filter { $0.acct == -77 }
            let fl3: Bool = fFound == 2 && fPending.count == 1 && fPending.first?.id == fCid
            MailFollow.dismiss(fCid)
            let fl4: Bool = MailFollow.pending().filter { $0.acct == -77 }.isEmpty
            check("邮箱-跟进提醒", fm1 && fm2 && fm3 && fm4 && fm5 && fm6 && fm7 && fl1 && fl2 && fl3 && fl4,
                  "\(fm1)/\(fm2)/\(fm3)/\(fm4)/\(fm5)/\(fm6)/\(fm7)/\(fl1)/\(fl2)/\(fl3)/\(fl4)")
            for t in DB.shared.rows("SELECT task FROM mail_follow WHERE acct=-77") { if t.i("task") > 0 { Tasks.remove(t.i("task")) } }
            DB.shared.run("DELETE FROM mail_follow WHERE acct=-77")
            DB.shared.run("DELETE FROM mail_triage WHERE acct=-77")
        }

        // 邮箱搜索：条件词 + 关键词，全部在本机匹配
        do {
            let sn = Date(timeIntervalSince1970: 1_800_000_000)      // 2027-01-15（周五）08:00 UTC
            var scal = Calendar(identifier: .gregorian)
            scal.timeZone = TimeZone(identifier: "UTC") ?? .current
            scal.firstWeekday = 2
            func srow(_ addr: String, _ subject: String, unread: Int = 0, flagged: Int = 0, att: Int = 0, grp: Int = 0, days: Double = 0.1) -> Row {
                var r: Row = [:]
                r["from_addr"] = addr
                r["from_name"] = ""
                r["subject"] = subject
                r["summary"] = ""
                r["snippet"] = ""
                r["unread"] = Int64(unread)
                r["flagged"] = Int64(flagged)
                r["att"] = Int64(att)
                r["grp"] = Int64(grp)
                r["ts"] = sn.timeIntervalSince1970 - days * 86_400
                return r
            }
            let sgA = MailGroupDef(id: 1, name: "工作", icon: "briefcase", kws: [], senders: [], hint: "")
            func sm(_ text: String, _ r: Row, topic: MailTidy.Topic? = nil) -> Bool {
                MailSearch.match(r, MailSearch.parse(text, groups: [sgA], now: sn, cal: scal), topic: topic)
            }
            let sA = srow("a@x.com", "合同终稿", unread: 1, att: 1)
            let sB = srow("a@x.com", "合同", unread: 1)
            let sC = srow("a@x.com", "合同", att: 1)
            let s1: Bool = sm("未读 有附件 合同", sA) && !sm("未读 有附件 合同", sB) && !sm("未读 有附件 合同", sC)
            let s2: Bool = sm("UNREAD attachment", sA) && sm("合同 终稿", sA) && !sm("合同 终稿", sB) && sm("星标", srow("a@x.com", "x", flagged: 1)) && !sm("星标", sA)
            let sToday = srow("a@x.com", "t", days: 0.1), sYest = srow("a@x.com", "t", days: 1), sWeek = srow("a@x.com", "t", days: 3)
            let sLast = srow("a@x.com", "t", days: 6), sOld = srow("a@x.com", "t", days: 20)
            let s3: Bool = sm("今天", sToday) && !sm("今天", sYest) && sm("昨天", sYest) && !sm("昨天", sToday)
            let s4: Bool = sm("本周", sToday) && sm("本周", sWeek) && !sm("本周", sLast) && sm("上周", sLast) && !sm("上周", sOld) && sm("本月", sWeek) && !sm("本月", sOld)
            let sBoss = srow("boss@corp.com", "周报")
            let s5: Bool = sm("from:boss", sBoss) && sm("来自：BOSS 周报", sBoss) && !sm("发件人:amy", sBoss)
            let sAtt = srow("a@x.com", "附件说明"), sFlag = srow("a@x.com", "别的", att: 1)
            let s6: Bool = sm("\"附件\"", sAtt) && !sm("\"附件\"", sFlag) && sm("附件", sFlag) && !sm("附件", sAtt)
            let s7: Bool = sm("工作 合同", srow("a@x.com", "合同", grp: 1)) && !sm("工作 合同", srow("a@x.com", "合同", grp: 0)) && !sm("工作", srow("a@x.com", "合同", grp: 2))
            let s8: Bool = sm("账单", sA, topic: .bill) && !sm("账单", sA, topic: .parcel) && !sm("账单", sA)
            let qPlain = MailSearch.parse("合同 终稿", groups: [sgA], now: sn, cal: scal)
            let qCond = MailSearch.parse("未读 本周 from:amy", groups: [sgA], now: sn, cal: scal)
            let s9: Bool = !qPlain.hasFilter && qPlain.terms == ["合同", "终稿"] && qCond.labels.count == 3 && qCond.terms.isEmpty
            let qEdge = MailSearch.parse("from: \"未读 本周\"", groups: [], now: sn, cal: scal)
            let s10: Bool = qEdge.terms == ["from:", "未读 本周"] && !qEdge.hasFilter && MailSearch.parse("  ", groups: [], now: sn, cal: scal).isEmpty
            let sc1: Bool = MailSearch.completion("未", add: "未读") == "未读 " && MailSearch.completion("合同 未", add: "未读") == "合同 未读 "
            let sc2: Bool = MailSearch.completion("合同 ", add: "今天") == "合同 今天 " && MailSearch.completion("", add: "来自:") == "来自:"
            let sh1: [String] = MailSearch.hints("", groups: [sgA])
            let sh2: [String] = MailSearch.hints("工", groups: [sgA])
            let s11: Bool = sc1 && sc2 && sh1.count == MailSearch.suggestions.count + 1 && sh2 == ["工作"]
            check("邮箱-搜索条件", s1 && s2 && s3 && s4 && s5 && s6 && s7 && s8 && s9 && s10 && s11,
                  "\(s1)/\(s2)/\(s3)/\(s4)/\(s5)/\(s6)/\(s7)/\(s8)/\(s9)/\(s10)/\(s11)")
            // 附件标记：multipart/mixed 的邮件算有附件，纯文本和 alternative 不算
            let mixed = "From: a@x.com\r\nSubject: t\r\nContent-Type: multipart/mixed; boundary=\"b1\"\r\n\r\n--b1\r\nContent-Type: text/plain\r\n\r\nhi\r\n--b1--\r\n"
            let alt = "From: a@x.com\r\nSubject: t\r\nContent-Type: multipart/alternative; boundary=\"b2\"\r\n\r\n--b2\r\nContent-Type: text/plain\r\n\r\nhi\r\n--b2--\r\n"
            let plain = "From: a@x.com\r\nSubject: t\r\n\r\nhi\r\n"
            let at1: Bool = MailMIME.parse(Data(mixed.utf8)).hasAttach && !MailMIME.parse(Data(alt.utf8)).hasAttach && !MailMIME.parse(Data(plain.utf8)).hasAttach
            let rel = "From: a@x.com\r\nSubject: t\r\nContent-Type: multipart/related; boundary=\"b3\"\r\n\r\n--b3\r\nContent-Type: text/html\r\n\r\n<p>hi</p>\r\n--b3\r\nContent-Type: image/png\r\nContent-ID: <logo>\r\nContent-Transfer-Encoding: base64\r\n\r\niVBORw0KGgo=\r\n--b3--\r\n"
            let pdf = "From: a@x.com\r\nSubject: t\r\nContent-Type: multipart/mixed; boundary=\"b4\"\r\n\r\n--b4\r\nContent-Type: text/plain\r\n\r\nhi\r\n--b4\r\nContent-Type: application/pdf; name=\"a.pdf\"\r\nContent-Disposition: attachment; filename=\"a.pdf\"\r\n\r\nJVBERi0=\r\n--b4--\r\n"
            let pRel = MailMIME.parse(Data(rel.utf8)), pPdf = MailMIME.parse(Data(pdf.utf8))
            let at2: Bool = !pRel.hasAttach && pRel.attachments.isEmpty && pPdf.hasAttach && pPdf.attachments == ["a.pdf"]
            check("邮箱-附件标记", at1 && at2, "\(at1)/\(at2)")
        }

        // 跟踪像素：1×1 / 隐藏 / 一看就是打开统计的远程图；普通图片和占位图不算
        do {
            let th1 = "<p>hi</p><img src=\"https://track.example.com/a.gif\" width=\"1\" height=\"1\"><img src=\"https://cdn.example.com/logo.png\" width=\"200\">"
            let th2 = "<img src='https://list-manage.com/track/open.php?u=1&id=2'><img style=\"display:none\" src=\"https://x.example.net/p.png\">"
            let th3 = "<img src=\"https://cdn.example.com/spacer.gif\" width=\"1\" height=\"1\"><img src=\"cid:logo\" width=\"1\"><img src=\"https://cdn.example.com/hero.jpg\" style=\"line-height:1px;max-width:600px\">"
            let tr1 = MailMIME.trackers(htmls: [th1])
            let tr2 = MailMIME.trackers(htmls: [th2])
            let tr3 = MailMIME.trackers(htmls: [th3, ""])
            let tr4 = MailMIME.trackers(htmls: [th1, th2])
            let tk1: Bool = tr1.count == 1 && tr1.hosts == ["example.com"]
            let tk2: Bool = tr2.count == 2 && tr2.hosts.contains("list-manage.com") && tr2.hosts.contains("example.net")
            let tk3: Bool = tr3.count == 0 && tr3.hosts.isEmpty
            let tk4: Bool = tr4.count == 3 && MailMIME.trackers(htmls: []).count == 0
            let tkMail = "From: a@x.com\r\nSubject: t\r\nContent-Type: text/html; charset=utf-8\r\n\r\n" + th1 + "\r\n"
            let tkParsed = MailMIME.parse(Data(tkMail.utf8))
            let tk5: Bool = tkParsed.trackerN == 1 && tkParsed.trackerHosts == ["example.com"]
            check("邮箱-跟踪像素", tk1 && tk2 && tk3 && tk4 && tk5, "\(tk1)/\(tk2)/\(tk3)/\(tk4)/\(tk5) \(tr1)|\(tr2)|\(tr3)")
        }

        // 分组自动处理：安全底线（星标 / 重要联系人 / 紧急 / 待回复不动）与存取
        do {
            let gr1: Bool = MailGroups.action(rule: "read", cat: "info", flagged: false, vip: false) == .read
                && MailGroups.action(rule: "archive", cat: "notice", flagged: false, vip: false) == .archive
                && MailGroups.action(rule: "", cat: "info", flagged: false, vip: false) == .none
                && MailGroups.action(rule: "mute", cat: "info", flagged: false, vip: false) == .none
            let gr2: Bool = MailGroups.action(rule: "archive", cat: "info", flagged: true, vip: false) == .none
                && MailGroups.action(rule: "archive", cat: "info", flagged: false, vip: true) == .none
                && MailGroups.action(rule: "read", cat: "urgent", flagged: false, vip: false) == .none
                && MailGroups.action(rule: "read", cat: "reply", flagged: false, vip: false) == .none
            let gr3: Bool = MailGroups.silenced(rule: "mute", vip: false) && !MailGroups.silenced(rule: "mute", vip: true)
                && !MailGroups.silenced(rule: "read", vip: false) && !MailGroups.silenced(rule: "", vip: false)
            let grID = MailGroups.save(MailGroupDef(id: 0, name: "自测规则组", icon: "folder", kws: ["自测规则词"], senders: [], hint: "", rule: "archive"))
            let grLoaded: MailGroupDef? = MailGroups.all().first { $0.id == grID }
            var grEdit = grLoaded ?? MailGroupDef(id: 0, name: "", icon: "folder", kws: [], senders: [], hint: "")
            grEdit.rule = "不存在的值"
            MailGroups.save(grEdit)
            let grAfter: MailGroupDef? = MailGroups.all().first { $0.id == grID }
            let gr4: Bool = grLoaded?.rule == "archive" && grAfter?.rule == "" && MailGroups.cleanRule("mute") == "mute" && MailGroups.ruleName("read") == "自动已读"
            MailGroups.remove(grID)
            check("邮箱-分组自动处理", gr1 && gr2 && gr3 && gr4, "\(gr1)/\(gr2)/\(gr3)/\(gr4)")
        }

        // 撤销发送：时长选项与存取
        do {
            let keep = DB.shared.kv("mail.undo")
            let ud1: Bool = Mail.cleanUndo(10) == 10 && Mail.cleanUndo(0) == 0 && Mail.cleanUndo(3) == 5 && Mail.cleanUndo(-1) == 5 && Mail.undoOptions.first == 0
            DB.shared.setKV("mail.undo", "")
            let ud2: Bool = Mail.undoSeconds == 5
            Mail.setUndoSeconds(20)
            let ud3: Bool = Mail.undoSeconds == 20
            Mail.setUndoSeconds(0)
            let ud4: Bool = Mail.undoSeconds == 0
            Mail.setUndoSeconds(7)
            let ud5: Bool = Mail.undoSeconds == 5
            DB.shared.setKV("mail.undo", keep ?? "")
            check("邮箱-撤销发送", ud1 && ud2 && ud3 && ud4 && ud5, "\(ud1)/\(ud2)/\(ud3)/\(ud4)/\(ud5)")
        }
        let tplBad = ["scrape", "tables", "rss", "research", "meta"].filter { id in
            guard let t = Skills.templates.first(where: { $0.id == id }) else { return true }
            return !ScriptEngine.run(code: t.code, input: "", name: "~selftest").ok
        }
        check("脚本-新模板可运行", tplBad.isEmpty, tplBad.joined(separator: ","))
        check("脚本-取代码", Skills.clean(Skills.extractCode("好的：\n```js\nfunction(input){return 1}\n```\n说明")) == "function(input){return 1}"
              && Skills.extractCode("改好了 function(i){return 2}") == "function(i){return 2}" && Skills.extractCode("return input") == "return input"
              && Skills.clean(Skills.extractCode("```\nfunction(){return 3}")) == "function(){return 3}")
        // 脚本调用本机工具：白名单、次数上限、试运行不真的写入。放到后台线程跑，把主线程让给工具执行
        func bg(_ code: String, name: String = "~selftest") async -> String {
            await Task.detached { ScriptEngine.run(code: code, input: "", name: name).output }.value
        }
        let tlOK = await bg("function(){return tool('calc', {expr:'2+3*4'}) + '|' + tool('now').length}")
        let tlDeny = await bg("function(){try{tool('mail_send',{});return 'noerr'}catch(e){return e.message}}")
        let tlQuota = await bg("function(){var n=0;try{for(var i=0;i<12;i++){tool('calc',{expr:'1+1'});n++}}catch(e){return n+'|'+e.message}return 'noerr'}")
        let tlTrial = await bg("function(){return tool('add_reminder',{time:'2030-01-01T09:00',title:'x'})}", name: Skills.testName)
        let tlWrites = await bg("function(){var n=0;try{for(var i=0;i<4;i++){tool('create_file',{name:'a.txt',content:'b'});n++}}catch(e){return n+'|'+e.message}return 'noerr'}", name: Skills.testName)
        let tlBad = await bg("function(){try{tool('calc',{expr:'((('});return 'noerr'}catch(e){return e.message.slice(0,8)}}")
        check("脚本-调用工具", !Flavor.scripting || (tlOK.hasPrefix("2+3*4 = 14|") && (Int(tlOK.dropFirst("2+3*4 = 14|".count)) ?? 0) > 10
              && tlDeny.hasPrefix("脚本不能调用工具「mail_send」") && tlQuota == "10|一次运行最多调用 10 次工具"
              && tlTrial == "（试运行：没有真正执行 add_reminder）" && tlWrites.hasPrefix("3|一次运行最多执行 3 次写入类工具") && tlBad == "工具「calc」"),
              "\(tlOK) | \(tlDeny) | \(tlQuota) | \(tlTrial) | \(tlWrites) | \(tlBad)")
        let l1 = ScriptEngine.run(code: "function(input) {\n  var a = 1;\n  return a.b.c;\n}", input: "", name: "~selftest").output
        let l2 = ScriptEngine.run(code: "var a = 1;\nreturn a.b.c;", input: "", name: "~selftest").output
        let l3 = ScriptEngine.runSnippet("var a = 1;\nconsole.log(a.b.c)").output
        check("脚本-报错行号", l1.contains("第 3 行") && l2.contains("第 2 行") && l3.contains("第 2 行") && l3.hasPrefix("代码出错"), "\(l1) | \(l2) | \(l3)")
        // 云端模型层：关思考参数、请求体、模型下线判断与自动换模型
        let gUrl = "https://generativelanguage.googleapis.com/v1beta/openai"
        let zBase = "https://open.bigmodel.cn/api/paas/v4"
        let ex1 = CloudLLM.extraBody(root: zBase, model: "glm-4.7-flash")
        let ex2 = CloudLLM.extraBody(root: zBase, model: "glm-5.3-flash")
        let ex3 = CloudLLM.extraBody(root: "https://api.deepseek.com", model: "deepseek-flash")
        let ex4 = CloudLLM.extraBody(root: gUrl, model: "gemini-3.8-flash")
        check("云端-思考参数", (ex1["thinking"] as? [String: String])?["type"] == "disabled" && ex2["thinking"] == nil && (ex3["thinking"] as? [String: String])?["type"] == "disabled" && ex4["reasoning_effort"] as? String == "low" && CloudLLM.extraBody(root: "https://api.groq.com/openai/v1", model: "x").isEmpty)
        // 用量统计与提示词前缀缓存：各家用量字段都能读；不同问题的系统提示开头必须一致，时间/记忆/画像在工具说明之后
        let us1 = CloudLLM.parseUsage(["usage": ["prompt_tokens": 1200, "completion_tokens": 80, "prompt_cache_hit_tokens": 1000]])
        let us2 = CloudLLM.parseUsage(["usage": ["prompt_tokens": 900, "completion_tokens": 20, "prompt_tokens_details": ["cached_tokens": 512]]])
        let us3 = CloudLLM.parseUsage(["choices": []])
        let us4 = CloudLLM.parseUsage(["usage": ["prompt_tokens": 10, "completion_tokens": 5, "prompt_cache_hit_tokens": 99]])
        let sy1 = Brain.system(query: "你好", trace: nil)
        let sy2 = Brain.system(query: "明天北京天气怎么样，顺便帮我查一下航班", trace: nil)
        let syCommon = zip(sy1, sy2).prefix { $0 == $1 }.count
        let syDoc = sy1.range(of: "调用格式：").map { sy1.distance(from: sy1.startIndex, to: $0.lowerBound) } ?? Int.max
        let syTime = sy1.range(of: "现在是").map { sy1.distance(from: sy1.startIndex, to: $0.lowerBound) } ?? 0
        check("云端-用量与缓存前缀", us1?.input == 1200 && us1?.cached == 1000 && us1?.output == 80 && us2?.cached == 512 && us3 == nil && us4?.cached == 10
              && CloudLLM.extraBody(root: "https://api.deepseek.com", model: "deepseek-flash")["stream_options"] != nil
              && syCommon > syDoc && syTime > syDoc && syDoc > 500, "\(syCommon) | \(syDoc) | \(syTime) | \(sy1.count)")
        let rb1 = CloudLLM.requestBody(root: gUrl, model: "gemini-3.8-flash", messages: [], maxTokens: 10, temperature: 0.4, extras: true)
        let rb2 = CloudLLM.requestBody(root: "https://api.deepseek.com", model: "deepseek-flash", messages: [], maxTokens: 10, temperature: 0.4, extras: false)
        check("云端-请求体", rb1["temperature"] == nil && rb1["reasoning_effort"] != nil && rb2["temperature"] as? Double == 0.4 && rb2["thinking"] == nil && rb2["stream"] as? Bool == true)
        check("云端-模型失效判断", CloudLLM.modelGone(404, "") && CloudLLM.modelGone(400, "The model `glm-x` does not exist") && !CloudLLM.modelGone(401, "model not found") && !CloudLLM.modelGone(400, "messages invalid") && !CloudLLM.modelGone(429, "model overloaded"))
        check("云端-参数被拒判断", CloudLLM.rejectsExtras(400, "Unknown parameter: thinking", keys: ["thinking"]) && !CloudLLM.rejectsExtras(401, "thinking", keys: []) && !CloudLLM.rejectsExtras(400, "max_tokens too large", keys: ["thinking"]))
        let gIDs = ["gemini-2.5-flash", "gemini-3.8-flash-lite", "gemini-3.8-flash", "gemini-3.8-pro", "gemini-3.8-flash-image"]
        check("云端-自动换模型", CloudLLM.pickModel(ids: gIDs, current: "gemini-9", prefer: []) == "gemini-3.8-flash" && CloudLLM.pickModel(ids: gIDs, current: "gemini-2.5-flash", prefer: []) == nil && CloudLLM.pickModel(ids: ["a", "glm-4.5-flash"], current: "glm-4.7-flash", prefer: ["glm-4.7-flash", "glm-4.5-flash"]) == "glm-4.5-flash" && CloudLLM.pickModel(ids: [], current: "x", prefer: ["x"]) == nil && CloudLLM.pickModel(ids: ["Qwen/Qwen3-32B"], current: "Qwen/Qwen3-8B", prefer: ["Qwen/Qwen3-8B"]) == nil)
        // 备用服务商：线路条件齐全才生效；哪些错误值得换线路
        let bk = CloudLLM.backupRoute(id: "gemini", primaryID: "zhipu", key: "k", consented: ["gemini"], model: "")
        check("云端-备用线路", bk?.base.contains("generativelanguage") == true && bk?.model == "gemini-3.8-flash" && bk?.primary == false
              && CloudLLM.backupRoute(id: "gemini", primaryID: "gemini", key: "k", consented: ["gemini"], model: "") == nil
              && CloudLLM.backupRoute(id: "gemini", primaryID: "zhipu", key: "", consented: ["gemini"], model: "") == nil
              && CloudLLM.backupRoute(id: "gemini", primaryID: "zhipu", key: "k", consented: [], model: "") == nil
              && CloudLLM.backupRoute(id: "custom", primaryID: "zhipu", key: "k", consented: ["custom"], model: "") == nil
              && CloudLLM.backupRoute(id: "groq", primaryID: "zhipu", key: "k", consented: ["groq"], model: " llama-x ")?.model == "llama-x")
        check("云端-换线路判断", CloudLLM.failoverWorthy(CloudError.http(429, "")) && CloudLLM.failoverWorthy(CloudError.http(503, "")) && CloudLLM.failoverWorthy(CloudError.http(401, ""))
              && !CloudLLM.failoverWorthy(CloudError.http(400, "")) && CloudLLM.failoverWorthy(URLError(.timedOut)) && !CloudLLM.failoverWorthy(URLError(.notConnectedToInternet))
              && !CloudLLM.failoverWorthy(URLError(.cancelled)) && !CloudLLM.failoverWorthy(CloudError.config("x")))
        // 云端看图：图片标记的拆分、按模型能力编码、哪些模型能看图、服务商拒图判断
        let vwSp = CloudLLM.splitImages("hi" + CloudLLM.imageMarker("AAA") + "there" + CloudLLM.imageMarker("BBB"))
        let vwBad = CloudLLM.splitImages("a\u{2}IMG:zzz")
        check("云端-图片标记", vwSp.text == "hithere" && vwSp.images == ["AAA", "BBB"] && vwBad.text == "a" && vwBad.images.isEmpty
              && CloudLLM.hasImages([["role": "user", "content": "x" + CloudLLM.imageMarker("A")]]) && !CloudLLM.hasImages([["role": "user", "content": "x"]]), "\(vwSp) \(vwBad)")
        let vwMsgs: [[String: String]] = [["role": "system", "content": "s"], ["role": "user", "content": "看看" + CloudLLM.imageMarker("AAA")]]
        let vwOn = CloudLLM.wireMessages(vwMsgs, vision: true, root: gUrl)
        let vwParts = vwOn[1]["content"] as? [[String: Any]]
        let vwUrl = ((vwParts?.first?["image_url"]) as? [String: Any])?["url"] as? String
        let vwOff = CloudLLM.wireMessages(vwMsgs, vision: false, root: gUrl)
        let vwZ = CloudLLM.wireMessages(vwMsgs, vision: true, root: zBase)
        let vwZUrl = ((((vwZ[1]["content"] as? [[String: Any]])?.first?["image_url"]) as? [String: Any])?["url"]) as? String
        check("云端-图片编码", vwOn[0]["content"] as? String == "s" && vwParts?.count == 2 && vwParts?.first?["type"] as? String == "image_url"
              && vwUrl == "data:image/jpeg;base64,AAA" && vwParts?.last?["text"] as? String == "看看"
              && vwOff[1]["content"] as? String == "看看" && vwZUrl == "AAA", "\(vwOn)")
        check("云端-看图模型", CloudLLM.supportsVision("gemini-3.8-flash") && CloudLLM.supportsVision("glm-4.6v-flash") && CloudLLM.supportsVision("Qwen/Qwen3-VL-8B-Instruct")
              && CloudLLM.supportsVision("gpt-4o-mini") && !CloudLLM.supportsVision("glm-4.7-flash") && !CloudLLM.supportsVision("deepseek-flash")
              && !CloudLLM.supportsVision("Qwen/Qwen3-8B") && !CloudLLM.supportsVision("llama-3.3-70b-versatile") && !CloudLLM.supportsVision("text-embedding-3")
              && CloudLLM.visionModel(presetID: "zhipu", model: "glm-4.7-flash") == "glm-4.6v-flash"
              && CloudLLM.visionModel(presetID: "zhipu", model: "glm-4.7-flash", noVision: ["glm-4.6v-flash"]) == nil
              && CloudLLM.visionModel(presetID: "gemini", model: "gemini-3.8-flash") == "gemini-3.8-flash"
              && CloudLLM.visionModel(presetID: "gemini", model: "gemini-3.8-flash", noVision: ["gemini-3.8-flash"]) == nil
              && CloudLLM.visionModel(presetID: "deepseek", model: "deepseek-flash") == nil)
        check("云端-拒图判断", CloudLLM.rejectsImages(400, "image input is not supported") && CloudLLM.rejectsImages(422, "Invalid content type") && CloudLLM.rejectsImages(400, "该模型不支持图片")
              && !CloudLLM.rejectsImages(400, "messages invalid") && !CloudLLM.rejectsImages(401, "image") && !CloudLLM.rejectsImages(429, "image"))
        try? lines.joined(separator: "\n").appending("\nDONE\n").write(to: outURL, atomically: true, encoding: .utf8)
    }

    private static func conv(_ title: String, _ ago: Double, pin: Int, _ msgs: [(String, String)], now: Date = Date()) -> Int {
        let ts = now.timeIntervalSince1970 - ago
        let c = Int(DB.shared.run("INSERT INTO conv(title,ts) VALUES(?,?)", [title, ts]))
        DB.shared.run("UPDATE conv SET pin=? WHERE id=?", [pin, c])
        for m in msgs {
            DB.shared.run("INSERT INTO msg(role,text,ts,conv,files,meta) VALUES(?,?,?,?,?,?)", [m.0, m.1, ts, c, "", ""])
        }
        return c
    }

    // 商店截图用的演示内容：只展示 App 真能做到的事，数字都核过
    @MainActor private static func store(_ screen: String) {
        // 时间固定在今天 9:30 之前，和状态栏的 9:41 对得上，出图时刻不影响画面
        let t = Calendar.current.startOfDay(for: Date()).addingTimeInterval(9.5 * 3600)
        _ = conv("读书笔记整理", 86_400 * 6 + 2_700, pin: 0, [("user", "整理一下读书笔记"), ("assistant", "好的。")], now: t)
        _ = conv("三周健身计划", 86_400 * 3 - 18_000, pin: 0, [("user", "排一个三周健身计划"), ("assistant", "好的。")], now: t)
        _ = conv("周末东京行程", 86_400 - 36_000, pin: 0, [("user", "帮我排一下周末东京的行程"), ("assistant", "好的。")], now: t)
        let write = conv("催方案的说法", 1_800, pin: 0, [("user", "把这句话改得客气一点，再给个英文版：方案下周二之前必须给我。"), ("assistant", """
        ## 中文
        辛苦您在下周二前把方案发我，方便我安排后续评审。如时间上有困难，也请提前告诉我。

        ## English
        Could you please send me the proposal by next Tuesday, so I can arrange the review? If that timing is difficult, just let me know in advance.
        """)], now: t)
        let calc = conv("房贷月供计算", 900, pin: 0, [("user", "房贷 120 万，30 年，利率 3.1%，月供多少？"), ("assistant", """
        等额本息，每月还 **5,124.20 元**。

        | 项目 | 金额（元） |
        |---|---|
        | 贷款本金 | 1,200,000.00 |
        | 总利息 | 644,710.84 |
        | 还款总额 | 1,844,710.84 |

        改用等额本金：首月 6,433.33 元，之后逐月减少，总利息 559,550.00 元。
        """)], now: t)
        let plan = conv("本周工作安排", 60, pin: 1, [("user", "这周要交季度汇报，周三有评审会，周五想早点走。帮我排一下。"), ("assistant", """
        按截止时间倒排，周五下午能空出来：

        | 时间 | 要做的事 |
        |---|---|
        | 周一 | 汇总数据，列提纲 |
        | 周二 | 写初稿，做图表 |
        | 周三 | 评审会，记修改意见 |
        | 周四 | 改稿定版并发出 |
        | 周五上午 | 收尾，下午留白 |

        要不要把周三的评审会加到日历，周四下班前再提醒你发稿？
        """)], now: t)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            switch screen {
            case "calc": Agent.shared.open(calc)
            case "write": Agent.shared.open(write)
            case "tools": AppState.shared.page = .tools
            case "drawer":
                Agent.shared.open(plan)
                AppState.shared.drawer = true
            default: Agent.shared.open(plan)
            }
        }
    }

    private static func seed() -> Int {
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
