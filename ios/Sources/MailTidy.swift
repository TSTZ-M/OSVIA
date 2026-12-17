import Foundation

// 邮箱整理收纳：全部在本机按规则判断，不用 AI、不联网、不上传邮件内容。
// 1) 主题收纳：按主题里的关键词把邮件分成 账单与收据 / 物流 / 行程与预订 / 验证码 / 会议与日程，列表上一键筛出来
// 2) 整理建议：扫一遍收件箱，找出可以一起归档的邮件（订阅与营销、过期验证码、已读的旧通知、很久以前已读的邮件、同一发件人刷屏）
// 安全底线：星标邮件、重要联系人的来信、「紧急」和「待回复」的邮件永远不会出现在建议里。
enum MailTidy {
    enum Topic: Int, CaseIterable {
        case bill = 5, parcel, trip, code, meeting

        var title: String {
            switch self {
            case .bill: return "账单与收据"
            case .parcel: return "物流"
            case .trip: return "行程与预订"
            case .code: return "验证码"
            case .meeting: return "会议与日程"
            }
        }

        var short: String {
            switch self {
            case .bill: return "账单"
            case .parcel: return "物流"
            case .trip: return "行程"
            case .code: return "验证码"
            case .meeting: return "会议"
            }
        }

        var icon: String {
            switch self {
            case .bill: return "doc.text"
            case .parcel: return "shippingbox"
            case .trip: return "airplane"
            case .code: return "number.circle"
            case .meeting: return "calendar"
            }
        }
    }

    // MARK: 主题收纳（只看主题；验证码另外看正文开头）
    private static let codeWords = ["验证码", "校验码", "动态密码", "登录码", "确认码", "verification code", "security code", "one-time password", "one-time code", "one-time passcode", "your code is", "is your code"]
    private static let parcelWords = ["快递", "包裹", "物流", "发货", "已发出", "派送", "签收", "取件", "揽收", "运单", "配送", "shipped", "shipment", "tracking number", "out for delivery", "has been delivered", "your package", "parcel", "dispatched"]
    private static let tripWords = ["机票", "航班", "登机", "值机", "行程", "酒店", "订房", "预订", "预约", "高铁", "火车票", "车票", "改签", "退票", "flight", "boarding pass", "itinerary", "reservation", "booking", "check-in", "hotel", "e-ticket", "your trip"]
    private static let meetingWords = ["会议", "日程", "日历", "议程", "研讨会", "直播", "邀请你", "邀请您", "invitation:", "invited you", "meeting", "calendar", "webinar", "rsvp", "zoom"]
    private static let billWords = ["账单", "发票", "收据", "对账", "付款", "支付", "扣款", "还款", "缴费", "订单", "退款", "invoice", "receipt", "statement", "payment", "billing", "order confirmation", "your order", "charged", "refund"]

    nonisolated private static func has(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains($0) }
    }

    nonisolated static func topic(subject: String, snippet: String) -> Topic? {
        let s = subject.lowercased()
        let body = String(snippet.prefix(160)).lowercased()
        if has(s + " " + body, codeWords) { return .code }
        if has(s, parcelWords) { return .parcel }
        if has(s, tripWords) { return .trip }
        if has(s, meetingWords) { return .meeting }
        if has(s, billWords) { return .bill }
        return nil
    }

    // 订阅与营销邮件里常有「酒店特惠」「订单优惠」这类词，不算主题
    nonisolated static func topic(_ r: Row) -> Topic? {
        if r.s("cat") == "promo" { return nil }
        return topic(subject: r.s("subject"), snippet: r.s("snippet"))
    }

    // MARK: 整理建议
    struct Suggestion: Identifiable {
        enum Kind: String { case promo, code, notice, old, sender }
        var kind: Kind
        var ids: [Int]
        var unread: Int
        var action: String          // archive / trash
        var sender = ""             // kind == .sender：发件人地址
        var name = ""               // 发件人显示名
        var names: [String] = []    // 其中几个发件人，在列表里举例
        var id: String { kind == .sender ? "sender:" + sender : kind.rawValue }
    }

    nonisolated static func suggestions(_ rows: [Row], vips: Set<String>, now: Date = Date()) -> [Suggestion] {
        let t = now.timeIntervalSince1970
        let day: Double = 86_400
        var pool: [Row] = []
        for r in rows {
            let cat = r.s("cat")
            if cat == "blocked" || cat == "urgent" || cat == "reply" { continue }
            if r.i("flagged") == 1 { continue }
            if vips.contains(r.s("from_addr").lowercased()) { continue }
            pool.append(r)
        }
        var taken = Set<Int>()
        var out: [Suggestion] = []

        func fresh(_ list: [Row]) -> [Row] { list.filter { !taken.contains($0.i("id")) } }
        func make(_ kind: Suggestion.Kind, _ list: [Row], _ action: String) -> Suggestion {
            var names: [String] = []
            for r in list {
                let n = r.s("from_name").isEmpty ? r.s("from_addr") : r.s("from_name")
                if !n.isEmpty, !names.contains(n) { names.append(n) }
                if names.count >= 3 { break }
            }
            var s = Suggestion(kind: kind, ids: list.map { $0.i("id") }, unread: list.filter { $0.i("unread") == 1 }.count, action: action)
            s.names = names
            taken.formUnion(s.ids)
            return s
        }

        func age(_ r: Row) -> Double { t - r.d("ts") }

        // 1 订阅与营销
        let promo = fresh(pool.filter { $0.s("cat") == "promo" })
        if promo.count >= 2 { out.append(make(.promo, promo, "archive")) }
        // 2 超过一天的验证码
        let codes = fresh(pool.filter { r -> Bool in
            if age(r) <= day { return false }
            return topic(r) == .code
        })
        if !codes.isEmpty { out.append(make(.code, codes, "trash")) }
        // 3 已读、超过 7 天的通知
        let notices = fresh(pool.filter { r -> Bool in
            if r.s("cat") != "notice" || r.i("unread") != 0 { return false }
            return age(r) > 7 * day
        })
        if notices.count >= 2 { out.append(make(.notice, notices, "archive")) }
        // 4 已读、超过 30 天的其他邮件
        let olds = fresh(pool.filter { r -> Bool in
            if r.i("unread") != 0 { return false }
            return age(r) > 30 * day
        })
        if olds.count >= 3 { out.append(make(.old, olds, "archive")) }
        // 5 同一发件人来得太多
        var bySender: [String: [Row]] = [:]
        for r in fresh(pool) {
            let a = r.s("from_addr").lowercased()
            if a.isEmpty { continue }
            bySender[a, default: []].append(r)
        }
        let heavy = bySender.filter { $0.value.count >= 4 }.sorted { x, y in
            x.value.count != y.value.count ? x.value.count > y.value.count : x.key < y.key
        }
        for (addr, list) in heavy.prefix(4) {
            var s = make(.sender, list, "archive")
            s.sender = addr
            s.name = list.first.map { $0.s("from_name").isEmpty ? addr : $0.s("from_name") } ?? addr
            out.append(s)
        }
        return out
    }

    nonisolated static func total(_ list: [Suggestion]) -> Int {
        list.reduce(0) { $0 + $1.ids.count }
    }

    // 一键整理全部：只做归档，不含删除，也不含「同一发件人」（那是要用户自己判断的）
    nonisolated static func bulkIDs(_ list: [Suggestion]) -> [Int] {
        list.filter { $0.action == "archive" && $0.kind != .sender }.flatMap { $0.ids }
    }
}
