import SwiftUI
import JavaScriptCore

// 脚本工坊：一句话 → 别处能直接用的脚本（Scriptable、油猴、Python、Shell、Node、Swift 等）。
// 和「脚本技能」的区别：技能在 OSVIA 里运行；这里生成的是普通脚本文件，复制或导出就能用。
// 质量靠三道关：① 按平台写法约束生成 ② 本机检查（JS 类用 JavaScriptCore 编译做真语法检查；各平台的常见坑做规则检查）
// ③ 云端大脑复查（找不存在的 API、缺依赖、答非所问）。有问题就把问题交还模型修，最多 3 轮；交付时如实写出检查了什么、没检查什么。
enum ScriptStudio {
    // MARK: 目标平台
    struct Target: Identifiable, Equatable {
        let id: String
        let label: String
        let ext: String        // 文件后缀（不带点）
        let fence: String      // Markdown 围栏语言
        let keys: [String]     // 说到这些词就认为要这个平台（小写）
        let js: Bool           // 能在本机用 JavaScriptCore 做语法检查
        let run: String        // 怎么用（固定提示，和模型写的 USAGE 互补）
        let rules: String      // 平台写法约束，给模型
    }

    static let targets: [Target] = [
        Target(id: "scriptable", label: "Scriptable", ext: "js", fence: "javascript",
               keys: ["scriptable"], js: true,
               run: "点「导出为文件」，在分享菜单里选 Scriptable 即可导入；也可以存到「文件」里的 Scriptable 文件夹。要在快捷指令里用，添加「运行脚本」动作选它。",
               rules: """
               目标平台：iOS 上的 Scriptable App（JavaScript，系统 JavaScriptCore，支持现代语法、顶层 await 和顶层 return）。
               - 没有 fetch、require、import/export、XMLHttpRequest、localStorage、process、window、document（WebView 里的网页脚本除外）。
               - 联网：const r = new Request(url); r.method = "POST"; r.headers = {...}; r.body = ...; 然后 await r.loadJSON() / loadString() / loadImage() / load()；状态码看 r.response.statusCode。
               - 交互：Alert（title、message、addAction、addCancelAction、addTextField、presentAlert()/presentSheet()，返回按钮序号；addTextField 之后用 textFieldValue(序号) 取值）、Notification（title、body、schedule()）、QuickLook.present(内容)、Safari.open(url)、Safari.openInApp(url)、Pasteboard.copyString(文本)/Pasteboard.paste()、UITable、WebView.loadURL/loadHTML/evaluateJavaScript、DocumentPicker.open()。
               - 小组件：const w = new ListWidget(); w.addText("…")、addStack()、addImage(img)、addSpacer()；w.backgroundColor = new Color("#1c1c1e")；在小组件里 Script.setWidget(w)，在 App 里预览 await w.presentSmall()/presentMedium()/presentLarge()；用 config.runsInWidget 区分运行环境。
               - 输入：args.shortcutParameter（快捷指令传入，可以是文本、列表、字典）、args.plainTexts、args.urls、args.images、args.fileURLs、args.widgetParameter、args.queryParameters。
               - 输出给快捷指令：Script.setShortcutOutput(值)，或在脚本末尾 return 值；跑完调用 Script.complete()。
               - 文件：const fm = FileManager.local() 或 FileManager.iCloud()；fm.documentsDirectory()、fm.joinPath(a, b)、fm.readString/writeString/readImage/writeImage/fileExists/createDirectory/remove；读 iCloud 文件前先 await fm.downloadFileFromiCloud(路径)。
               - 其他：Location.current()、Device.model()/systemVersion()/batteryLevel()、Keychain.get/set、DateFormatter、importModule("模块名")、console.log。
               - 联网拿到的数据结构要先判断再用（字段可能不存在、数组可能为空），不要假设一定有。
               - 文档里没有的 API 不要编造，改用标准 JavaScript 实现。脚本会先在按官方 API 声明做的沙盒里模拟运行，用了不存在的类、方法、属性会被退回重写。
               """),
        Target(id: "userscript", label: "油猴脚本", ext: "user.js", fence: "javascript",
               keys: ["油猴", "篡改猴", "tampermonkey", "greasemonkey", "violentmonkey", "userscript", "用户脚本"], js: true,
               run: "把文件放进 Userscripts（Safari 扩展）的脚本文件夹，或在 Tampermonkey 的「实用工具」里导入；电脑上的 Tampermonkey 也可以直接新建脚本后粘贴。",
               rules: """
               目标平台：浏览器用户脚本（Tampermonkey、Violentmonkey、Userscripts、Stay 等）。
               - 文件必须以元数据块开头：// ==UserScript==，包含 @name、@namespace、@version、@description、@match（写具体站点，如 https://example.com/*）、@run-at（按需）、@grant，以 // ==/UserScript== 结束。
               - 用到 GM_* 或 GM.* 接口才写对应的 @grant（GM_setValue、GM_getValue、GM_xmlhttpRequest、GM_addStyle、GM_registerMenuCommand）；一个都不用就写 // @grant none。跨域请求用 GM_xmlhttpRequest，并为目标域名写 @connect。
               - 用 IIFE 包住：(function () { 'use strict'; ... })();
               - 页面是动态加载的，用 MutationObserver 或轮询等元素出现，不要写固定延时；选择器用稳定的 class 或属性，并要有找不到元素时的兜底。
               - 脚本写好后会在手机上的网页引擎里加载真实页面试运行一遍：选择器的 class、id 必须照着给你的页面内容原样抄，不要凭印象猜；拿到的元素先判断存不存在再用。
               - 只做阅读体验、整理、导出、屏蔽广告这类事；不做自动刷量、绕过付费或验证、窃取数据。
               """),
        Target(id: "node", label: "Node.js", ext: "js", fence: "javascript",
               keys: ["node.js", "nodejs", "node 脚本", "node脚本"], js: true,
               run: "在电脑终端运行：node 文件名.js（需要 Node.js 20 或更新）。",
               rules: """
               目标平台：Node.js 20+，CommonJS：用 require，不用 import/export，不用顶层 await。
               - 联网用全局 fetch（Node 18+ 自带）；入口写成 async function main() { ... }，末尾 main().catch(e => { console.error(e.message); process.exit(1); });
               - 优先只用内置模块（fs、path、os、https、child_process、readline）；确实要第三方包，在 USAGE 里写 npm install 命令。
               - 命令行参数用 process.argv，并给默认值，直接运行就能看到效果。
               """),
        Target(id: "python", label: "Python", ext: "py", fence: "python",
               keys: ["python", "py脚本", "py 脚本"], js: false,
               run: "在电脑终端运行：python3 文件名.py；iPhone 上可以用 Pyto 或 Pythonista 打开。",
               rules: """
               目标平台：Python 3.9+（macOS、Linux、Windows，也可在 iOS 的 Pyto、Pythonista 里运行）。
               - 优先只用标准库（urllib.request、json、csv、pathlib、argparse、datetime、re、subprocess、sqlite3）；确实要第三方库才用，并在 USAGE 里写 pip install 命令。
               - 写成 def main(): ... 加 if __name__ == "__main__": main()；命令行参数用 argparse 并给默认值，直接运行就能看到效果。
               - 网络请求设置 timeout 和 User-Agent，捕获异常并给出清楚的提示；读写文件指定 encoding="utf-8"。
               - 不用 Python 2 语法。
               """),
        Target(id: "applescript", label: "AppleScript", ext: "applescript", fence: "applescript",
               keys: ["applescript"], js: false,
               run: "在 Mac 的终端运行：osascript 文件名.applescript，或在「脚本编辑器」里打开。",
               rules: """
               目标平台：macOS 的 AppleScript（osascript 或「脚本编辑器」运行）。
               - 只用 macOS 自带 App 的真实可用词汇；操作前用 tell application "名字" 并检查 App 是否存在；需要时用 do shell script 调用命令行。
               - 把 App 名、路径、文本这些可改的值放在脚本开头的变量里；出错时用 try ... on error errMsg 给出清楚提示。
               """),
        Target(id: "swift", label: "Swift", ext: "swift", fence: "swift",
               keys: ["swift"], js: false,
               run: "在 Mac 的终端运行：swift 文件名.swift（需要安装 Xcode 或命令行工具）。",
               rules: """
               目标平台：单文件 Swift 脚本（macOS 上 swift 文件名.swift 直接运行，Swift 5.9+）。
               - 只用 Foundation（需要时加 import Foundation）；入口直接写顶层代码；命令行参数用 CommandLine.arguments 并给默认值。
               - 网络请求用 URLSession，同步等待可以用 DispatchSemaphore 或 async + Task，并让脚本在完成前不退出；错误要打印到标准错误并以非零状态退出。
               """),
        Target(id: "powershell", label: "PowerShell", ext: "ps1", fence: "powershell",
               keys: ["powershell", "pwsh"], js: false,
               run: "在 PowerShell 中运行：./文件名.ps1（可能需要先执行 Set-ExecutionPolicy -Scope Process Bypass）。",
               rules: """
               目标平台：PowerShell 7（尽量兼容 Windows PowerShell 5.1）。
               - 脚本开头用 param() 声明参数并给默认值；开头加 $ErrorActionPreference = 'Stop'；错误用 try/catch 给出清楚提示。
               - 路径用 Join-Path；输出用对象或 Write-Output，调试信息用 Write-Verbose。
               """),
        Target(id: "batch", label: "Windows 批处理", ext: "bat", fence: "bat",
               keys: ["批处理", ".bat", "bat脚本", "bat 脚本", "cmd 脚本", "cmd脚本"], js: false,
               run: "在 Windows 上双击运行，或在 cmd 里执行：文件名.bat。",
               rules: """
               目标平台：Windows cmd 批处理（.bat）。
               - 第一行 @echo off，需要中文时第二行 chcp 65001 >nul；变量用 set "名=值" 的写法；路径一律加引号；用 if errorlevel 检查关键命令的结果；结束前 pause 方便看结果。
               """),
        Target(id: "shell", label: "Shell", ext: "sh", fence: "bash",
               keys: ["bash", "shell", "zsh", "终端脚本", "命令行脚本", "sh脚本", "sh 脚本"], js: false,
               run: "在终端运行：chmod +x 文件名.sh && ./文件名.sh；iPhone 上可以在 a-Shell 或 iSH 里运行。",
               rules: """
               目标平台：bash（macOS、Linux，也可在 iOS 的 a-Shell、iSH 里运行；尽量兼容 macOS 自带的 bash 3.2：不用关联数组、mapfile）。
               - 第一行 #!/usr/bin/env bash，随后 set -euo pipefail（需要容错的命令单独处理）。
               - 变量一律加引号，路径要能处理空格；用 command -v 检查依赖，缺了就提示怎么安装。
               - 提供 usage 函数和参数校验；删除、覆盖这类危险操作前先确认，或提供 --dry-run。
               - 优先使用系统自带命令；要用 curl、jq 等先检查是否存在。
               """),
    ]

    private static let common = """
    你是资深脚本工程师。按用户需求写一份完整、可以直接运行的脚本。
    通用要求：
    1. 先想清楚输入、输出和边界情况；代码必须完整，不留 TODO、省略号、伪代码。
    2. 全程容错：网络失败、数据为空、权限被拒都给出清楚的提示，不要崩溃，也不要静默失败。
    3. 需要用户自己填的东西（密钥、账号、路径、网址）集中放在脚本开头的常量里，并在 USAGE 里说明去哪里取；不要编造看起来真实的密钥。
    4. 少用第三方依赖；确实要用就在 USAGE 里写清楚安装方法。
    5. 注释用需求的语言，简短，只写必要的。
    6. 不写恶意软件、盗号、勒索、键盘记录、刷量作弊这类脚本。
    7. 用到网络接口时，只用你确定真实存在的公开服务（域名和路径都要对）；不确定的不要猜，放进开头的常量让用户自己填。交付前会探测代码里写死的网址，域名不存在的会被退回重写。
    """

    private static let format = """
    严格按下面的格式输出，不要输出别的内容，CODE 里不要加 ``` 围栏：
    NAME: 脚本名（简短，4 到 12 个字；需求是外语时用该语言）
    DESC: 一句话说明它做什么
    USAGE: 怎么用（1 到 4 行：放到哪里、怎么运行、需要先填什么）
    CODE:
    完整代码
    """

    // MARK: 识别
    nonisolated static func target(id: String) -> Target? { targets.first { $0.id == id } }

    // 句子里说了哪个平台。SwiftUI 不算 Swift 脚本
    nonisolated static func target(in text: String) -> Target? {
        let low = text.lowercased().replacingOccurrences(of: "swiftui", with: "")
        return targets.first { t in t.keys.contains { low.contains($0) } }
    }

    // 对话里「帮我写个 Scriptable 脚本……」这类生成请求：要同时有平台、脚本字样和「写/做/生成」。解释、排错、提问不算
    nonisolated static func wantsTarget(_ text: String) -> Target? {
        let low = text.lowercased()
        guard text.count <= 600, !low.contains("```"), let t = target(in: text) else { return nil }
        let nouns = ["脚本", "script", "代码", "程序", "小工具"]
        guard nouns.contains(where: { low.contains($0) }) else { return nil }
        let ask = ["解释", "什么意思", "为什么", "报错", "怎么回事", "区别", "哪个好", "怎么", "如何", "能不能", "可以吗", "哪里", "看看", "写错", "什么问题", "有什么", "what is", "explain", "difference", "debug", "how to", "how do", "how can"]
        if ask.contains(where: { low.contains($0) }) { return nil }
        let make = ["做一个", "做个", "写一个", "写个", "写段", "写一段", "写一份", "写一套", "生成一个", "生成个", "生成一段", "帮我做", "帮我写", "帮我生成", "创建一个", "创建个", "编一个", "弄一个", "弄个", "搞一个", "搞个", "整一个", "整个", "来一个", "来个", "开发一个", "实现一个", "我要一个", "我想要一个", "想要一个", "新建一个", "给我写", "给我做", "给我生成", "给我一个", "给我个", "生成", "写出", "做出",
                    "write a", "write me", "make a", "make me", "create a", "generate a", "build a", "i need a"]
        return make.contains { low.contains($0) } ? t : nil
    }

    // 刚生成完脚本，接着说「加上失败重试」「把输出改成英文」「这个脚本报错了」：要同时有指代、修改动作，且不是新的生成请求
    nonisolated static func isFollowUp(_ text: String) -> Bool {
        let low = text.lowercased()
        guard text.count <= 200, wantsTarget(text) == nil else { return false }
        let ref = ["脚本", "代码", "script", "code", "刚才", "上面", "上一个", "它", "这个", "那个", "输出", "默认"]
        let act = ["改成", "改为", "改一下", "改下", "加上", "加个", "加一个", "增加", "去掉", "去除", "删掉", "删除", "换成", "优化", "修一下", "修复", "不对", "不行", "报错", "出错", "有问题", "不能用", "跑不了", "支持", "再加", "还要", "另外", "add ", "change ", "remove ", "fix ", "make it", "also "]
        let q = ["为什么", "怎么运行", "怎么用", "怎么导入", "how do i", "how to run"]
        return ref.contains { low.contains($0) } && act.contains { low.contains($0) } && !q.contains { low.contains($0) }
    }

    nonisolated static func isUndo(_ text: String) -> Bool {
        let low = text.lowercased()
        guard text.count <= 60 else { return false }
        let other = ["提醒", "闹钟", "日程", "日历", "事件", "待办", "任务", "邮件", "定时", "记忆"]
        if other.contains(where: { low.contains($0) }) { return false }
        return ["撤销", "还原", "改回去", "恢复上一版", "undo", "revert"].contains { low.contains($0) }
    }

    // 明显恶意或作弊的需求不写
    nonisolated static func refusal(_ spec: String) -> String? {
        let low = spec.lowercased()
        let bad = ["刷赞", "刷粉", "刷量", "刷单", "外挂", "盗号", "盗取", "窃取", "木马", "勒索", "键盘记录", "钓鱼网站", "ddos", "破解密码", "keylogger", "ransomware", "phishing"]
        if bad.contains(where: { low.contains($0) }) { return "这类脚本我不会写（涉及作弊、盗取或破坏）。换一个正当的需求试试。" }
        return nil
    }

    // MARK: 本机检查
    private final class ErrBox { var msg: String? }

    // 用 JavaScriptCore 编译（不执行）做语法检查，行号已扣掉包装行
    nonisolated static func jsSyntaxError(_ code: String) -> String? {
        guard let ctx = JSContext() else { return nil }
        let box = ErrBox()
        ctx.exceptionHandler = { _, e in
            guard let e, e.isObject else { box.msg = "语法错误"; return }
            let m = e.objectForKeyedSubscript("message")?.toString() ?? "语法错误"
            if let ln = e.objectForKeyedSubscript("line"), ln.isNumber, ln.toInt32() > 1 {
                box.msg = "第 \(ln.toInt32() - 1) 行：" + m
            } else {
                box.msg = m
            }
        }
        var src = code
        if src.hasPrefix("#!") { src = "//" + String(src.dropFirst(2)) }
        _ = ctx.evaluateScript("(async function(){\n" + src + "\n})")
        return box.msg
    }

    nonisolated private static func has(_ code: String, _ pattern: String) -> Bool {
        code.range(of: pattern, options: .regularExpression) != nil
    }

    // 去掉整行注释，规则检查只看真正的代码
    nonisolated private static func body(_ code: String) -> String {
        code.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    }

    private static let pipNames: [String: String] = [
        "requests": "requests", "bs4": "beautifulsoup4", "lxml": "lxml", "numpy": "numpy", "pandas": "pandas", "yaml": "pyyaml",
        "PIL": "pillow", "openpyxl": "openpyxl", "matplotlib": "matplotlib", "selenium": "selenium", "aiohttp": "aiohttp", "httpx": "httpx",
        "flask": "flask", "dotenv": "python-dotenv", "pyperclip": "pyperclip", "tqdm": "tqdm", "cv2": "opencv-python", "scipy": "scipy",
        "feedparser": "feedparser", "docx": "python-docx", "pypdf": "pypdf", "PyPDF2": "PyPDF2", "openai": "openai", "playwright": "playwright",
        "schedule": "schedule", "pytz": "pytz", "dateutil": "python-dateutil", "rich": "rich", "click": "click", "psutil": "psutil",
    ]

    private static let gmKnown: Set<String> = [
        "GM_addStyle", "GM_addElement", "GM_setValue", "GM_getValue", "GM_deleteValue", "GM_listValues", "GM_setValues", "GM_getValues", "GM_deleteValues",
        "GM_addValueChangeListener", "GM_removeValueChangeListener", "GM_getResourceText", "GM_getResourceURL", "GM_registerMenuCommand",
        "GM_unregisterMenuCommand", "GM_openInTab", "GM_xmlhttpRequest", "GM_download", "GM_notification", "GM_setClipboard", "GM_info", "GM_log",
        "GM_getTab", "GM_saveTab", "GM_getTabs", "GM_cookie", "GM_webRequest",
        "GM.addStyle", "GM.addElement", "GM.setValue", "GM.getValue", "GM.deleteValue", "GM.listValues", "GM.setValues", "GM.getValues", "GM.deleteValues",
        "GM.getResourceUrl", "GM.registerMenuCommand", "GM.openInTab", "GM.xmlHttpRequest", "GM.download", "GM.notification", "GM.setClipboard", "GM.info", "GM.log",
        "GM.getTab", "GM.saveTab", "GM.getTabs", "GM.cookie",
    ]

    private static let nodeBuiltin: Set<String> = [
        "fs", "path", "os", "http", "https", "crypto", "child_process", "url", "util", "readline", "events", "stream", "zlib", "buffer",
        "assert", "net", "dns", "timers", "process", "querystring", "string_decoder", "tty", "worker_threads", "perf_hooks", "module",
    ]

    nonisolated private static func matches(_ code: String, _ pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = code as NSString
        return re.matches(in: code, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            m.numberOfRanges > 1 ? ns.substring(with: m.range(at: 1)) : nil
        }
    }

    // 返回 issues（必须修的问题）和 notes（提醒用户的事，比如要先装依赖）
    nonisolated static func check(_ t: Target, _ code: String) -> (issues: [String], notes: [String]) {
        var issues: [String] = []
        var notes: [String] = []
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return (["代码是空的"], []) }
        if trimmed.contains("```") { issues.append("代码里混进了 ``` 围栏，只能是纯代码") }
        if t.js, let e = jsSyntaxError(code) { issues.append("语法错误（" + e + "）") }
        let src = t.js ? body(code) : code
        switch t.id {
        case "scriptable":
            if has(src, "(^|[^A-Za-z0-9_$.])fetch\\s*\\(") { issues.append("Scriptable 没有 fetch，网络请求要用 new Request(url) 再 await req.loadJSON() / loadString()") }
            if has(src, "(^|[^A-Za-z0-9_$.])require\\s*\\(") { issues.append("Scriptable 没有 require，引用模块用 importModule(\"名字\")") }
            if has(src, "XMLHttpRequest|localStorage|sessionStorage") { issues.append("Scriptable 里没有 XMLHttpRequest / localStorage，网络用 Request，存东西用 FileManager 或 Keychain") }
            if has(src, "(^|[^A-Za-z0-9_$.])process\\.(argv|env|exit|cwd)") { issues.append("Scriptable 没有 process，输入用 args，结束用 Script.complete()") }
        case "userscript":
            let hs = code.range(of: "// ==UserScript==")
            let he = code.range(of: "// ==/UserScript==")
            if let hs, let he, hs.upperBound <= he.lowerBound {
                let head = String(code[hs.upperBound..<he.lowerBound])
                let rest = String(code[he.upperBound...])
                if !head.contains("@name") { issues.append("元数据块缺少 @name") }
                if !head.contains("@match") && !head.contains("@include") { issues.append("元数据块缺少 @match（写明在哪些网址生效）") }
                let used = Set(matches(rest, "\\b(GM_[A-Za-z]+|GM\\.[A-Za-z]+)\\b")).sorted()
                let grants = Set(matches(head, "@grant\\s+(\\S+)"))
                let grantNone = grants.contains("none")
                let unknownGM = used.filter { !gmKnown.contains($0) }
                if !unknownGM.isEmpty { issues.append("油猴里没有这些接口：" + unknownGM.joined(separator: "、") + "。常用的有 GM_getValue、GM_setValue、GM_xmlhttpRequest、GM_addStyle、GM_registerMenuCommand、GM_notification、GM_setClipboard、GM_openInTab") }
                if !used.isEmpty && (grants.isEmpty || grantNone) {
                    issues.append("用到了 GM_ 接口，元数据块里要写对应的 // @grant GM_xxx，不能写 @grant none")
                } else {
                    let missing = used.filter { gmKnown.contains($0) && !grants.contains($0) }
                    if !missing.isEmpty { issues.append("用到了 " + missing.joined(separator: "、") + "，元数据块里没有对应的 // @grant 行") }
                }
                if has(rest, "GM_xmlhttpRequest|GM\\.xmlHttpRequest") && !head.contains("@connect") { issues.append("GM_xmlhttpRequest 跨域请求要在元数据块里写 // @connect 目标域名") }
                if head.contains("@match *://*/*") || head.contains("@match https://*/*") || head.contains("@match *") { notes.append("匹配范围是所有网站，建议改成具体站点，避免在不相关的页面运行。") }
            } else {
                issues.append("缺少元数据块：文件最开头必须是 // ==UserScript== … // ==/UserScript==")
            }
        case "node":
            if has(src, "(?m)^\\s*(import\\s.+from\\s|export\\s)") { issues.append("Node 脚本要用 CommonJS（require），不要用 import/export") }
            var deps = Set<String>()
            for m in matches(src, "require\\(\\s*['\"]([^'\"]+)['\"]\\s*\\)") {
                if m.hasPrefix(".") || m.hasPrefix("node:") { continue }
                let parts = m.split(separator: "/")
                let root = m.hasPrefix("@") ? parts.prefix(2).joined(separator: "/") : String(parts.first ?? "")
                if !root.isEmpty, !nodeBuiltin.contains(root) { deps.insert(root) }
            }
            if !deps.isEmpty { notes.append("需要先安装依赖：npm install " + deps.sorted().joined(separator: " ")) }
        case "python":
            if has(code, "(?m)^\\s*print\\s+[^\\s(=]") { issues.append("用了 Python 2 的 print 写法，要写 print(...)") }
            var deps = Set<String>()
            for m in matches(code, "(?m)^\\s*(?:import|from)\\s+([A-Za-z_][A-Za-z0-9_]*)") {
                if let p = pipNames[m] { deps.insert(p) }
            }
            if !deps.isEmpty { notes.append("需要先安装依赖：pip install " + deps.sorted().joined(separator: " ")) }
        default:
            break
        }
        let ph = ["YOUR_API_KEY", "YOUR_TOKEN", "你的密钥", "你的API", "<API_KEY>", "xxxxxxxx"]
        if ph.contains(where: { code.contains($0) }) { notes.append("脚本里有需要你自己填的密钥或账号，先按「怎么用」里的说明填好。") }
        return (issues, notes)
    }

    // 补上各平台约定的第一行，统一换行
    nonisolated static func finalize(_ t: Target, _ code: String) -> String {
        var c = code.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let sheb: [String: String] = ["python": "#!/usr/bin/env python3", "shell": "#!/usr/bin/env bash", "node": "#!/usr/bin/env node"]
        if let s = sheb[t.id], !c.hasPrefix("#!") { c = s + "\n" + c }
        return c + "\n"
    }

    // MARK: 数据
    struct Item: Identifiable, Codable, Equatable {
        var id = UUID().uuidString
        var name = ""
        var desc = ""
        var usage = ""
        var target = ""
        var code = ""
        var spec = ""
        var date = Date().timeIntervalSince1970
        var checks: [String] = []      // 通过的检查（固定中文，显示时翻译）
        var warn: [String] = []        // 没解决的问题
        var notes: [String] = []       // 提醒（依赖、要填的密钥）
        var prev: String?              // 上一版代码，用来撤销
    }

    struct Made {
        var item: Item?
        var ok = false
        var out = ""
    }

    private static let storeKey = "scriptstudio.items"

    static func list() -> [Item] {
        guard let s = DB.shared.kv(storeKey), let d = s.data(using: .utf8), let a = try? JSONDecoder().decode([Item].self, from: d) else { return [] }
        return a
    }

    static func item(_ id: String) -> Item? { list().first { $0.id == id } }

    private static func write(_ a: [Item]) {
        guard let d = try? JSONEncoder().encode(Array(a.prefix(40))), let s = String(data: d, encoding: .utf8) else { return }
        DB.shared.setKV(storeKey, s)
    }

    static func save(_ it: Item) {
        var a = list()
        a.removeAll { $0.id == it.id }
        a.insert(it, at: 0)
        write(a)
    }

    static func remove(_ id: String) {
        var a = list()
        a.removeAll { $0.id == id }
        write(a)
    }

    // 导出成文件：文件名只留字母数字空格和 . _ -
    static func exportURL(_ it: Item) -> URL? {
        guard let t = target(id: it.target) else { return nil }
        var base = ""
        for u in it.name.unicodeScalars {
            if CharacterSet.alphanumerics.contains(u) || " ._-".unicodeScalars.contains(u) { base.unicodeScalars.append(u) } else { base += "-" }
        }
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: " .-"))
        if base.isEmpty { base = "script" }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(String(base.prefix(40)) + "." + t.ext)
        do {
            try it.code.write(to: u, atomically: true, encoding: .utf8)
            return u
        } catch {
            return nil
        }
    }

    // MARK: 解析
    struct Draft {
        var name = ""
        var desc = ""
        var usage = ""
        var code = ""
    }

    nonisolated static func parse(_ text: String) -> Draft? {
        guard let cr = text.range(of: "CODE:") else { return nil }
        let head = String(text[..<cr.lowerBound]).replacingOccurrences(of: "**", with: "")
        var code = String(text[cr.upperBound...])
        if code.contains("```") { code = Skills.extractCode(code) }
        code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if code.hasSuffix("```") { code = String(code.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !code.isEmpty else { return nil }
        var d = Draft()
        d.code = code
        var cur = ""
        for line in head.components(separatedBy: "\n") {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("NAME:") {
                cur = "n"
                d.name = String(l.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if l.hasPrefix("DESC:") {
                cur = "d"
                d.desc = String(l.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if l.hasPrefix("USAGE:") {
                cur = "u"
                d.usage = String(l.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if !l.isEmpty, cur == "u" {
                d.usage += (d.usage.isEmpty ? "" : "\n") + l
            }
        }
        if d.name.isEmpty { d.name = "新脚本" }
        if d.desc.isEmpty { d.desc = d.name }
        return d
    }

    // MARK: 生成
    nonisolated static func prompt(_ spec: String, _ t: Target, base: String?, facts: String, last: String, issues: [String]) -> String {
        var p: String
        if let b = base {
            p = "按要求修改下面这份 \(t.label) 脚本，输出修改后的完整脚本（不是补丁，不要省略没改的部分）。\n修改要求：" + spec + "\n\n现有脚本：\n" + b
        } else {
            p = "需求：" + spec + "\n目标：\(t.label) 脚本（文件后缀 .\(t.ext)）。"
        }
        if !facts.isEmpty { p += "\n\n需求里网址的真实内容（解析字段、写选择器时必须以它为准，不要凭想象）：\n" + facts }
        if !issues.isEmpty {
            p += "\n\n上一版代码：\n" + last + "\n\n它有下面这些问题，请逐条修掉后输出完整的新版本：\n" + issues.map { "- " + $0 }.joined(separator: "\n")
        }
        return p + "\n\n" + format
    }

    static func system(_ t: Target) -> String { common + "\n\n" + t.rules }

    // 云端大脑当审查员：只找会跑不起来或明显做错的问题
    private static func review(_ t: Target, _ spec: String, _ code: String) async -> [String]? {
        let ins = "你是严格的代码审查员。只找会让脚本直接运行失败或明显没做到需求的问题：语法错误、不存在的函数或参数、未定义的变量、缺少依赖、平台不支持的写法、与需求不符。不要提风格建议，不要重写代码。"
        let p = "目标平台与约束：\n" + t.rules + "\n\n需求：" + spec + "\n\n代码：\n" + String(code.prefix(9000)) + "\n\n没有这类问题只回答 OK。有就回答 NO:，后面每行一条（最多 5 条），写明位置和改法。"
        guard let r = await AI.oneShot(ins, p, maxTokens: 600, local: false) else { return nil }
        let s = r.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.uppercased().hasPrefix("NO") else { return [] }
        let lines = s.dropFirst(2).components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " :：-•*\t")) }
            .filter { !$0.isEmpty }
        return Array(lines.prefix(5).map { String($0.prefix(240)) })
    }

    // 生成 → 检查 → 复查 → 有问题交还模型修。base 不为空表示在现有脚本上改
    static func generate(_ spec: String, target t: Target, base: Item? = nil, progress: @escaping (String) -> Void) async -> Made {
        guard Flavor.scripting else { return Made(out: "此版本不支持脚本") }
        if let why = refusal(spec) { return Made(out: why) }
        guard await AI.available() else { return Made(out: "现在没有可用的 AI 模型：请到 设置 → 云端大脑 填入密钥，或下载本机模型") }
        let cloud = await MainActor.run { CloudLLM.ready }
        let tries = cloud ? 3 : 2
        var facts = ""
        if base == nil {
            for u in Skills.urls(in: spec).prefix(2) {
                progress("正在读取网页…")
                if let d = await Skills.fetchDigest(u, limit: cloud ? 3500 : 1500) { facts += "【\(u)】\n" + d + "\n\n" }
            }
        }
        var d = Draft()
        var issues: [String] = []
        var notes: [String] = []
        var silent = 0
        var reviewed = false
        var simulated = 0   // 0 没跑 1 跑了没发现问题但没跑完 2 从头跑到尾没问题
        var simCheck = ""   // 油猴网页试运行的结论
        var simNotes: [String] = []
        var linkCheck = ""  // 接口地址检查的结论
        var realCheck = false   // 用真实接口数据试跑通过
        var attempt = 0
        while attempt < tries {
            attempt += 1
            progress(attempt == 1 ? "正在编写脚本…" : "正在修复…")
            let p = prompt(spec, t, base: base?.code, facts: facts, last: d.code, issues: issues)
            guard let text = await AI.oneShot(system(t), p, maxTokens: cloud ? 4500 : 1800) else {
                silent += 1
                issues = ["模型没有响应"]
                if silent >= 2 { break }
                continue
            }
            guard var nd = parse(text) else {
                issues = ["没有按格式输出：要有 NAME、DESC、USAGE、CODE 四段，CODE 是纯代码"]
                continue
            }
            nd.code = finalize(t, nd.code)
            d = nd
            progress("正在检查…")
            let r = check(t, d.code)
            issues = r.issues
            notes = r.notes
            reviewed = false
            simulated = 0
            simCheck = ""
            simNotes = []
            linkCheck = ""
            realCheck = false
            if issues.isEmpty, t.id == "userscript" {
                progress("正在网页里试运行…")
                let rep = await UserscriptSim.simulate(d.code, spec: (base?.spec ?? "") + "\n" + spec, fetch: ScriptableSim.liveFetch)
                var found = rep.issues.map { "网页试运行：" + $0 }
                if found.isEmpty, attempt < tries { found = rep.soft.map { "网页试运行：" + $0 } }
                if found.isEmpty, attempt >= tries { simNotes += rep.soft }
                simNotes += rep.notes
                issues = found
                if issues.isEmpty, rep.ran, rep.soft.isEmpty { simCheck = rep.summary }
            }
            if issues.isEmpty, t.id == "scriptable" {
                progress("正在模拟运行…")
                let sim = await ScriptableSim.simulate(d.code)
                var found = sim.issues.map { "模拟运行：" + $0 }
                if found.isEmpty, attempt < tries { found = sim.soft.map { "真实数据试跑：" + $0 } }
                if found.isEmpty, attempt >= tries { simNotes += sim.soft }
                issues = found
                simulated = issues.isEmpty ? (sim.completed ? 2 : 1) : 0
                if issues.isEmpty, sim.verified { realCheck = true }
            }
            if issues.isEmpty {
                progress("正在检查接口地址…")
                let lr = await ScriptLinks.check(d.code, spec: (base?.spec ?? "") + "\n" + spec)
                var found = lr.issues.map { "接口地址：" + $0 }
                if found.isEmpty, attempt < tries { found = lr.soft.map { "接口地址：" + $0 } }
                if found.isEmpty, attempt >= tries { simNotes += lr.soft }
                issues = found
                if issues.isEmpty, lr.allOK { linkCheck = "接口地址检查通过：脚本里写死的网址都能访问到（只确认地址存在，不保证参数和返回内容正确）" }
            }
            if issues.isEmpty, cloud, attempt < tries {
                progress("正在复查…")
                if let rv = await review(t, spec, d.code) {
                    issues = rv
                    reviewed = rv.isEmpty
                }
            }
            if issues.isEmpty { break }
        }
        guard !d.code.isEmpty else { return Made(out: issues.first ?? "模型没有返回内容") }
        var it = Item()
        it.id = base?.id ?? UUID().uuidString
        it.name = base?.name ?? d.name
        it.desc = d.desc
        it.usage = d.usage
        it.target = t.id
        it.code = d.code
        it.spec = base?.spec ?? spec
        it.notes = notes + simNotes
        it.warn = issues
        it.prev = base?.code
        if issues.isEmpty {
            it.checks.append(t.js ? "语法检查通过（已用 JavaScriptCore 编译，没有实际运行）" : "写法检查通过（没有在手机上运行，手机上没有这个运行环境）")
            if simulated == 2 { it.checks.append("模拟运行通过：按官方 API 声明在沙盒里从头跑到尾，API 名字和调用方式没有问题（没有联网、没有真实数据，不保证结果正是你要的）") }
            if simulated == 1 { it.checks.append("模拟运行没发现 API 用法问题（脚本有些步骤要真实数据，没能在沙盒里跑完）") }
            if realCheck { it.checks.append("真实数据试跑通过：脚本请求的公开接口已按真实返回的内容跑完，字段路径没有出错（接口内容随时间变化，不保证显示的结果正是你要的）") }
            if !simCheck.isEmpty { it.checks.append(simCheck) }
            if !linkCheck.isEmpty { it.checks.append(linkCheck) }
            if reviewed { it.checks.append("模型复查：没发现会导致运行失败的问题") }
        }
        if !cloud { it.notes.append("这份脚本由本机模型写成，复杂需求更容易出错；在 设置 → 云端大脑 填入密钥后会多一轮复查，质量更稳。") }
        return Made(item: it, ok: issues.isEmpty, out: issues.joined(separator: "；"))
    }

    // 新建并保存（有问题的草稿也保存，可以继续让 AI 改）
    static func create(_ spec: String, target t: Target, progress: @escaping (String) -> Void) async -> Made {
        let r = await generate(spec, target: t, progress: progress)
        if let it = r.item { save(it) }
        return r
    }

    // 在现有脚本上按一句话修改，保留上一版用于撤销
    static func revise(_ id: String, instruction: String, progress: @escaping (String) -> Void) async -> Made {
        guard let base = item(id), let t = target(id: base.target) else { return Made(out: "找不到这个脚本") }
        let r = await generate(instruction, target: t, base: base, progress: progress)
        guard var it = r.item else { return r }
        // 改坏了（有没解决的问题）就不替换，原脚本原样保留
        if !r.ok { return Made(item: nil, ok: false, out: r.out) }
        it.date = Date().timeIntervalSince1970
        save(it)
        return Made(item: it, ok: true, out: "")
    }

    static func undo(_ id: String) -> Bool {
        guard var it = item(id), let p = it.prev else { return false }
        it.prev = it.code
        it.code = p
        it.warn = []
        let r = target(id: it.target).map { check($0, p) }
        it.notes = r?.notes ?? []
        it.checks = []
        save(it)
        return true
    }

    // 对话里的回复：固定文字按当前语言翻译，代码原样放进围栏
    static func chatReply(_ r: Made, target t: Target) -> String {
        guard let it = r.item else { return L10n.tr("没能生成脚本：") + L10n.tr(r.out) }
        var s = L10n.f("已生成 {} 脚本「{}」：{}", t.label, it.name, it.desc) + "\n\n"
        s += "```" + t.fence + "\n" + it.code + "```\n\n"
        if !it.usage.isEmpty { s += L10n.tr("用法：") + "\n" + it.usage + "\n\n" }
        s += L10n.tr(t.run) + "\n\n"
        for c in it.checks { s += "✓ " + L10n.tr(c) + "\n" }
        for n in it.notes { s += "• " + L10n.tr(n) + "\n" }
        for w in it.warn { s += "⚠︎ " + w + "\n" }
        if !it.warn.isEmpty { s += L10n.tr("上面这些问题我没能自动解决，可以在 脚本技能 → 我的脚本文件 里让 AI 继续改。") + "\n" }
        s += "\n" + L10n.tr("文件已附在下面，可以分享或存到「文件」；也保存在 脚本技能 → 我的脚本文件，可以继续让 AI 修改。")
        s += "\n" + L10n.tr("想改的话直接接着说，比如「加上失败重试」「输出改成英文」；改坏了说「撤销」。")
        return s
    }
}

// MARK: 脚本文件详情：代码、复制、导出、让 AI 改
struct ScriptItemView: View {
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var item: ScriptStudio.Item?
    @State private var exportURL: URL?
    @State private var ask = ""
    @State private var busy = false
    @State private var status = ""
    @State private var msg = ""
    @State private var copied = false

    var body: some View {
        List {
            if let it = item {
                let tg = ScriptStudio.target(id: it.target)
                Section {
                    Text(verbatim: it.desc).font(.subheadline)
                    if let tg {
                        Text(verbatim: tg.label + " · ." + tg.ext).font(.caption).foregroundStyle(.secondary)
                    }
                    if !it.usage.isEmpty {
                        Text(verbatim: it.usage).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let tg {
                        Text(verbatim: L10n.tr(tg.run)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    ForEach(it.checks, id: \.self) { c in
                        Label { Text(verbatim: L10n.tr(c)).font(.footnote) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    }
                    ForEach(it.notes, id: \.self) { n in
                        Label { Text(verbatim: L10n.tr(n)).font(.footnote) } icon: { Image(systemName: "info.circle").foregroundStyle(.blue) }
                    }
                    ForEach(it.warn, id: \.self) { w in
                        Label { Text(verbatim: w).font(.footnote) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    }
                } header: { Text("检查结果") }
                Section("代码") {
                    ScrollView(.horizontal) {
                        Text(verbatim: it.code).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: true, vertical: true)
                    }
                    Button {
                        UIPasteboard.general.string = it.code
                        copied = true
                    } label: {
                        Label { Text(verbatim: copied ? L10n.tr("已复制") : L10n.tr("复制代码")) } icon: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                    }
                    if let u = exportURL {
                        ShareLink(item: u) { Label("导出为文件", systemImage: "square.and.arrow.up") }
                    }
                }
                Section("让 AI 改一下") {
                    TextField("例如：加上失败重试；输出改成英文", text: $ask, axis: .vertical).lineLimit(1...3)
                    Button { revise() } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView() }
                            Text(busy ? status : L10n.tr("修改")).frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || ask.trimmingCharacters(in: .whitespaces).isEmpty)
                    .listRowBackground(Color.clear)
                    if it.prev != nil {
                        Button { undo() } label: { Label("撤销上一次修改", systemImage: "arrow.uturn.backward") }.disabled(busy)
                    }
                    if !msg.isEmpty { Text(verbatim: msg).font(.footnote).foregroundStyle(.secondary) }
                }
                Section {
                    Button(role: .destructive) {
                        ScriptStudio.remove(id)
                        dismiss()
                    } label: { Label("删除这个脚本", systemImage: "trash") }
                }
            } else {
                Text("找不到这个脚本").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(item?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .onAppear(perform: load)
    }

    func load() {
        item = ScriptStudio.item(id)
        exportURL = item.flatMap { ScriptStudio.exportURL($0) }
    }

    func revise() {
        let s = ask
        hideKeyboard()
        busy = true
        msg = ""
        status = L10n.tr("准备中…")
        Task {
            let r = await ScriptStudio.revise(id, instruction: s) { m in DispatchQueue.main.async { status = L10n.tr(m) } }
            busy = false
            if r.ok {
                ask = ""
                msg = L10n.tr("已修改，检查通过。不满意可以撤销。")
            } else {
                msg = L10n.f("没能改好（{}），原脚本没有动。", String(r.out.prefix(160)))
            }
            load()
        }
    }

    func undo() {
        msg = ScriptStudio.undo(id) ? L10n.tr("已撤销。再点一次可以恢复。") : L10n.tr("没有可以撤销的修改。")
        load()
    }
}
