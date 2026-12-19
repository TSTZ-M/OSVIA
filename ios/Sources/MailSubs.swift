import Foundation

// 订阅管理：把收件箱里的订阅、营销发件人按发件人合并列出来，一键退订（或跳到退订页）。
// 退订方式按可靠程度依次试：邮件头里的一键退订（RFC 8058，直接 POST）→ 邮件头里的退订邮件地址（用你的邮箱发一封）→ 退订网页（交给浏览器，需要你点一下确认）。
// 邮件头里没有退订方式的，去邮件正文里找退订链接。退订过的发件人会记下来，过一周还在发就提醒你屏蔽。
@MainActor
enum MailSubs {
    static let followDays: Double = 7          // 退订后给发件人这么久处理，之后还来的才算「仍在发送」

    struct Sender: Identifiable {
        var addr: String
        var name: String
        var ids: [Int]             // 缓存里这个发件人的邮件（新的在前）
        var unread: Int
        var last: Double
        var recent: Int            // 近 30 天来了几封
        var latestID: Int
        var header: String         // 最近一封带退订头的邮件的 List-Unsubscribe
        var post: Bool             // 支持一键退订（List-Unsubscribe-Post）
        var link: String           // 正文里找到的退订链接
        var state: String          // "" 没退订过 / done 已退订 / web 打开过退订页面
        var doneAt: Double
        var still: Int             // 退订满一周以后又收到几封
        var authBad: Bool          // 发件人验证没通过（可能是钓鱼或垃圾邮件）
        var method = "none"        // oneclick / mail / web / none
        var id: String { addr }
        // 收到至少 3 封，一封都没读过：多半是你根本不看的订阅
        var neverRead: Bool { ids.count >= 3 && unread >= ids.count }
    }

    // MARK: 退订记录
    static func states() -> [String: (ts: Double, state: String)] {
        var m: [String: (ts: Double, state: String)] = [:]
        for r in DB.shared.rows("SELECT * FROM mail_unsub") { m[r.s("addr")] = (ts: r.d("ts"), state: r.s("state")) }
        return m
    }

    static func record(_ addr: String, name: String, state: String, how: String) {
        DB.shared.run("INSERT OR REPLACE INTO mail_unsub(addr,name,ts,state,how) VALUES(?,?,?,?,?)",
                      [addr.lowercased(), String(name.prefix(60)), Date().timeIntervalSince1970, state, how])
    }

    static func forget(_ addr: String) {
        DB.shared.run("DELETE FROM mail_unsub WHERE addr=?", [addr.lowercased()])
    }

    static var archiveOld: Bool {
        get { DB.shared.kv("mail.unsub.archive") != "0" }
        set { DB.shared.setKV("mail.unsub.archive", newValue ? "1" : "0") }
    }

    // MARK: 判断
    // 发件人验证没通过：Authentication-Results 里 DKIM / SPF / DMARC 明确失败（没有这个头不算失败）
    nonisolated static func authBad(_ header: String) -> Bool {
        let h = header.lowercased()
        if h.isEmpty { return false }
        return h.contains("dkim=fail") || h.contains("spf=fail") || h.contains("dmarc=fail")
    }

    // 自动退订（POST）只发给公网上的 https 站点：不发给本机、内网、IP 地址和带账号密码的地址
    nonisolated static func safeHost(_ u: URL) -> Bool {
        guard u.scheme?.lowercased() == "https", let host = u.host?.lowercased(), !host.isEmpty else { return false }
        if u.user != nil || u.password != nil { return false }
        if let p = u.port, p != 443 { return false }
        if host == "localhost" || !host.contains(".") || host.contains(":") { return false }
        for tail in [".local", ".internal", ".lan", ".localdomain", ".home", ".corp"] where host.hasSuffix(tail) { return false }
        let parts = host.split(separator: ".")
        if parts.allSatisfy({ Int($0) != nil }) { return false }
        return true
    }

    // 交给浏览器打开的退订页面：只认 https，不带账号密码
    nonisolated static func webOK(_ u: URL) -> Bool {
        u.scheme?.lowercased() == "https" && !(u.host ?? "").isEmpty && u.user == nil && u.password == nil
    }

    static func methodOf(header: String, post: Bool, link: String) -> String {
        guard let t = Mail.unsubTarget(header: header, post: post, link: link) else { return "none" }
        if let u = t.https, t.oneClick, safeHost(u) { return "oneclick" }
        if t.mail != nil { return "mail" }
        return "web"
    }

    // MARK: 汇总：订阅 / 营销邮件按发件人合并
    static func senders(_ rows: [Row], vips: Set<String>, now: Date = Date()) -> [Sender] {
        let t = now.timeIntervalSince1970
        let marks = states()
        var by: [String: [Row]] = [:]
        for r in rows {
            let cat = r.s("cat")
            let addr = r.s("from_addr").lowercased()
            if addr.isEmpty || cat == "blocked" || vips.contains(addr) { continue }
            if cat != "promo" && r.s("unsub").isEmpty { continue }
            by[addr, default: []].append(r)
        }
        var out: [Sender] = []
        for (addr, list) in by {
            let sorted = list.sorted { $0.d("ts") > $1.d("ts") }
            let latest = sorted[0]
            let withHeader = sorted.first { !$0.s("unsub").isEmpty }
            let withLink = sorted.first { !$0.s("body_link").isEmpty }
            let name = sorted.first { !$0.s("from_name").isEmpty }?.s("from_name") ?? addr
            let mark = marks[addr]
            var still = 0
            if let m = mark, m.state == "done" {
                still = sorted.filter { $0.d("ts") > m.ts + followDays * 86_400 }.count
            }
            let header = withHeader?.s("unsub") ?? ""
            let post = withHeader?.i("unsub_post") == 1
            let link = withLink?.s("body_link") ?? ""
            var s = Sender(addr: addr, name: name, ids: sorted.map { $0.i("id") },
                           unread: sorted.filter { $0.i("unread") == 1 }.count, last: latest.d("ts"),
                           recent: sorted.filter { t - $0.d("ts") < 30 * 86_400 }.count, latestID: latest.i("id"),
                           header: header, post: post, link: link,
                           state: mark?.state ?? "", doneAt: mark?.ts ?? 0, still: still,
                           authBad: sorted.contains { $0.i("authbad") == 1 })
            s.method = methodOf(header: header, post: post, link: link)
            out.append(s)
        }
        return out.sorted { x, y in
            if x.recent != y.recent { return x.recent > y.recent }
            if x.ids.count != y.ids.count { return x.ids.count > y.ids.count }
            return x.addr < y.addr
        }
    }

    static func current(acct: Int = 0) -> [Sender] {
        senders(Mail.tidyRows(acct: acct), vips: Set(Mail.vips))
    }

    // 邮件打开读过全文后，把邮件头里的退订方式、正文里的退订链接和发件人验证结果记下来，订阅管理里就不用再去服务器取
    static func learn(_ m: ParsedMail, id: Int) {
        let h = m.h("list-unsubscribe")
        if !h.isEmpty {
            let post = m.h("list-unsubscribe-post").lowercased().contains("one-click") ? 1 : 0
            DB.shared.run("UPDATE mail_triage SET unsub=?, unsub_post=? WHERE id=? AND unsub=''", [String(h.prefix(1500)), post, id])
        }
        if !m.unsubLink.isEmpty {
            DB.shared.run("UPDATE mail_triage SET body_link=? WHERE id=? AND body_link=''", [String(m.unsubLink.prefix(800)), id])
        }
        if authBad(m.h("authentication-results")) {
            DB.shared.run("UPDATE mail_triage SET authbad=1 WHERE id=?", [id])
        }
    }

    // MARK: 退订
    static func execute(_ t: Mail.UnsubTarget, acct a: Row, addr: String, name: String) async -> (ok: Bool, msg: String, open: URL?) {
        let who = name.isEmpty ? addr : name
        if let u = t.https, t.oneClick, safeHost(u) {
            var req = URLRequest(url: u)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("List-Unsubscribe=One-Click".utf8)
            if let (_, resp) = try? await URLSession.shared.data(for: req), let code = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(code) {
                record(addr, name: who, state: "done", how: "oneclick")
                Mail.log(a.i("id"), "已退订：" + String(who.prefix(40)))
                return (true, "已退订（发件人服务器已确认）。", nil)
            }
        }
        if let to = t.mail, Mail.validAddress(to) {
            let e = await Mail.send(account: a, to: [to], subject: t.subject, body: t.mailBody)
            if e.isEmpty {
                record(addr, name: who, state: "done", how: "mail")
                Mail.log(a.i("id"), "已发送退订邮件：" + to)
                return (true, "已用你的邮箱向 \(to) 发送了退订请求。", nil)
            }
            if t.https == nil && t.link == nil { return (false, "退订邮件没发出去：" + e, nil) }
        }
        if let u = t.https ?? t.link, webOK(u) {
            record(addr, name: who, state: "web", how: "web")
            return (false, "这个发件人需要在网页上确认退订。", u)
        }
        return (false, "没能自动退订。", nil)
    }

    // 对一个发件人退订：先用缓存里的退订方式；没有就读最近一封的全文，从邮件头和正文里找
    static func unsubscribeSender(_ s: Sender, archiveOld doArchive: Bool) async -> (ok: Bool, msg: String, open: URL?) {
        guard let latest = Mail.row(s.latestID), let a = Mail.account(latest.i("acct")) else { return (false, "找不到这封邮件，请先刷新。", nil) }
        var t = Mail.unsubTarget(header: s.header, post: s.post, link: s.link)
        if t == nil {
            let f = await Mail.fullBody(s.latestID)
            if let m = f.mail {
                learn(m, id: s.latestID)
                t = Mail.unsubTarget(m)
            } else if !f.error.isEmpty {
                return (false, f.error, nil)
            }
        }
        guard let target = t else { return (false, "没找到退订方式。", nil) }
        let res = await execute(target, acct: a, addr: s.addr, name: s.name)
        if res.ok && doArchive { await archive(s) }
        return res
    }

    // 归档这个发件人缓存里的邮件（星标的不动）
    static func archive(_ s: Sender) async {
        let ids = s.ids.filter { Mail.row($0)?.i("flagged") != 1 }
        if !ids.isEmpty { _ = await Mail.actBatch(ids, "archive") }
    }

    // 同一发件人的其他邮件（不含星标）
    static func otherIDs(addr: String, except id: Int) -> [Int] {
        DB.shared.rows("SELECT id FROM mail_triage WHERE lower(from_addr)=? AND flagged=0 AND cat<>'blocked' AND id<>?", [addr.lowercased(), id]).map { $0.i("id") }
    }

    struct Bulk {
        var done: [String] = []
        var web: [(name: String, url: URL)] = []
        var failed: [(name: String, why: String)] = []
        var skipped = 0            // 发件人验证没通过，没退订
    }

    static func unsubscribeMany(_ list: [Sender], archiveOld doArchive: Bool, progress: (Int, Int) -> Void) async -> Bulk {
        var b = Bulk()
        for (i, s) in list.enumerated() {
            progress(i, list.count)
            let who = s.name.isEmpty ? s.addr : s.name
            if s.authBad { b.skipped += 1; continue }
            let r = await unsubscribeSender(s, archiveOld: doArchive)
            if r.ok {
                b.done.append(who)
            } else if let u = r.open {
                b.web.append((name: who, url: u))
            } else {
                b.failed.append((name: who, why: r.msg))
            }
        }
        progress(list.count, list.count)
        return b
    }

    // 可疑发件人：移到垃圾邮件并屏蔽，不退订（退订会让对方确认你的地址是活的）
    static func junkAndBlock(_ s: Sender) async -> String {
        let e = await Mail.actBatch(s.ids, "junk")
        Mail.setBlocked(s.addr, true)
        return e
    }
}
