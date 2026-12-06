import SwiftUI

// MARK: 提醒推送设置：开关、浏览器提醒（默认）、推送哪些内容、Bark（高级，可选）
struct BarkPage: View {
    @AppStorage("bark.on") private var on = false
    @AppStorage("bark.server") private var server = ""
    @AppStorage("bark.level") private var level = "timeSensitive"
    @AppStorage("bark.sound") private var sound = ""
    @AppStorage("bark.group") private var group = ""
    @State private var keys = ""
    @State private var enc = ""
    @State private var testing = false
    @State private var result = ""
    @State private var resultOK = false
    @State private var evs: [String: Bool] = [:]
    @State private var pending: [Row] = []
    @State private var loaded = false
    @State private var devices: [Account.PushDevice] = []
    @State private var devicesLoaded = false
    @State private var webResult = ""
    @State private var webOK = false
    @State private var webTesting = false
    @State private var showBark = false
    @Environment(\.openURL) private var openURL

    private func badge(_ icon: String, _ color: Color) -> some View {
        Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 29, height: 29).background(color)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $on) {
                    HStack(spacing: 12) {
                        badge("bell.badge.fill", .orange)
                        Text("开启提醒推送").foregroundStyle(Brand.ink)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .green))
            } footer: {
                Text("开启后，提醒、闹钟、定时任务和重要邮件除了这台设备的系统通知，还会推送到你的其他设备：电脑、平板、另一部手机，任何浏览器都行。")
            }

            browserSection

            Section {
                DisclosureGroup(isExpanded: $showBark) {
                    TextField("服务器（留空用官方 https://api.day.app）", text: $server)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    TextField("设备密钥，可直接粘贴 Bark 里复制的推送地址", text: $keys, axis: .vertical)
                        .lineLimit(1...3)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("加密密钥（可选，16 / 24 / 32 个字符）", text: $enc)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button { test() } label: {
                        HStack(spacing: 8) {
                            if testing { ProgressView() }
                            Label(testing ? "正在发送…" : "发送 Bark 测试推送", systemImage: "paperplane")
                        }
                    }
                    .disabled(testing || keys.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !result.isEmpty {
                        Label { Text(verbatim: result) } icon: {
                            Image(systemName: resultOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(resultOK ? Brand.mint : .orange)
                        }
                        .font(.subheadline)
                    }
                    Picker("通知级别", selection: $level) {
                        ForEach(Bark.levels, id: \.0) { l in Text(l.1).tag(l.0) }
                    }
                    TextField("铃声名（可选，如 minuet）", text: $sound)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("分组（默认 OSVIA）", text: $group)
                } label: {
                    HStack(spacing: 12) {
                        badge("bell.and.waves.left.and.right", .gray)
                        Text("高级：Bark（可选）").foregroundStyle(Brand.ink)
                    }
                }
            } footer: {
                Text("已经在用 Bark 的话可以继续用：打开 Bark，首页示例地址里 api.day.app/ 后面那串字母就是设备密钥，多台设备的密钥用换行分开。填了加密密钥后，推送内容会用 AES-GCM 加密再发送，请在 Bark 的加密设置里选同样的密钥和 GCM 模式。")
            }

            Section("推送哪些内容") {
                ForEach(Bark.Event.allCases) { e in
                    Toggle(isOn: Binding(get: { evs[e.rawValue] ?? Bark.on(e) }, set: { evs[e.rawValue] = $0; Bark.setOn(e, $0) })) {
                        HStack(spacing: 12) {
                            Image(systemName: e.icon).foregroundStyle(Brand.mint).frame(width: 24)
                            Text(e.title)
                        }
                    }
                    .tint(Brand.mint)
                }
            }

            if !pending.isEmpty {
                Section {
                    ForEach(Array(pending.prefix(6).enumerated()), id: \.offset) { _, r in
                        HStack {
                            Text(verbatim: r.s("body").isEmpty ? r.s("title") : r.s("body")).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(verbatim: Sys.friendly(Date(timeIntervalSince1970: r.d("due")))).font(.footnote).foregroundStyle(Brand.sub)
                        }
                    }
                } header: {
                    Text("待推送")
                } footer: {
                    Text("到点推送在 OSVIA 打开时（前台每 15 秒检查）和系统给的后台刷新机会里发出；App 被完全关闭时系统不允许联网，推送可能延迟。本机通知始终准时。")
                }
            }
        }
        .pickerStyle(.menu)
        .navigationTitle("提醒推送")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
        .onAppear {
            if !loaded {
                keys = SecretStore.get("bark.keys")
                enc = SecretStore.get("bark.enc")
                loaded = true
            }
            pending = Bark.pending()
            showBark = !keys.isEmpty
            loadDevices()
        }
        .onChange(of: keys) { _, v in
            guard loaded else { return }
            let p = Bark.parse(v)
            if !p.server.isEmpty {
                server = p.server == Bark.defaultServer ? "" : p.server
                keys = p.key
                return
            }
            SecretStore.set("bark.keys", v)
        }
        .onChange(of: enc) { _, v in if loaded { SecretStore.set("bark.enc", v.trimmingCharacters(in: .whitespaces)) } }
        .onChange(of: on) { _, v in
            if v { Task { await Sys.ensureNotif(); Bark.scheduleBG() } }
        }
    }

    func test() {
        hideKeyboard()
        testing = true
        result = ""
        Task {
            let e = await Bark.send(nil, title: "OSVIA", body: L10n.tr("这是一条测试推送，收到说明 Bark 已连通。"), force: true, webChannel: false)
            resultOK = e.isEmpty
            result = e.isEmpty ? L10n.tr("已发送，请到 Bark 查看。") : L10n.tr(e)
            testing = false
            UINotificationFeedbackGenerator().notificationOccurred(e.isEmpty ? .success : .warning)
        }
    }

    // MARK: 浏览器提醒
    @ViewBuilder private var browserSection: some View {
        Section {
            if !Account.signedIn {
                NavigationLink { AccountPage() } label: { Label("登录 OSVIA 账号", systemImage: "person.crop.circle") }
            } else {
                ForEach(devices) { d in
                    HStack {
                        Image(systemName: icon(for: d.label)).foregroundStyle(Brand.mint).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: d.label.isEmpty ? L10n.tr("未命名设备") : d.label)
                            Text(verbatim: d.lastOK.map { L10n.tr("上次送达") + " " + Sys.friendly($0) } ?? L10n.tr("还没有送达过"))
                                .font(.footnote).foregroundStyle(Brand.sub)
                        }
                    }
                    .swipeActions { Button(role: .destructive) { remove(d) } label: { Label("移除", systemImage: "trash") } }
                    .accessibilityElement(children: .combine)
                }
                if devicesLoaded && devices.isEmpty {
                    Text("还没有设备开启。按下面的步骤在另一台设备上开启。").font(.subheadline).foregroundStyle(Brand.sub)
                }
                if let u = Account.webURL {
                    Button { openURL(u) } label: { Label("在这台设备的浏览器里开启", systemImage: "safari") }
                    ShareLink(item: u) { Label("把开启链接发到其他设备", systemImage: "square.and.arrow.up") }
                }
                Button { webTest() } label: {
                    HStack(spacing: 8) {
                        if webTesting { ProgressView() }
                        Label(webTesting ? "正在发送…" : "发送测试通知", systemImage: "paperplane")
                    }
                }
                .disabled(webTesting || devices.isEmpty)
                if !webResult.isEmpty {
                    Label { Text(verbatim: webResult) } icon: {
                        Image(systemName: webOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(webOK ? Brand.mint : .orange)
                    }
                    .font(.subheadline)
                }
            }
        } header: {
            Text("浏览器提醒")
        } footer: {
            Text("在电脑、平板或另一部手机的浏览器里打开 OSVIA 网页版，登录同一个账号，进入「我的」→「浏览器提醒」开启就行。支持 Chrome、Edge、Firefox、Safari 等所有主流浏览器；iPhone 和 iPad 要先把网页添加到主屏幕。这台设备本身已有系统通知，不用再开。")
        }
    }

    private func icon(for label: String) -> String {
        let l = label.lowercased()
        if l.contains("iphone") || l.contains("android") { return "iphone" }
        if l.contains("ipad") { return "ipad" }
        return "desktopcomputer"
    }

    private func loadDevices() {
        guard Account.signedIn else { return }
        Task {
            if let d = try? await Account.pushDevices() { devices = d }
            devicesLoaded = true
        }
    }

    private func remove(_ d: Account.PushDevice) {
        Task {
            try? await Account.removePushDevice(d.id)
            loadDevices()
        }
    }

    private func webTest() {
        webTesting = true
        webResult = ""
        Task {
            do {
                let n = try await Account.testPush()
                webOK = n > 0
                webResult = n > 0 ? L10n.tr("已发送，几秒内会收到通知") : L10n.tr("没有送达：设备可能离线，或浏览器已撤销通知权限。")
            } catch {
                webOK = false
                webResult = error.localizedDescription
            }
            webTesting = false
            loadDevices()
            UINotificationFeedbackGenerator().notificationOccurred(webOK ? .success : .warning)
        }
    }
}
