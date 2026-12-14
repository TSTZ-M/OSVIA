import Foundation
import JavaScriptCore
import FoundationModels

@Generable
struct SkillDraft {
    @Guide(description: "技能名，4到8个汉字") var name: String
    @Guide(description: "一句话用途") var desc: String
    @Guide(description: "测试用的示例输入，一个简短字符串") var sample: String
    @Guide(description: "JavaScript 函数源码，形式 function(input){ ... return 字符串; }") var code: String
}

// 只放行一次：超时和正常结束谁先到谁生效
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

// 脚本技能：自然语言描述 → 自动生成 → 自动测试运行 → 失败自动修复 → 保存。运行用系统自带的 JavaScriptCore。
// 生成代码优先用云端大脑（已填密钥时）和本地大模型（已下载时），否则用系统自带模型。
enum Skills {
    static let rules = """
    你是 JavaScript 工程师。写在 iPhone 内置 JavaScriptCore 里运行的脚本，优先写简单直接的同步代码。
    代码必须是单个函数表达式：function(input){ ... return 结果; }，input 是用户传入的字符串；返回字符串，或返回对象（会自动转成 JSON 文本）。
    可以用 ES2015 语法（const、let、箭头函数、模板字符串）、Math、Date、JSON、正则。不能用 require、import、XMLHttpRequest、document。async/await 和 fetch(url, {method, headers, body}) 也能用（同步执行，返回 Promise，text()/json() 可 await），但同步的 fetchJSON 更简单；setTimeout 会立刻执行回调，要等待用 sleep(毫秒)。
    可用的同步函数：
    httpGet(url, 请求头?)、httpPost(url, 请求体, 请求头?)：返回 {ok, status, body, headers}，只能访问公开 https 地址；fetchJSON(url) 返回解析后的对象；fetchText(url) 返回文本；readPage(url) 返回网页正文。
    store.get(键, 默认值)、store.set(键, 值)、store.remove(键)、store.keys()：这个脚本私有的持久存储，可存对象。
    notify(标题, 内容)：本机通知；bark(标题, 内容)：推送到 Bark。
    ask(提示, 系统指令?)：调用大模型，返回文本。kbSearch(关键词)：搜索知识库，返回字符串数组。calc("1+2*3")：精确计算。
    md5、sha1、sha256、hmac(密钥, 文本)、base64、unbase64、uuid()、formatDate(毫秒时间戳, "yyyy-MM-dd HH:mm")、csvParse(文本)、csvStringify(二维数组)。
    webSearch(关键词)：联网搜索，返回 [{title, url, snippet}]。askJSON(提示)：问大模型并解析成对象；parseJSON(文本)：宽松解析（能去掉 ``` 围栏和多余文字）。
    htmlText(html)：网页转纯文本；htmlLinks(html, 基准网址)：返回 [{text, href}]；parseFeed(文本)：解析 RSS/Atom，返回 [{title, link, date(毫秒), summary}]。
    parseTime("明早9点")：返回 {ts(毫秒), repeat(0一次/1每天/7每周), clock, rest}，认不出为 null；remind(标题, "明早9点")：设一条本机提醒，返回是否成功。
    URL、URLSearchParams、atob/btoa、structuredClone 可以直接用。
    htmlSelect(html, CSS选择器, 基准网址?)：按选择器取网页元素，返回 [{tag, id, cls, attrs, text, html, href, src}]，href/src 已按基准网址补全。选择器支持 标签、#id、.类、[属性]、[属性=值]（也有 ^= $= *=）、空格、>、+、~、逗号、:first-child、:last-child、:nth-child(n/odd/even)、:not(…)、:contains(文字)。htmlFirst(html, 选择器) 返回第一个或 null。
    htmlTables(html)：返回每个表格的二维文本数组；htmlMeta(html)：返回 {title, description, image, url, site, lang, author}。抓网页先用 httpGet(url).body 拿到 html，再用 htmlSelect 取内容，比写正则可靠。
    runSkill(技能名, 输入)：调用另一个已保存的技能，返回它的输出文本，出错会抛异常（最多嵌套 2 层、一次最多 5 个）。env：{lang, tz, app, skill, now}。
    tool(工具名, 参数对象)：调用本机工具，返回文字结果，出错会抛异常（一次最多 10 次，其中写入类最多 3 次，试运行时写入类不会真的执行）。读取类：now {}、calc {expr}、agenda {days}（日历日程和提醒事项）、weather {city?}、device {}（电量存储）、search_memory {q}、list_files {}、read_file {name}。写入类：add_reminder / add_event / set_alarm {time:"yyyy-MM-dd'T'HH:mm", title, ...}、create_file {name, content}、copy_text {text}。读日历、查天气再整理成通知，用 tool 而不是自己拼网络请求。
    console.log 用于调试。必须有返回值。不要输出解释。
    """

    struct Template: Identifiable {
        let id: String
        let icon: String
        let title: String
        let desc: String
        let sample: String
        let code: String
    }

    static let templates: [Template] = [
        Template(id: "summary", icon: "doc.text.magnifyingglass", title: "网页摘要", desc: "读取网址正文，让大模型总结成三句话", sample: "https://example.com",
                 code: """
                 function(input) {
                   var url = input.trim();
                   if (!url) return "请输入网址";
                   var text = readPage(url);
                   if (!text) return "读取失败";
                   return ask("用三句话总结下面的网页内容：\\n" + text.slice(0, 6000));
                 }
                 """),
        Template(id: "watch", icon: "eye", title: "网页变化监控", desc: "内容变了就通知（配合定时运行）", sample: "https://example.com",
                 code: """
                 function(input) {
                   var url = input.trim();
                   if (!url) return "请输入要监控的网址";
                   var text = readPage(url);
                   if (!text) return "读取失败";
                   var h = sha256(text);
                   var old = store.get("h:" + url, null);
                   store.set("h:" + url, h);
                   if (old === null) return "已开始监控，下次运行时对比";
                   if (old !== h) {
                     notify("网页有变化", url);
                     bark("网页有变化", url);
                     return "页面内容变了";
                   }
                   return "没有变化";
                 }
                 """),
        Template(id: "rate", icon: "dollarsign.arrow.circlepath", title: "汇率换算", desc: "输入「100 USD to CNY」得到实时汇率", sample: "100 USD to CNY",
                 code: """
                 function(input) {
                   var m = input.trim().toUpperCase().match(/([0-9.]+)\\s*([A-Z]{3})\\s*(?:TO|IN|->|=>)?\\s*([A-Z]{3})/);
                   if (!m) return "格式：100 USD to CNY";
                   var d = fetchJSON("https://open.er-api.com/v6/latest/" + m[2]);
                   if (!d || !d.rates || !d.rates[m[3]]) return "查不到这组货币的汇率";
                   var v = parseFloat(m[1]) * d.rates[m[3]];
                   return m[1] + " " + m[2] + " ≈ " + v.toFixed(2) + " " + m[3];
                 }
                 """),
        Template(id: "api", icon: "network", title: "查询 JSON 接口", desc: "请求任意公开接口，返回前 2000 字", sample: "https://api.github.com/zen",
                 code: """
                 function(input) {
                   var r = httpGet(input.trim());
                   if (!r.ok) return "请求失败：" + (r.error || r.status);
                   return r.body.slice(0, 2000);
                 }
                 """),
        Template(id: "rewrite", icon: "text.badge.checkmark", title: "AI 改写", desc: "把输入的文字改成更正式、简洁的表达", sample: "这个事情我觉得吧可能得再看看",
                 code: """
                 function(input) {
                   if (!input.trim()) return "请输入要改写的文字";
                   return ask("把下面的文字改写得正式、简洁，保持原意，只输出结果：\\n" + input);
                 }
                 """),
        Template(id: "csv", icon: "tablecells", title: "CSV 转 JSON", desc: "第一行当表头，转成对象数组", sample: "name,age\nTom,18\nAnn,20",
                 code: """
                 function(input) {
                   var rows = csvParse(input);
                   if (rows.length < 2) return "至少需要表头和一行数据";
                   var head = rows[0];
                   return rows.slice(1).map(function(r) {
                     var o = {};
                     head.forEach(function(h, i) { o[h] = r[i] === undefined ? "" : r[i]; });
                     return o;
                   });
                 }
                 """),
        Template(id: "count", icon: "number", title: "文本统计", desc: "字数、行数、词数一次看清", sample: "Hello world\n你好，世界",
                 code: """
                 function(input) {
                   var chars = input.replace(/\\s/g, "").length;
                   var lines = input.split("\\n").length;
                   var words = (input.match(/[A-Za-z0-9_']+/g) || []).length;
                   var han = (input.match(/[\\u4e00-\\u9fff]/g) || []).length;
                   return "字符 " + chars + "，行 " + lines + "，英文词 " + words + "，汉字 " + han;
                 }
                 """),
        Template(id: "hash", icon: "lock.rectangle", title: "哈希与编码", desc: "MD5、SHA-256、Base64 一起算", sample: "hello",
                 code: """
                 function(input) {
                   return ["MD5     " + md5(input), "SHA-256 " + sha256(input), "Base64  " + base64(input)].join("\\n");
                 }
                 """),
        Template(id: "counter", icon: "plus.circle", title: "运行计数器", desc: "演示脚本私有存储：每次运行加一", sample: "",
                 code: """
                 function(input) {
                   var n = store.get("n", 0) + 1;
                   store.set("n", n);
                   return "这是第 " + n + " 次运行";
                 }
                 """),
        Template(id: "remind", icon: "bell", title: "发送提醒", desc: "运行时弹出本机通知（和 Bark）", sample: "站起来活动一下",
                 code: """
                 function(input) {
                   var text = input.trim() || "该休息一下了";
                   notify("提醒", text);
                   bark("提醒", text);
                   return "已发送：" + text;
                 }
                 """),
        Template(id: "scrape", icon: "scope", title: "网页抓取", desc: "按 CSS 选择器取网页内容：「网址 | 选择器」", sample: "https://news.ycombinator.com | .titleline > a",
                 code: """
                 function(input) {
                   var parts = input.split("|");
                   var url = parts[0].trim(), sel = (parts[1] || "a").trim();
                   if (!url) return "格式：网址 | CSS选择器";
                   var r = httpGet(url);
                   if (!r.ok) return "请求失败：" + (r.error || r.status);
                   var list = htmlSelect(r.body, sel, url, 20);
                   if (!list.length) return "没有匹配「" + sel + "」的元素";
                   return list.map(function(e, i) {
                     return (i + 1) + ". " + e.text + (e.href ? "\\n   " + e.href : "");
                   }).join("\\n");
                 }
                 """),
        Template(id: "tables", icon: "tablecells.badge.ellipsis", title: "网页表格提取", desc: "把网页里的第一个表格取出来，转成 CSV", sample: "https://en.wikipedia.org/wiki/ISO_4217",
                 code: """
                 function(input) {
                   var r = httpGet(input.trim());
                   if (!r.ok) return "请求失败：" + (r.error || r.status);
                   var tables = htmlTables(r.body);
                   if (!tables.length) return "页面里没有表格";
                   var t = tables[0];
                   return "共 " + tables.length + " 个表格，第一个 " + t.length + " 行：\\n" + csvStringify(t.slice(0, 50));
                 }
                 """),
        Template(id: "rss", icon: "dot.radiowaves.up.forward", title: "订阅新内容提醒", desc: "RSS / Atom 有新文章就通知（配合定时运行）", sample: "https://hnrss.org/frontpage",
                 code: """
                 function(input) {
                   var url = input.trim();
                   if (!url) return "请输入 RSS / Atom 地址";
                   var r = httpGet(url);
                   if (!r.ok) return "请求失败：" + (r.error || r.status);
                   var items = parseFeed(r.body);
                   if (!items.length) return "没有解析到条目";
                   var seen = store.get("seen:" + url, []);
                   var fresh = items.filter(function(x) { return seen.indexOf(x.link) < 0; });
                   store.set("seen:" + url, items.map(function(x) { return x.link; }).slice(0, 100));
                   if (!seen.length) return "已订阅，当前最新：\\n" + items.slice(0, 3).map(function(x) { return "· " + x.title; }).join("\\n");
                   if (!fresh.length) return "没有新内容";
                   notify("有 " + fresh.length + " 条新内容", fresh[0].title);
                   return fresh.slice(0, 10).map(function(x) { return "· " + x.title + "\\n  " + x.link; }).join("\\n");
                 }
                 """),
        Template(id: "research", icon: "magnifyingglass.circle", title: "搜索并总结", desc: "联网搜索，读前两个结果，让大模型归纳要点", sample: "iPhone 电池健康怎么保养",
                 code: """
                 function(input) {
                   var q = input.trim();
                   if (!q) return "请输入要查的问题";
                   var hits = webSearch(q).slice(0, 4);
                   if (!hits.length) return "没有搜到结果";
                   var pages = hits.slice(0, 2).map(function(h) { return h.title + "\\n" + readPage(h.url).slice(0, 2500); });
                   var answer = ask("根据下面的资料回答问题「" + q + "」，简洁，给出要点：\\n\\n" + pages.join("\\n\\n---\\n\\n"));
                   return answer + "\\n\\n来源：\\n" + hits.map(function(h) { return "· " + h.url; }).join("\\n");
                 }
                 """),
        Template(id: "brief", icon: "sun.max", title: "每日简报", desc: "读取日程和天气，整理成一条通知（配合定时运行）", sample: "",
                 code: """
                 function(input) {
                   function safe(name, args) {
                     try { return tool(name, args); } catch (e) { return ""; }
                   }
                   var city = input.trim();
                   var info = [
                     safe("now", {}),
                     safe("weather", city ? { city: city } : {}),
                     safe("agenda", { days: 1 })
                   ].filter(Boolean).join("\\n\\n");
                   var brief = ask("把下面的信息整理成早晨简报，三五句话：先说今天最重要的安排，再说天气和穿衣建议，没有的信息不要编。\\n\\n" + info);
                   if (!brief) return info;
                   notify("今日简报", brief.slice(0, 150));
                   return brief;
                 }
                 """),
        Template(id: "meta", icon: "link", title: "链接预览", desc: "取网页的标题、描述、站点和封面图", sample: "https://www.apple.com",
                 code: """
                 function(input) {
                   var url = input.trim();
                   var r = httpGet(url);
                   if (!r.ok) return "请求失败：" + (r.error || r.status);
                   var m = htmlMeta(r.body);
                   var img = m.image ? new URL(m.image, url).href : "";
                   return [m.title, m.description, m.site && ("站点：" + m.site), img && ("图片：" + img)].filter(Boolean).join("\\n");
                 }
                 """)
    ]

    static func list() -> [Row] { Flavor.scripting ? DB.shared.rows("SELECT name, desc, ts FROM skill ORDER BY ts DESC") : [] }

    static func get(_ name: String) -> Row? { DB.shared.rows("SELECT name, desc, code, ts FROM skill WHERE name=?", [name]).first }

    static func exists(_ name: String) -> Bool { get(name) != nil }

    static func remove(_ name: String) {
        DB.shared.run("DELETE FROM skill WHERE name=?", [name])
        DB.shared.run("DELETE FROM chunk WHERE doc IN (SELECT id FROM doc WHERE name=?)", ["技能:" + name])
        DB.shared.run("DELETE FROM doc WHERE name=?", ["技能:" + name])
        for t in schedules(name) { Tasks.remove(t.i("id")) }
        ScriptEngine.clearStore(name)
        DB.shared.run("DELETE FROM kv WHERE k IN (?,?,?)", ["skill.prev." + name, "skill.sample." + name, "skill.heal." + name])
    }

    static func save(_ name: String, _ desc: String, _ code: String) {
        guard Flavor.scripting else { return }
        DB.shared.run("INSERT OR REPLACE INTO skill(name,desc,code,ts) VALUES(?,?,?,?)", [name, desc, code, Date().timeIntervalSince1970])
        KB.shared.upsert("技能:" + name, desc + "（用 run_skill 调用：" + name + "）")
    }

    static func clean(_ code: String) -> String {
        var c = code
        for f in ["```javascript", "```js", "```JavaScript", "```"] { c = c.replacingOccurrences(of: f, with: "") }
        c = c.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.hasSuffix(";") { c.removeLast() }
        return c
    }

    // MARK: 运行
    static let testName = "~test"

    // 同步执行（调用方放后台线程）。测试用的临时存储运行完就清掉
    static func exec(_ code: String, _ input: String, name: String = testName) -> ScriptEngine.Outcome {
        guard Flavor.scripting else { return ScriptEngine.Outcome(ok: false, output: "此版本不支持运行脚本", logs: [], ms: 0) }
        let r = ScriptEngine.run(code: code, input: input, name: name)
        if name == testName { ScriptEngine.clearStore(testName) }
        return r
    }

    // 返回（是否成功，输出或人话报错）
    static func runCode(_ code: String, _ input: String) -> (Bool, String) {
        let r = exec(code, input)
        return (r.ok, r.output)
    }

    static func run(_ name: String, _ input: String) -> (Bool, String) {
        let r = runFull(name, input)
        return (r.ok, r.output)
    }

    static func runFull(_ name: String, _ input: String) -> ScriptEngine.Outcome {
        guard let code = get(name)?.s("code"), !code.isEmpty else {
            return ScriptEngine.Outcome(ok: false, output: "没有找到这个技能", logs: [], ms: 0)
        }
        let r = exec(code, input, name: name)
        record(name, input, r)
        return r
    }

    // 超时放弃等待的线程仍在运行；累计卡住 3 个就拒绝再运行，避免把后台线程占满
    private final class Stuck: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func add(_ d: Int) {
            lock.lock()
            n += d
            lock.unlock()
        }
        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return n
        }
    }
    private static let stuck = Stuck()

    // 在后台线程运行并限时：脚本死循环或网络很慢时不会卡住界面，超时就放弃等待
    static func runAsyncFull(_ name: String, _ input: String, timeout: Double = 30) async -> ScriptEngine.Outcome {
        if stuck.count >= 3 {
            return ScriptEngine.Outcome(ok: false, output: "有脚本卡住没有结束。请完全退出并重新打开 OSVIA 后再试。", logs: [], ms: 0)
        }
        return await withCheckedContinuation { (c: CheckedContinuation<ScriptEngine.Outcome, Never>) in
            let once = Once()
            DispatchQueue.global(qos: .userInitiated).async {
                let r = Skills.runFull(name, input)
                if once.claim() { c.resume(returning: r) } else { stuck.add(-1) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if once.claim() {
                    stuck.add(1)
                    c.resume(returning: ScriptEngine.Outcome(ok: false, output: "脚本运行超时（超过 \(Int(timeout)) 秒），已放弃等待。", logs: [], ms: Int(timeout * 1000)))
                }
            }
        }
    }

    static func runAsync(_ name: String, _ input: String, timeout: Double = 30) async -> (Bool, String) {
        let r = await runAsyncFull(name, input, timeout: timeout)
        return (r.ok, r.output)
    }

    // 测试运行一段还没保存的代码（编辑器、创建流程用）
    static func testAsync(_ code: String, _ input: String, timeout: Double = 30) async -> ScriptEngine.Outcome {
        if stuck.count >= 3 {
            return ScriptEngine.Outcome(ok: false, output: "有脚本卡住没有结束。请完全退出并重新打开 OSVIA 后再试。", logs: [], ms: 0)
        }
        return await withCheckedContinuation { (c: CheckedContinuation<ScriptEngine.Outcome, Never>) in
            let once = Once()
            DispatchQueue.global(qos: .userInitiated).async {
                let r = Skills.exec(code, input)
                if once.claim() { c.resume(returning: r) } else { stuck.add(-1) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if once.claim() {
                    stuck.add(1)
                    c.resume(returning: ScriptEngine.Outcome(ok: false, output: "脚本运行超时（超过 \(Int(timeout)) 秒），已放弃等待。", logs: [], ms: Int(timeout * 1000)))
                }
            }
        }
    }

    // MARK: 最近一次运行记录
    struct LastRun {
        var date: Date
        var ok: Bool
        var output: String
        var logs: [String]
        var ms: Int
    }

    private static func record(_ name: String, _ input: String, _ r: ScriptEngine.Outcome) {
        let o: [String: Any] = ["ts": Date().timeIntervalSince1970, "ok": r.ok, "out": String(r.output.prefix(2000)), "logs": Array(r.logs.prefix(60)), "ms": r.ms]
        guard let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) else { return }
        DB.shared.setKV("skill.last." + name, s)
    }

    static func lastRun(_ name: String) -> LastRun? {
        guard let s = DB.shared.kv("skill.last." + name), let d = s.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ts = o["ts"] as? Double else { return nil }
        return LastRun(date: Date(timeIntervalSince1970: ts), ok: o["ok"] as? Bool ?? false, output: o["out"] as? String ?? "",
                       logs: o["logs"] as? [String] ?? [], ms: o["ms"] as? Int ?? 0)
    }

    // MARK: 定时运行：复用「定时任务」，到点前在 OSVIA 里算好结果，由系统通知准时送达
    static func schedules(_ name: String) -> [Row] {
        Tasks.list().filter { $0.s("instr").hasPrefix("skill:" + name + "|") && $0.i("state") == 0 }
    }

    @discardableResult
    static func schedule(_ name: String, input: String, at: Date, rep: Int) -> Int64 {
        Tasks.add("脚本：" + name, "skill:" + name + "|" + input, at, useModel: true, rep: rep)
    }

    // 任务里的「skill:名字|输入」：返回运行结果
    static func runTask(_ instr: String) async -> String {
        let rest = String(instr.dropFirst(6))
        let parts = rest.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let name = parts.first.map(String.init) ?? ""
        let input = parts.count > 1 ? String(parts[1]) : ""
        let r = await runAsyncFull(name, input, timeout: 40)
        let out = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        // 定时脚本是提前算好、到点才通知的：这时发现出错（网站改版常见），趁人不在先让云端大脑修一次，通知里直接是正确结果
        if !r.ok || brokenReason(out) != nil, autoHeal, healDue(name), await MainActor.run(body: { CloudLLM.ready }) {
            markHeal(name)
            if let h = await healWithin(80, name: name, input: input), h.ok {
                let fixed = h.out.trimmingCharacters(in: .whitespacesAndNewlines)
                return h.changed ? L10n.f("（脚本「{}」出了问题，已自动修复；原来的版本可在脚本页撤销）", name) + "\n" + fixed : fixed
            }
        }
        if r.ok { return out }
        return L10n.f("脚本「{}」运行失败：{}", name, out) + "\n" + L10n.tr("可以打开 脚本技能，点「让 AI 修复这个脚本」。")
    }

    // MARK: 定时脚本自愈：默认开；只在已填云端密钥时动手（不在后台加载本地大模型）；每个脚本每天最多试一次，免得网站挂了反复烧调用
    static var autoHeal: Bool { UserDefaults.standard.object(forKey: "skillAutoHeal") as? Bool ?? true }

    static func healDue(_ name: String, now: Date = Date()) -> Bool {
        guard let s = DB.shared.kv("skill.heal." + name), let t = Double(s) else { return true }
        return now.timeIntervalSince1970 - t > 20 * 3600
    }

    static func markHeal(_ name: String, now: Date = Date()) {
        DB.shared.setKV("skill.heal." + name, String(now.timeIntervalSince1970))
    }

    // 修复可能要几轮云端调用：超过时限就不等了（修复还在后台跑，改好会照常替换），这次通知先用失败说明
    private static func healWithin(_ seconds: Double, name: String, input: String) async -> Edited? {
        await withCheckedContinuation { (c: CheckedContinuation<Edited?, Never>) in
            let once = Once()
            Task {
                let r = await Skills.repair(name, input: input) { _ in }
                if once.claim() { c.resume(returning: r) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
                if once.claim() { c.resume(returning: nil) }
            }
        }
    }

    // MARK: 导出
    static func exportPack(_ names: [String]) -> URL? {
        let items = names.compactMap { n -> [String: String]? in
            guard let r = get(n) else { return nil }
            return ["name": n, "desc": r.s("desc"), "code": r.s("code")]
        }
        guard !items.isEmpty, let d = try? JSONSerialization.data(withJSONObject: items, options: [.prettyPrinted, .sortedKeys]) else { return nil }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(names.count == 1 ? "\(names[0]).osvskill.json" : "OSVIA-skills.json")
        do {
            try d.write(to: u, options: .atomic)
            return u
        } catch {
            return nil
        }
    }

    typealias Draft = (name: String, desc: String, sample: String, code: String)

    // 大模型（云端或本地）：用分段格式而不是 JSON，多行代码不会因为转义出错
    static func parseDraft(_ t: String) -> Draft? {
        guard let cr = t.range(of: "CODE:") else { return nil }
        let head = String(t[..<cr.lowerBound])
        let code = String(t[cr.upperBound...])
        func field(_ k: String) -> String {
            guard let r = head.range(of: k + ":") else { return "" }
            let rest = head[r.upperBound...]
            let line = rest.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            return line.trimmingCharacters(in: .whitespaces)
        }
        let name = field("NAME")
        let desc = field("DESC")
        let sample = field("SAMPLE")
        guard !name.isEmpty, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (name, desc.isEmpty ? name : desc, sample, code)
    }

    private static func localDraft(_ spec: String, _ last: String, _ err: String, _ attempt: Int) async -> Draft? {
        var prompt = "需求：" + spec + "\n\n严格按下面的格式输出，不要输出别的：\nNAME: 技能名（4到8个汉字）\nDESC: 一句话用途\nSAMPLE: 测试用的示例输入\nCODE:\nfunction(input){ ... return 字符串; }"
        if attempt > 1 { prompt += "\n\n上次的代码：\n" + last + "\n运行结果：" + err + "\n请修复后重新按格式输出。" }
        guard let text = await LLM.complete(instructions: rules, prompt: prompt, maxTokens: 900, temperature: 0.2) else { return nil }
        return parseDraft(text)
    }

    // 一句话生成的结果。失败时 code 是最后一版草稿，界面可以让用户带着它去编辑器继续改
    struct Made {
        var name = ""
        var desc = ""
        var sample = ""
        var code = ""
        var ok = false
        var out = ""
        var note = ""                                   // 额外做了什么，例如「已设为每天 08:00 定时运行」
        var suggest: (date: Date, rep: Int)?            // 需求里提到了时间但不够明确：界面给一个「定时运行」按钮，由用户点
    }

    // 试运行「跑通了」不等于「做对了」：空输出、undefined、[object Object] 都是脚本没取到值或拼错了，交给模型继续修
    nonisolated static func brokenReason(_ out: String) -> String? {
        let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "脚本没有返回任何内容，必须 return 一段给人看的文字" }
        if t == "null" || t == "NaN" || t == "undefined" { return "脚本返回了「\(t)」，说明取值有问题" }
        if t.count < 300, t.contains("undefined") || t.contains("[object Object]") || t.contains("NaN") {
            return "输出里出现了 undefined / [object Object] / NaN，说明字段取错或拼接有问题"
        }
        return nil
    }

    // 生成提示。云端大脑和本地大模型都用这套分段格式（不用 JSON，多行代码不会因为转义出错）
    nonisolated static func draftPrompt(_ spec: String, last: String, err: String) -> String {
        var p = "需求：" + spec + "\n\n写一个能直接在 iPhone 上运行的脚本技能。要求：\n"
        p += "1. 先想清楚输入是什么、输出给人看什么。input 可能为空：为空时返回一句使用说明或合理的默认结果，不要报错。\n"
        p += "2. 优先用上面列出的现成函数：联网用 httpGet / fetchJSON / readPage / webSearch，网页取内容用 htmlSelect，问大模型用 ask，日历天气等本机信息用 tool，不要自己写复杂的解析。\n"
        p += "3. 全程容错：网络失败、字段缺失、结果为空都返回一句清楚的说明，不要抛异常，也不要返回 undefined。\n"
        p += "4. 返回值是给人直接看的文字（可以分行、带序号），不要返回 JSON 原文，除非需求本身就要 JSON。\n"
        p += "5. SAMPLE 填真实可用的示例输入（需要网址就用真实可访问的公开网址，需要文字就写一句真实的话；不需要输入就留空），用来测试。\n\n"
        p += "严格按下面的格式输出，不要输出别的：\nNAME: 技能名（4到8个汉字概括用途；需求是外语时用该语言 2 到 4 个词）\nDESC: 一句话用途\nSAMPLE: 测试用的示例输入（一行）\nCODE:\nfunction(input){ ... return 字符串; }"
        if !err.isEmpty { p += "\n\n上次的代码：\n" + last + "\n\n试运行的问题：" + err + "\n请修复后重新按上面的格式输出完整内容。" }
        return p
    }

    // MARK: 让模型看到真实数据：需求里的网址先取回来，选择器和字段名才不会靠想象
    nonisolated static func urls(in spec: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "https://[^\\s\"'`<>，。、）)】」》]+") else { return [] }
        var out: [String] = []
        for m in re.matches(in: spec, range: NSRange(spec.startIndex..., in: spec)) {
            if let r = Range(m.range, in: spec) {
                let u = String(spec[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
                if !out.contains(u) { out.append(u) }
            }
            if out.count >= 2 { break }
        }
        return out
    }

    // 网页 → 给模型看的精简内容：去掉脚本样式，保留标签和类名（写选择器要用），压缩空白，截断。全程线性扫描，不用会卡死的正则
    nonisolated static func digest(_ raw: String, limit: Int = 3500) -> String {
        let src = String(raw.prefix(400_000)).trimmingCharacters(in: .whitespacesAndNewlines)
        if src.hasPrefix("{") || src.hasPrefix("[") { return String(src.prefix(min(limit, 2500))) }
        func cut(_ text: String, _ open: String, _ close: String) -> String {
            var out = ""
            var rest = Substring(text)
            while let a = rest.range(of: open, options: .caseInsensitive) {
                out += rest[..<a.lowerBound]
                guard let b = rest.range(of: close, options: .caseInsensitive, range: a.upperBound..<rest.endIndex) else { return out }
                rest = rest[b.upperBound...]
            }
            return out + rest
        }
        var t = src
        for (o, c) in [("<script", "</script>"), ("<style", "</style>"), ("<svg", "</svg>"), ("<noscript", "</noscript>"), ("<!--", "-->")] { t = cut(t, o, c) }
        t = t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        var visible = 0
        var inTag = false
        for ch in t {
            if ch == "<" { inTag = true } else if ch == ">" { inTag = false } else if !inTag, ch != " " { visible += 1 }
        }
        var out = String(t.prefix(limit))
        if visible < 200 && src.count > 2000 {
            out += "\n（注意：这个页面的正文很少，内容多半靠浏览器里的脚本渲染，普通请求拿不到；优先找它背后的公开 JSON 接口）"
        }
        return out
    }

    private static func fetchDigest(_ url: String, limit: Int) async -> String? {
        let r = await testAsync("function(u){ var r = httpGet(u); return r.ok ? r.body : ''; }", url, timeout: 20)
        guard r.ok else { return nil }
        let d = digest(r.output, limit: limit)
        return d.isEmpty ? nil : d
    }

    // 跑通了还要问一句「答对题了吗」：只拦明显没做到的（答非所问、原样返回、内容空泛、请求失败），云端大脑才做，其余不额外花调用
    private static func critique(_ spec: String, sample: String, out: String) async -> String? {
        let ins = "你是严格的测试员，只判断脚本的输出是否在合理地完成需求。"
        let p = "需求：" + spec + "\n示例输入：" + (sample.isEmpty ? "（空）" : sample) + "\n脚本的输出：\n" + String(out.prefix(1500))
            + "\n\n只有明显没做到（答非所问、原样返回了输入、内容空泛、显示请求失败或没取到数据）才回答 NO，并用一句话说明原因；否则只回答 OK。格式：OK 或 NO: 原因"
        guard let r = await AI.oneShot(ins, p, maxTokens: 120, local: false) else { return nil }
        let t = r.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.uppercased().hasPrefix("NO") ? t : nil
    }

    // 需求里的时间 → 定时方案。「每天8点」这样既有重复又有几点的才自动设（auto）；只说「每天早上」「明早」的给个按钮让用户点
    nonisolated static func schedulePlan(_ spec: String, now: Date = Date()) -> (date: Date, rep: Int, auto: Bool)? {
        let p = Nlp.parse(spec, now: now)
        guard let d = p.date, d > now || p.rep > 0 else { return nil }
        if p.rep > 0 { return (d, p.rep, p.clock) }
        return p.clock ? (d, 0, false) : nil
    }

    // 生成 → 试运行 → 检查输出 → 有问题把错误交还模型修复（云端 4 次，本机 3 次）。不保存，由调用方决定
    static func generate(_ spec: String, progress: @escaping (String) -> Void) async -> Made {
        guard Flavor.scripting else { return Made(out: "此版本不支持脚本技能") }
        guard await AI.available() else { return Made(out: "现在没有可用的 AI 模型：请到 设置 → 云端大脑 填入密钥，或下载本机模型") }
        var m = Made()
        var err = ""
        let cloud = await MainActor.run { CloudLLM.ready }
        var silent = 0
        var local = false
        if !cloud { local = await LLM.localAvailable() }
        let tries = cloud ? 4 : 3
        // 网页真实内容：云端给得多，本机模型和系统模型上下文小，少给一点
        let cap = cloud ? 4000 : (local ? 2500 : 1200)
        var facts = ""
        var seen: Set<String> = []
        func ground(_ u: String) async {
            guard !seen.contains(u), seen.count < 3 else { return }
            seen.insert(u)
            progress("正在读取网页…")
            if let d = await fetchDigest(u, limit: cap) { facts += "【\(u) 的真实内容（开头部分）】\n" + d + "\n\n" }
        }
        for u in urls(in: spec) { await ground(u) }
        for attempt in 1...tries {
            progress(attempt == 1 ? "正在编写脚本…" : "正在修复脚本（第 \(attempt) 次尝试）…")
            // 附上真实内容后，选择器、字段名必须以它为准
            let specF = facts.isEmpty ? spec : spec + "\n\n下面是需求里网址的真实内容，写选择器、字段名和解析逻辑时必须以它为准，不要凭想象：\n" + facts
            var draft: Draft?
            if cloud {
                let prompt = draftPrompt(specF, last: m.code, err: err)
                if let text = await AI.oneShot(rules, prompt, maxTokens: 2600) {
                    draft = parseDraft(text)
                } else {
                    silent += 1
                    if silent >= 2 { err = "模型没有响应，请检查网络和云端大脑的密钥"; break }   // 连着没回应就不再空等
                }
            } else if local {
                draft = await localDraft(specF, m.code, err, attempt)
            } else {
                var prompt = "需求：" + specF
                if attempt > 1 { prompt += "\n上次的代码：\n" + m.code + "\n运行结果：" + err + "\n请修复后重新输出。" }
                let s = LanguageModelSession(instructions: rules)
                if let g = try? await s.respond(to: prompt, generating: SkillDraft.self).content {
                    draft = (g.name, g.desc, g.sample, g.code)
                }
            }
            guard let d = draft else {
                err = "模型没有按格式返回内容"
                continue
            }
            m.name = d.name; m.desc = d.desc; m.sample = d.sample
            m.code = clean(d.code.contains("```") ? extractCode(d.code) : d.code)
            progress("正在测试运行…")
            let r = await testAsync(m.code, d.sample, timeout: 45)
            m.out = r.output
            if r.ok, let why = brokenReason(r.output) {
                err = why + "。输出：" + String(r.output.prefix(200))
                if d.sample.hasPrefix("https://") { await ground(d.sample) }   // 模型自己挑的网址也取回来看看真实结构
                continue
            }
            if r.ok {
                if cloud, attempt < tries {
                    progress("正在检查输出…")
                    if let why = await critique(spec, sample: d.sample, out: r.output) {
                        err = "输出没有满足需求（" + String(why.prefix(160)) + "）。输出：" + String(r.output.prefix(200))
                        if d.sample.hasPrefix("https://") { await ground(d.sample) }
                        continue
                    }
                }
                m.ok = true
                return m
            }
            err = String(r.output.prefix(600)) + (r.logs.isEmpty ? "" : "\n控制台：" + r.logs.suffix(5).joined(separator: " | "))
            if d.sample.hasPrefix("https://") { await ground(d.sample) }
        }
        m.out = err.isEmpty ? m.out : err
        return m
    }

    // 创建并运行：生成成功就保存；需求里说了「每天8点」这类明确的时间，顺手设好定时运行
    static func create(_ spec: String, progress: @escaping (String) -> Void) async -> Made {
        var m = await generate(spec, progress: progress)
        guard m.ok else { return m }
        save(m.name, m.desc, m.code)
        DB.shared.setKV("skill.sample." + m.name, m.sample)
        if let plan = schedulePlan(spec) {
            if plan.auto, schedules(m.name).isEmpty {
                schedule(m.name, input: m.sample, at: plan.date, rep: plan.rep)
                _ = await Tasks.refresh()
                let when = (plan.rep > 0 ? Sys.repText(plan.rep) + " " : "") + Sys.friendly(plan.date)
                m.note = L10n.f("已设为{}自动运行，结果会用通知送达；可在脚本页取消。", when)
            } else {
                m.suggest = (plan.date, plan.rep)
            }
        }
        return m
    }

    // 模型回复里取出代码：优先第一个 ``` 围栏里的内容，其次从第一个 function 开始，都没有就原样
    static func extractCode(_ t: String) -> String {
        if let a = t.range(of: "```") {
            let rest = t[a.upperBound...]
            let body = rest.drop(while: { $0 != "\n" }).dropFirst()   // 跳过 ```js 这一行
            if let b = body.range(of: "```") { return String(body[..<b.lowerBound]) }
            return String(body)
        }
        if let f = t.range(of: "function") { return String(t[f.lowerBound...]) }
        return t
    }

    // 用一句话修改已有脚本：改完自动试运行，报错就把结果交回模型修复（最多 3 次）。不保存，由编辑器决定是否采用
    static func revise(code: String, instruction: String, sample: String, strict: Bool = false, progress: @escaping (String) -> Void) async -> (code: String, ok: Bool, out: String) {
        guard Flavor.scripting else { return (code, false, "此版本不支持脚本技能") }
        var last = ""
        var err = ""
        for attempt in 1...3 {
            progress(attempt == 1 ? "正在修改脚本…" : "正在修复脚本（第 \(attempt) 次尝试）…")
            var prompt = "已有的脚本：\n" + code + "\n\n修改要求：" + instruction
                + "\n\n输出修改后的完整脚本（形式 function(input){ ... return 结果; }），保留原有功能，只输出代码，不要解释，不要 Markdown 围栏。"
            if attempt > 1 { prompt += "\n\n上次修改后的代码：\n" + last + "\n运行结果：" + err + "\n请修复后重新输出完整脚本。" }
            guard let text = await AI.oneShot(rules, prompt, maxTokens: 2000) else {
                err = "模型没有返回内容"
                continue
            }
            last = clean(extractCode(text))
            guard !last.isEmpty else {
                err = "模型没有返回代码"
                continue
            }
            progress("正在测试运行…")
            let r = await testAsync(last, sample, timeout: 45)
            if r.ok {
                // 修复场景要求输出真的有内容：空、undefined 之类还不算修好
                if strict, let why = brokenReason(r.output) { err = why + "。输出：" + String(r.output.prefix(200)); continue }
                return (last, true, r.output)
            }
            err = r.output
        }
        return (code, false, err)
    }

    // MARK: 改过的脚本可以撤销：每次替换前把旧版本存下来，再撤销一次就是重做
    static func sample(_ name: String) -> String { DB.shared.kv("skill.sample." + name) ?? "" }

    static func hasPrevious(_ name: String) -> Bool { DB.shared.kv("skill.prev." + name) != nil }

    static func apply(_ name: String, code: String) {
        guard let row = get(name) else { return }
        DB.shared.setKV("skill.prev." + name, row.s("code"))
        save(name, row.s("desc"), code)
    }

    @discardableResult
    static func undo(_ name: String) -> Bool {
        guard let row = get(name), let prev = DB.shared.kv("skill.prev." + name) else { return false }
        DB.shared.setKV("skill.prev." + name, row.s("code"))
        save(name, row.s("desc"), prev)
        return true
    }

    struct Edited {
        var ok = false
        var changed = false
        var out = ""
    }

    // 按一句话修改已保存的技能：用它自己的示例输入试运行，通过了才替换（旧版本留着可撤销）
    static func edit(_ name: String, instruction: String, input: String = "", progress: @escaping (String) -> Void) async -> Edited {
        guard Flavor.scripting, let row = get(name) else { return Edited(out: "没有这个技能") }
        let smp = input.isEmpty ? sample(name) : input
        let rv = await revise(code: row.s("code"), instruction: instruction, sample: smp, progress: progress)
        guard rv.ok else { return Edited(out: rv.out) }
        apply(name, code: rv.code)
        return Edited(ok: true, changed: true, out: rv.out)
    }

    // 一键修复：先用当前输入重现问题（现在正常就不动它），再把错误、控制台和代码里网址的真实内容一起交给模型改，试运行通过才替换
    static func repair(_ name: String, input: String, progress: @escaping (String) -> Void) async -> Edited {
        guard Flavor.scripting, let row = get(name) else { return Edited(out: "没有这个技能") }
        let code = row.s("code")
        let smp = input.isEmpty ? sample(name) : input
        progress("正在重现问题…")
        let r0 = await testAsync(code, smp, timeout: 45)
        var problem = ""
        if r0.ok {
            guard let why = brokenReason(r0.output) else { return Edited(ok: true, changed: false, out: r0.output) }   // 现在运行正常
            problem = why + "。输出：" + String(r0.output.prefix(200))
        } else {
            problem = String(r0.output.prefix(500)) + (r0.logs.isEmpty ? "" : "\n控制台：" + r0.logs.suffix(5).joined(separator: " | "))
        }
        guard await AI.available() else { return Edited(out: "现在没有可用的 AI 模型：请到 设置 → 云端大脑 填入密钥，或下载本机模型") }
        let cloud = await MainActor.run { CloudLLM.ready }
        var facts = ""
        var seen: [String] = []
        for u in urls(in: code) + urls(in: smp) where !seen.contains(u) && seen.count < 2 {
            seen.append(u)
            progress("正在读取网页…")
            if let d = await fetchDigest(u, limit: cloud ? 4000 : 2000) { facts += "【\(u) 现在的真实内容（开头部分）】\n" + d + "\n\n" }
        }
        var ins = "这个脚本现在运行有问题：" + problem + "\n输入：" + (smp.isEmpty ? "（空）" : smp)
            + "\n可能是网站结构、接口或数据格式变了。请修复，让它对这个输入返回正确的结果，保持原有功能。"
        if !facts.isEmpty { ins += "\n\n下面是脚本里用到的网址现在的真实内容，选择器、字段名必须以它为准，不要凭想象：\n" + facts }
        let rv = await revise(code: code, instruction: ins, sample: smp, strict: true, progress: progress)
        guard rv.ok else { return Edited(out: rv.out) }
        apply(name, code: rv.code)
        return Edited(ok: true, changed: true, out: rv.out)
    }

    // 对话里改脚本：找出说的是哪个技能、是改、修还是撤销。名字完整出现在话里最可靠；说「刚才的脚本」就指最近改过的那个。
    // 想新建脚本的口气（做一个…脚本）、或点名别的语言，一律不算
    nonisolated static func editTarget(_ t: String, names: [String]) -> (name: String, kind: Int)? {
        let low = t.lowercased()
        guard !Agent.wantsScript(t), !low.isEmpty else { return nil }
        let noun = ["脚本", "技能", "script", "skill"].contains { low.contains($0) }
        var name = names.filter { $0.count >= 2 && t.contains($0) }.max { $0.count < $1.count }
        if name == nil, noun, ["刚才", "刚刚", "上一个", "这个脚本", "那个脚本", "刚做的", "刚建的", "刚生成的", "最近的脚本"].contains(where: { t.contains($0) }) {
            name = names.first
        }
        guard let n = name else { return nil }
        if ["撤销", "还原", "恢复原来", "改回去", "回退", "undo"].contains(where: { low.contains($0) }), noun || low.contains("修改") || low.contains("改动") { return (n, 2) }
        if ["修复", "修一下", "修好", "修修", "不好用", "不能用", "用不了", "坏了", "出错", "报错", "失效", "没结果", "跑不通", "fix", "broken"].contains(where: { low.contains($0) }) { return (n, 1) }
        if ["改成", "改为", "修改", "改一下", "改改", "改下", "调整", "优化", "升级", "加上", "加个", "增加", "去掉", "换成", "精简", "缩短"].contains(where: { low.contains($0) }) { return (n, 0) }
        return nil
    }

    // 导入技能包：[{"name","desc","code"}]，也接受单个对象；返回导入数量
    @discardableResult
    static func importPack(_ url: URL) -> Int {
        guard Flavor.scripting else { return 0 }
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        struct S: Decodable { let name: String; let desc: String?; let code: String }
        guard let data = try? Data(contentsOf: url) else { return 0 }
        let dec = JSONDecoder()
        let list = (try? dec.decode([S].self, from: data)) ?? (try? dec.decode(S.self, from: data)).map { [$0] } ?? []
        var n = 0
        for s in list where !s.name.trimmingCharacters(in: .whitespaces).isEmpty && !s.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            save(s.name.trimmingCharacters(in: .whitespaces), s.desc ?? s.name, s.code)
            n += 1
        }
        return n
    }
}
