import SwiftUI
import UniformTypeIdentifiers

// MARK: 外接键盘 / iPad 菜单栏 / Mac 的命令
// iPad 外接键盘长按 ⌘ 会列出这些快捷键；iPadOS 26 与 Mac 的菜单栏里也有。
// 命令只发信号（AppState 里的计数）或直接调用单例，界面自己响应，所以窗口折叠、旋转、分屏时都不受影响。
struct OSVIACommands: Commands {
    @ObservedObject private var l10n = L10nState.shared   // 切换语言后菜单文字跟着重算

    // 全部放进自己的菜单里，不去「替换」系统菜单组（.newItem、.appSettings）：iPhone 上没有那些系统菜单，
    // 替换不会生效，快捷键就注册不上（云端实测 ⌘, 打不开设置）。逐项写出，不用 ForEach 生成。
    // 每条命令都记一行诊断：云端实测时能分清「按键没送到应用」和「送到了但页面没弹出」
    private func run(_ name: String, _ f: () -> Void) {
        Diag.mark("快捷键：" + name)
        f()
    }

    var body: some Commands {
        CommandMenu(L10n.tr("对话")) {
            Button("新对话") { run("新对话") { Agent.shared.newChat() } }
                .keyboardShortcut("n")
            Button("聚焦输入框") { run("聚焦输入框") { AppState.shared.focusTick += 1 } }
                .keyboardShortcut("l")
            Button("发送") { run("发送") { AppState.shared.sendTick += 1 } }
                .keyboardShortcut(.return, modifiers: .command)
            Button("停止生成") { run("停止生成") { Agent.shared.stop() } }
                .keyboardShortcut(".")
            Button("重新生成") { run("重新生成") { Agent.shared.regenerate() } }
                .keyboardShortcut("r")
            Divider()
            Button("搜索对话") { run("搜索对话") { AppState.shared.searchTick += 1 } }
                .keyboardShortcut("f")
            Button("显示 / 隐藏侧栏") { run("显示 / 隐藏侧栏") { AppState.shared.drawer.toggle() } }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button("设置") { run("设置") { NotifRouter.show(.settings) } }
                .keyboardShortcut(",")
        }
        CommandMenu(L10n.tr("前往")) {
            Button("邮箱") { run("邮箱") { NotifRouter.show(.mail) } }.keyboardShortcut("1")
            Button("任务") { run("任务") { NotifRouter.show(.tasks) } }.keyboardShortcut("2")
            Button("工具箱") { run("工具箱") { NotifRouter.show(.tools) } }.keyboardShortcut("3")
            Button("知识库") { run("知识库") { NotifRouter.show(.kb) } }.keyboardShortcut("4")
            Button("AI 记忆") { run("AI 记忆") { NotifRouter.show(.memory) } }.keyboardShortcut("5")
            Button("互传") { run("互传") { NotifRouter.show(.drops) } }.keyboardShortcut("6")
            Button("自动化") { run("自动化") { NotifRouter.show(.autos) } }.keyboardShortcut("7")
            Button("MCP 服务") { run("MCP 服务") { NotifRouter.show(.mcp) } }.keyboardShortcut("8")
            Button("进化") { run("进化") { NotifRouter.show(.evolve) } }.keyboardShortcut("9")
        }
    }
}

// 把命令信号接到对话页：⌘L 聚焦输入框、⌘↩ 发送。单独做成修饰器，避免对话页 body 的修饰符链继续变长拖慢编译。
struct CommandSignals: ViewModifier {
    @ObservedObject private var state = AppState.shared
    var onFocus: () -> Void
    var onSend: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: state.focusTick) { _, _ in onFocus() }
            .onChange(of: state.sendTick) { _, _ in onSend() }
    }
}

// MARK: 拖放：从「文件」「照片」「相册」「Safari」拖进对话页，文件和图片变成附件，文字和链接放进输入框
// iPad 分屏时最顺手的输入方式；Mac 上同理。长文本（超过 6000 字）存成 .txt 附件，免得把输入框撑爆。
struct DropToAttach: ViewModifier {
    var onFile: (URL) -> Void
    var onText: (String) -> Void
    var onError: (String) -> Void
    @State private var targeted = false

    private static let longText = 6000

    func body(content: Content) -> some View {
        content
            .onDrop(of: [UTType.item], isTargeted: $targeted) { providers in
                handle(providers)
            }
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Brand.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .background(Brand.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay {
                            Label("松开即可添加", systemImage: "square.and.arrow.down")
                                .font(.headline)
                                .foregroundStyle(Brand.accent)
                        }
                        .padding(8)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    private func isFile(_ p: NSItemProvider) -> Bool {
        let t: [UTType] = [.fileURL, .image, .movie, .audio, .pdf]
        if t.contains(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) { return true }
        // 其余的看是不是纯文字或网址：不是的话当文件处理（Word、表格、压缩包……）
        let isText = p.hasItemConformingToTypeIdentifier(UTType.text.identifier) || p.hasItemConformingToTypeIdentifier(UTType.url.identifier)
        return !isText
    }

    private func handle(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let onFile = self.onFile, onText = self.onText, onError = self.onError
        for p in providers {
            if isFile(p) {
                // 要真正的文件类型（pdf、jpeg……）；public.file-url 只是个地址，不能当文件内容读
                let id = p.registeredTypeIdentifiers.first { i in
                    guard let t = UTType(i) else { return false }
                    return t.conforms(to: .data) && !t.conforms(to: .url)
                }
                let done: (URL?, Error?) -> Void = { url, err in
                    guard let url else {
                        let m = err?.localizedDescription ?? L10n.tr("读取失败")
                        Task { @MainActor in onError(L10n.f("无法添加拖入的内容：{}", m)) }
                        return
                    }
                    // 临时文件出了回调就没了：必须在回调里复制走
                    let res = Files.importFile(url)
                    Task { @MainActor in
                        if let u = res.url { onFile(u) } else if let e = res.error { onError(e) }
                    }
                }
                if let id {
                    _ = p.loadFileRepresentation(forTypeIdentifier: id) { u, e in done(u, e) }
                } else if p.canLoadObject(ofClass: URL.self) {
                    _ = p.loadObject(ofClass: URL.self) { u, e in done(u, e) }   // 只给了文件地址：按地址读（沙盒外的会先申请访问权限）
                }
            } else if p.canLoadObject(ofClass: String.self) {
                _ = p.loadObject(ofClass: String.self) { s, _ in
                    guard let s, !s.isEmpty else { return }
                    Task { @MainActor in Self.place(s, onFile, onText, onError) }
                }
            } else if p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    guard let u else { return }
                    Task { @MainActor in Self.place(u.absoluteString, onFile, onText, onError) }
                }
            }
        }
        return true
    }

    @MainActor private static func place(_ s: String, _ onFile: (URL) -> Void, _ onText: (String) -> Void, _ onError: (String) -> Void) {
        if s.count > longText, let d = s.data(using: .utf8) {
            let r = Files.save(d, name: "拖入文本-\(Files.stampText()).txt")
            if let u = r.url { onFile(u) } else { onError(L10n.f("拖入的文字保存失败（{}）", r.error)) }
        } else {
            onText(s)
        }
    }
}
