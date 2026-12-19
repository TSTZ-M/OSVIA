import SwiftUI

// 订阅管理页：订阅和营销邮件按发件人合并，一键退订；需要网页确认的，统一列出来逐个打开。

struct MailSubsResult: Identifiable {
    let id = UUID()
    let bulk: MailSubs.Bulk
}

struct MailSubsView: View {
    var acct = 0
    var onChange: () -> Void = {}
    @State private var list: [MailSubs.Sender] = []
    @State private var doneRows: [Row] = []
    @State private var sel = Set<String>()
    @State private var busy = false
    @State private var prog = ""
    @State private var notice = ""
    @State private var error = ""
    @State private var archiveOld = MailSubs.archiveOld
    @State private var askMany = false
    @State private var askOne: MailSubs.Sender?
    @State private var junkOne: MailSubs.Sender?
    @State private var result: MailSubsResult?

    private var pending: [MailSubs.Sender] { list.filter { $0.state != "done" } }
    private var still: [MailSubs.Sender] { list.filter { $0.state == "done" && $0.still > 0 } }
    private var pickable: [MailSubs.Sender] { pending.filter { !$0.authBad } }
    private var never: [MailSubs.Sender] { pickable.filter { $0.neverRead } }
    private var chosen: [MailSubs.Sender] { pending.filter { sel.contains($0.addr) && !$0.authBad } }

    var body: some View {
        List {
            if !notice.isEmpty {
                Label { Text(verbatim: notice) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint) }
                    .font(.footnote)
            }
            if !error.isEmpty {
                Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    .font(.footnote)
            }
            if busy {
                HStack(spacing: 8) { ProgressView(); Text(verbatim: prog).fontSz(13.5).foregroundStyle(Brand.sub) }
            }
            if list.isEmpty && doneRows.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "bell.slash.fill").font(.system(size: 38)).foregroundStyle(Brand.mint)
                        Text("没有订阅邮件").fontSz(17, weight: .semibold).foregroundStyle(Brand.ink)
                        Text("收件箱里没有订阅或营销邮件。").fontSz(14).foregroundStyle(Brand.sub)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            }
            if !pending.isEmpty {
                Section {
                    Toggle(isOn: $archiveOld) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("退订后归档他们的旧邮件").fontSz(15)
                            Text("星标的邮件不动。").fontSz(12.5).foregroundStyle(Brand.sub)
                        }
                    }
                    .tint(Brand.mint)
                    .onChange(of: archiveOld) { _, v in MailSubs.archiveOld = v }
                    ForEach(pending) { s in row(s) }
                } header: {
                    Text(verbatim: L10n.f("订阅发件人 · {}", "\(pending.count)"))
                } footer: {
                    Text("「一键退订」直接由发件人服务器确认；「发邮件退订」会用你的邮箱发一封退订邮件；「网页确认」要在打开的网页上点一下。验证没通过的发件人可能是钓鱼邮件，不会退订，建议直接标为垃圾邮件。")
                }
            }
            if !still.isEmpty {
                Section {
                    ForEach(still) { s in stillRow(s) }
                } header: {
                    Text("退订后仍在发送")
                } footer: {
                    Text("这些发件人退订满一周后还在发邮件，可以直接屏蔽，他们的来信就不会再出现在收件箱里。")
                }
            }
            if !doneRows.isEmpty {
                Section {
                    ForEach(doneRows.indices, id: \.self) { i in
                        let r = doneRows[i]
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: r.s("name").isEmpty ? r.s("addr") : r.s("name")).fontSz(15).foregroundStyle(Brand.ink).lineLimit(1)
                            Text(verbatim: r.s("addr") + " · " + Mail.shortStamp(r.d("ts"))).fontSz(12.5).foregroundStyle(Brand.sub).lineLimit(1)
                        }
                    }
                    .onDelete { idx in
                        for i in idx { MailSubs.forget(doneRows[i].s("addr")) }
                        refresh()
                    }
                } header: {
                    Text(verbatim: L10n.f("已退订 · {}", "\(doneRows.count)"))
                } footer: {
                    Text("左滑可以删除记录，该发件人会重新出现在订阅列表里。")
                }
            }
        }
        .navigationTitle("订阅管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !pickable.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(sel.count >= pickable.count ? "取消全选" : "全选") {
                            sel = sel.count >= pickable.count ? [] : Set(pickable.map { $0.addr })
                        }
                        if !never.isEmpty {
                            Button {
                                sel = Set(never.map { $0.addr })
                            } label: {
                                Label { Text(verbatim: L10n.f("选中从没读过的（{}）", "\(never.count)")) } icon: { Image(systemName: "envelope.badge") }
                            }
                        }
                    } label: {
                        Image(systemName: "checklist").accessibilityLabel(Text("选择"))
                    }
                    .disabled(busy)
                }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                if !chosen.isEmpty {
                    Spacer()
                    Button { askMany = true } label: {
                        Label { Text(verbatim: L10n.f("退订所选（{}）", "\(chosen.count)")) } icon: { Image(systemName: "bell.slash") }
                            .fontSz(15.5, weight: .semibold)
                    }
                    .disabled(busy)
                    Spacer()
                }
            }
        }
        .confirmationDialog(L10n.f("退订 {} 个发件人？", "\(chosen.count)"), isPresented: $askMany, titleVisibility: .visible) {
            Button("退订") { runMany(chosen) }
            Button("取消", role: .cancel) {}
        } message: {
            Text(archiveOld ? "会按每个发件人邮件里的退订方式处理，并归档他们的旧邮件（星标的不动）。" : "会按每个发件人邮件里的退订方式处理。")
        }
        .confirmationDialog(L10n.f("退订 {}？", askOne.map { $0.name.isEmpty ? $0.addr : $0.name } ?? ""),
                            isPresented: Binding(get: { askOne != nil }, set: { if !$0 { askOne = nil } }), titleVisibility: .visible) {
            Button("退订") { if let s = askOne { runOne(s) }; askOne = nil }
            Button("取消", role: .cancel) { askOne = nil }
        } message: {
            Text(verbatim: askOne.map { methodNote($0) } ?? "")
        }
        .confirmationDialog("移到垃圾邮件并屏蔽？", isPresented: Binding(get: { junkOne != nil }, set: { if !$0 { junkOne = nil } }), titleVisibility: .visible) {
            Button("移到垃圾邮件并屏蔽", role: .destructive) { if let s = junkOne { junk(s) }; junkOne = nil }
            Button("取消", role: .cancel) { junkOne = nil }
        } message: {
            Text("这个发件人没有通过身份验证，可能是冒充的。退订会让对方确认你的地址有人在用，所以不退订，直接丢进垃圾邮件并屏蔽。")
        }
        .sheet(item: $result) { r in MailSubsResultView(bulk: r.bulk) }
        .onAppear(perform: refresh)
    }

    // MARK: 一行
    private func methodName(_ m: String) -> String {
        switch m {
        case "oneclick": return L10n.tr("一键退订")
        case "mail": return L10n.tr("发邮件退订")
        case "web": return L10n.tr("网页确认")
        default: return L10n.tr("自动查找")
        }
    }

    private func methodNote(_ s: MailSubs.Sender) -> String {
        switch s.method {
        case "oneclick": return L10n.tr("会直接向发件人服务器提出退订。")
        case "mail": return L10n.tr("会用你的邮箱向发件人发一封退订邮件。")
        case "web": return L10n.tr("会打开发件人的退订网页，需要你在网页上点一下确认。")
        default: return L10n.tr("会读取最近一封邮件，找到退订方式后处理。")
        }
    }

    private func row(_ s: MailSubs.Sender) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if !s.authBad {
                Button {
                    if sel.contains(s.addr) { sel.remove(s.addr) } else { sel.insert(s.addr) }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: sel.contains(s.addr) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(sel.contains(s.addr) ? Brand.mint : Brand.sub)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("选择"))
                .accessibilityValue(Text(verbatim: L10n.tr(sel.contains(s.addr) ? "已选" : "未选")))
            } else {
                Image(systemName: "exclamationmark.shield.fill").font(.title3).foregroundStyle(.orange).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: s.name.isEmpty ? s.addr : s.name).fontSz(15.5, weight: .semibold).foregroundStyle(Brand.ink).lineLimit(1)
                Text(verbatim: s.addr).fontSz(12.5).foregroundStyle(Brand.sub).lineLimit(1)
                HStack(spacing: 6) {
                    Text(verbatim: L10n.f("近 30 天 {} 封", "\(s.recent)")).fontSz(12).foregroundStyle(Brand.sub)
                    if s.unread > 0 { Text(verbatim: L10n.f("{} 未读", "\(s.unread)")).fontSz(12).foregroundStyle(Brand.sub) }
                    if s.authBad {
                        badge(L10n.tr("身份验证未通过"), .orange)
                    } else if s.neverRead {
                        badge(L10n.tr("从没读过"), .orange)
                    } else if s.state == "web" {
                        badge(L10n.tr("等你网页确认"), .teal)
                    } else {
                        badge(methodName(s.method), s.method == "oneclick" ? Brand.mint : Brand.sub)
                    }
                }
            }
            Spacer(minLength: 6)
            if s.authBad {
                Button { junkOne = s } label: { pill(L10n.tr("标垃圾"), .orange) }
                    .buttonStyle(.plain).disabled(busy)
            } else {
                Button { askOne = s } label: { pill(L10n.tr("退订"), Brand.mint) }
                    .buttonStyle(.plain).disabled(busy)
            }
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { block(s) } label: { Label("屏蔽", systemImage: "nosign") }
        }
    }

    private func stillRow(_ s: MailSubs.Sender) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: s.name.isEmpty ? s.addr : s.name).fontSz(15.5, weight: .semibold).foregroundStyle(Brand.ink).lineLimit(1)
                Text(verbatim: L10n.f("退订后又来了 {} 封", "\(s.still)")).fontSz(12.5).foregroundStyle(.orange)
            }
            Spacer(minLength: 6)
            Button { block(s) } label: { pill(L10n.tr("屏蔽"), .red) }
                .buttonStyle(.plain)
        }
        .padding(.vertical, 3)
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(verbatim: t)
            .fontSz(11, weight: .semibold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(c)
            .background(c.opacity(0.14), in: Capsule())
            .lineLimit(1)
    }

    private func pill(_ t: String, _ c: Color) -> some View {
        Text(verbatim: t)
            .fontSz(13, weight: .semibold)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(Brand.onMint)
            .background(c, in: Capsule())
    }

    // MARK: 执行
    private func refresh() {
        list = MailSubs.current(acct: acct)
        doneRows = DB.shared.rows("SELECT * FROM mail_unsub WHERE state='done' ORDER BY ts DESC LIMIT 100")
        let live = Set(pending.map { $0.addr })
        sel = sel.intersection(live)
    }

    private func runOne(_ s: MailSubs.Sender) {
        guard !busy else { return }
        busy = true
        prog = L10n.tr("正在退订…")
        error = ""
        notice = ""
        Task {
            let r = await MailSubs.unsubscribeSender(s, archiveOld: archiveOld)
            busy = false
            if let u = r.open {
                notice = L10n.tr("请在打开的网页上确认退订。")
                _ = await UIApplication.shared.open(u)
            } else if r.ok {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                notice = L10n.tr(r.msg)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                error = L10n.tr(r.msg)
            }
            refresh()
            onChange()
        }
    }

    private func runMany(_ senders: [MailSubs.Sender]) {
        guard !busy, !senders.isEmpty else { return }
        busy = true
        error = ""
        notice = ""
        sel = []
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let n = senders.count
        prog = L10n.f("正在退订 0 / {}", "\(n)")
        let keep = archiveOld
        Task {
            let b = await MailSubs.unsubscribeMany(senders, archiveOld: keep) { i, total in
                prog = L10n.f("正在退订 {} / {}", "\(min(i + 1, total))", "\(total)")
            }
            busy = false
            UINotificationFeedbackGenerator().notificationOccurred(b.done.isEmpty ? .warning : .success)
            result = MailSubsResult(bulk: b)
            refresh()
            onChange()
        }
    }

    private func block(_ s: MailSubs.Sender) {
        Mail.setBlocked(s.addr, true)
        notice = L10n.f("已屏蔽 {}，他们的来信不会再出现在收件箱里。", s.name.isEmpty ? s.addr : s.name)
        refresh()
        onChange()
    }

    private func junk(_ s: MailSubs.Sender) {
        guard !busy else { return }
        busy = true
        prog = L10n.tr("正在处理…")
        Task {
            let e = await MailSubs.junkAndBlock(s)
            busy = false
            if e.isEmpty { notice = L10n.f("已把 {} 的邮件移到垃圾邮件并屏蔽。", s.name.isEmpty ? s.addr : s.name) }
            else { error = L10n.tr(e) }
            refresh()
            onChange()
        }
    }
}

// 批量退订的结果：已退订的、需要在网页上确认的（逐个打开）、没成功的
struct MailSubsResultView: View {
    let bulk: MailSubs.Bulk
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                if !bulk.done.isEmpty {
                    Section {
                        ForEach(bulk.done.indices, id: \.self) { i in
                            Label { Text(verbatim: bulk.done[i]).lineLimit(1) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint) }
                        }
                    } header: {
                        Text(verbatim: L10n.f("已退订 · {}", "\(bulk.done.count)"))
                    }
                }
                if !bulk.web.isEmpty {
                    Section {
                        ForEach(bulk.web.indices, id: \.self) { i in
                            let w = bulk.web[i]
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: w.name).fontSz(15).foregroundStyle(Brand.ink).lineLimit(1)
                                    Text(verbatim: w.url.host ?? "").fontSz(12.5).foregroundStyle(Brand.sub).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Button { openURL(w.url) } label: {
                                    Text("打开").fontSz(13, weight: .semibold)
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .foregroundStyle(Brand.onMint).background(Brand.mint, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } header: {
                        Text(verbatim: L10n.f("需要在网页上确认 · {}", "\(bulk.web.count)"))
                    } footer: {
                        Text("这些发件人没有提供自动退订，请逐个打开网页，按页面提示点一下确认。")
                    }
                }
                if !bulk.failed.isEmpty {
                    Section {
                        ForEach(bulk.failed.indices, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: bulk.failed[i].name).fontSz(15).foregroundStyle(Brand.ink).lineLimit(1)
                                Text(verbatim: L10n.tr(bulk.failed[i].why)).fontSz(12.5).foregroundStyle(.orange)
                            }
                        }
                    } header: {
                        Text(verbatim: L10n.f("没成功 · {}", "\(bulk.failed.count)"))
                    }
                }
                if bulk.skipped > 0 {
                    Section {
                        Label { Text(verbatim: L10n.f("有 {} 个发件人没通过身份验证，没有退订。", "\(bulk.skipped)")) } icon: { Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange) }
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("退订结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
