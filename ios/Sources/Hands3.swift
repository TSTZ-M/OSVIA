import Foundation
import UIKit
import UniformTypeIdentifiers

// MARK: 动手工具（第三批）：翻历史对话、读剪贴板、下载文件、删除闹钟、存进知识库
@MainActor
enum Hands3 {
    static func doc() -> String {
        var s = ""
        s += "- search_chats {\"q\":\"关键词\"}：在以前的对话里查找（用户说「上次聊的」「之前你给我的那个」时用），返回对话编号和片段；read_chat {\"id\":对话编号}：读那段对话的内容\n"
        s += "- read_clipboard {}：读剪贴板里的文字（只在用户明确提到「刚复制的」「剪贴板」时用）\n"
        s += "- download_file {\"url\":\"https://…\",\"name\":\"可选文件名\"}：把网上的图片、PDF、文档、数据文件（25MB 以内，不支持音视频）下载到工作区并附在回复下方，之后可继续用其他工具处理\n"
        s += "- cancel_reminder {\"q\":\"提醒内容关键词\"}：取消还没发出的提醒通知（稍后提醒等，会先问用户；系统「提醒事项」里的用 reminders）\n"
        s += "- cancel_alarm {\"q\":\"闹钟标题或时间如 07:30\"}：删除闹钟（会先问用户）\n"
        s += "- save_to_kb {\"name\":\"标题\",\"content\":\"正文\"} 或 {\"file\":\"工作区文件名\"}：存进知识库，以后提问能查到（用户说「存到知识库」「收藏这份资料」时用）\n"
        return s
    }

    nonisolated static let sequentialNames = ["read_clipboard", "download_file", "cancel_alarm", "cancel_reminder", "save_to_kb"]

    static func run(_ c: ToolCall, trace: Tracer, cloud: Bool) async -> ToolResult? {
        let a = c.args
        switch c.name {
        case "search_chats": return searchChats(str(a, "q"), trace)
        case "read_chat": return readChat(Int(str(a, "id")), trace, cloud: cloud)
        case "read_clipboard": return readClipboard(trace, cloud: cloud)
        case "download_file": return await download(str(a, "url"), name: str(a, "name"), trace)
        case "cancel_alarm": return await cancelAlarm(str(a, "q"), trace)
        case "cancel_reminder": return await cancelReminder(str(a, "q"), trace)
        case "save_to_kb": return saveToKB(name: str(a, "name"), content: str(a, "content"), file: str(a, "file"), trace)
        default: return nil
        }
    }

    private static func str(_ a: [String: Any], _ k: String) -> String {
        if let s = a[k] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = a[k] as? NSNumber { return n.stringValue }
        return ""
    }

    private static func day(_ ts: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }

    // MARK: 历史对话
    private static func searchChats(_ q: String, _ trace: Tracer) -> ToolResult {
        guard !q.isEmpty else { return ToolResult(text: "需要关键词。", ok: false) }
        let sid = trace.begin(.memory, "查找历史对话", q)
        let hits = Agent.shared.search(q)
        let current = Agent.shared.convId
        var out: [String] = []
        for r in DB.shared.rows("SELECT id,title,ts FROM conv ORDER BY ts DESC") {
            let id = r.i("id")
            let title = r.s("title")
            guard id != current, hits[id] != nil || title.localizedCaseInsensitiveContains(q) else { continue }
            out.append("- 编号 \(id)（\(day(r.d("ts")))）《\(title)》 \(hits[id] ?? "")")
            if out.count >= 8 { break }
        }
        trace.end(sid, detail: q + " · " + L10n.f("{} 条", "\(out.count)"))
        if out.isEmpty { return ToolResult(text: "以前的对话里没有找到「\(q)」，可以换个关键词。") }
        return ToolResult(text: out.joined(separator: "\n"))
    }

    private static func readChat(_ id: Int?, _ trace: Tracer, cloud: Bool) -> ToolResult {
        guard let id, let c = DB.shared.rows("SELECT title,ts FROM conv WHERE id=?", [id]).first else {
            return ToolResult(text: "没有这段对话，先用 search_chats 查编号。", ok: false)
        }
        let limit = cloud ? 6000 : 2000
        var parts: [String] = []
        var n = 0
        // 从最新的往回装，超出长度就丢掉更早的
        for r in DB.shared.rows("SELECT role,text FROM msg WHERE conv=? ORDER BY id DESC LIMIT 40", [id]) {
            let line = (r.s("role") == "user" ? "用户：" : "助理：") + String(r.s("text").prefix(limit / 4))
            if n + line.count > limit && !parts.isEmpty { break }
            parts.insert(line, at: 0)
            n += line.count
        }
        trace.note(.memory, "读取历史对话", c.s("title"))
        return ToolResult(text: "《\(c.s("title"))》（\(day(c.d("ts")))）\n" + parts.joined(separator: "\n"))
    }

    // MARK: 剪贴板（系统会弹「允许粘贴」，由用户决定）
    private static func readClipboard(_ trace: Tracer, cloud: Bool) -> ToolResult {
        let pb = UIPasteboard.general
        if pb.hasStrings, let t = pb.string, !t.isEmpty {
            trace.note(.phone, "读取剪贴板", String(t.prefix(40)))
            return ToolResult(text: "剪贴板内容：\n" + String(t.prefix(cloud ? 8000 : 2000)))
        }
        if pb.hasImages { return ToolResult(text: "剪贴板里是图片。要识别其中的文字请用 ocr {}。") }
        return ToolResult(text: "剪贴板里没有文字，或者没有允许读取。", ok: false)
    }

    // MARK: 下载文件
    private static func download(_ raw: String, name: String, _ trace: Tracer) async -> ToolResult {
        guard let u = URL(string: raw), u.scheme == "https", let host = u.host, !Hands.blockedHost(host) else {
            return ToolResult(text: "只支持公网的 https 地址。", ok: false)
        }
        // App Store 审核指南 5.2.3：不提供保存第三方音视频的功能
        let media = "不支持下载音视频（版权与应用商店规定）。"
        if isMedia(ext: u.pathExtension, mime: "") { return ToolResult(text: media, ok: false) }
        let cap = 25_000_000
        let sid = trace.begin(.file, "下载文件", host)
        var req = URLRequest(url: u)
        req.timeoutInterval = 30
        do {
            let (d, resp) = try await Web.fetchCappedThrowing(req, htmlCap: cap, pdfCap: cap)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code), !d.isEmpty else { return failed(sid, host, trace, "下载失败：HTTP \(code)") }
            if let h = resp.url?.host, Hands.blockedHost(h) { return failed(sid, host, trace, "链接跳转到了内网地址，已停止。") }
            if d.count >= cap { return failed(sid, host, trace, "文件超过 25MB，没有下载。") }
            if resp.expectedContentLength > 0 && Int64(d.count) < resp.expectedContentLength { return failed(sid, host, trace, "下载中断，请重试。") }
            if isMedia(ext: (resp.suggestedFilename as NSString?)?.pathExtension ?? "", mime: resp.mimeType ?? "") {
                return failed(sid, host, trace, media)
            }
            var n = name.isEmpty ? (resp.suggestedFilename ?? u.lastPathComponent) : name
            if (n as NSString).pathExtension.isEmpty, let m = resp.mimeType, let ext = UTType(mimeType: m)?.preferredFilenameExtension {
                n += "." + ext
            }
            if isMedia(ext: (n as NSString).pathExtension, mime: "") { return failed(sid, host, trace, media) }
            let url = Hands.uniqueURL(Hands.safeName(n, defaultExt: "bin"))
            try d.write(to: url, options: .atomic)
            Agent.shared.mutate(trace.mid) { $0.files.append(url) }
            let size = ByteCountFormatter.string(fromByteCount: Int64(d.count), countStyle: .file)
            trace.end(sid, detail: url.lastPathComponent + " · " + size)
            return ToolResult(text: "已下载「\(url.lastPathComponent)」（\(size)），附在回复下方。")
        } catch {
            return failed(sid, host, trace, "下载失败：" + error.localizedDescription)
        }
    }

    static func isMedia(ext: String, mime: String) -> Bool {
        let m = mime.lowercased()
        if m.hasPrefix("audio/") || m.hasPrefix("video/") || m.contains("mpegurl") { return true }
        let more = ["mkv", "webm", "avi", "flv", "wmv", "ogg", "opus", "m3u8", "mpg", "mpeg", "3gp", "wma"]
        return (Convert.vidExt + Convert.audExt + more).contains(ext.lowercased())
    }

    private static func failed(_ sid: UUID, _ host: String, _ trace: Tracer, _ why: String) -> ToolResult {
        trace.end(sid, ok: false, detail: host)
        return ToolResult(text: why, ok: false)
    }

    // MARK: 删除闹钟
    private static func cancelAlarm(_ q: String, _ trace: Tracer) async -> ToolResult {
        let all = Tasks.alarms()
        guard !all.isEmpty else { return ToolResult(text: "现在没有闹钟。") }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        func time(_ r: Row) -> String { f.string(from: Date(timeIntervalSince1970: r.d("due"))) }
        let hits = q.isEmpty ? all : all.filter { Sys.plainLabel($0.s("label")).localizedCaseInsensitiveContains(q) || q.contains(time($0)) }
        guard hits.count == 1, let r = hits.first else {
            let list = (hits.isEmpty ? all : hits).prefix(12).map { "- \(time($0)) \($0.s("label"))" }.joined(separator: "\n")
            return ToolResult(text: (hits.isEmpty ? "没有匹配的闹钟。现有：\n" : "有多个匹配，请让用户指明时间：\n") + list, ok: false)
        }
        let label = Sys.plainLabel(r.s("label"))
        let ok = await Agent.shared.requestConfirm(title: L10n.tr("删除这个闹钟？"), detail: time(r) + " " + label)
        guard ok else { return ToolResult(text: "用户没有同意，闹钟保留。", ok: false) }
        let inClock = r.s("label").contains("已写入时钟")
        Sys.cancelAlarm(r.s("id"))
        trace.note(.time, "删除闹钟", time(r) + " " + label)
        return ToolResult(text: "已删除 \(time(r)) 的闹钟「\(label)」。" + (inClock ? "系统「时钟」里的那一份需要在时钟 App 里删除。" : ""), final: true)
    }

    // MARK: 取消待发提醒
    private static func cancelReminder(_ q: String, _ trace: Tracer) async -> ToolResult {
        let all = await PendingNotif.all()
        guard !all.isEmpty else { return ToolResult(text: "现在没有待发提醒。") }
        let hits = q.isEmpty ? all : all.filter { $0.text.localizedCaseInsensitiveContains(q) }
        guard hits.count == 1, let p = hits.first else {
            let list = (hits.isEmpty ? all : hits).prefix(12).map { "- \($0.when) \($0.text.prefix(60))" }.joined(separator: "\n")
            return ToolResult(text: (hits.isEmpty ? "没有匹配的待发提醒。现有：\n" : "有多个匹配，请让用户指明哪一个：\n") + list, ok: false)
        }
        let ok = await Agent.shared.requestConfirm(title: L10n.tr("取消这条提醒？"), detail: p.when + " " + p.text)
        guard ok else { return ToolResult(text: "用户没有同意，提醒保留。", ok: false) }
        PendingNotif.cancel(p.id)
        trace.note(.time, "取消提醒", p.text)
        return ToolResult(text: "已取消提醒「\(p.text)」。", final: true)
    }

    // MARK: 存进知识库
    private static func saveToKB(name: String, content: String, file: String, _ trace: Tracer) -> ToolResult {
        var title = name
        var text = content
        if !file.isEmpty {
            guard let u = Hands.workspaceURL(file) else { return ToolResult(text: "工作区里没有这个文件。", ok: false) }
            text = KB.shared.text(of: u)
            if title.isEmpty { title = u.lastPathComponent }
        }
        guard !text.isEmpty else { return ToolResult(text: "没有读到可保存的文字。", ok: false) }
        if title.isEmpty { title = String(text.prefix(20)).replacingOccurrences(of: "\n", with: " ") }
        // 不覆盖同名资料
        let names = Set(KB.shared.docs().map { $0.s("name") })
        var unique = title
        var i = 2
        while names.contains(unique) {
            unique = "\(title) \(i)"
            i += 1
        }
        KB.shared.add(unique, String(text.prefix(100_000)))
        trace.note(.memory, "存进知识库", unique)
        return ToolResult(text: "已存进知识库：「\(unique)」。")
    }
}
