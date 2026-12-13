import SwiftUI

// 设置 → 云端大脑：每个用户填自己的免费密钥，成本由用户自己的免费额度承担，开发者零成本
struct CloudPage: View {
    @AppStorage("cloudOn") private var on = true
    @AppStorage("cloudPreset") private var preset = "zhipu"
    @AppStorage("cloudBase") private var customBase = ""
    @AppStorage("cloudModel") private var customModel = ""
    @State private var key = ""
    @State private var testing = false
    @State private var result = ""
    @State private var models: [String] = []
    @State private var loadingModels = false
    @State private var modelsError = ""
    @AppStorage("cloudConsent") private var consentList = ""
    @AppStorage("cloudMail") private var mailOK = true
    @AppStorage("cloudBackup") private var backupID = ""
    @State private var backupKey = ""
    @State private var backupTesting = false
    @State private var backupResult = ""
    @State private var usage = CloudLLM.Usage()

    private var current: CloudPreset { CloudLLM.presets.first { $0.id == preset } ?? CloudLLM.presets[0] }

    var body: some View {
        Form {
            Section {
                Text("填一个免费的 AI 服务密钥后，回答、联网搜索、设闹钟都会明显更聪明、更快。请求由你的手机直接发给所选服务商，不经过任何第三方服务器；密钥只保存在本机钥匙串。不填则继续使用本机模型。")
                    .font(.footnote).foregroundStyle(Brand.sub)
            }
            Section {
                Toggle("使用云端大脑", isOn: $on).toggleStyle(SwitchToggleStyle(tint: .green))
            }
            Section("服务商") {
                Picker("服务商", selection: $preset) {
                    ForEach(CloudLLM.presets) { p in Text(p.name).tag(p.id) }
                }
                .pickerStyle(.menu)
                Text(current.note).font(.footnote).foregroundStyle(Brand.sub)
                if let u = URL(string: current.keyURL), !current.keyURL.isEmpty {
                    Link(destination: u) { Label("去获取免费密钥", systemImage: "key") }
                }
            }
            if preset == "custom" {
                Section("接口地址（到 /v1 为止，不含 /chat/completions）") {
                    TextField("https://…/v1", text: $customBase)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            Section("模型名（留空用默认）") {
                TextField(current.model.isEmpty ? "例如 gpt-4o-mini" : current.model, text: $customModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                Button {
                    loadModels()
                } label: {
                    HStack(spacing: 8) {
                        if loadingModels { ProgressView() }
                        Label("获取可用模型列表", systemImage: "list.bullet")
                    }
                }
                .disabled(loadingModels || key.isEmpty)
                if !models.isEmpty {
                    Picker("选择模型", selection: $customModel) {
                        Text("默认").tag("")
                        ForEach(models, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.navigationLink)
                }
                if !modelsError.isEmpty { Text(verbatim: L10n.tr(modelsError)).font(.footnote).foregroundStyle(.red) }
            } footer: {
                Text("服务商更新了模型名、或想换更强的模型时，先填好密钥，点这里读取你账号当前能用的模型。")
            }
            Section("密钥") {
                SecureField("粘贴 API Key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            if !key.isEmpty { consentSection }
            backupSection
            Section {
                Button { runTest() } label: {
                    HStack(spacing: 8) {
                        if testing { ProgressView() }
                        Text(testing ? "测试中…" : "测试连接").frame(maxWidth: .infinity)
                    }
                }
                .disabled(testing || key.isEmpty)
                if !result.isEmpty {
                    Text(result).font(.subheadline).foregroundStyle(result.hasPrefix("连接成功") ? Color.green : Color.red)
                }
            }
            if usage.calls > 0 {
                Section {
                    LabeledContent("请求次数", value: "\(usage.calls)")
                    LabeledContent("输入 tokens", value: "\(usage.input)")
                    LabeledContent("其中缓存命中", value: "\(usage.cached)（\(usage.hitPercent)%）")
                    LabeledContent("输出 tokens", value: "\(usage.output)")
                } header: {
                    Text("今日用量（仅在本机统计）")
                } footer: {
                    Text("缓存命中的输入通常按更低的价格计费，响应也更快。是否命中取决于服务商，部分服务商不返回这项数据。")
                }
            }
        }
        .navigationTitle("云端大脑")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            usage = CloudLLM.usageToday()
            key = SecretStore.get("cloudKey")
            backupKey = SecretStore.get(CloudLLM.backupKeyAccount(backupID))
        }
        .onChange(of: backupID) { _, v in
            backupKey = SecretStore.get(CloudLLM.backupKeyAccount(v))
            backupResult = ""
        }
        .onChange(of: backupKey) { _, v in
            if !backupID.isEmpty { SecretStore.set(CloudLLM.backupKeyAccount(backupID), v.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        .onChange(of: key) { _, v in SecretStore.set("cloudKey", v.trimmingCharacters(in: .whitespacesAndNewlines)) }
        .onChange(of: preset) { _, v in
            if backupID == v { backupID = "" }
            customModel = ""
            models = []
            modelsError = ""
            result = ""
        }
    }

    // 备用服务商：主线路限流 / 额度用完 / 故障 / 超时时，自动换这家重新回答
    private var backupSection: some View {
        let bp = CloudLLM.presets.first { $0.id == backupID && $0.id != "custom" }
        let granted = consentList.split(separator: "\n").map(String.init).contains(backupID)
        return Section {
            Picker("备用服务商", selection: $backupID) {
                Text("不设置").tag("")
                ForEach(CloudLLM.presets.filter { $0.id != "custom" && $0.id != preset }) { p in Text(p.name).tag(p.id) }
            }
            .pickerStyle(.menu)
            if let bp {
                if let u = URL(string: bp.keyURL), !bp.keyURL.isEmpty {
                    Link(destination: u) { Label("去获取免费密钥", systemImage: "key") }
                }
                SecureField("粘贴备用服务商的 API Key", text: $backupKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !backupKey.isEmpty {
                    Toggle(L10n.f("允许把内容发给 {}", bp.name.components(separatedBy: "（")[0]),
                           isOn: Binding(get: { granted }, set: { CloudLLM.setConsent($0, id: backupID) }))
                        .tint(.green)
                    Button { runBackupTest() } label: {
                        HStack(spacing: 8) {
                            if backupTesting { ProgressView() }
                            Text(backupTesting ? "测试中…" : "测试备用线路").frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(backupTesting)
                    if !backupResult.isEmpty {
                        Text(backupResult).font(.subheadline).foregroundStyle(backupResult.hasPrefix("连接成功") ? Color.green : Color.red)
                    }
                }
            }
        } header: {
            Text("备用服务商（主线路出错时自动切换）")
        } footer: {
            Text("主线路遇到限流、额度用完、服务故障或超时，会自动改用这里的服务商重新回答，不用你操作。密钥只保存在本机钥匙串；开启授权后内容才会发给它。")
        }
    }

    private func runBackupTest() {
        backupTesting = true
        backupResult = ""
        Task {
            backupResult = await CloudLLM.testBackup()
            backupTesting = false
        }
    }

    private var consentSection: some View {
        let granted = consentList.split(separator: "\n").map(String.init).contains(CloudLLM.consentID)
        return Section {
            Toggle(L10n.f("允许把内容发给 {}", CloudLLM.providerName),
                   isOn: Binding(get: { granted }, set: { CloudLLM.setConsent($0) }))
                .tint(.green)
            if granted {
                Toggle("邮件分拣、摘要、代写也用云端", isOn: $mailOK).tint(.green)
            }
        } header: {
            Text("数据授权")
        } footer: {
            Text("开启后，你的提问、对话历史、相关记忆、附件文字、你让它看的图片（缩小后）和联网结果会直接从手机发给该服务商用于生成回答，记忆整理和对话标题也会用到。不开启则只用本机模型。")
        }
    }

    private func loadModels() {
        loadingModels = true
        modelsError = ""
        SecretStore.set("cloudKey", key.trimmingCharacters(in: .whitespacesAndNewlines))
        Task {
            let r = await CloudLLM.listModels()
            models = r.ids
            modelsError = r.error
            loadingModels = false
        }
    }

    private func runTest() {
        testing = true
        result = ""
        SecretStore.set("cloudKey", key.trimmingCharacters(in: .whitespacesAndNewlines))
        Task {
            let r = await CloudLLM.test()
            result = r
            testing = false
        }
    }
}
