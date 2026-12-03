import Foundation
import NaturalLanguage
import SwiftUI
import Translation

// 邮件自动翻译：外语邮件自动译成你的语言（读信时的主题和正文，邮件列表里的主题）。
// 翻译用系统翻译在本机完成，邮件内容不会上传；译文缓存在本机（mail_tr 表），再打开秒开、离线也能看，随时可以切回原文。
enum MailTr {
    struct Out {
        var subject: String
        var body: String
        var truncated = false
    }

    // MARK: 设置（默认全开）
    static var auto: Bool { DB.shared.kv("mail.tr.auto") != "0" }
    static func setAuto(_ on: Bool) { DB.shared.setKV("mail.tr.auto", on ? "1" : "0") }
    static var listOn: Bool { DB.shared.kv("mail.tr.list") != "0" }
    static func setListOn(_ on: Bool) { DB.shared.setKV("mail.tr.list", on ? "1" : "0") }
    static var targetSetting: String { DB.shared.kv("mail.tr.target") ?? "auto" }
    static func setTarget(_ s: String) { DB.shared.setKV("mail.tr.target", s) }

    // 翻译成什么语言：设置里选的；默认跟随应用语言
    static var target: String {
        let s = targetSetting
        return s == "auto" ? L10n.info.apple : s
    }

    static func name(_ id: String) -> String { L10n.locale.localizedString(forIdentifier: id) ?? id }

    // MARK: 判断是不是外语
    // 只比语言本身（简体和繁体都算中文，不翻）；识别把握不够（太短、夹杂代码）就不翻，宁可少翻也不要翻错
    static func base(_ s: String) -> String { String(s.split(separator: "-").first ?? Substring(s)).lowercased() }
    static func same(_ a: String, _ b: String) -> Bool { base(a) == base(b) }

    // 不翻译的语言：你也能直接读的（比如中文用户读英文）。存语言前缀，如 en、ja
    static var skip: Set<String> {
        Set((DB.shared.kv("mail.tr.skip") ?? "").split(separator: ",").map(String.init))
    }

    static func setSkip(_ s: Set<String>) {
        DB.shared.setKV("mail.tr.skip", s.sorted().joined(separator: ","))
        _ = DB.shared.run("DELETE FROM mail_tr")   // 译文缓存随时能重新生成，改了设置就清掉，列表和读信立刻按新设置显示
    }

    static func foreign(_ text: String) -> String? {
        let sample = String(text.prefix(1500))
        guard sample.count >= 12 else { return nil }
        let rec = NLLanguageRecognizer()
        rec.processString(sample)
        guard let dom = rec.dominantLanguage, dom != .undetermined,
              (rec.languageHypotheses(withMaximum: 1)[dom] ?? 0) >= 0.6 else { return nil }
        if same(dom.rawValue, target) || skip.contains(base(dom.rawValue)) { return nil }
        return dom.rawValue
    }

    // 语言包状态：还没下载就不在后台悄悄翻列表（避免弹出下载窗口），读信时主动翻译才会提示下载
    static func status(from src: String) async -> LanguageAvailability.Status {
        await LanguageAvailability().status(from: Locale.Language(identifier: src), to: Locale.Language(identifier: target))
    }

    // MARK: 本机缓存
    static func cached(_ id: Int) -> Out? {
        guard let r = DB.shared.rows("SELECT subject, body FROM mail_tr WHERE id=? AND target=?", [id, target]).first else { return nil }
        return Out(subject: r.s("subject"), body: r.s("body"))
    }

    // 列表用：已翻译好的主题和摘要（邮件 id → 译文）
    static func cachedList(_ ids: [Int]) -> (subjects: [Int: String], sums: [Int: String]) {
        guard !ids.isEmpty else { return ([:], [:]) }
        let marks = ids.map { _ in "?" }.joined(separator: ",")
        var args: [Any?] = [target]
        for i in ids { args.append(i) }
        let rows = DB.shared.rows("SELECT id, subject, sum FROM mail_tr WHERE target=? AND id IN (\(marks))", args)
        var subs: [Int: String] = [:]
        var sums: [Int: String] = [:]
        for r in rows {
            if !r.s("subject").isEmpty { subs[r.i("id")] = r.s("subject") }
            if !r.s("sum").isEmpty { sums[r.i("id")] = r.s("sum") }
        }
        return (subs, sums)
    }

    // 读信时翻好的整封译文；不动列表里存的摘要
    static func save(_ id: Int, _ o: Out) {
        _ = DB.shared.run("INSERT INTO mail_tr(id,target,subject,body,ts) VALUES(?,?,?,?,?) ON CONFLICT(id,target) DO UPDATE SET subject=excluded.subject, body=excluded.body, ts=excluded.ts",
                          [id, target, o.subject, o.body, Date().timeIntervalSince1970])
    }

    // 列表里翻的主题 / 摘要：只更新给了值的那一项，不覆盖已存的正文和另一项
    static func saveList(_ id: Int, subject: String = "", sum: String = "") {
        _ = DB.shared.run("""
            INSERT INTO mail_tr(id,target,subject,body,sum,ts) VALUES(?,?,?,'',?,?)
            ON CONFLICT(id,target) DO UPDATE SET
              subject=CASE WHEN excluded.subject<>'' THEN excluded.subject ELSE subject END,
              sum=CASE WHEN excluded.sum<>'' THEN excluded.sum ELSE sum END,
              ts=excluded.ts
            """, [id, target, subject, sum, Date().timeIntervalSince1970])
    }

    // 两个月没看的译文清掉，缓存不会越攒越大
    static func trim() {
        _ = DB.shared.run("DELETE FROM mail_tr WHERE ts<?", [Date().timeIntervalSince1970 - 60 * 86_400])
    }

    // MARK: 翻译
    // 按行翻译正文：空行、纯符号行、引用的历史回复（以 > 开头）原样保留；最多 400 行 / 约 1.2 万字
    static func translate(_ text: String, subject: String, with session: TranslationSession) async throws -> Out {
        let lines = text.components(separatedBy: "\n")
        var reqs: [TranslationSession.Request] = []
        var used = 0
        var skipped = false
        for (i, l) in lines.enumerated() {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix(">") || !t.contains(where: \.isLetter) { continue }
            if reqs.count >= 400 || used > 12_000 { skipped = true; break }
            used += t.count
            reqs.append(TranslationSession.Request(sourceText: t, clientIdentifier: String(i)))
        }
        let sub = subject.trimmingCharacters(in: .whitespaces)
        if !sub.isEmpty { reqs.append(TranslationSession.Request(sourceText: sub, clientIdentifier: "s")) }
        guard !reqs.isEmpty else { return Out(subject: subject, body: text) }
        let rs = try await session.translations(from: reqs)
        var map: [Int: String] = [:]
        var s = subject
        for r in rs {
            guard let id = r.clientIdentifier else { continue }
            if id == "s" { s = r.targetText } else if let i = Int(id) { map[i] = r.targetText }
        }
        let body = lines.enumerated().map { map[$0.offset] ?? $0.element }.joined(separator: "\n")
        return Out(subject: s, body: body, truncated: skipped)
    }

    // 列表里的主题和摘要：一批一起翻（键 s<id> 是主题、m<id> 是摘要）；整批失败（混着不支持的语言）就逐条翻，翻不了的跳过
    static func translateItems(_ items: [(key: String, text: String)], with session: TranslationSession) async -> [String: String] {
        var out: [String: String] = [:]
        let reqs = items.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.key) }
        if let rs = try? await session.translations(from: reqs) {
            for r in rs { if let k = r.clientIdentifier { out[k] = r.targetText } }
        } else {
            for it in items {
                if let r = try? await session.translate(it.text) { out[it.key] = r.targetText }
            }
        }
        return out.filter { !$0.value.isEmpty }
    }
}

// 读信页顶部的翻译条：显示语言、翻译中、切换原文 / 译文
struct MailTrBanner: View {
    let from: String
    let busy: Bool
    let translated: Bool
    let showing: Bool
    var onToggle: () -> Void
    var onTranslate: () -> Void
    var onSkip: () -> Void

    var body: some View {
        let src = MailTr.name(from)
        let dst = MailTr.name(MailTr.target)
        HStack(spacing: 10) {
            Image(systemName: "translate").foregroundStyle(Brand.mint)
            Text(verbatim: busy ? L10n.f("正在把{}翻译成{}…", src, dst)
                 : showing ? L10n.f("已从{}翻译成{}", src, dst)
                 : L10n.f("这封邮件是{}", src))
                .fontSz(13.5)
                .foregroundStyle(Brand.ink)
                .lineLimit(2)
            Spacer(minLength: 6)
            if busy {
                ProgressView().controlSize(.small)
            } else if translated {
                Button(action: onToggle) { Text(verbatim: L10n.tr(showing ? "显示原文" : "显示译文")).fontSz(13.5, weight: .semibold) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Brand.mint)
            } else {
                Button(action: onTranslate) { Text("翻译").fontSz(13.5, weight: .semibold) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Brand.mint)
            }
            if !busy {
                Menu {
                    Button(action: onSkip) {
                        Label { Text(verbatim: L10n.f("以后不翻译{}", src)) } icon: { Image(systemName: "nosign") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Brand.sub)
                }
                .accessibilityLabel("更多")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Brand.mint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// 设置：不翻译的语言（勾选的语言，邮件不会被翻译）
struct MailTrSkipView: View {
    @State private var skip = MailTr.skip

    // 简体和繁体中文算同一种语言，只列一次
    private var langs: [AppLang] {
        var seen = Set<String>()
        return L10n.langs.filter { seen.insert(MailTr.base($0.apple)).inserted }
    }

    var body: some View {
        List {
            Section {
                ForEach(langs) { l in
                    let b = MailTr.base(l.apple)
                    Button {
                        if skip.contains(b) { skip.remove(b) } else { skip.insert(b) }
                        MailTr.setSkip(skip)
                    } label: {
                        HStack {
                            Text(verbatim: l.native).foregroundStyle(Brand.ink)
                            Spacer()
                            if skip.contains(b) { Image(systemName: "checkmark").foregroundStyle(Brand.mint) }
                        }
                    }
                    .accessibilityAddTraits(skip.contains(b) ? .isSelected : [])
                }
            } footer: {
                Text("勾选的语言，邮件不会被翻译（比如你能直接读英文）。你的目标语言本来就不会翻译。")
            }
        }
        .navigationTitle("不翻译的语言")
        .navigationBarTitleDisplayMode(.inline)
    }
}
