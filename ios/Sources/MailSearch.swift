import Foundation

// 邮箱搜索：除了关键词，还认识「条件」——未读 / 星标 / 有附件 / 今天 / 本周 / 来自:某人 / 分组名 / 分类名。
// 例：「未读 本周 有附件 合同」＝本周的、有附件的、没读过的、含「合同」的邮件。全部在本机完成。
// 想把条件词当关键词搜，加引号："附件"
struct MailQuery {
    var terms: [String] = []            // 关键词，全部要命中
    var unread = false
    var starred = false
    var attach = false
    var from: [String] = []             // 发件人名字或地址里含有
    var since: Double?                  // 时间范围（含）
    var until: Double?                  // （不含）
    var groupIDs: [Int] = []
    var topics: [MailTidy.Topic] = []
    var labels: [String] = []           // 给人看的条件摘要，用于列表上方的提示

    var hasFilter: Bool { !labels.isEmpty }
    var isEmpty: Bool { terms.isEmpty && !hasFilter }
}

enum MailSearch {
    // 搜索框下面的快捷建议
    static let suggestions: [String] = ["未读", "有附件", "星标", "今天", "本周", "来自:"]

    // 当前该提示哪些条件：没输入时给常用的；正在输入某个词时只给包含它的
    static func hints(_ current: String, groups: [MailGroupDef]) -> [String] {
        let all = suggestions.map { L10n.tr($0) } + groups.prefix(4).map { $0.name }
        let last = current.hasSuffix(" ") ? "" : (tokens(current).last ?? "").lowercased()
        if last.isEmpty { return all }
        return all.filter { $0.lowercased().contains(last) && $0.lowercased() != last }
    }

    // 点了建议之后搜索框里的文字：保留已输入的条件和关键词，把最后一个没写完的词换成建议（输入「未」→ 点「未读」）
    static func completion(_ current: String, add word: String) -> String {
        var parts = tokens(current)
        if let last = parts.last, !current.hasSuffix(" "), word.lowercased().contains(last.lowercased()) {
            parts.removeLast()
        }
        parts.append(word)
        return parts.joined(separator: " ") + (word.hasSuffix(":") || word.hasSuffix("：") ? "" : " ")
    }

    private static let unreadWords: Set<String> = ["未读", "unread"]
    private static let starWords: Set<String> = ["星标", "星标邮件", "starred", "flagged"]
    private static let attachWords: Set<String> = ["附件", "有附件", "带附件", "attachment", "attachments", "attach"]
    private static let fromKeys = ["from:", "来自:", "发件人:", "from：", "来自：", "发件人："]

    static func parse(_ raw: String, groups: [MailGroupDef] = [], now: Date = Date(), cal: Calendar = .current) -> MailQuery {
        var q = MailQuery()
        // 英文的 this week / last week / this month 是两个词，合成一个条件
        let toks = tokens(raw)
        var merged: [String] = []
        var i = 0
        while i < toks.count {
            if i + 1 < toks.count {
                let two = toks[i].lowercased() + " " + toks[i + 1].lowercased()
                if ["this week", "last week", "this month"].contains(two) { merged.append(two); i += 2; continue }
            }
            merged.append(toks[i])
            i += 1
        }
        for tok in merged {
            let quoted = tok.hasPrefix("\"") && tok.hasSuffix("\"") && tok.count >= 2
            let word = quoted ? String(tok.dropFirst().dropLast()) : tok
            if word.isEmpty { continue }
            let low = word.lowercased()
            if quoted { q.terms.append(low); continue }
            if let key = fromKeys.first(where: { low.hasPrefix($0) }) {
                let v = String(low.dropFirst(key.count))
                if !v.isEmpty { q.from.append(v); q.labels.append(L10n.f("来自 {}", word.dropFirst(key.count).description)) }
                else { q.terms.append(low) }
                continue
            }
            if unreadWords.contains(low) { q.unread = true; q.labels.append(L10n.tr("未读")); continue }
            if starWords.contains(low) { q.starred = true; q.labels.append(L10n.tr("星标")); continue }
            if attachWords.contains(low) { q.attach = true; q.labels.append(L10n.tr("有附件")); continue }
            if let r = range(low, now: now, cal: cal) {
                q.since = r.since
                q.until = r.until
                q.labels.append(L10n.tr(r.label))
                continue
            }
            if let g = groups.first(where: { $0.name.lowercased() == low }) {
                q.groupIDs.append(g.id)
                q.labels.append(g.name)
                continue
            }
            if let tp = MailTidy.Topic.allCases.first(where: { $0.short.lowercased() == low || $0.title.lowercased() == low || L10n.tr($0.short).lowercased() == low || L10n.tr($0.title).lowercased() == low }) {
                q.topics.append(tp)
                q.labels.append(L10n.tr(tp.short))
                continue
            }
            q.terms.append(low)
        }
        return q
    }

    // 按空白切词，引号里的空白不切
    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var inQuote = false
        for ch in s {
            if ch == "\"" { inQuote.toggle(); cur.append(ch); continue }
            if ch.isWhitespace && !inQuote {
                if !cur.isEmpty { out.append(cur); cur = "" }
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private static func range(_ w: String, now: Date, cal: Calendar) -> (since: Double, until: Double, label: String)? {
        let startToday = cal.startOfDay(for: now)
        func day(_ d: Int) -> Date { cal.date(byAdding: .day, value: d, to: startToday) ?? startToday }
        switch w {
        case "今天", "today":
            return (startToday.timeIntervalSince1970, day(1).timeIntervalSince1970, "今天")
        case "昨天", "yesterday":
            return (day(-1).timeIntervalSince1970, startToday.timeIntervalSince1970, "昨天")
        case "本周", "这周", "this week":
            guard let wk = cal.dateInterval(of: .weekOfYear, for: now) else { return nil }
            return (wk.start.timeIntervalSince1970, wk.end.timeIntervalSince1970, "本周")
        case "上周", "last week":
            guard let wk = cal.dateInterval(of: .weekOfYear, for: now), let s = cal.date(byAdding: .day, value: -7, to: wk.start) else { return nil }
            return (s.timeIntervalSince1970, wk.start.timeIntervalSince1970, "上周")
        case "本月", "这个月", "this month":
            guard let mo = cal.dateInterval(of: .month, for: now) else { return nil }
            return (mo.start.timeIntervalSince1970, mo.end.timeIntervalSince1970, "本月")
        default:
            return nil
        }
    }

    static func match(_ r: Row, _ q: MailQuery, topic: MailTidy.Topic?) -> Bool {
        if q.unread, r.i("unread") != 1 { return false }
        if q.starred, r.i("flagged") != 1 { return false }
        if q.attach, r.i("att") != 1 { return false }
        let ts = r.d("ts")
        if let s = q.since, ts < s { return false }
        if let u = q.until, ts >= u { return false }
        if !q.groupIDs.isEmpty, !q.groupIDs.contains(r.i("grp")) { return false }
        if !q.topics.isEmpty { guard let t = topic, q.topics.contains(t) else { return false } }
        if !q.from.isEmpty {
            let who = (r.s("from_name") + " " + r.s("from_addr")).lowercased()
            if !q.from.contains(where: { who.contains($0) }) { return false }
        }
        if !q.terms.isEmpty {
            let hay = [r.s("subject"), r.s("from_name"), r.s("from_addr"), r.s("summary"), r.s("snippet")].joined(separator: " ").lowercased()
            if !q.terms.allSatisfy({ hay.contains($0) }) { return false }
        }
        return true
    }
}
