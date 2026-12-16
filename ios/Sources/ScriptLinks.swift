//
//  ScriptLinks.swift — 脚本里网址的「可达性检查」
//  模型最常见的失败是编造接口：域名根本不存在、路径是猜的。生成后把代码里写死的网址探测一遍：
//  域名不存在（并用公共 DNS 复核）= 必须改；GET 明确返回 404/410 = 可能写错，交还模型但最后一轮只当提醒。
//  对 Python / Shell / Node 这类手机上跑不了的平台，这是少数能「真验证」的一环。
//
import Foundation

enum ScriptLinks {
    enum Probe: Equatable { case status(Int), noHost, unknown }

    struct Cand: Equatable {
        var url: URL
        var full: Bool      // 没有 ${} / {} / %s 之类的占位，整个网址是写死的
    }

    struct Result {
        var issues: [String] = []   // 域名不存在：必须修
        var soft: [String] = []     // 返回 404/410：可能写错，也可能是要登录或要 POST
        var total = 0
        var conclusive = 0

        var allOK: Bool { total > 0 && conclusive == total && issues.isEmpty && soft.isEmpty }
    }

    // MARK: 从代码里取网址
    nonisolated private static let skipHosts: Set<String> = [
        "example.com", "example.org", "example.net", "www.example.com", "www.example.org", "test.com", "domain.com", "yourdomain.com",
        "www.w3.org", "w3.org", "schemas.xmlsoap.org", "json-schema.org", "purl.org", "www.apple.com", "schema.org",
        "xmlns.com", "ns.adobe.com", "creativecommons.org", "www.gnu.org", "opensource.org", "tampermonkey.net", "www.tampermonkey.net",
    ]

    // 示例域名、占位域名、文档里的命名空间地址：不是真实服务，不检查也不请求
    nonisolated static func fakeHost(_ host: String) -> Bool {
        if skipHosts.contains(host) || host.hasSuffix(".example.com") || host.hasSuffix(".example.org") || host.hasSuffix(".test") || host.hasSuffix(".invalid") { return true }
        return ["your", "xxx", "yyy", "foo.", "bar.", "mydomain", "my-domain", "my-app", "myapp", "placeholder"].contains(where: { host.contains($0) })
    }

    nonisolated static func extract(_ code: String, spec: String = "") -> [Cand] {
        guard let re = try? NSRegularExpression(pattern: "https?://[^\\s\"'`<>)\\]},;\\\\]+") else { return [] }
        let lowSpec = spec.lowercased()
        var out: [Cand] = []
        var seen = Set<String>()
        for raw in code.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let low = line.lowercased()
            if line.hasPrefix("//") || line.hasPrefix("#") || line.hasPrefix("*") || line.hasPrefix("/*") || line.hasPrefix("--")
                || low.hasPrefix("rem ") || line.hasPrefix("::") || line.hasPrefix("<!--") { continue }
            let ns = line as NSString
            for m in re.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                var s = ns.substring(with: m.range).trimmingCharacters(in: CharacterSet(charactersIn: ".,:;!?"))
                var full = true
                if let cut = s.firstIndex(where: { $0 == "$" || $0 == "{" || $0 == "%" || $0 == "[" }) {
                    s = String(s[..<cut])
                    full = false
                }
                if s.count < 9 { continue }
                guard let u = URL(string: s), let host = u.host?.lowercased(), UserscriptSim.safeHost(host) else { continue }
                if fakeHost(host) { continue }
                if s.hasSuffix(".dtd") || s.hasSuffix(".xsd") { continue }
                if !lowSpec.isEmpty, lowSpec.contains(s.lowercased()) { continue }   // 用户自己给的网址不在检查范围内
                let key = full ? s : (u.scheme ?? "https") + "://" + host
                if !seen.insert(key).inserted { continue }
                out.append(Cand(url: full ? u : (URL(string: (u.scheme ?? "https") + "://" + host + "/") ?? u), full: full))
                if out.count >= 8 { return out }
            }
        }
        return out
    }

    // 脚本里是不是在 POST 之类：这种接口直接 GET 返回 404 很正常，只查域名
    nonisolated static func writesData(_ code: String) -> Bool {
        let pats = [
            "(?i)\\bPOST\\b", "(?i)method\\s*[:=]\\s*[\"']?(PUT|PATCH|DELETE)", "(?i)requests\\.(post|put|patch|delete)\\(",
            "(?i)curl[^\\n]*(\\s-X\\s*(POST|PUT|PATCH|DELETE)|\\s-d\\s|--data|\\s-F\\s)", "(?i)-Method\\s+(Post|Put|Patch|Delete)",
            "(?i)\\.(post|put|patch|delete)\\(", "(?i)httpMethod\\s*=\\s*\"(POST|PUT|PATCH|DELETE)\"",
        ]
        for p in pats {
            if let re = try? NSRegularExpression(pattern: p), re.firstMatch(in: code, range: NSRange(location: 0, length: (code as NSString).length)) != nil { return true }
        }
        return false
    }

    // MARK: 判定（纯逻辑）
    nonisolated static func judge(_ results: [(Cand, Probe)], code: String) -> Result {
        var r = Result()
        r.total = results.count
        let post = writesData(code)
        for (c, p) in results {
            switch p {
            case .unknown: break
            case .noHost:
                r.conclusive += 1
                r.issues.append("\(c.url.host ?? c.url.absoluteString) 这个域名不存在（多半是编造的接口）。换成你确定真实存在的公开服务；拿不准的接口别猜，放到脚本开头的常量里让用户自己填")
            case .status(let code404):
                r.conclusive += 1
                if (code404 == 404 || code404 == 410), c.full, !post {
                    r.soft.append("\(c.url.absoluteString) 返回 \(code404)（地址不存在）。路径可能写错了：不确定的接口路径别猜，换成你确定存在的，或让用户自己填")
                }
            }
        }
        if r.issues.count > 4 { r.issues = Array(r.issues.prefix(4)) }
        if r.soft.count > 4 { r.soft = Array(r.soft.prefix(4)) }
        return r
    }

    // MARK: 探测
    static func check(_ code: String, spec: String = "", probe: (@Sendable (URL) async -> Probe)? = nil) async -> Result {
        let cands = extract(code, spec: spec)
        if cands.isEmpty { return Result() }
        var got: [(Int, Probe)] = []
        await withTaskGroup(of: (Int, Probe).self) { g in
            for (i, c) in cands.enumerated() {
                g.addTask {
                    if let probe { return (i, await probe(c.url)) }
                    return (i, await ScriptLinks.probe(c.url))
                }
            }
            for await x in g { got.append(x) }
        }
        got.sort { $0.0 < $1.0 }
        // 全部「不确定」多半是没网：不下结论
        if got.allSatisfy({ $0.1 == .unknown }) { var r = Result(); r.total = cands.count; return r }
        return judge(got.map { (cands[$0.0], $0.1) }, code: code)
    }

    static func probe(_ url: URL) async -> Probe {
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.httpMethod = "GET"
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        req.setValue(Web.ua, forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 9
        cfg.httpCookieStorage = nil
        let s = URLSession(configuration: cfg)
        defer { s.invalidateAndCancel() }
        do {
            let (bytes, resp) = try await s.bytes(for: req)
            _ = bytes
            if let h = resp as? HTTPURLResponse { return .status(h.statusCode) }
            return .unknown
        } catch let e as URLError {
            if e.code == .cannotFindHost || e.code == .dnsLookupFailed {
                // 本机 DNS 解析不了不等于域名不存在（有的地区会屏蔽），再问公共 DNS 复核
                if let host = url.host, await nxdomain(host) == true { return .noHost }
            }
            return .unknown
        } catch {
            return .unknown
        }
    }

    // 公共 DNS（DoH）确认域名真的不存在：Status 3 = NXDOMAIN；查不到结论返回 nil
    static func nxdomain(_ host: String) async -> Bool? {
        let enc = host.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? host
        let eps = ["https://cloudflare-dns.com/dns-query?type=A&name=" + enc, "https://dns.google/resolve?type=A&name=" + enc]
        for ep in eps {
            guard let u = URL(string: ep) else { continue }
            var req = URLRequest(url: u, timeoutInterval: 5)
            req.setValue("application/dns-json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
                  let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let st = o["Status"] as? Int else { continue }
            return st == 3
        }
        return nil
    }
}
