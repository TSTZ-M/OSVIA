import SwiftUI

// 等待回复：发出去的邮件里，设了「没回复时提醒我」又还没收到回复的。
struct MailFollowView: View {
    var onChange: () -> Void = {}
    @State private var items: [MailFollow.Item] = []
    @State private var snoozing: MailFollow.Item?

    private var overdue: [MailFollow.Item] { items.filter { $0.overdue } }
    private var waiting: [MailFollow.Item] { items.filter { !$0.overdue } }

    var body: some View {
        List {
            if items.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle").font(.system(size: 38)).foregroundStyle(Brand.mint)
                        Text("没有在等回复的邮件").fontSz(17, weight: .semibold).foregroundStyle(Brand.ink)
                        Text("写邮件时打开「没回复时提醒我」，到期还没收到回复就会通知你。").fontSz(14).foregroundStyle(Brand.sub)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            }
            if !overdue.isEmpty {
                Section {
                    ForEach(overdue) { it in row(it) }
                } header: {
                    Text(verbatim: L10n.f("已超过期限 · {}", "\(overdue.count)"))
                }
            }
            if !waiting.isEmpty {
                Section {
                    ForEach(waiting) { it in row(it) }
                } header: {
                    Text(verbatim: L10n.f("还在等 · {}", "\(waiting.count)"))
                } footer: {
                    Text("收到对方的回复后会自动从这里消失。")
                }
            }
        }
        .navigationTitle("等待回复")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("什么时候再提醒你？", isPresented: Binding(get: { snoozing != nil }, set: { if !$0 { snoozing = nil } }), titleVisibility: .visible) {
            ForEach(Array(Mail.snoozeOptions().enumerated()), id: \.offset) { _, o in
                Button(o.title) {
                    if let it = snoozing { MailFollow.remind(it.id, at: o.date) }
                    snoozing = nil
                    refresh()
                }
            }
            Button("取消", role: .cancel) { snoozing = nil }
        }
        .onAppear { refresh(notify: false) }
    }

    private func row(_ it: MailFollow.Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: it.who).fontSz(15.5, weight: .semibold).foregroundStyle(Brand.ink).lineLimit(1)
            Text(verbatim: it.subject.isEmpty ? L10n.tr("（无主题）") : it.subject).fontSz(14).foregroundStyle(Brand.ink).lineLimit(2)
            Text(verbatim: status(it)).fontSz(12.5).foregroundStyle(it.overdue ? .orange : Brand.sub)
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button { MailFollow.dismiss(it.id); refresh() } label: { Label("已处理", systemImage: "checkmark") }
                .tint(Brand.mint)
            Button { snoozing = it } label: { Label("再提醒", systemImage: "clock") }
                .tint(.indigo)
        }
        .contextMenu {
            Button { MailFollow.dismiss(it.id); refresh() } label: { Label("已处理", systemImage: "checkmark") }
            Button { snoozing = it } label: { Label("再提醒…", systemImage: "clock") }
            Button(role: .destructive) { MailFollow.remove(it.id); refresh() } label: { Label("删除", systemImage: "trash") }
        }
    }

    private func status(_ it: MailFollow.Item) -> String {
        let sent = L10n.f("{} 发出", Mail.shortStamp(it.ts))
        if it.overdue { return sent + " · " + L10n.tr("还没收到回复") }
        return sent + " · " + L10n.f("{} 提醒", Mail.shortStamp(it.due))
    }

    private func refresh(notify: Bool = true) {
        MailFollow.check()
        items = MailFollow.pending()
        if notify { onChange() }
    }
}
