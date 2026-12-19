import Foundation

// 跟进提醒：发出的邮件到期还没收到回复，就用系统通知提醒你。
// 回复检测全在本机：同步到的邮件里，References / In-Reply-To 带着你发出的 Message-ID，
// 或者收件人在发出之后回了同一个主题。发现回复就取消提醒。
@MainActor
enum MailFollow {
    struct Item: Identifiable {
        let id: Int
        let acct: Int
        let msgid: String
        let to: [String]
        let subject: String
        let ts: Double
        let due: Double
        let task: Int
        let state: String

        var overdue: Bool { due <= Date().timeIntervalSince1970 }
        var who: String { to.count > 1 ? L10n.f("{} 等 {} 人", to[0], "\(to.count)") : (to.first ?? "") }
    }

    static let options: [(days: Int, title: String)] = [(0, "不提醒"), (2, "2 天后"), (3, "3 天后"), (7, "1 周后")]

    private static func item(_ r: Row) -> Item {
        Item(id: r.i("id"), acct: r.i("acct"), msgid: r.s("msgid"),
             to: r.s("to_addr").split(separator: ",").map { String($0) }, subject: r.s("subject"),
             ts: r.d("ts"), due: r.d("due"), task: r.i("task"), state: r.s("state"))
    }

    // 到期时间：发出后第 N 天的上午 9 点（太早或太晚的通知没人看）
    nonisolated static func dueDate(from d: Date, days: Int) -> Date {
        let cal = Calendar.current
        guard let day = cal.date(byAdding: .day, value: days, to: d) else { return d.addingTimeInterval(Double(days) * 86400) }
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    @discardableResult
    static func add(acct: Int, msgid: String, to: [String], subject: String, days: Int, now: Date = Date()) -> Int {
        guard days > 0, !msgid.isEmpty, !to.isEmpty else { return 0 }
        let due = dueDate(from: now, days: days)
        let who = to.count > 1 ? L10n.f("{} 等 {} 人", to[0], "\(to.count)") : to[0]
        let subj = subject.isEmpty ? L10n.tr("（无主题）") : String(subject.prefix(80))
        let task = Tasks.add(L10n.tr("邮件跟进"), L10n.f("{} 还没有回复你的邮件「{}」", who, subj), due, useModel: false, rep: 0)
        return Int(DB.shared.run("INSERT INTO mail_follow(acct,msgid,to_addr,subject,ts,due,task,state) VALUES(?,?,?,?,?,?,?,'')",
                                 [acct, msgid, to.joined(separator: ","), String(subject.prefix(200)), now.timeIntervalSince1970, due.timeIntervalSince1970, task]))
    }

    static func pending() -> [Item] {
        DB.shared.rows("SELECT * FROM mail_follow WHERE state='' ORDER BY due").map(item)
    }

    static func overdueCount() -> Int { pending().filter { $0.overdue }.count }

    // 去掉 Re: / 回复： / Fwd: 前缀，只留主题本身
    nonisolated static func baseSubject(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while let r = t.range(of: "^(re|fwd?|回复|答复|转发)\\s*[:：]\\s*", options: [.regularExpression, .caseInsensitive]) {
            t = String(t[r.upperBound...])
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    nonisolated static func cleanID(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: "<> \n\t")).lowercased()
    }

    // 这封收到的邮件是不是对这条跟进的回复
    nonisolated static func isReply(refs: String, from: String, subject: String, ts: Double,
                                    msgid: String, to: [String], sentSubject: String, sentTs: Double) -> Bool {
        guard ts >= sentTs - 60 else { return false }
        let mid = cleanID(msgid)
        if !mid.isEmpty, refs.lowercased().contains(mid) { return true }
        // 有的客户端回信不带 References：收件人之后回了同一个主题也算
        let base = baseSubject(sentSubject)
        guard !base.isEmpty, baseSubject(subject) == base else { return false }
        let f = from.lowercased()
        return to.contains { $0.lowercased() == f }
    }

    // 检查所有等待中的邮件，发现回复就收起并取消提醒。返回这次发现的回复数
    @discardableResult
    static func check() -> Int {
        let items = pending()
        guard !items.isEmpty else { return 0 }
        var found = 0
        for it in items {
            let cands = DB.shared.rows("SELECT refs, from_addr, subject, ts FROM mail_triage WHERE acct=? AND ts>=?", [it.acct, it.ts - 60])
            let hit = cands.contains {
                isReply(refs: $0.s("refs"), from: $0.s("from_addr"), subject: $0.s("subject"), ts: $0.d("ts"),
                        msgid: it.msgid, to: it.to, sentSubject: it.subject, sentTs: it.ts)
            }
            if hit {
                close(it, "replied")
                found += 1
            }
        }
        return found
    }

    private static func close(_ it: Item, _ state: String) {
        DB.shared.run("UPDATE mail_follow SET state=? WHERE id=?", [state, it.id])
        if it.task > 0 { Tasks.remove(it.task) }
    }

    static func dismiss(_ id: Int) {
        if let it = pending().first(where: { $0.id == id }) { close(it, "done") }
    }

    static func remove(_ id: Int) { dismiss(id); DB.shared.run("DELETE FROM mail_follow WHERE id=?", [id]) }

    // 再提醒一次：换一个时间
    static func remind(_ id: Int, at d: Date) {
        guard let it = pending().first(where: { $0.id == id }) else { return }
        if it.task > 0 { Tasks.remove(it.task) }
        let who = it.who
        let subj = it.subject.isEmpty ? L10n.tr("（无主题）") : String(it.subject.prefix(80))
        let task = Tasks.add(L10n.tr("邮件跟进"), L10n.f("{} 还没有回复你的邮件「{}」", who, subj), d, useModel: false, rep: 0)
        DB.shared.run("UPDATE mail_follow SET due=?, task=? WHERE id=?", [d.timeIntervalSince1970, task, id])
    }

    // 超过 60 天的记录自动清理（已回复、已处理的）
    static func prune() {
        DB.shared.run("DELETE FROM mail_follow WHERE state<>'' AND ts<?", [Date().addingTimeInterval(-60 * 86400).timeIntervalSince1970])
    }
}
