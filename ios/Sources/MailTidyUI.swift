import SwiftUI

// 邮箱整理：把可以一起归档的邮件列成建议，一键处理。星标、重要联系人、需要处理的邮件不会出现在这里。

struct MailBulkAsk {
    var title: String
    var ids: [Int]
    var action: String
}

struct MailTidyView: View {
    var acct = 0
    var onChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var list: [MailTidy.Suggestion] = []
    @State private var busy = false
    @State private var notice = ""
    @State private var error = ""
    @State private var ask: MailTidy.Suggestion?

    private var total: Int { MailTidy.total(list) }
    private var bulk: [Int] { MailTidy.bulkIDs(list) }
    private var hasSender: Bool { list.contains { $0.kind == .sender } }
    private var askTitle: String { ask.map { L10n.f("删除这 {} 封邮件？", "\($0.ids.count)") } ?? "" }

    var body: some View {
        NavigationStack {
            List {
                if !notice.isEmpty {
                    Label { Text(verbatim: notice) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint) }
                        .font(.footnote)
                }
                if !error.isEmpty {
                    Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                        .font(.footnote)
                }
                if list.isEmpty {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(Brand.mint)
                            Text("收件箱很干净").fontSz(17, weight: .semibold).foregroundStyle(Brand.ink)
                            Text("现在没有需要整理的邮件。").fontSz(14).foregroundStyle(Brand.sub)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: L10n.f("共 {} 封邮件可以整理", "\(total)")).fontSz(17, weight: .semibold).foregroundStyle(Brand.ink)
                            Text("星标邮件、重要联系人和需要你处理的邮件不会被动。归档只是移到邮箱的归档文件夹，随时能找回。")
                                .fontSz(13).foregroundStyle(Brand.sub)
                        }
                        .padding(.vertical, 2)
                    }
                    Section {
                        ForEach(list) { s in row(s) }
                    } footer: {
                        if hasSender {
                            Text("「以后自动归档」在开了「自动处理」的邮箱里生效：新邮件同步到时，直接标为已读并归档。可以在 邮箱 → 重要联系人与屏蔽 里取消。")
                        }
                    }
                    if !bulk.isEmpty {
                        Section {
                            Button {
                                runIDs(bulk, "archive")
                            } label: {
                                HStack {
                                    Spacer()
                                    if busy { ProgressView() }
                                    Label { Text(verbatim: L10n.f("一键归档 {} 封（不含删除）", "\(bulk.count)")) } icon: { Image(systemName: "sparkles") }
                                        .fontSz(16, weight: .semibold)
                                    Spacer()
                                }
                            }
                            .disabled(busy)
                            .tint(Brand.mint)
                        }
                    }
                }
            }
            .navigationTitle("整理邮箱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
            .confirmationDialog(askTitle, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if let s = ask { runIDs(s.ids, s.action) }
                    ask = nil
                }
                Button("取消", role: .cancel) { ask = nil }
            } message: {
                Text("会移到邮箱的「已删除」文件夹。")
            }
            .onAppear(perform: refresh)
        }
    }

    // MARK: 一条建议
    private func title(_ s: MailTidy.Suggestion) -> String { s.label }

    private func detail(_ s: MailTidy.Suggestion) -> String {
        var t = L10n.f("{} 封", "\(s.ids.count)")
        if s.unread > 0 { t += " · " + L10n.f("{} 封未读", "\(s.unread)") }
        if !s.names.isEmpty && s.kind != .sender { t += " · " + s.names.joined(separator: "、") }
        return t
    }

    private func icon(_ s: MailTidy.Suggestion) -> String {
        switch s.kind {
        case .promo: return "newspaper"
        case .code: return "number.circle"
        case .notice: return "bell"
        case .old: return "clock.arrow.circlepath"
        case .sender: return "person.2"
        }
    }

    private func color(_ s: MailTidy.Suggestion) -> Color {
        switch s.kind {
        case .promo: return .indigo
        case .code: return .red
        case .notice: return .teal
        case .old: return .brown
        case .sender: return .orange
        }
    }

    private func row(_ s: MailTidy.Suggestion) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle().fill(color(s).opacity(0.15))
                Image(systemName: icon(s)).foregroundStyle(color(s))
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title(s)).fontSz(15.5, weight: .semibold).foregroundStyle(Brand.ink).lineLimit(1)
                Text(verbatim: detail(s)).fontSz(13).foregroundStyle(Brand.sub).lineLimit(2)
            }
            Spacer(minLength: 8)
            action(s)
        }
        .padding(.vertical, 4)
    }

    private func pill(_ title: LocalizedStringKey, _ c: Color) -> some View {
        Text(title)
            .fontSz(13, weight: .semibold)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(Brand.onMint)
            .background(c, in: Capsule())
    }

    @ViewBuilder
    private func action(_ s: MailTidy.Suggestion) -> some View {
        if s.kind == .sender {
            Menu {
                Button { runSender(s, auto: false) } label: { Label("归档这些邮件", systemImage: "archivebox") }
                Button { runSender(s, auto: true) } label: { Label("归档，以后自动归档", systemImage: "arrow.triangle.2.circlepath") }
                Button(role: .destructive) { block(s) } label: { Label("屏蔽这个发件人", systemImage: "nosign") }
            } label: {
                pill("整理", Brand.mint)
            }
            .disabled(busy)
        } else if s.action == "trash" {
            Button { ask = s } label: { pill("删除", .red) }
                .buttonStyle(.plain)
                .disabled(busy)
        } else {
            Button { runIDs(s.ids, s.action) } label: { pill("归档", Brand.mint) }
                .buttonStyle(.plain)
                .disabled(busy)
        }
    }

    // MARK: 执行
    private func refresh() {
        let vips = Set(Mail.vips)
        list = MailTidy.suggestions(Mail.tidyRows(acct: acct), vips: vips)
    }

    private func runIDs(_ ids: [Int], _ action: String) {
        guard !ids.isEmpty, !busy else { return }
        busy = true
        error = ""
        notice = ""
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            let e = await Mail.actBatch(ids, action)
            if e.isEmpty {
                notice = L10n.f("已整理 {} 封邮件", "\(ids.count)")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                error = L10n.tr(e)
            }
            busy = false
            refresh()
            onChange()
        }
    }

    private func runSender(_ s: MailTidy.Suggestion, auto: Bool) {
        if auto { Mail.setAutoArchive(s.sender, true) }
        runIDs(s.ids, "archive")
    }

    private func block(_ s: MailTidy.Suggestion) {
        Mail.setBlocked(s.sender, true)
        notice = L10n.f("已屏蔽 {}，他们的来信不会再出现在收件箱里。", s.name)
        refresh()
        onChange()
    }
}

extension MailTidy.Suggestion {
    var label: String {
        switch kind {
        case .promo: return L10n.tr("订阅与营销邮件")
        case .code: return L10n.tr("过期的验证码邮件")
        case .notice: return L10n.tr("已读的旧通知")
        case .old: return L10n.tr("超过 30 天的已读邮件")
        case .sender: return L10n.f("来自 {} 的邮件", name)
        }
    }

    var shortLabel: String {
        switch kind {
        case .promo: return L10n.tr("订阅")
        case .code: return L10n.tr("验证码")
        case .notice: return L10n.tr("旧通知")
        case .old: return L10n.tr("旧邮件")
        case .sender: return name
        }
    }
}
