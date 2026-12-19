import SwiftUI

// 邮件分组：自己建分组，按发件人、关键词或一句话描述自动归类；也可以手动把邮件放进分组。

struct MailGroupsView: View {
    var onChange: () -> Void = {}
    @State private var groups: [MailGroupDef] = []
    @State private var counts: [Int: Int] = [:]
    @State private var aiOn = MailGroups.aiOn
    @State private var busy = false
    @State private var prog = ""
    @State private var notice = ""
    @State private var editing: MailGroupDef?
    @State private var removeAsk: MailGroupDef?

    private var missing: [MailGroups.Preset] { MailGroups.presets.filter { p in !groups.contains { $0.name == p.name || $0.name == L10n.tr(p.name) } } }
    private var cloudAI: Bool { CloudLLM.ready && CloudLLM.mailAllowed }

    var body: some View {
        List {
            if !notice.isEmpty {
                Label { Text(verbatim: notice) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint) }
                    .font(.footnote)
            }
            Section {
                if groups.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("还没有分组").fontSz(16, weight: .semibold).foregroundStyle(Brand.ink)
                        Text("建一个分组，写上发件人或关键词，来信就会自动放进去。也可以长按邮件，手动放进分组。")
                            .fontSz(13.5).foregroundStyle(Brand.sub)
                    }
                    .padding(.vertical, 4)
                }
                ForEach(groups) { g in
                    Button { editing = g } label: { row(g) }
                        .buttonStyle(.plain)
                }
                .onDelete { idx in if let i = idx.first { removeAsk = groups[i] } }
                .onMove { from, to in
                    groups.move(fromOffsets: from, toOffset: to)
                    MailGroups.reorder(groups.map { $0.id })
                    onChange()
                }
                if groups.count < MailGroups.maxGroups {
                    Button { editing = MailGroupDef(id: 0, name: "", icon: "folder", kws: [], senders: [], hint: "") } label: {
                        Label("新建分组", systemImage: "plus.circle.fill").foregroundStyle(Brand.mint)
                    }
                }
            } header: {
                Text("我的分组")
            } footer: {
                Text("每封邮件只属于一个分组。优先级：你手动放的 › 发件人 › 主题里的关键词 › 正文里的关键词 › AI 按描述判断。规则判断都在本机完成。")
            }

            if !missing.isEmpty && groups.count < MailGroups.maxGroups {
                Section {
                    ForEach(missing) { p in
                        Button { addPreset(p) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: p.icon).foregroundStyle(Brand.mint).frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: L10n.tr(p.name)).fontSz(15).foregroundStyle(Brand.ink)
                                    Text(verbatim: L10n.tr(p.hint)).fontSz(12.5).foregroundStyle(Brand.sub).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "plus").foregroundStyle(Brand.sub)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("快速添加")
                }
            }

            Section {
                Toggle(isOn: $aiOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("让 AI 按内容判断").fontSz(15)
                        Text("规则没命中的邮件，按分组的描述判断。").fontSz(12.5).foregroundStyle(Brand.sub)
                    }
                }
                .tint(Brand.mint)
                .onChange(of: aiOn) { _, v in MailGroups.setAI(v) }
                Button { reclassify() } label: {
                    HStack {
                        Label("重新分类全部邮件", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if busy { ProgressView() }
                    }
                }
                .disabled(busy || groups.isEmpty)
                if busy && !prog.isEmpty { Text(verbatim: prog).fontSz(12.5).foregroundStyle(Brand.sub) }
            } footer: {
                Text(cloudAI ? "新邮件同步到时，会把没命中规则的邮件开头发给你设置的云端模型来分组。关掉后只用本机规则。" : "后台只用本机规则分组。点「重新分类」时，会用本机模型按描述判断；设置里配置云端模型并允许处理邮件后，新邮件也会自动按内容分组。")
            }

            Section {
                ForEach(MailTidy.Topic.allCases, id: \.rawValue) { t in
                    Label { Text(verbatim: L10n.tr(t.title)) } icon: { Image(systemName: t.icon).foregroundStyle(Brand.sub) }
                        .fontSz(14.5)
                }
            } header: {
                Text("自动内容分类")
            } footer: {
                Text("这些分类不用设置：每封邮件会按主题、发件人和内容自动归类，在收件箱顶部的筛选条里直接点。订阅与营销邮件不参与。")
            }
        }
        .navigationTitle("邮件分组")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !groups.isEmpty { ToolbarItem(placement: .topBarTrailing) { EditButton() } } }
        .sheet(item: $editing) { g in
            MailGroupEditor(group: g) { msg in
                notice = msg
                refresh()
                onChange()
            }
        }
        .confirmationDialog(L10n.f("删除分组「{}」？", removeAsk?.name ?? ""), isPresented: Binding(get: { removeAsk != nil }, set: { if !$0 { removeAsk = nil } }), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let g = removeAsk { MailGroups.remove(g.id); notice = L10n.f("已删除分组「{}」，里面的邮件还在收件箱里。", g.name) }
                removeAsk = nil
                refresh()
                onChange()
            }
            Button("取消", role: .cancel) { removeAsk = nil }
        } message: {
            Text("只删除分组，邮件不会被删除。")
        }
        .onAppear(perform: refresh)
    }

    private func row(_ g: MailGroupDef) -> some View {
        HStack(spacing: 12) {
            Image(systemName: g.icon).foregroundStyle(Brand.mint)
                .frame(width: 34, height: 34)
                .background(Brand.mint.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: g.name).fontSz(15.5, weight: .semibold).foregroundStyle(Brand.ink)
                Text(verbatim: summary(g)).fontSz(12.5).foregroundStyle(Brand.sub).lineLimit(1)
            }
            Spacer(minLength: 6)
            let n = counts[g.id] ?? 0
            if n > 0 { Text(verbatim: "\(n)").fontSz(13, weight: .semibold, design: .rounded).foregroundStyle(Brand.sub) }
            Image(systemName: "chevron.right").fontSz(12, weight: .semibold).foregroundStyle(Brand.sub.opacity(0.6))
        }
        .contentShape(Rectangle())
    }

    private func summary(_ g: MailGroupDef) -> String {
        var parts: [String] = []
        if !g.senders.isEmpty { parts.append(L10n.f("{} 个发件人", "\(g.senders.count)")) }
        if !g.kws.isEmpty { parts.append(L10n.f("{} 个关键词", "\(g.kws.count)")) }
        if !g.hint.isEmpty { parts.append(L10n.tr("AI 描述")) }
        var s = parts.isEmpty ? L10n.tr("还没有规则") : parts.joined(separator: " · ")
        let rn = MailGroups.ruleName(g.rule)
        if !rn.isEmpty { s += " · " + L10n.tr(rn) }
        return s
    }

    private func refresh() {
        groups = MailGroups.all()
        counts = MailGroups.counts()
    }

    private func addPreset(_ p: MailGroups.Preset) {
        MailGroups.add(p)
        let n = MailGroups.applyRules()
        notice = n > 0 ? L10n.f("已添加「{}」，放进 {} 封邮件。", L10n.tr(p.name), "\(MailGroups.counts().values.reduce(0, +))") : L10n.f("已添加「{}」。", L10n.tr(p.name))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        refresh()
        onChange()
    }

    private func reclassify() {
        guard !busy else { return }
        busy = true
        notice = ""
        prog = ""
        let useAI = aiOn
        Task {
            let o = await MailGroups.reclassify(ai: useAI) { prog = $0 }
            busy = false
            prog = ""
            notice = L10n.f("分类完成：{} 封邮件里，{} 封在分组里。", "\(o.total)", "\(o.grouped)")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            refresh()
            onChange()
        }
    }
}

// MARK: 新建 / 编辑分组
struct MailGroupEditor: View {
    let group: MailGroupDef
    var done: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "folder"
    @State private var kws = ""
    @State private var senders = ""
    @State private var hint = ""
    @State private var rule = ""
    @State private var loaded = false

    private var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private let cols = [GridItem(.adaptive(minimum: 44), spacing: 8)]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("分组名称，例如：工作", text: $name)
                    LazyVGrid(columns: cols, spacing: 8) {
                        ForEach(MailGroups.icons, id: \.self) { ic in
                            Button { icon = ic; UISelectionFeedbackGenerator().selectionChanged() } label: {
                                Image(systemName: ic)
                                    .frame(width: 40, height: 40)
                                    .foregroundStyle(icon == ic ? Brand.onMint : Brand.ink)
                                    .background(icon == ic ? Brand.mint : Brand.card, in: Circle())
                                    .overlay(Circle().stroke(Brand.line.opacity(icon == ic ? 0 : 0.6), lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: ic))
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("名称与图标")
                }
                Section {
                    TextField("例如：boss@company.com、@company.com", text: $senders, axis: .vertical)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress)
                        .lineLimit(2...6)
                } header: {
                    Text("发件人")
                } footer: {
                    Text("完整地址只匹配这个人；写成 @域名 则匹配这个域名下的所有人。用逗号或换行分隔。")
                }
                Section {
                    TextField("例如：项目、合同、周报", text: $kws, axis: .vertical)
                        .autocorrectionDisabled()
                        .lineLimit(2...6)
                } header: {
                    Text("关键词")
                } footer: {
                    Text("邮件主题、发件人名字或正文开头里出现任意一个，就放进这个分组。每个至少 2 个字。")
                }
                Section {
                    TextField("例如：和公司项目、客户有关的邮件", text: $hint, axis: .vertical)
                        .lineLimit(1...4)
                } header: {
                    Text("一句话描述（可选）")
                } footer: {
                    Text("规则没命中的邮件，AI 会按这句话判断。留空就只用上面的规则。")
                }
                Section {
                    Picker("新邮件自动处理", selection: $rule) {
                        Text("不处理").tag("")
                        Text("不发通知").tag("mute")
                        Text("自动标为已读").tag("read")
                        Text("标为已读并归档").tag("archive")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("新邮件")
                } footer: {
                    Text("只处理之后新来的邮件。星标邮件、重要联系人的来信永远不会被自动处理；「紧急」「待回复」的邮件也不会被标已读或归档，照常通知。归档的邮件在邮箱的归档文件夹里。需要先在邮箱账号里打开「自动处理」。")
                }
            }
            .navigationTitle(group.id == 0 ? "新建分组" : "编辑分组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.disabled(!canSave) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                name = group.name
                icon = group.icon
                kws = group.kws.joined(separator: "、")
                senders = group.senders.joined(separator: "\n")
                hint = group.hint
                rule = group.rule
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        var g = group
        g.name = name
        g.icon = icon
        g.kws = MailGroups.items(kws)
        g.senders = MailGroups.items(senders)
        g.hint = hint
        g.rule = rule
        MailGroups.save(g)
        let n = MailGroups.applyRules()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        done(n > 0 ? L10n.f("已保存「{}」，重新整理了 {} 封邮件。", name, "\(n)") : L10n.f("已保存「{}」。", name))
        dismiss()
    }
}

// MARK: 移到分组
struct MailMoveSheet: View {
    let ids: [Int]
    var onChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var groups: [MailGroupDef] = []
    @State private var current = Set<Int>()
    @State private var learn = true
    @State private var editing: MailGroupDef?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(groups) { g in
                        Button { move(g.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: g.icon).foregroundStyle(Brand.mint).frame(width: 26)
                                Text(verbatim: g.name).foregroundStyle(Brand.ink)
                                Spacer()
                                if current == [g.id] { Image(systemName: "checkmark").foregroundStyle(Brand.mint) }
                            }
                        }
                    }
                    if groups.count < MailGroups.maxGroups {
                        Button { editing = MailGroupDef(id: 0, name: "", icon: "folder", kws: [], senders: [], hint: "") } label: {
                            Label("新建分组", systemImage: "plus.circle.fill").foregroundStyle(Brand.mint)
                        }
                    }
                    if !current.isEmpty && current != [0] {
                        Button { move(0) } label: {
                            Label("移出分组", systemImage: "tray.and.arrow.up").foregroundStyle(Brand.sub)
                        }
                    }
                } footer: {
                    if ids.count == 1 { Text("你手动放的分组不会被规则改动。") }
                }
                Section {
                    Toggle(isOn: $learn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("以后同一发件人的邮件也放进来").fontSz(15)
                            Text("会把发件人加进分组的发件人规则。").fontSz(12.5).foregroundStyle(Brand.sub)
                        }
                    }
                    .tint(Brand.mint)
                }
            }
            .navigationTitle(ids.count > 1 ? L10n.f("移 {} 封到分组", "\(ids.count)") : L10n.tr("移到分组"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .sheet(item: $editing) { g in
                MailGroupEditor(group: g) { _ in load() }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
    }

    private func load() {
        groups = MailGroups.all()
        var s = Set<Int>()
        for id in ids { s.insert(Mail.row(id)?.i("grp") ?? 0) }
        current = s
    }

    private func move(_ gid: Int) {
        MailGroups.move(ids, to: gid, learnSender: learn)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onChange()
        dismiss()
    }
}
