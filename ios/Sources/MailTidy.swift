import Foundation

// 邮箱整理收纳：全部在本机按规则判断，不用 AI、不联网、不上传邮件内容。
// 1) 内容分类：按主题、发件人域名和正文开头的关键词，把邮件分成 账单与收据 / 物流 / 行程与预订 / 验证码 / 会议与日程 / 安全提醒 / 银行与金融 / 社交与社区 / 开发与协作，列表上一键筛出来；结果存在 mail_triage.topic
// 2) 整理建议：扫一遍收件箱，找出可以一起归档的邮件（订阅与营销、过期验证码、已读的旧通知、很久以前已读的邮件、同一发件人刷屏）
// 安全底线：星标邮件、重要联系人的来信、「紧急」和「待回复」的邮件永远不会出现在建议里。
enum MailTidy {
    enum Topic: Int, CaseIterable {
        case bill = 5, parcel, trip, code, meeting, security, finance, social, dev

        var title: String {
            switch self {
            case .bill: return "账单与收据"
            case .parcel: return "物流"
            case .trip: return "行程与预订"
            case .code: return "验证码"
            case .meeting: return "会议与日程"
            case .security: return "安全提醒"
            case .finance: return "银行与金融"
            case .social: return "社交与社区"
            case .dev: return "开发与协作"
            }
        }

        var short: String {
            switch self {
            case .bill: return "账单"
            case .parcel: return "物流"
            case .trip: return "行程"
            case .code: return "验证码"
            case .meeting: return "会议"
            case .security: return "安全"
            case .finance: return "金融"
            case .social: return "社交"
            case .dev: return "开发"
            }
        }

        var icon: String {
            switch self {
            case .bill: return "doc.text"
            case .parcel: return "shippingbox"
            case .trip: return "airplane"
            case .code: return "number.circle"
            case .meeting: return "calendar"
            case .security: return "lock.shield"
            case .finance: return "banknote"
            case .social: return "bubble.left.and.bubble.right"
            case .dev: return "chevron.left.forwardslash.chevron.right"
            }
        }

        // 存进数据库的名字
        var key: String { String(describing: self) }
        nonisolated static func byKey(_ k: String) -> Topic? { allCases.first { $0.key == k } }
    }

    // MARK: 按内容分类（主题 + 发件人 + 正文开头；全部在本机按关键词判断）
    private static let codeWords = ["验证码", "校验码", "动态密码", "登录码", "确认码", "verification code", "security code", "one-time password", "one-time code", "one-time passcode", "your code is", "is your code"]
    private static let securityWords = ["登录提醒", "异地登录", "新设备登录", "账号安全", "账户安全", "安全提醒", "安全警报", "密码已", "重置密码", "修改密码", "找回密码", "异常登录", "风险提醒", "两步验证", "security alert", "new sign-in", "new login", "sign-in attempt", "suspicious", "password reset", "reset your password", "password changed", "unusual activity", "two-factor", "2-step"]
    private static let parcelWords = ["快递", "包裹", "物流", "发货", "已发出", "派送", "签收", "取件", "揽收", "运单", "配送", "shipped", "shipment", "tracking number", "out for delivery", "has been delivered", "your package", "parcel", "dispatched"]
    private static let tripWords = ["机票", "航班", "登机", "值机", "行程", "酒店", "订房", "预订", "预约", "高铁", "火车票", "车票", "改签", "退票", "flight", "boarding pass", "itinerary", "reservation", "booking", "check-in", "hotel", "e-ticket", "your trip"]
    private static let meetingWords = ["会议", "日程", "日历", "议程", "研讨会", "直播", "邀请你", "邀请您", "invitation:", "invited you", "meeting", "calendar", "webinar", "rsvp", "zoom"]
    private static let billWords = ["账单", "发票", "收据", "对账", "付款", "支付", "扣款", "还款", "缴费", "订单", "退款", "invoice", "receipt", "statement", "payment", "billing", "order confirmation", "your order", "charged", "refund"]
    private static let socialWords = ["关注了你", "评论了你", "回复了你", "给你点赞", "赞了你", "私信", "好友请求", "提到了你", "mentioned you", "followed you", "new follower", "commented on", "liked your", "connection request", "wants to connect", "friend request", "replied to your", "tagged you"]
    private static let devWords = ["pull request", "merge request", "build failed", "build succeeded", "workflow run", "your commit", "issue #", "testflight", "app store connect", "构建失败", "部署失败", "部署成功", "代码审查", "合并请求"]
    private static let financeWords = ["银行", "信用卡", "证券", "基金", "理财", "保险", "贷款", "转账", "余额", "入账", "分红", "bank", "credit card", "brokerage", "mutual fund", "insurance", "loan", "wire transfer", "account balance"]
    // 正文里的明确用语（主题没命中时才用）
    private static let parcelBody = ["快递单号", "运单号", "物流单号", "已签收", "tracking number", "out for delivery", "has shipped"]
    private static let tripBody = ["航班", "登机牌", "boarding pass", "check-in", "入住", "离店", "confirmation number", "预订号"]
    private static let meetingBody = ["会议链接", "会议号", "meeting id", "zoom.us", "teams.microsoft.com", "meet.google.com", "calendar invite", "日历邀请", ".ics"]
    private static let billBody = ["账单金额", "应还", "amount due", "invoice number", "发票号", "付款成功", "支付成功", "订单金额", "receipt number"]
    private static let financeBody = ["信用卡", "借记卡", "储蓄卡", "账户余额", "账户尾号", "account ending", "card ending"]
    // 发件人域名：不带点的按「域名里的一段」匹配（facebook 匹配 mail.facebook.com），带点的按完整域名或子域名匹配
    private static let socialDomains = ["facebook", "facebookmail", "linkedin", "twitter", "x.com", "instagram", "reddit", "pinterest", "tiktok", "discord", "telegram", "weibo", "zhihu", "douban", "xiaohongshu", "bilibili", "quora", "meetup", "nextdoor", "mastodon", "threads.net", "snapchat"]
    private static let devDomains = ["github", "gitlab", "bitbucket", "atlassian", "jira", "slack", "notion", "figma", "linear.app", "vercel", "netlify", "cloudflare", "amazonaws", "digitalocean", "heroku", "sentry", "npmjs", "developer.apple.com", "appstoreconnect.apple.com", "itunesconnect.apple.com"]
    private static let financeDomains = ["paypal", "stripe", "alipay", "wise", "revolut", "schwab", "fidelity", "vanguard", "robinhood", "coinbase", "binance", "icbc", "ccb", "boc", "abchina", "cmbchina", "pingan", "citibank", "hsbc", "chase", "wellsfargo", "bankofamerica", "americanexpress"]

    nonisolated private static func has(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains($0) }
    }

    nonisolated static func senderDomain(_ from: String) -> String {
        guard let at = from.lastIndex(of: "@") else { return "" }
        let rest = from[from.index(after: at)...]
        return String(rest.prefix { $0 != " " && $0 != ">" && $0 != "," && $0 != ";" }).lowercased()
    }

    nonisolated private static func domainHas(_ dom: String, _ list: [String]) -> Bool {
        if dom.isEmpty { return false }
        let labels = dom.split(separator: ".").map(String.init)
        for l in list {
            if l.contains(".") {
                if dom == l || dom.hasSuffix("." + l) { return true }
            } else if labels.contains(l) {
                return true
            }
        }
        return false
    }

    // 先看主题（最准），再看发件人，最后看正文开头的明确用语。验证码和安全提醒优先
    nonisolated static func topic(subject: String, snippet: String, from: String = "") -> Topic? {
        let s = subject.lowercased()
        let body = String(snippet.prefix(320)).lowercased()
        let dom = senderDomain(from)
        if has(s + " " + String(body.prefix(160)), codeWords) { return .code }
        if has(s + " " + String(body.prefix(120)), securityWords) { return .security }
        if has(s, parcelWords) { return .parcel }
        if has(s, tripWords) { return .trip }
        if has(s, meetingWords) { return .meeting }
        if has(s, billWords) { return .bill }
        if domainHas(dom, socialDomains) || has(s, socialWords) { return .social }
        if domainHas(dom, devDomains) || has(s, devWords) { return .dev }
        if has(s, financeWords) || domainHas(dom, financeDomains) { return .finance }
        if has(body, parcelBody) { return .parcel }
        if has(body, tripBody) { return .trip }
        if has(body, meetingBody) { return .meeting }
        if has(body, billBody) { return .bill }
        if has(body, financeBody) { return .finance }
        return nil
    }

    // 存进数据库的值：分类名，或「-」表示算过了、没有主题
    nonisolated static func topicKey(subject: String, snippet: String, from: String = "") -> String {
        topic(subject: subject, snippet: snippet, from: from)?.key ?? "-"
    }

    // 订阅与营销邮件里常有「酒店特惠」「订单优惠」这类词，不算主题
    nonisolated static func topic(_ r: Row) -> Topic? {
        if r.s("cat") == "promo" { return nil }
        let k = r.s("topic")
        if !k.isEmpty { return Topic.byKey(k) }
        return topic(subject: r.s("subject"), snippet: r.s("snippet"), from: r.s("from_addr"))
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
