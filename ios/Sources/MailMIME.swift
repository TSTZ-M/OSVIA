import Foundation

// MARK: 邮件解析：RFC 2047 头部编码、MIME 多段、base64 / quoted-printable、各种字符集（含 GBK / GB18030 / Big5）、HTML 转文字
struct ParsedMail {
    var headers: [String: String] = [:]      // 键小写，值已解码
    var text = ""
    var attachments: [String] = []
    var unsubLink = ""                       // 正文里找到的退订链接（没有 List-Unsubscribe 头时用）
    var hasAttach = false                    // 有附件（解析到附件，或整封邮件的外层是 multipart/mixed）
    var linkWarn: [String] = []              // 显示的网址和实际指向的网址不一致的链接（"显示 → 实际"，最多 3 个）
    var trackerN = 0                         // 邮件里的跟踪像素数（看不见的小图，一打开就告诉发件人你读了）
    var trackerHosts: [String] = []          // 它们来自哪些网站（最多 3 个）
    func h(_ k: String) -> String { headers[k] ?? "" }
}

enum MailMIME {
    // MARK: 字符集
    static func encoding(_ name: String) -> String.Encoding {
        let n = name.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        if n.isEmpty || n == "utf-8" || n == "utf8" || n == "us-ascii" || n == "ascii" { return .utf8 }
        if n == "gb2312" || n == "gbk" || n == "gb18030" || n == "x-gbk" || n == "cp936" {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        }
        if n == "big5" || n == "big5-hkscs" {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue)))
        }
        if n == "iso-8859-1" || n == "latin1" { return .isoLatin1 }
        if n == "windows-1252" || n == "cp1252" { return .windowsCP1252 }
        if n == "shift_jis" || n == "shift-jis" || n == "sjis" { return .shiftJIS }
        if n == "euc-jp" { return .japaneseEUC }
        let cf = CFStringConvertIANACharSetNameToEncoding(n as CFString)
        if cf != kCFStringEncodingInvalidId {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
        }
        return .utf8
    }

    static func decode(_ d: Data, charset: String) -> String {
        if let s = String(data: d, encoding: encoding(charset)) { return s }
        if let s = String(data: d, encoding: .utf8) { return s }
        return String(decoding: d, as: UTF8.self)
    }

    // MARK: 头部
    // 把「=?utf-8?B?....?=」解成文字；相邻的编码词之间的空白要去掉
    static func decodeHeader(_ raw: String) -> String {
        var s = raw
        s = s.replacingOccurrences(of: "(\\?=)\\s+(=\\?)", with: "$1$2", options: .regularExpression)
        guard s.contains("=?"), let re = try? NSRegularExpression(pattern: "=\\?([^?]+)\\?([BbQq])\\?([^?]*)\\?=") else { return s }
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let cs = ns.substring(with: m.range(at: 1)).components(separatedBy: "*")[0]
            let kind = ns.substring(with: m.range(at: 2)).uppercased()
            let payload = ns.substring(with: m.range(at: 3))
            var data: Data?
            if kind == "B" {
                data = Data(base64Encoded: pad(payload))
            } else {
                data = qpDecode(payload.replacingOccurrences(of: "_", with: " "), header: true)
            }
            out += data.map { decode($0, charset: cs) } ?? ns.substring(with: m.range)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    private static func pad(_ s: String) -> String {
        let t = s.filter { !$0.isWhitespace }
        let r = t.count % 4
        return r == 0 ? t : t + String(repeating: "=", count: 4 - r)
    }

    static func qpDecode(_ s: String, header: Bool = false) -> Data {
        var out = Data()
        let b = Array(s.utf8)
        var i = 0
        func hex(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 65...70: return c - 55
            case 97...102: return c - 87
            default: return nil
            }
        }
        while i < b.count {
            let c = b[i]
            if c == 61 { // =
                if i + 1 < b.count, b[i + 1] == 10 { i += 2; continue }
                if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { i += 3; continue }
                if i + 2 < b.count, let h = hex(b[i + 1]), let l = hex(b[i + 2]) {
                    out.append(h << 4 | l)
                    i += 3
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return out
    }

    // 拆头部和正文，返回（头部字典，原始头部字段，正文字节）
    static func split(_ data: Data) -> (headers: [String: String], body: Data) {
        let bytes = [UInt8](data)
        var sep = -1
        var sepLen = 0
        var i = 0
        while i + 1 < bytes.count {
            if bytes[i] == 13, i + 3 < bytes.count, bytes[i + 1] == 10, bytes[i + 2] == 13, bytes[i + 3] == 10 { sep = i; sepLen = 4; break }
            if bytes[i] == 10, bytes[i + 1] == 10 { sep = i; sepLen = 2; break }
            i += 1
        }
        let headData = sep >= 0 ? Data(bytes[0..<sep]) : data
        let body = sep >= 0 ? Data(bytes[(sep + sepLen)...]) : Data()
        let raw = String(decoding: headData, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        var fields: [String] = []
        for line in raw.components(separatedBy: "\n") {
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !fields.isEmpty {
                fields[fields.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else if !line.isEmpty {
                fields.append(line)
            }
        }
        var h: [String: String] = [:]
        for f in fields {
            guard let c = f.firstIndex(of: ":") else { continue }
            let k = f[..<c].lowercased()
            let v = f[f.index(after: c)...].trimmingCharacters(in: .whitespaces)
            if h[k] == nil { h[k] = v }
        }
        return (h, body)
    }

    // 「text/plain; charset="gbk"; name=x」→ 主值和参数
    static func params(_ v: String) -> (main: String, params: [String: String]) {
        var parts: [String] = []
        var cur = ""
        var q = false
        for c in v {
            if c == "\"" { q.toggle(); cur.append(c) } else if c == ";" && !q { parts.append(cur); cur = "" } else { cur.append(c) }
        }
        parts.append(cur)
        let main = (parts.first ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        var p: [String: String] = [:]
        for s in parts.dropFirst() {
            guard let e = s.firstIndex(of: "=") else { continue }
            let k = s[..<e].trimmingCharacters(in: .whitespaces).lowercased()
            let val = s[s.index(after: e)...].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            p[k] = val
        }
        return (main, p)
    }

    // MARK: 解析整封邮件（允许被截断：多段只处理已经收到的部分）
    static func parse(_ data: Data) -> ParsedMail {
        let (h, body) = split(data)
        var m = ParsedMail()
        for (k, v) in h { m.headers[k] = decodeHeader(v) }
        var texts: [String] = []
        var htmls: [String] = []
        var allHtml: [String] = []
        walk(headers: h, body: body, texts: &texts, htmls: &htmls, allHtml: &allHtml, attachments: &m.attachments, depth: 0)
        var t = texts.joined(separator: "\n\n")
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t = htmls.map { htmlToText($0) }.joined(separator: "\n\n") }
        m.text = tidy(t)
        m.unsubLink = unsubLink(htmls: allHtml, texts: texts)
        m.linkWarn = suspiciousLinks(htmls: allHtml)
        let trk = trackers(htmls: allHtml)
        m.trackerN = trk.count
        m.trackerHosts = trk.hosts
        m.hasAttach = !m.attachments.isEmpty || m.h("content-type").lowercased().hasPrefix("multipart/mixed")
        return m
    }

    private static func walk(headers h: [String: String], body: Data, texts: inout [String], htmls: inout [String], allHtml: inout [String], attachments: inout [String], depth: Int) {
        guard depth < 6 else { return }
        let ct = params(h["content-type"] ?? "text/plain")
        let disp = params(h["content-disposition"] ?? "")
        if ct.main.hasPrefix("multipart/"), let boundary = ct.params["boundary"] {
            let alt = ct.main == "multipart/alternative"
            var altText: [String] = []
            var altHtml: [String] = []
            for part in splitParts(body, boundary: boundary) {
                let (ph, pb) = split(part)
                var t: [String] = []
                var hh: [String] = []
                walk(headers: ph, body: pb, texts: &t, htmls: &hh, allHtml: &allHtml, attachments: &attachments, depth: depth + 1)
                if alt { altText += t; altHtml += hh } else { texts += t; htmls += hh }
            }
            if alt {
                if !altText.isEmpty { texts += altText } else { htmls += altHtml }
            }
            return
        }
        let name = disp.params["filename"] ?? ct.params["name"] ?? ""
        if disp.main != "attachment", ct.main.hasPrefix("image/"), h["content-id"] != nil { return }   // 正文里嵌的图（logo、配图）不算附件
        if disp.main == "attachment" || (!name.isEmpty && !ct.main.hasPrefix("text/")) || (!ct.main.hasPrefix("text/") && ct.main != "message/rfc822") {
            attachments.append(name.isEmpty ? ct.main : decodeHeader(name))
            return
        }
        guard ct.main == "text/plain" || ct.main == "text/html" || ct.main.isEmpty else { return }
        var raw = body
        let cte = (h["content-transfer-encoding"] ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        if cte == "base64" {
            let s = String(decoding: body, as: UTF8.self)
            // 被截断的 base64：只解码完整的 4 字符组
            var t = s.filter { !$0.isWhitespace }
            t = String(t.prefix(t.count / 4 * 4))
            raw = Data(base64Encoded: t) ?? Data()
        } else if cte == "quoted-printable" {
            raw = qpDecode(String(decoding: body, as: UTF8.self))
        }
        let s = decode(raw, charset: ct.params["charset"] ?? "utf-8")
        if ct.main == "text/html" { htmls.append(s); allHtml.append(s) } else { texts.append(s) }
    }

    private static func splitParts(_ body: Data, boundary: String) -> [Data] {
        let marker = Data(("--" + boundary).utf8)
        var parts: [Data] = []
        var idx = body.startIndex
        var starts: [Int] = []
        while let r = body.range(of: marker, in: idx..<body.endIndex) {
            starts.append(r.lowerBound)
            idx = r.upperBound
        }
        for (i, s) in starts.enumerated() {
            var from = s + marker.count
            // 结束标记 --boundary--
            if from + 1 < body.endIndex, body[from] == 45, body[from + 1] == 45 { break }
            // 跳过这一行剩下的内容
            while from < body.endIndex, body[from] != 10 { from += 1 }
            from += 1
            let end = i + 1 < starts.count ? starts[i + 1] : body.endIndex
            if from < end { parts.append(body.subdata(in: from..<end)) }
        }
        return parts
    }

    // MARK: 正文里的退订链接（没有 List-Unsubscribe 头的营销邮件）
    private static let unsubLabelWords = ["unsubscribe", "opt-out", "opt out", "optout", "退订", "取消订阅", "取消接收", "不再接收", "不想再收到", "管理订阅", "订阅设置"]
    private static let unsubURLWords = ["unsub", "optout", "opt-out", "optoff"]

    // 先看 HTML 里文字或地址带「退订」的链接，再看纯文字里「退订」附近的网址。只认 https
    static func unsubLink(htmls: [String], texts: [String]) -> String {
        if let re = try? NSRegularExpression(pattern: "<a\\s[^>]*?href\\s*=\\s*[\"']([^\"']+)[\"'][^>]*>([\\s\\S]*?)</a>", options: [.caseInsensitive]) {
            for html in htmls {
                let ns = html as NSString
                for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                    let url = Web.decodeEntities(ns.substring(with: m.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
                    let low = url.lowercased()
                    guard low.hasPrefix("https://") else { continue }
                    let label = htmlToText(ns.substring(with: m.range(at: 2))).lowercased()
                    if unsubLabelWords.contains(where: { label.contains($0) }) || unsubURLWords.contains(where: { low.contains($0) }) {
                        return String(url.prefix(800))
                    }
                }
            }
        }
        guard let urlRe = try? NSRegularExpression(pattern: "https://[^\\s<>\"'\\)\\]]+") else { return "" }
        for t in texts {
            let lines = t.components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let low = line.lowercased()
                guard unsubLabelWords.contains(where: { low.contains($0) }) else { continue }
                for cand in [line, i + 1 < lines.count ? lines[i + 1] : ""] {
                    let ns = cand as NSString
                    if let m = urlRe.firstMatch(in: cand, range: NSRange(location: 0, length: ns.length)) {
                        return String(ns.substring(with: m.range).prefix(800))
                    }
                }
            }
        }
        return ""
    }

    // MARK: 可疑链接：链接上显示的是一个网址，点开却是另一个网站（钓鱼邮件常见手法）
    // 只在「显示文字本身是网址」时才判断，营销邮件的「点击这里」「立即购买」不算；常见的邮件投递 / 点击追踪域名放行
    private static let twoLevelTLD: Set<String> = ["co.uk", "org.uk", "ac.uk", "com.cn", "net.cn", "org.cn", "gov.cn", "edu.cn", "com.hk", "com.tw", "com.au", "co.jp", "com.br", "co.in", "co.kr", "com.sg", "co.nz", "com.mx", "com.tr"]
    private static let trackerDomains: Set<String> = ["mailchimp.com", "list-manage.com", "mcsv.net", "sendgrid.net", "mandrillapp.com", "mailgun.org", "hubspot.com", "hs-sites.com", "constantcontact.com", "rs6.net", "sparkpostmail.com", "awstrack.me", "amazonses.com", "google.com", "t.co", "bit.ly", "ow.ly", "tinyurl.com", "klclick.com", "klaviyomail.com", "sendinblue.com", "brevo.com", "exacttarget.com", "salesforce.com", "marketo.com", "mktoweb.com", "createsend.com", "campaign-archive.com", "substack.com", "beehiiv.com", "convertkit-mail.com", "customer.io", "braze.com", "iterable.com", "returnpath.net", "mailjet.com", "mlsend.com", "cmail19.com", "cmail20.com"]

    nonisolated static func regDomain(_ host: String) -> String {
        let labels = host.lowercased().split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return host.lowercased() }
        let last2 = labels.suffix(2).joined(separator: ".")
        if labels.count >= 3, twoLevelTLD.contains(last2) { return labels.suffix(3).joined(separator: ".") }
        return last2
    }

    // 链接文字像网址时取出它的域名，否则返回 nil
    nonisolated static func shownHost(_ label: String) -> String? {
        let t = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 120, !t.contains(" "), !t.contains("\n") else { return nil }
        guard t.range(of: "^(https?://)?([a-z0-9][a-z0-9-]*\\.)+[a-z]{2,}(:[0-9]+)?([/?#]\\S*)?$", options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        var h = t.lowercased()
        for p in ["https://", "http://"] where h.hasPrefix(p) { h = String(h.dropFirst(p.count)) }
        if let e = h.firstIndex(where: { "/?#:".contains($0) }) { h = String(h[..<e]) }
        return h.isEmpty ? nil : h
    }

    static func suspiciousLinks(htmls: [String]) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "<a\\s[^>]*?href\\s*=\\s*[\"']([^\"']+)[\"'][^>]*>([\\s\\S]*?)</a>", options: [.caseInsensitive]) else { return [] }
        var out: [String] = []
        for raw in htmls {
            let html = String(raw.prefix(200_000))
            let ns = html as NSString
            for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                let href = Web.decodeEntities(ns.substring(with: m.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
                guard href.lowercased().hasPrefix("http"), let u = URL(string: href), let host = u.host?.lowercased() else { continue }
                let label = htmlToText(ns.substring(with: m.range(at: 2)))
                guard let shown = shownHost(label) else { continue }
                let rs = regDomain(shown)
                let rh = regDomain(host)
                if rs == rh || trackerDomains.contains(rh) { continue }
                let item = shown + " → " + host
                if !out.contains(item) { out.append(item) }
                if out.count >= 3 { return out }
            }
        }
        return out
    }

    // MARK: 跟踪像素：邮件里 1×1 或隐藏的远程小图，或网址一看就是「打开统计」的图片。正文是纯文字显示，这些图从来不会被加载
    static func trackers(htmls: [String]) -> (count: Int, hosts: [String]) {
        guard let imgRe = try? NSRegularExpression(pattern: "<img\\b[^>]*>", options: [.caseInsensitive]),
              let srcRe = try? NSRegularExpression(pattern: "\\bsrc\\s*=\\s*[\"']([^\"']+)[\"']", options: [.caseInsensitive]) else { return (0, []) }
        var seen = Set<String>()
        var hosts: [String] = []
        for raw in htmls {
            let html = String(raw.prefix(300_000))
            let ns = html as NSString
            for m in imgRe.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                let tag = ns.substring(with: m.range)
                let tn = tag as NSString
                guard let sm = srcRe.firstMatch(in: tag, range: NSRange(location: 0, length: tn.length)) else { continue }
                let src = Web.decodeEntities(tn.substring(with: sm.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
                guard src.lowercased().hasPrefix("http"), let u = URL(string: src), let host = u.host?.lowercased() else { continue }
                guard isTrackerImage(tag: tag.lowercased(), url: src.lowercased(), host: host) else { continue }
                if seen.insert(src).inserted {
                    let rd = regDomain(host)
                    if !hosts.contains(rd), hosts.count < 3 { hosts.append(rd) }
                }
            }
        }
        return (seen.count, hosts)
    }

    private static let pixelHostLabels: Set<String> = ["pixel", "track", "tracking", "trk", "beacon", "open", "opens", "analytics", "metrics", "stats"]
    private static let pixelPathHints = ["/track", "/pixel", "/beacon", "/open.", "/open/", "/open?", "/wf/open", "/e/o/", "open.gif", "/o.gif", "email_open", "emailopen", "/trk", "/impression", "/imp?"]

    private static func isTrackerImage(tag: String, url: String, host: String) -> Bool {
        func dim(_ name: String) -> Int? {
            for pat in ["\\b\(name)\\s*=\\s*[\"']?(\\d+)", "(?<![a-z-])\(name)\\s*:\\s*(\\d+)px"] {
                if let r = tag.range(of: pat, options: .regularExpression) {
                    let digits = tag[r].filter { $0.isNumber }
                    if let v = Int(digits) { return v }
                }
            }
            return nil
        }
        if ["spacer", "blank.gif", "transparent", "clear.gif", "/shim."].contains(where: { url.contains($0) }) { return false }   // 排版用的透明占位图不算
        if let w = dim("width"), w <= 2 { return true }
        if let h = dim("height"), h <= 2 { return true }
        if tag.contains("display:none") || tag.contains("display: none") || tag.contains("visibility:hidden") { return true }
        if let first = host.split(separator: ".").first, pixelHostLabels.contains(String(first)) { return true }
        return pixelPathHints.contains { url.contains($0) }
    }

    // MARK: HTML → 文字
    static func htmlToText(_ html: String) -> String {
        var s = html
        for pat in ["<style[\\s\\S]*?</style>", "<script[\\s\\S]*?</script>", "<head[\\s\\S]*?</head>", "<!--[\\s\\S]*?-->"] {
            s = s.replacingOccurrences(of: pat, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "<br[^>]*>|</p>|</div>|</tr>|</h[1-6]>|</li>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return Web.decodeEntities(s)
    }

    static func tidy(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{00A0}", with: " ")
        t = t.replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 地址 「名字 <a@b.com>」
    static func address(_ raw: String) -> (name: String, addr: String) {
        let s = decodeHeader(raw).trimmingCharacters(in: .whitespaces)
        if let lt = s.lastIndex(of: "<"), let gt = s.lastIndex(of: ">"), lt < gt {
            let addr = String(s[s.index(after: lt)..<gt]).trimmingCharacters(in: .whitespaces)
            let name = String(s[..<lt]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            return (name, addr)
        }
        return ("", s)
    }

    // MARK: IMAP 文件夹名（修改版 UTF-7）解码
    static func utf7Decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var it = s.makeIterator()
        while let c = it.next() {
            guard c == "&" else { out.append(c); continue }
            var b64 = ""
            while let n = it.next(), n != "-" { b64.append(n) }
            if b64.isEmpty { out.append("&"); continue }
            let std = b64.replacingOccurrences(of: ",", with: "/")
            if let d = Data(base64Encoded: pad(std)), let u = String(data: d, encoding: .utf16BigEndian) { out += u }
        }
        return out
    }
}
