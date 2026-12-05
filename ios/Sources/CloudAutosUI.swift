import SwiftUI

// 「自动化」：在 OSVIA 服务器上定时运行（手机关机也照常）——网页监控、RSS 订阅、每日简报。和网页版共用。
struct CloudAuto: Identifiable, Equatable {
    let id: String
    let kind: String
    let title: String
    let url: String
    let goal: String
    let prompt: String
    let hm: String
    let kw: String
    let ai: Bool
    let period: Int
    let last: Date?
    let next: Date?
    var enabled: Bool
    let fails: Int
    let err: String

    var icon: String {
        switch kind {
        case "watch": return "eye"
        case "rss": return "dot.radiowaves.up.forward"
        default: return "sun.max"
        }
    }
    var kindName: String {
        switch kind {
        case "watch": return L10n.tr("网页监控")
        case "rss": return L10n.tr("RSS 订阅")
        default: return L10n.tr("每日简报")
        }
    }
    var schedule: String {
        kind == "brief" ? L10n.tr("每天") + " " + hm : CloudAutos.periodName(period)
    }
}

struct CloudEvent: Identifiable, Equatable {
    let id: String
    let aid: String
    let title: String
    let body: String
    let url: String
    let created: Date
    var seen: Bool
}

enum CloudAutos {
    static let periods = [60, 360, 1440]
    static func periodName(_ p: Int) -> String {
        p <= 60 ? L10n.tr("每小时") : p <= 360 ? L10n.tr("每 6 小时") : L10n.tr("每天")
    }

    private static func date(_ v: Any?) -> Date? {
        guard let n = (v as? NSNumber)?.doubleValue, n > 0 else { return nil }
        return Date(timeIntervalSince1970: n)
    }

    static func list() async throws -> (items: [CloudAuto], max: Int) {
        let o = Account.obj(try await Account.call("GET", "/api/autos"))
        let items: [CloudAuto] = (o["items"] as? [[String: Any]] ?? []).compactMap { a in
            guard let id = a["id"] as? String else { return nil }
            let s = { (k: String) in (a[k] as? String) ?? "" }
            let i = { (k: String) in (a[k] as? NSNumber)?.intValue ?? 0 }
            return CloudAuto(id: id, kind: s("kind"), title: s("title"), url: s("url"), goal: s("goal"), prompt: s("prompt"),
                             hm: s("hm"), kw: s("kw"), ai: (a["ai"] as? Bool) ?? false, period: i("period"),
                             last: date(a["last"]), next: date(a["next"]), enabled: (a["enabled"] as? Bool) ?? true,
                             fails: i("fails"), err: s("err"))
        }
        return (items, (o["max"] as? NSNumber)?.intValue ?? 5)
    }

    static func feed() async throws -> [CloudEvent] {
        let o = Account.obj(try await Account.call("GET", "/api/feed"))
        return (o["items"] as? [[String: Any]] ?? []).compactMap { e in
            guard let id = e["id"] as? String else { return nil }
            let s = { (k: String) in (e[k] as? String) ?? "" }
            return CloudEvent(id: id, aid: s("aid"), title: s("title"), body: s("body"), url: s("url"),
                              created: date(e["created"]) ?? Date(), seen: ((e["seen"] as? NSNumber)?.intValue ?? 0) != 0)
        }
    }

    static func create(_ body: [String: Any]) async throws { _ = try await Account.call("POST", "/api/autos", json: body, timeout: 60) }
    static func update(_ id: String, _ body: [String: Any]) async throws { _ = try await Account.call("PUT", "/api/autos/" + id, json: body) }
    static func delete(_ id: String) async throws { _ = try await Account.call("DELETE", "/api/autos/" + id) }
    static func run(_ id: String) async throws -> Bool {
        let o = Account.obj(try await Account.call("POST", "/api/autos/\(id)/run", timeout: 90))
        return o["event"] is [String: Any]
    }
    // 列表里预览用：去掉 Markdown 记号，链接只留文字
    static func plain(_ md: String) -> String {
        var s = md.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?m)^\s*(#{1,6}\s+|[-*+]\s+|>\s?)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[*_`]{1,3}"#, with: "", options: .regularExpression)
        return s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    static func markSeen() async { _ = try? await Account.call("POST", "/api/feed/seen", json: [String: Any]()) }
    static func clearFeed() async throws { _ = try await Account.call("DELETE", "/api/feed") }
}

struct CloudAutosView: View {
    @State private var signedIn = Account.signedIn
    @State private var items: [CloudAuto] = []
    @State private var limit = 5
    @State private var events: [CloudEvent] = []
    @State private var loaded = false
    @State private var err = ""
    @State private var running: String?
    @State private var showNew = false
    @State private var editing: CloudAuto?
    @State private var confirmDelete: CloudAuto?
    @State private var confirmClear = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if signedIn { list } else { signInPrompt }
            }
            .navigationTitle("自动化")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if signedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button { Task { await load() } } label: { Label("刷新", systemImage: "arrow.clockwise") }
                            if let u = URL(string: Account.defaultBase) {
                                Button { openURL(u) } label: { Label("在网页版打开", systemImage: "safari") }
                            }
                            if !events.isEmpty {
                                Button(role: .destructive) { confirmClear = true } label: { Label("清空动态", systemImage: "trash") }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("更多")
                    }
                }
            }
            .sheet(isPresented: $showNew) { CloudAutoEditor(edit: nil) { Task { await load() } } }
            .sheet(item: $editing) { a in CloudAutoEditor(edit: a) { Task { await load() } } }
            .confirmationDialog("删除这个自动化？它的动态也会一起删除。", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    guard let a = confirmDelete else { return }
                    Task {
                        do {
                            try await CloudAutos.delete(a.id)
                            items.removeAll { $0.id == a.id }
                            events.removeAll { $0.aid == a.id }
                        } catch { err = error.localizedDescription }
                    }
                }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("清空所有动态？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空", role: .destructive) {
                    Task {
                        do { try await CloudAutos.clearFeed(); events = [] } catch { err = error.localizedDescription }
                    }
                }
                Button("取消", role: .cancel) {}
            }
        }
        .onAppear { signedIn = Account.signedIn }
    }

    private var signInPrompt: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "gearshape.2.fill").font(.system(size: 40)).foregroundStyle(Brand.mint)
                        .accessibilityHidden(true)
                    Text("云端自动化").font(.title3.weight(.semibold))
                    Text("让 OSVIA 在服务器上替你盯着：网页有变化、订阅的博客或新闻有新文章、每天早上的简报，都会推送到手机（需在设置里配好 Bark），手机关机也照常运行。")
                        .font(.subheadline).foregroundStyle(Brand.sub)
                }
                .padding(.vertical, 6)
            }
            Section {
                NavigationLink { AccountPage() } label: { Label("登录 OSVIA 账号", systemImage: "person.crop.circle") }
            }
        }
        // 从登录页返回时重新判断
        .onAppear { signedIn = Account.signedIn }
    }

    private var list: some View {
        List {
            Section {
                ForEach(items) { a in row(a) }
                if items.count < limit {
                    Button { showNew = true } label: { Label("新建自动化", systemImage: "plus.circle.fill") }
                }
            } header: {
                Text(verbatim: L10n.tr("我的自动化") + (loaded ? " · \(items.count)/\(limit)" : ""))
            } footer: {
                if !err.isEmpty { Text(verbatim: err).foregroundStyle(.red) }
                else if loaded && items.isEmpty { Text("网页监控：网页内容变了就提醒；RSS 订阅：博客、新闻有新文章就推送，可按关键词过滤并用 AI 摘要；每日简报：每天定时收到 AI 写的简报。") }
            }

            if !events.isEmpty {
                Section("动态") {
                    ForEach(events) { e in
                        NavigationLink { CloudEventPage(event: e) } label: { eventRow(e) }
                    }
                }
            }
        }
        .overlay { if !loaded { ProgressView() } }
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ a: CloudAuto) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: a.icon).font(.system(size: 20)).foregroundStyle(a.enabled ? Brand.mint : Brand.sub).frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: a.title).font(.body.weight(.medium)).lineLimit(1)
                    Text(verbatim: a.kindName + " · " + a.schedule + (a.kind == "rss" && !a.kw.isEmpty ? " · " + a.kw : ""))
                        .font(.caption).foregroundStyle(Brand.sub).lineLimit(1)
                    if !a.err.isEmpty {
                        Text(verbatim: a.err).font(.caption).foregroundStyle(.red).lineLimit(2)
                    } else if let l = a.last {
                        Text(verbatim: L10n.tr("上次运行") + " " + l.formatted(.relative(presentation: .named)))
                            .font(.caption2).foregroundStyle(Brand.sub)
                    }
                }
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
            .onTapGesture { editing = a }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(Text("编辑"))
            .accessibilityAction(named: Text("立即运行")) { runNow(a) }
            if running == a.id {
                ProgressView()
            } else {
                Toggle(isOn: Binding(get: { a.enabled }, set: { v in toggle(a, v) })) { Text(verbatim: a.title) }
                    .labelsHidden()
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { confirmDelete = a } label: { Label("删除", systemImage: "trash") }
            Button { runNow(a) } label: { Label("运行", systemImage: "play.fill") }.tint(Brand.mint)
        }
        .contextMenu {
            Button { runNow(a) } label: { Label("立即运行", systemImage: "play") }
            Button { editing = a } label: { Label("编辑", systemImage: "pencil") }
            if let u = URL(string: a.url), !a.url.isEmpty {
                Button { openURL(u) } label: { Label("打开网址", systemImage: "safari") }
            }
            Button(role: .destructive) { confirmDelete = a } label: { Label("删除", systemImage: "trash") }
        }
    }

    private func eventRow(_ e: CloudEvent) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(e.seen ? Color.clear : Brand.mint).frame(width: 8, height: 8).padding(.top, 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: e.title).font(.subheadline.weight(e.seen ? .regular : .semibold)).lineLimit(2)
                Text(verbatim: CloudAutos.plain(e.body)).font(.caption).foregroundStyle(Brand.sub).lineLimit(2)
                Text(verbatim: e.created.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(Brand.sub)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(e.seen ? "" : L10n.tr("未读"))
    }

    private func toggle(_ a: CloudAuto, _ v: Bool) {
        guard let i = items.firstIndex(where: { $0.id == a.id }) else { return }
        items[i].enabled = v
        Task {
            do { try await CloudAutos.update(a.id, ["enabled": v]) } catch {
                if let j = items.firstIndex(where: { $0.id == a.id }) { items[j].enabled = !v }
                err = error.localizedDescription
            }
        }
    }

    private func runNow(_ a: CloudAuto) {
        guard running == nil else { return }
        running = a.id
        Task {
            defer { running = nil }
            do {
                let got = try await CloudAutos.run(a.id)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Toast.shared.show(got ? L10n.tr("有新内容，已加到动态") : L10n.tr("运行完成，没有新内容"))
                await load(markSeen: false)
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                Toast.shared.show(error.localizedDescription)
            }
        }
    }

    private func load(markSeen: Bool = true) async {
        guard Account.signedIn else { signedIn = false; return }
        do {
            async let l = CloudAutos.list()
            async let f = CloudAutos.feed()
            let (r, ev) = try await (l, f)
            items = r.items; limit = r.max; events = ev; err = ""
            if markSeen && ev.contains(where: { !$0.seen }) { await CloudAutos.markSeen() }
        } catch {
            err = error.localizedDescription
        }
        loaded = true
    }
}

struct CloudEventPage: View {
    let event: CloudEvent
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: event.title).font(.title3.weight(.semibold))
                Text(verbatim: event.created.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Brand.sub)
                MarkdownText(text: event.body)
                if let u = URL(string: event.url), !event.url.isEmpty {
                    Button { openURL(u) } label: { Label("打开原网页", systemImage: "safari") }
                        .buttonStyle(.bordered)
                }
            }
            .padding()
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("动态")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: event.title + "\n\n" + event.body + (event.url.isEmpty ? "" : "\n\n" + event.url)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("分享")
            }
        }
    }
}

// 新建 / 编辑自动化
struct CloudAutoEditor: View {
    let edit: CloudAuto?
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "watch"
    @State private var title = ""
    @State private var url = ""
    @State private var goal = ""
    @State private var kw = ""
    @State private var ai = false
    @State private var period = 1440
    @State private var prompt = ""
    @State private var time = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var saving = false
    @State private var err = ""

    var body: some View {
        NavigationStack {
            Form {
                if edit == nil {
                    Section {
                        Picker("类型", selection: $kind) {
                            Text("网页监控").tag("watch")
                            Text("RSS 订阅").tag("rss")
                            Text("每日简报").tag("brief")
                        }
                        .pickerStyle(.segmented)
                    } footer: {
                        Text(kind == "watch" ? "定时打开网页，内容有变化就提醒你，AI 会说清楚变了什么。"
                             : kind == "rss" ? "博客、新闻、播客有新文章就推送。填网站首页也行，会自动找订阅地址。"
                             : "每天定时让 AI 写一份简报推送给你。")
                    }
                }
                Section {
                    TextField("名称（可选）", text: $title)
                    if kind == "watch" || kind == "rss" {
                        if edit == nil {
                            TextField(kind == "rss" ? "订阅地址或网站" : "网页地址", text: $url)
                                .keyboardType(.URL).textContentType(.URL)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                        } else {
                            LabeledContent { Text(verbatim: url).lineLimit(1) } label: { Text("地址") }
                        }
                    }
                    if kind == "watch" {
                        TextField("关注什么（可选，例如：有没有降价）", text: $goal, axis: .vertical).lineLimit(1...4)
                    }
                    if kind == "rss" {
                        TextField("关键词（可选，逗号分隔）", text: $kw)
                            .textInputAutocapitalization(.never)
                        Toggle("AI 摘要", isOn: $ai)
                    }
                    if kind == "brief" {
                        TextField("想每天收到什么？例如：总结今天的科技新闻，再给一条学习建议", text: $prompt, axis: .vertical).lineLimit(2...6)
                        DatePicker(selection: $time, displayedComponents: .hourAndMinute) { Text("推送时间") }
                    } else {
                        Picker("检查频率", selection: $period) {
                            ForEach(CloudAutos.periods, id: \.self) { Text(CloudAutos.periodName($0)).tag($0) }
                        }
                    }
                } footer: {
                    if !err.isEmpty { Text(verbatim: err).foregroundStyle(.red) }
                    else if kind == "rss" && ai { Text("AI 摘要会占用内置 AI 的每日额度。") }
                }
            }
            .navigationTitle(edit == nil ? "新建自动化" : "编辑自动化")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button(edit == nil ? "创建" : "保存") { Task { await save() } }.disabled(!valid)
                    }
                }
            }
            .interactiveDismissDisabled(saving)
            .onChange(of: kind) { _, k in if edit == nil { period = k == "rss" ? 360 : 1440 } }
        }
        .onAppear(perform: fill)
    }

    private var valid: Bool {
        switch kind {
        case "brief": return !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: return !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var hm: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return String(format: "%02d:%02d", c.hour ?? 8, c.minute ?? 0)
    }

    private func fill() {
        guard let a = edit else { period = kind == "rss" ? 360 : 1440; return }
        kind = a.kind; title = a.title; url = a.url; goal = a.goal; kw = a.kw; ai = a.ai
        period = CloudAutos.periods.contains(a.period) ? a.period : 1440
        prompt = a.prompt
        let p = a.hm.split(separator: ":").compactMap { Int($0) }
        if p.count == 2, let d = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date()) { time = d }
    }

    private func save() async {
        saving = true; err = ""
        defer { saving = false }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var b: [String: Any] = [:]
        if !t.isEmpty { b["title"] = t }
        switch kind {
        case "watch": b["goal"] = goal.trimmingCharacters(in: .whitespacesAndNewlines); b["period"] = period
        case "rss": b["kw"] = kw.trimmingCharacters(in: .whitespacesAndNewlines); b["ai"] = ai; b["period"] = period
        default:
            b["prompt"] = prompt.trimmingCharacters(in: .whitespacesAndNewlines); b["hm"] = hm
            b["tz"] = -TimeZone.current.secondsFromGMT() / 60
        }
        do {
            if let a = edit {
                try await CloudAutos.update(a.id, b)
            } else {
                b["kind"] = kind
                if kind != "brief" { b["url"] = url.trimmingCharacters(in: .whitespacesAndNewlines) }
                if kind == "rss" { b["lang"] = L10n.isChinese ? "zh" : "en" }
                try await CloudAutos.create(b)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            done()
            dismiss()
        } catch {
            err = error.localizedDescription
        }
    }
}
