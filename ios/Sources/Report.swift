import SwiftUI

// 举报与反馈：发到开发者的 OSVIA 服务器（审核指南 1.2：AI 生成内容要有举报入口和联系方式）。
// 只发送表单里看得到的内容，点「提交」才发送。
struct ReportRequest: Identifiable {
    let id = UUID()
    var content: String?   // 要举报的回答；nil = 一般反馈
}

enum Report {
    static let maxContent = 4000

    enum Reason: String, CaseIterable, Identifiable {
        case harmful, wrong, rights, privacy, other
        var id: String { rawValue }
        var title: String {
            switch self {
            case .harmful: return "有害或不当内容"
            case .wrong: return "错误或误导"
            case .rights: return "侵犯权利"
            case .privacy: return "涉及隐私"
            case .other: return "其他"
            }
        }
    }

    static func payload(content: String?, reason: Reason, note: String, contact: String) -> [String: Any] {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return [
            "kind": content == nil ? "feedback" : "report",
            "reason": content == nil ? "" : reason.rawValue,
            "content": String((content ?? "").prefix(maxContent)),
            "note": String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000)),
            "contact": String(contact.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)),
            "source": "ios",
            "version": v
        ]
    }

    // 成功返回 nil，失败返回给用户看的原因
    static func send(_ body: [String: Any]) async -> String? {
        guard let url = URL(string: Account.defaultBase + "/api/report") else { return L10n.tr("服务器地址不正确") }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let code = (resp as? HTTPURLResponse)?.statusCode else { return L10n.tr("网络不通，请检查连接") }
            if code == 200 { return nil }
            let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            return (o?["message"] as? String).map { L10n.tr($0) } ?? "HTTP \(code)"
        } catch {
            return L10n.tr("网络不通，请检查连接")
        }
    }
}

struct ReportView: View {
    var content: String?
    @Environment(\.dismiss) private var dismiss
    @State private var reason = Report.Reason.harmful
    @State private var attach = true
    @State private var note = ""
    @State private var contact = ""
    @State private var sending = false
    @State private var done = false
    @State private var error = ""

    init(content: String? = nil) { self.content = content }

    private var isReport: Bool { content != nil }
    private var canSend: Bool {
        !sending && (isReport || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Group {
                if done {
                    ContentUnavailableView {
                        Label("已收到", systemImage: "checkmark.circle")
                    } description: {
                        Text("谢谢反馈，开发者会尽快处理。")
                    }
                } else {
                    form
                }
            }
            .navigationTitle(isReport ? "举报内容" : "反馈与举报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(done ? "完成" : "取消") { dismiss() }
                }
                if !done {
                    ToolbarItem(placement: .confirmationAction) {
                        if sending { ProgressView() } else { Button("提交") { submit() }.disabled(!canSend) }
                    }
                }
            }
        }
        .interactiveDismissDisabled(sending)
    }

    private var form: some View {
        Form {
            if let content {
                Section("原因") {
                    Picker("原因", selection: $reason) {
                        ForEach(Report.Reason.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section {
                    Toggle("附上这条回答", isOn: $attach)
                    if attach {
                        Text(verbatim: String(content.prefix(300))).font(.footnote).foregroundStyle(.secondary).lineLimit(4)
                    }
                }
            }
            Section("说明") {
                TextField(isReport ? "哪里有问题（选填）" : "想告诉开发者什么", text: $note, axis: .vertical)
                    .lineLimit(3...8)
            }
            Section {
                TextField("邮箱或微信（选填，方便回复你）", text: $contact)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("点「提交」后，上面的内容会发送到 OSVIA 服务器，仅用于开发者处理，最多保存 180 天。")
                    if let u = Account.legalURL("privacy") { Link(destination: u) { Text("隐私政策") } }
                    if !error.isEmpty { Text(verbatim: error).foregroundStyle(.red) }
                }
            }
        }
    }

    private func submit() {
        sending = true
        error = ""
        let body = Report.payload(content: content.map { attach ? $0 : "" }, reason: reason, note: note, contact: contact)
        Task {
            let e = await Report.send(body)
            sending = false
            if let e { error = e } else { done = true }
        }
    }
}
