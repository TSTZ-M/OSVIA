import SwiftUI

// 一个能用的模型都没有时（老机型、没开 Apple 智能、国行暂未上线），在输入框上方给出设置入口
struct NoModelBar: View {
    var tick: Int
    var action: () -> Void
    @AppStorage("modelMode") private var mode = "auto"
    @AppStorage("cloudConsent") private var consent = ""
    @ObservedObject private var local = LocalLLM.shared
    // 从系统设置里开启 Apple 智能再回来时，提示条要能自己消失
    @Environment(\.scenePhase) private var phase

    init(tick: Int, action: @escaping () -> Void) {
        self.tick = tick
        self.action = action
    }

    var body: some View {
        // 读一下这些值：任何一个变化都要重新判断
        let _ = (tick, mode, consent, phase)
        if ModelPref.needsModel {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.bubble").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("还没有可用的 AI 模型").fontSz(14, weight: .semibold).foregroundStyle(Brand.ink)
                        Text("聊天要先接一个模型，点这里设置").fontSz(12.5).foregroundStyle(Brand.sub)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Brand.sub)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.top, 6)
        }
    }
}

struct ModelSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("modelMode") private var mode = "auto"

    var body: some View {
        NavigationStack {
            Form {
                Section("系统自带模型") {
                    Text(L10n.tr(ModelPref.systemReason)).font(.footnote)
                }
                if mode == "system" && (CloudLLM.ready || LocalLLM.shared.canUse) {
                    Section {
                        Button("改用自动选择") {
                            mode = "auto"
                            dismiss()
                        }
                    } footer: {
                        Text("你已经接好了别的模型，现在固定用的是系统模型。")
                    }
                }
                Section {
                    NavigationLink { CloudPage() } label: { Label("填一个云端密钥", systemImage: "cloud") }
                } footer: {
                    Text(CloudLLM.configured && !CloudLLM.consented
                         ? "密钥已经填好，还需要在云端大脑里打开「数据授权」开关。"
                         : "智谱、硅基流动有免费模型，国内可直连。填好后回到聊天即可使用。")
                }
#if !APPSTORE
                Section {
                    NavigationLink { LocalModelPage() } label: { Label("下载本地模型", systemImage: "externaldrive") }
                } footer: {
                    Text("下载后可离线使用。文件较大，建议连 Wi‑Fi。")
                }
#endif
            }
            .navigationTitle("接一个模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}
