import Foundation
import UIKit
import UniformTypeIdentifiers

// 互传：手机 ↔ 电脑传文字、链接和文件。和 OSVIA 网页版共用一条时间线（服务器 /api/drops，7 天自动清理）。
struct DropItem: Identifiable, Equatable {
    let id: String
    let fromApp: Bool
    let kind: String
    let text: String
    let name: String
    let size: Int64
    let mime: String
    let device: String
    let created: Date
    var seen: Bool

    var isFile: Bool { kind == "file" }
    var isImage: Bool { isFile && mime.hasPrefix("image/") }
    var link: URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isFile, !t.contains(where: \.isWhitespace), t.lowercased().hasPrefix("http"), let u = URL(string: t), u.host != nil else { return nil }
        return u
    }
}

enum Drops {
    struct Page {
        var items: [DropItem] = []
        var unread = 0
        var used: Int64 = 0
        var max: Int64 = 300_000_000
        var fileMax: Int64 = 50_000_000
        var days = 7
    }

    static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    private static func item(_ i: [String: Any]) -> DropItem? {
        guard let id = i["id"] as? String else { return nil }
        let num = { (k: String) in (i[k] as? NSNumber)?.int64Value ?? 0 }
        return DropItem(id: id, fromApp: (i["src"] as? String) == "app", kind: (i["kind"] as? String) ?? "text",
                        text: (i["text"] as? String) ?? "", name: (i["name"] as? String) ?? "", size: num("size"),
                        mime: (i["mime"] as? String) ?? "", device: (i["device"] as? String) ?? "",
                        created: Date(timeIntervalSince1970: Double(num("created"))), seen: (i["seen"] as? Bool) ?? false)
    }

    static func list() async throws -> Page {
        let o = Account.obj(try await Account.call("GET", "/api/drops?side=app"))
        let n = { (k: String, d: Int64) in (o[k] as? NSNumber)?.int64Value ?? d }
        let items = (o["items"] as? [[String: Any]] ?? []).compactMap(item)
        await MainActor.run { DropsBadge.shared.unread = Int(n("unread", 0)) }
        return Page(items: items, unread: Int(n("unread", 0)), used: n("used", 0), max: n("max", 300_000_000),
                    fileMax: n("fileMax", 50_000_000), days: Int(n("days", 7)))
    }

    static func sendText(_ s: String) async throws -> DropItem {
        let t = String(s.prefix(20000))
        let o = Account.obj(try await Account.call("POST", "/api/drops", json: ["text": t, "side": "app", "device": device]))
        guard let i = o["item"] as? [String: Any], let d = item(i) else { throw Account.Err(code: "bad", message: L10n.tr("出错了")) }
        return d
    }

    static func sendFile(_ url: URL, name: String? = nil) async throws -> DropItem {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        guard size > 0 else { throw Account.Err(code: "empty", message: L10n.tr("文件是空的")) }
        guard size <= 50_000_000 else { throw Account.Err(code: "too_large", message: L10n.tr("单个文件最大 50 MB")) }
        let fname = name ?? url.lastPathComponent
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        var c = URLComponents()
        c.queryItems = [URLQueryItem(name: "name", value: fname), URLQueryItem(name: "side", value: "app"),
                        URLQueryItem(name: "device", value: device), URLQueryItem(name: "type", value: mime)]
        let q = (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        let o = Account.obj(try await Account.call("PUT", "/api/drops/file?" + q, file: url, timeout: 300))
        guard let i = o["item"] as? [String: Any], let d = item(i) else { throw Account.Err(code: "bad", message: L10n.tr("出错了")) }
        return d
    }

    static func markSeen() async {
        _ = try? await Account.call("POST", "/api/drops/seen", json: ["side": "app"])
        await MainActor.run { DropsBadge.shared.unread = 0 }
    }

    static func delete(_ d: DropItem) async throws {
        _ = try await Account.call("DELETE", "/api/drops/" + d.id)
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(d.id))
    }

    static func clear() async throws {
        _ = try await Account.call("DELETE", "/api/drops")
        try? FileManager.default.removeItem(at: cacheDir)
    }

    // 下载到缓存（同一个只下一次），返回带原文件名的本地地址，可直接预览、分享、存到「文件」
    static var cacheDir: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Drops", isDirectory: true) }
    static func cached(_ d: DropItem) -> URL? {
        let u = cacheDir.appendingPathComponent(d.id, isDirectory: true).appendingPathComponent(safeName(d.name))
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    static func download(_ d: DropItem) async throws -> URL {
        if let u = cached(d) { return u }
        let data = try await Account.call("GET", "/api/drops/\(d.id)/file", timeout: 300)
        let dir = cacheDir.appendingPathComponent(d.id, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = dir.appendingPathComponent(safeName(d.name))
        try data.write(to: u, options: .atomic)
        return u
    }
    private static func safeName(_ s: String) -> String {
        let n = s.components(separatedBy: CharacterSet(charactersIn: "/\\:\0")).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "file" : String(n.prefix(120))
    }

    // MARK: Agent 工具：发到电脑
    static func doc() -> String {
        guard Account.signedIn else { return "" }
        var s = ""
        s += "- send_to_computer {\"text\":\"文字或链接（可选）\",\"file\":\"文件名（可选，留空且没有文字时发最近的文件）\"}：发到用户电脑上的 OSVIA 网页版「互传」（登录同一账号的浏览器能收到）。用户说「发到电脑」「传到电脑上」时用\n"
        return s
    }

    @MainActor static func run(_ c: ToolCall, trace: Tracer) async -> ToolResult? {
        guard c.name == "send_to_computer" else { return nil }
        guard Account.signedIn else {
            return ToolResult(text: "用户还没有登录 OSVIA 账号。请告诉用户：设置 → 隐私与数据 → OSVIA 账号 登录后，就能和电脑上的网页版互传。", ok: false)
        }
        let text = ((c.args["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fname = ((c.args["file"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let file: URL? = !fname.isEmpty || text.isEmpty ? Toolkit.file(fname) : nil
        if !fname.isEmpty && file == nil { return ToolResult(text: "找不到文件「\(fname)」。", ok: false) }
        guard file != nil || !text.isEmpty else { return ToolResult(text: "没有要发送的内容。", ok: false) }
        let sid = trace.begin(.phone, "发到电脑", file?.lastPathComponent ?? String(text.prefix(40)))
        do {
            if !text.isEmpty { _ = try await sendText(text) }
            if let file { _ = try await sendFile(file) }
            trace.end(sid, ok: true)
            return ToolResult(text: "已发到电脑：在浏览器打开 OSVIA 网页版（\(Account.defaultBase.replacingOccurrences(of: "https://", with: ""))）→「互传」即可看到。")
        } catch {
            trace.end(sid, ok: false, detail: error.localizedDescription)
            return ToolResult(text: "发送失败：" + error.localizedDescription, ok: false)
        }
    }
}

// 侧栏「互传」上的未读数（电脑发来、还没在手机上看过的）
@MainActor
final class DropsBadge: ObservableObject {
    static let shared = DropsBadge()
    @Published var unread = 0
    private var last = Date.distantPast

    func refresh(force: Bool = false) {
        guard Account.signedIn, force || Date().timeIntervalSince(last) > 30 else { return }
        last = Date()
        Task {
            guard let d = try? await Account.call("GET", "/api/drops?side=app") else { return }
            self.unread = (Account.obj(d)["unread"] as? NSNumber)?.intValue ?? 0
        }
    }
}
