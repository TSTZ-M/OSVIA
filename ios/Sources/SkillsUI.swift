import SwiftUI

// MARK: 脚本技能：列表、模板、一句话创建、导入导出
struct SkillsView: View {
    @State private var skills: [Row] = []
    @State private var last: [String: Skills.LastRun] = [:]
    @State private var spec = ""
    @State private var busy = false
    @State private var status = ""
    @State private var result: Skills.Made?
    @State private var targetID = "auto"
    @State private var made: ScriptStudio.Made?
    @State private var files: [ScriptStudio.Item] = []
    @AppStorage("skillAutoHeal") private var autoHeal = true
    @State private var showPack = false
    @State private var note = ""
    @State private var exportURL: URL?

    // 点一下就填进输入框，给第一次用的人参考怎么描述
    static let ideas = ["每天早上告诉我天气和今天的日程", "把输入的网址文章总结成三个要点", "统计输入文字的字数和大约阅读时长",
                        "输入一个城市名，查它现在的天气", "监控一个网页，内容变了就通知我", "把输入的一段话翻译成英文并润色",
                        "写一个 Scriptable 脚本，把剪贴板里的链接去掉跟踪参数", "写一个 Python 脚本，把文件夹里的图片按拍摄日期重命名"]

    var body: some View {
        List {
            Section {
                Text("脚本技能是用 JavaScript 写的小工具：能联网取数据、读网页、调用大模型、保存数据、发通知（含 Bark），还能定时运行。它看不到屏幕，也不能操作别的 App；翻译截图请用「屏幕翻译」。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("想要能在别处用的脚本（Scriptable、油猴、Python、Shell…）：在下面选好类型，或直接在描述里写出来，生成后可以复制、导出文件。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("用一句话创建") {
                TextField("例如：把输入的文字倒过来", text: $spec, axis: .vertical).lineLimit(2...4)
                Picker("类型", selection: $targetID) {
                    Text("自动判断").tag("auto")
                    Text("OSVIA 技能（在本 App 内运行）").tag("osvia")
                    ForEach(ScriptStudio.targets) { t in Text(verbatim: t.label).tag(t.id) }
                }
                Button { create() } label: {
                    HStack(spacing: 8) {
                        if busy { ProgressView() }
                        Text(busy ? status : L10n.tr(targetID == "auto" || targetID == "osvia" ? "创建并运行" : "生成脚本")).frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || spec.trimmingCharacters(in: .whitespaces).isEmpty)
                .listRowBackground(Color.clear)
                if spec.isEmpty && result == nil {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(SkillsView.ideas, id: \.self) { idea in
                                Button { spec = L10n.tr(idea) } label: {
                                    Text(verbatim: L10n.tr(idea)).font(.footnote).padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
                if let m = made {
                    if let it = m.item {
                        VStack(alignment: .leading, spacing: 8) {
                            Label {
                                Text(verbatim: m.ok ? L10n.f("已生成「{}」", it.name) : L10n.f("已生成「{}」，但还有问题没解决", it.name))
                            } icon: {
                                Image(systemName: m.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(m.ok ? Color.green : Color.orange)
                            }
                            Text(verbatim: it.desc).font(.callout)
                            ForEach(it.warn, id: \.self) { w in
                                Text(verbatim: "⚠︎ " + w).font(.footnote).foregroundStyle(.orange)
                            }
                            NavigationLink { ScriptItemView(id: it.id) } label: { Label("查看、复制、导出", systemImage: "doc.text") }
                        }
                    } else {
                        Label { Text(L10n.f("没能生成脚本（{}）", L10n.tr(String(m.out.prefix(200))))) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    }
                }
                if let r = result {
                    if r.ok {
                        VStack(alignment: .leading, spacing: 8) {
                            Label { Text(L10n.f("已创建「{}」并运行成功", r.name)) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                            Text(verbatim: String(r.out.prefix(600))).font(.callout).textSelection(.enabled)
                            if !r.note.isEmpty {
                                Label { Text(verbatim: r.note) } icon: { Image(systemName: "clock.badge.checkmark") }.font(.footnote).foregroundStyle(.secondary)
                            }
                            if let sg = r.suggest {
                                let when = (sg.rep > 0 ? Sys.repText(sg.rep) + " " : "") + Sys.friendly(sg.date)
                                Button {
                                    Skills.schedule(r.name, input: r.sample, at: sg.date, rep: sg.rep)
                                    Task { _ = await Tasks.refresh() }
                                    result?.suggest = nil
                                    result?.note = L10n.f("已设为{}自动运行，结果会用通知送达；可在脚本页取消。", when)
                                } label: { Label { Text(verbatim: L10n.f("设为 {} 自动运行", when)) } icon: { Image(systemName: "clock") } }
                            }
                            NavigationLink { SkillRunView(name: r.name) } label: { Label("打开并运行", systemImage: "play.circle") }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Label { Text(L10n.f("没能生成可运行的脚本（{}），请换个描述再试一次", String(r.out.prefix(200)))) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                            if !r.code.isEmpty {
                                NavigationLink {
                                    SkillEditor(name: nil, template: Skills.Template(id: "draft", icon: "pencil", title: r.name, desc: r.desc, sample: r.sample, code: r.code))
                                } label: { Label("保存草稿，去编辑器里继续改", systemImage: "square.and.pencil") }
                            }
                        }
                    }
                }
            }
            Section("我的技能") {
                if skills.isEmpty { Text("还没有技能，先在上面创建一个，或从下面的模板开始").foregroundStyle(.secondary) }
                ForEach(Array(skills.enumerated()), id: \.offset) { _, elem in
                    NavigationLink {
                        SkillRunView(name: elem.s("name"))
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: elem.s("name")).font(.headline)
                            Text(verbatim: elem.s("desc")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            if let l = last[elem.s("name")] {
                                Label {
                                    Text(verbatim: Sys.friendly(l.date))
                                } icon: {
                                    Image(systemName: l.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(l.ok ? Color.green : Color.orange)
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .onDelete { idx in
                    for i in idx { Skills.remove(skills[i].s("name")) }
                    reload()
                }
            }
            if !files.isEmpty {
                Section("我的脚本文件") {
                    ForEach(files) { it in
                        NavigationLink {
                            ScriptItemView(id: it.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: it.name).font(.headline)
                                Text(verbatim: (ScriptStudio.target(id: it.target)?.label ?? "") + " · " + it.desc).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .onDelete { idx in
                        for i in idx { ScriptStudio.remove(files[i].id) }
                        reload()
                    }
                }
            }
            Section("新建") {
                NavigationLink {
                    SkillEditor(name: nil)
                } label: { Label("新建空白脚本", systemImage: "plus.square") }
                ForEach(Skills.templates) { t in
                    NavigationLink {
                        SkillEditor(name: nil, template: t)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: t.icon).foregroundStyle(Brand.mint).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title)
                                Text(t.desc).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
            Section {
                Button { showPack = true } label: { Label("导入技能包", systemImage: "square.and.arrow.down") }
                if let u = exportURL {
                    ShareLink(item: u) { Label("导出全部技能", systemImage: "square.and.arrow.up") }
                }
                if !note.isEmpty { Text(verbatim: note).font(.footnote).foregroundStyle(.secondary) }
            } footer: {
                Text("技能包是一个 .json 文件，可以在设备之间分享，也可以用电脑写好再导入。")
            }
            Section {
                Toggle("定时脚本出错时自动修复", isOn: $autoHeal)
            } footer: {
                Text("只在已填云端密钥时生效：定时脚本提前运行发现出错或没有输出，会让云端大脑尝试修复，试运行通过才替换，旧版本可在脚本页撤销。每个脚本每天最多尝试一次。")
            }
        }
        .navigationTitle("脚本技能")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("完成") { hideKeyboard() } } }
        .fileImporter(isPresented: $showPack, allowedContentTypes: [.json]) { r in
            if let u = try? r.get() {
                let n = Skills.importPack(u)
                note = n > 0 ? L10n.f("已导入 {} 个技能", "\(n)") : L10n.tr("没有读到可导入的技能，请确认文件格式。")
                reload()
            }
        }
        .onAppear(perform: reload)
    }

    func reload() {
        files = ScriptStudio.list()
        skills = Skills.list()
        var m: [String: Skills.LastRun] = [:]
        for s in skills { if let l = Skills.lastRun(s.s("name")) { m[s.s("name")] = l } }
        last = m
        exportURL = skills.isEmpty ? nil : Skills.exportPack(skills.map { $0.s("name") })
    }

    func create() {
        let s = spec
        hideKeyboard()
        busy = true
        result = nil
        made = nil
        status = L10n.tr("准备中…")
        // 说了 Scriptable / 油猴 / Python 之类，或手动选了类型：生成普通脚本文件；否则是 OSVIA 里运行的技能
        let tg = targetID == "auto" ? ScriptStudio.target(in: s) : ScriptStudio.target(id: targetID)
        if let tg {
            Task {
                let r = await ScriptStudio.create(s, target: tg) { msg in DispatchQueue.main.async { status = L10n.tr(msg) } }
                made = r
                busy = false
                if r.item != nil { spec = "" }
                reload()
            }
            return
        }
        Task {
            let r = await Skills.create(s) { msg in DispatchQueue.main.async { status = L10n.tr(msg) } }
            result = r
            busy = false
            if r.ok { spec = "" }
            reload()
        }
    }
}

// MARK: 运行页：输入、运行、日志、定时、导出
struct SkillRunView: View {
    let name: String
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var outcome: ScriptEngine.Outcome?
    @State private var running = false
    @State private var copied = false
    @State private var desc = ""
    @State private var last: Skills.LastRun?
    @State private var sched: [Row] = []
    @State private var when = Date().addingTimeInterval(3600)
    @State private var rep = 0
    @State private var exportURL: URL?
    @State private var storeCount = 0
    @State private var repairing = false
    @State private var repairMsg = ""
    @State private var repairNote = ""
    @State private var canUndo = false

    private struct Shown {
        var ok: Bool
        var out: String
        var logs: [String]
        var ms: Int
        var date: Date?
    }

    private var shown: Shown? {
        if let o = outcome { return Shown(ok: o.ok, out: o.output, logs: o.logs, ms: o.ms, date: nil) }
        if let l = last { return Shown(ok: l.ok, out: l.output, logs: l.logs, ms: l.ms, date: l.date) }
        return nil
    }

    // 名字像「屏幕翻译」的旧技能：脚本读不到屏幕，引导到新版
    private var looksLikeScreenTranslate: Bool {
        name.contains("翻译") && (name.contains("屏") || name.contains("截"))
    }

    private var link: String {
        let n = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
        return "osvia://run?name=\(n)&input="
    }

    private func repName(_ r: Int) -> String {
        r == 1 ? L10n.tr("每天") : (r == 7 ? L10n.tr("每周") : L10n.tr("仅一次"))
    }

    var body: some View {
        List {
            if !desc.isEmpty {
                Section("这个技能做什么") { Text(verbatim: desc) }
            }
            if looksLikeScreenTranslate {
                Section {
                    NavigationLink {
                        ScreenTranslateView()
                    } label: { Label("改用新版「屏幕翻译」", systemImage: "character.bubble") }
                    Text("脚本只能处理你输入的文字，看不到屏幕，所以这个技能运行不出结果。新版会识别截图里的文字，翻译后把译文贴回原位。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("输入内容") {
                TextField("要处理的文字（有的技能可以留空）", text: $input, axis: .vertical).lineLimit(1...5)
            }
            Section {
                Button { run() } label: {
                    HStack(spacing: 8) {
                        if running { ProgressView() }
                        Label(running ? "正在运行…" : "运行", systemImage: "play.fill")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(running)
                .listRowBackground(Color.clear)
            }
            if let s = shown {
                Section {
                    Text(verbatim: s.out).textSelection(.enabled).foregroundStyle(s.ok ? Color.primary : Color.red)
                    if !s.logs.isEmpty {
                        DisclosureGroup {
                            ForEach(Array(s.logs.enumerated()), id: \.offset) { _, l in
                                Text(verbatim: l).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            }
                        } label: {
                            Text(L10n.f("运行日志（{} 条）", "\(s.logs.count)"))
                        }
                    }
                } header: {
                    Text(s.date == nil ? "运行结果" : "上次运行")
                } footer: {
                    Text(L10n.f("耗时 {} 毫秒", "\(s.ms)") + (s.date.map { " · " + Sys.friendly($0) } ?? ""))
                }
            }
            if Flavor.scripting, let s = shown, !s.ok || Skills.brokenReason(s.out) != nil || !repairNote.isEmpty || canUndo {
                Section {
                    if !s.ok || Skills.brokenReason(s.out) != nil {
                        Button { repair() } label: {
                            HStack(spacing: 8) {
                                if repairing { ProgressView() }
                                Label(repairing ? repairMsg : L10n.tr("让 AI 修复这个脚本"), systemImage: "wand.and.stars")
                            }
                        }
                        .disabled(repairing || running)
                    }
                    if !repairNote.isEmpty { Text(verbatim: repairNote).font(.footnote).foregroundStyle(.secondary) }
                    if canUndo && !repairing {
                        Button {
                            Skills.undo(name)
                            canUndo = Skills.hasPrevious(name)
                            repairNote = L10n.tr("已切换到另一个版本。再点一次可以换回来。")
                        } label: { Label("撤销上一次修改", systemImage: "arrow.uturn.backward") }
                    }
                } footer: {
                    Text("会用上面的输入重现问题，把错误和网页现在的真实内容交给模型修改，试运行通过才替换原脚本，旧版本留着可以撤销。")
                }
            }
            Section {
                ForEach(Array(sched.enumerated()), id: \.offset) { _, t in
                    HStack {
                        Label { Text(verbatim: Sys.friendly(Date(timeIntervalSince1970: t.d("due")))) } icon: { Image(systemName: "clock") }
                        Spacer()
                        Text(verbatim: repName(t.i("rep"))).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .onDelete { idx in
                    for i in idx { Tasks.remove(sched[i].i("id")) }
                    sched = Skills.schedules(name)
                }
                DatePicker(selection: $when, in: Date()...) { Text("时间") }
                Picker("重复", selection: $rep) {
                    Text("仅一次").tag(0)
                    Text("每天").tag(1)
                    Text("每周").tag(7)
                }
                Button { addSchedule() } label: { Label("添加定时运行", systemImage: "calendar.badge.plus") }
            } header: {
                Text("定时运行")
            } footer: {
                Text("到点前 OSVIA 会先运行脚本，结果通过系统通知准时送达（开启 Bark 时同步推送）。脚本需要联网时，请隔一阵打开一次 OSVIA。上面「输入内容」会作为每次运行的输入。")
            }
            Section("怎么用") {
                Text("① 在上面「输入内容」里填要处理的文字，点「运行」。\n② 在对话里说：运行 \(name) 加上要处理的内容。\n③ 给快捷指令或其他 App 用：点下面「复制调用链接」，在链接末尾 input= 后面接上要处理的文字。")
                    .font(.subheadline)
                Text("④ 在「快捷指令」App 里添加「运行脚本技能」动作并选这个技能，配合「自动化」可在到家、充电、闹钟响起等时刻自动运行（后台运行，输出能接给后面的动作）。")
                    .font(.subheadline)
                Text("注意：调用链接是给别的 App 用的，不要粘贴到上面的输入框里。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section("管理") {
                NavigationLink {
                    SkillEditor(name: name)
                } label: { Label("编辑脚本", systemImage: "pencil.and.scribble") }
                if let u = exportURL {
                    ShareLink(item: u) { Label("导出这个技能", systemImage: "square.and.arrow.up") }
                }
                Button {
                    UIPasteboard.general.string = link
                    copied = true
                } label: { Label(copied ? "已复制调用链接" : "复制调用链接", systemImage: "link") }
                if storeCount > 0 {
                    Button(role: .destructive) {
                        ScriptEngine.clearStore(name)
                        storeCount = 0
                    } label: { Label { Text(L10n.f("清空脚本保存的数据（{} 项）", "\(storeCount)")) } icon: { Image(systemName: "trash") } }
                }
            }
            Section {
                Button("删除这个技能", role: .destructive) {
                    Skills.remove(name)
                    dismiss()
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("完成") { hideKeyboard() } } }
        .onAppear(perform: reload)
    }

    func repair() {
        hideKeyboard()
        repairing = true
        repairNote = ""
        repairMsg = L10n.tr("正在重现问题…")
        let text = input
        Task {
            let r = await Skills.repair(name, input: text) { msg in
                DispatchQueue.main.async { repairMsg = L10n.tr(msg) }
            }
            repairing = false
            canUndo = Skills.hasPrevious(name)
            if r.ok {
                outcome = ScriptEngine.Outcome(ok: true, output: r.out, logs: [], ms: 0)
                repairNote = r.changed ? L10n.tr("已修复，并通过试运行。") : L10n.tr("现在运行正常，没有改动。")
            } else {
                repairNote = L10n.f("没能修好（{}），原脚本没有改动。", String(r.out.prefix(200)))
            }
            UINotificationFeedbackGenerator().notificationOccurred(r.ok ? .success : .error)
        }
    }

    func reload() {
        canUndo = Skills.hasPrevious(name)
        desc = Skills.get(name)?.s("desc") ?? ""
        last = Skills.lastRun(name)
        sched = Skills.schedules(name)
        storeCount = ScriptEngine.storeKeys(name).count
        exportURL = Skills.exportPack([name])
    }

    func addSchedule() {
        hideKeyboard()
        Skills.schedule(name, input: input, at: when, rep: rep)
        sched = Skills.schedules(name)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task {
            await Tasks.refresh()
            sched = Skills.schedules(name)
        }
    }

    func run() {
        hideKeyboard()
        copied = false
        if input.hasPrefix("osvia://") {
            outcome = ScriptEngine.Outcome(ok: false, output: L10n.tr("这里要填的是要处理的文字，不是调用链接。调用链接是给快捷指令或其他 App 用的。请清空后重新输入。"), logs: [], ms: 0)
            return
        }
        running = true
        let text = input
        Task {
            var r = await Skills.runAsyncFull(name, text, timeout: 60)
            if !r.ok && r.output.contains("没有返回") {
                r.output = text.isEmpty
                    ? L10n.tr("这个技能需要输入内容：请先在上面「输入内容」里填写要处理的文字，再点运行。")
                    : L10n.tr("脚本运行了但没有产出结果，可能不适合这段输入。可以换一段文字试试，或编辑脚本。")
            }
            outcome = r
            running = false
            last = Skills.lastRun(name)
            storeCount = ScriptEngine.storeKeys(name).count
            UINotificationFeedbackGenerator().notificationOccurred(r.ok ? .success : .error)
        }
    }
}

// MARK: 脚本编辑器：新建、改代码、试运行
struct SkillEditor: View {
    let original: String?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var desc: String
    @State private var code: String
    @State private var sample: String
    @State private var testing = false
    @State private var outcome: ScriptEngine.Outcome?
    @State private var error = ""
    @State private var edit = ""
    @State private var revising = false
    @State private var reviseStatus = ""
    @State private var prevCode: String?

    init(name: String?, template: Skills.Template? = nil) {
        original = name
        if let n = name, let r = Skills.get(n) {
            _name = State(initialValue: n)
            _desc = State(initialValue: r.s("desc"))
            _code = State(initialValue: r.s("code"))
            _sample = State(initialValue: "")
        } else if let t = template {
            _name = State(initialValue: L10n.tr(t.title))
            _desc = State(initialValue: L10n.tr(t.desc))
            _code = State(initialValue: t.code)
            _sample = State(initialValue: t.sample)
        } else {
            _name = State(initialValue: "")
            _desc = State(initialValue: "")
            _code = State(initialValue: "function(input) {\n  return input;\n}")
            _sample = State(initialValue: "")
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section("基本信息") {
                if original == nil {
                    TextField("名称", text: $name)
                } else {
                    HStack {
                        Text("名称")
                        Spacer()
                        Text(verbatim: name).foregroundStyle(.secondary)
                    }
                }
                TextField("一句话说明用途", text: $desc)
            }
            Section {
                CodeEditor(text: $code).frame(minHeight: 220)
            } header: {
                Text("脚本代码")
            } footer: {
                Text("写成 function(input){ … return 结果; }，也可以直接写函数体。input 是传入的文字，返回字符串或对象。")
            }
            Section {
                TextField("想怎么改？比如：失败时重试一次、结果按时间排序", text: $edit, axis: .vertical).lineLimit(1...3)
                Button { revise() } label: {
                    HStack(spacing: 8) {
                        if revising { ProgressView() }
                        Label(revising ? reviseStatus : L10n.tr("让 AI 修改并试运行"), systemImage: "wand.and.stars")
                    }
                }
                .disabled(revising || testing || edit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !canSave)
                if let old = prevCode {
                    Button { code = old; prevCode = nil; outcome = nil } label: { Label("撤销这次修改", systemImage: "arrow.uturn.backward") }
                }
            } header: {
                Text("让 AI 帮你改")
            } footer: {
                Text("改完会自动试运行，通过才替换上面的代码（不会自动保存）；不满意可以撤销。")
            }
            Section {
                TextField("测试输入（可选）", text: $sample, axis: .vertical).lineLimit(1...4)
                Button { test() } label: {
                    HStack(spacing: 8) {
                        if testing { ProgressView() }
                        Label(testing ? "正在运行…" : "试运行", systemImage: "play.fill")
                    }
                }
                .disabled(testing || !canSave)
                if let o = outcome {
                    Text(verbatim: o.output).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        .foregroundStyle(o.ok ? Color.primary : Color.red)
                    if !o.logs.isEmpty {
                        DisclosureGroup {
                            ForEach(Array(o.logs.enumerated()), id: \.offset) { _, l in
                                Text(verbatim: l).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            }
                        } label: {
                            Text(L10n.f("运行日志（{} 条）", "\(o.logs.count)"))
                        }
                    }
                    if o.ms > 0 { Text(L10n.f("耗时 {} 毫秒", "\(o.ms)")).font(.caption).foregroundStyle(.secondary) }
                }
            } header: {
                Text("试运行")
            } footer: {
                Text("试运行时脚本保存的数据会在结束后清掉，不会影响正式运行。")
            }
            if !error.isEmpty {
                Section {
                    Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }
            }
            Section {
                DisclosureGroup {
                    Text(verbatim: SkillsDoc.api).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                } label: {
                    Label("函数速查", systemImage: "book")
                }
            }
        }
        .navigationTitle(original ?? L10n.tr("新建脚本"))
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { save() }.disabled(!canSave)
            }
        }
    }

    func test() {
        hideKeyboard()
        testing = true
        let c = Skills.clean(code)
        let s = sample
        Task {
            let r = await Skills.testAsync(c, s, timeout: 60)
            outcome = r
            testing = false
            UINotificationFeedbackGenerator().notificationOccurred(r.ok ? .success : .error)
        }
    }

    func revise() {
        hideKeyboard()
        let ask = edit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ask.isEmpty else { return }
        revising = true
        reviseStatus = L10n.tr("正在修改脚本…")
        error = ""
        let before = code
        let s = sample
        Task {
            let r = await Skills.revise(code: Skills.clean(before), instruction: ask, sample: s) { msg in
                DispatchQueue.main.async { reviseStatus = L10n.tr(msg) }
            }
            revising = false
            if r.ok {
                prevCode = before
                code = r.code
                edit = ""
                outcome = ScriptEngine.Outcome(ok: true, output: r.out, logs: [], ms: 0)
            } else {
                error = L10n.tr("没改成功，原脚本没有变：") + r.out
            }
            UINotificationFeedbackGenerator().notificationOccurred(r.ok ? .success : .error)
        }
    }

    func save() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = Skills.clean(code)
        guard !n.isEmpty, !c.isEmpty else { return }
        if n.contains("|") || n.hasPrefix("~") {
            error = L10n.tr("名称里不能有「|」，也不能以「~」开头。")
            return
        }
        if original == nil, Skills.exists(n) {
            error = L10n.tr("已经有同名技能了，换一个名字。")
            return
        }
        let d = desc.trimmingCharacters(in: .whitespacesAndNewlines)
        Skills.save(n, d.isEmpty ? n : d, c)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}

enum SkillsDoc {
    static let api = """
    联网（只能访问公开 https 地址，每次运行最多 20 次）
    httpGet(url, 请求头?) → {ok, status, body, headers}
    httpPost(url, 请求体, 请求头?)  httpPut  httpDelete
    fetchJSON(url) → 对象    fetchText(url) → 文本
    readPage(url) → 网页正文

    存储（每个脚本独立，最多 200 项，可存对象）
    store.get(键, 默认值)  store.set(键, 值)
    store.remove(键)  store.keys()

    通知（合计每次运行最多 3 条）
    notify(标题, 内容)  本机通知
    bark(标题, 内容)  推送到 Bark

    智能
    ask(提示, 系统指令?) → 文本（每次最多 3 次）
    kbSearch(关键词) → 字符串数组
    calc("1+2*3") → "7"

    工具
    md5  sha1  sha256  hmac(密钥, 文本)
    base64  unbase64  uuid()  secureRandom(n)
    formatDate(毫秒, "yyyy-MM-dd HH:mm")
    csvParse(文本)  csvStringify(二维数组)
    sleep(毫秒，最多 2000)  console.log(...)
    params：input 是 JSON 文本时自动解析成对象
    env：{lang, tz, app, skill, now}

    联网搜索与解析
    webSearch(关键词) → [{title, url, snippet}]
    askJSON(提示) → 对象    parseJSON(文本)  宽松解析
    htmlText(html)  htmlLinks(html, 基准网址)  parseFeed(文本)
    htmlSelect(html, 选择器, 基准网址?) → [{tag, id, cls, attrs, text, html, href, src}]
      选择器：标签 #id .类 [属性=值] 空格 > + ~ 逗号 :first-child :nth-child() :not() :contains()
    htmlFirst(html, 选择器)  htmlTables(html) → 二维数组  htmlMeta(html) → {title, description, image, …}

    时间与提醒
    parseTime("明早9点") → {ts, repeat, clock, rest}
    remind(标题, "明早9点")

    组合
    runSkill(技能名, 输入) → 对方输出（最多嵌套 2 层，一次最多 5 个）

    本机工具
    tool(工具名, 参数) → 文字结果，出错抛异常（一次最多 10 次，写入类最多 3 次）
      读取：now  calc {expr}  agenda {days}  weather {city}  device  search_memory {q}  list_files  read_file {name}
      写入：add_reminder / add_event / set_alarm {time, title}  create_file {name, content}  copy_text {text}
      试运行时写入类不会真的执行

    支持 async / await，但没有 setTimeout；上面的函数都是同步的，直接调用即可。
    """
}

// MARK: 代码输入框：等宽字体、关闭智能引号和自动更正，键盘上方有常用符号
struct CodeEditor: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: UIFont.monospacedSystemFont(ofSize: 13, weight: .regular))
        v.adjustsFontForContentSizeCategory = true
        v.autocorrectionType = .no
        v.autocapitalizationType = .none
        v.smartQuotesType = .no
        v.smartDashesType = .no
        v.smartInsertDeleteType = .no
        v.spellCheckingType = .no
        v.backgroundColor = .clear
        v.isScrollEnabled = false
        v.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        v.text = text
        v.delegate = context.coordinator
        context.coordinator.view = v

        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        var items: [UIBarButtonItem] = []
        for s in ["{", "}", "(", ")", "[", "]", ";", "\"", "'", "=>", "."] {
            items.append(UIBarButtonItem(title: s, style: .plain, target: context.coordinator, action: #selector(Coordinator.insert(_:))))
            items.append(UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil))
        }
        items.append(UIBarButtonItem(title: L10n.tr("完成"), style: .done, target: v, action: #selector(UIResponder.resignFirstResponder)))
        bar.items = items
        v.inputAccessoryView = bar
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.parent = self
        if v.text != text { v.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 320
        let h = uiView.sizeThatFits(CGSize(width: w, height: CGFloat.greatestFiniteMagnitude)).height
        return CGSize(width: w, height: max(220, h))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeEditor
        weak var view: UITextView?

        init(_ p: CodeEditor) { parent = p }

        func textViewDidChange(_ v: UITextView) { parent.text = v.text }

        @objc func insert(_ b: UIBarButtonItem) {
            guard let v = view, let t = b.title else { return }
            v.insertText(t)
            parent.text = v.text
        }
    }
}
