import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import QuickLook

// 互传页：和电脑上的 OSVIA 网页版共用一条时间线。右边是这台手机发出的，左边是电脑发来的。
struct DropsView: View {
    @State private var signedIn = Account.signedIn
    @State private var page = Drops.Page()
    @State private var loaded = false
    @State private var err = ""
    @State private var text = ""
    @State private var uploading: [String] = []
    @State private var preview: URL?
    @State private var photos: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var confirmClear = false
    @State private var opening: String?
    @State private var thumbs: [String: UIImage] = [:]
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if signedIn { timeline.background(Color(UIColor.systemBackground)) } else { signInPrompt }
            }
            .navigationTitle("互传")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if signedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button { Task { await load() } } label: { Label("刷新", systemImage: "arrow.clockwise") }
                            if let u = URL(string: Account.defaultBase) {
                                Button { UIPasteboard.general.string = u.absoluteString } label: { Label("复制网页版地址", systemImage: "link") }
                            }
                            Button(role: .destructive) { confirmClear = true } label: { Label("清空互传", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("更多")
                    }
                }
            }
            .confirmationDialog("清空互传？电脑上也会一起清空。", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空", role: .destructive) {
                    Task {
                        do { try await Drops.clear(); page.items = []; page.used = 0 } catch { err = error.localizedDescription }
                    }
                }
                Button("取消", role: .cancel) {}
            }
        }
        .quickLookPreview($preview)
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 9, matching: .any(of: [.images, .videos]))
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            Task { await sendPhotos(items) }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { Task { await sendFiles(urls) } }
        }
        .onAppear { signedIn = Account.signedIn }
    }

    // MARK: 未登录
    private var signInPrompt: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "arrow.up.arrow.down.circle.fill").font(.system(size: 40)).foregroundStyle(Brand.mint)
                        .accessibilityHidden(true)
                    Text("手机和电脑互传").font(.title3.weight(.semibold))
                    Text("在 iPhone 和任何电脑（Windows、Mac、Linux）之间传文字、链接、照片和文件。电脑上用浏览器打开 OSVIA 网页版，登录同一个账号即可收发，不用装任何软件。")
                        .font(.subheadline).foregroundStyle(Brand.sub)
                }
                .padding(.vertical, 6)
            }
            Section {
                NavigationLink { AccountPage() } label: { Label("登录 OSVIA 账号", systemImage: "person.crop.circle") }
            } footer: {
                Text("内容保存在 OSVIA 服务器上，只有登录同一账号的设备能看到，7 天后自动删除。")
            }
        }
        // 从登录页返回时重新判断
        .onAppear { signedIn = Account.signedIn }
    }

    // MARK: 时间线
    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if !loaded {
                        ProgressView().padding(.top, 40)
                    } else if page.items.isEmpty && uploading.isEmpty {
                        empty
                    }
                    ForEach(page.items) { d in row(d).id(d.id) }
                    ForEach(uploading, id: \.self) { n in pendingRow(n) }
                    if !err.isEmpty {
                        Text(verbatim: err).font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .center)
                    }
                    if loaded {
                        Text(verbatim: usage).font(.caption2).foregroundStyle(Brand.sub).padding(.top, 4)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await load() }
            .onChange(of: page.items.count + uploading.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom) { composer }
            .task {
                // 停在这一页时每 5 秒看一次电脑有没有发来新东西；离开页面自动停止
                await load()
                proxy.scrollTo("end", anchor: .bottom)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    if Task.isCancelled { break }
                    await load(quiet: true)
                }
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 34)).foregroundStyle(Brand.sub)
                .accessibilityHidden(true)
            Text("还没有内容").font(.headline)
            Text(verbatim: L10n.tr("电脑上用浏览器打开 OSVIA 网页版，登录同一账号，进入「互传」。") + "\n" + Account.defaultBase.replacingOccurrences(of: "https://", with: ""))
                .font(.footnote).foregroundStyle(Brand.sub).multilineTextAlignment(.center)
        }
        .padding(.top, 50).padding(.horizontal, 20)
    }

    private var usage: String {
        let f = { (n: Int64) in ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
        return L10n.tr("已用") + " \(f(page.used)) / \(f(page.max)) · \(page.days) " + L10n.tr("天后自动清理")
    }

    @ViewBuilder
    private func row(_ d: DropItem) -> some View {
        VStack(alignment: d.fromApp ? .trailing : .leading, spacing: 4) {
            Text(verbatim: meta(d)).font(.caption2).foregroundStyle(Brand.sub)
            bubble(d)
                .contextMenu { menu(d) }
        }
        .frame(maxWidth: .infinity, alignment: d.fromApp ? .trailing : .leading)
        .padding(d.fromApp ? .leading : .trailing, 40)
    }

    private func meta(_ d: DropItem) -> String {
        let who = d.fromApp ? L10n.tr("这台手机") : L10n.tr("来自电脑")
        let dev = d.device.isEmpty ? "" : " · " + d.device
        return who + dev + " · " + d.created.formatted(date: .abbreviated, time: .shortened)
    }

    @ViewBuilder
    private func bubble(_ d: DropItem) -> some View {
        let fresh = !d.fromApp && !d.seen
        if d.isImage, d.size <= 15_000_000 {
            Group {
                if let img = thumbs[d.id] {
                    Image(uiImage: img).resizable().scaledToFit()
                        .frame(maxWidth: 240, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.codeBg)
                        .frame(width: 160, height: 120)
                        .overlay(ProgressView())
                        .task { await loadThumb(d) }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Brand.mint, lineWidth: fresh ? 2 : 0))
            .onTapGesture { Task { await open(d) } }
            .accessibilityElement()
            .accessibilityLabel(L10n.tr("图片") + " " + d.name)
            .accessibilityAddTraits(.isButton)
        } else if d.isFile {
            Button { Task { await open(d) } } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon(d)).font(.system(size: 22)).foregroundStyle(Brand.mint).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: d.name).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink).lineLimit(2)
                        Text(verbatim: ByteCountFormatter.string(fromByteCount: d.size, countStyle: .file)).font(.caption).foregroundStyle(Brand.sub)
                    }
                    if opening == d.id { ProgressView().padding(.leading, 4) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Brand.codeBg)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Brand.mint, lineWidth: fresh ? 2 : 0))
            }
            .buttonStyle(.plain)
        } else {
            Group {
                if let u = d.link {
                    Link(destination: u) { Text(verbatim: d.text).underline() }
                } else {
                    Text(verbatim: d.text).textSelection(.enabled)
                }
            }
            .font(.body)
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(d.fromApp ? Brand.userBubble : Brand.codeBg)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Brand.mint, lineWidth: fresh ? 2 : 0))
        }
    }

    private func icon(_ d: DropItem) -> String {
        let m = d.mime
        if m.hasPrefix("video/") { return "film" }
        if m.hasPrefix("audio/") { return "waveform" }
        if m == "application/pdf" { return "doc.richtext" }
        if m.contains("zip") || m.contains("compressed") { return "doc.zipper" }
        if m.contains("sheet") || m.contains("excel") || m.contains("csv") { return "tablecells" }
        if m.contains("word") || m.hasPrefix("text/") { return "doc.text" }
        return "doc"
    }

    @ViewBuilder
    private func menu(_ d: DropItem) -> some View {
        if d.isFile {
            Button { Task { await open(d) } } label: { Label("预览", systemImage: "eye") }
            Button { Task { await shareFile(d) } } label: { Label("存储到「文件」或分享", systemImage: "square.and.arrow.up") }
            if d.isImage {
                Button { Task { await saveToPhotos(d) } } label: { Label("存到相册", systemImage: "photo.badge.plus") }
            }
        } else {
            Button { UIPasteboard.general.string = d.text } label: { Label("复制", systemImage: "doc.on.doc") }
            if let u = d.link { Button { UIApplication.shared.open(u) } label: { Label("打开链接", systemImage: "safari") } }
            Button { AppState.shared.page = nil; Agent.shared.start(d.text) } label: { Label("交给 AI 处理", systemImage: "sparkles") }
            Button { Task { _ = await Export.share([d.text]) } } label: { Label("分享", systemImage: "square.and.arrow.up") }
        }
        Button(role: .destructive) {
            Task {
                do { try await Drops.delete(d); page.items.removeAll { $0.id == d.id } } catch { err = error.localizedDescription }
            }
        } label: { Label("删除", systemImage: "trash") }
    }

    private func pendingRow(_ name: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(verbatim: L10n.tr("正在上传") + " · " + name).font(.footnote).foregroundStyle(Brand.sub).lineLimit(1)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Brand.codeBg)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: 输入栏
    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Menu {
                Button { pasteClipboard() } label: { Label("发送剪贴板", systemImage: "doc.on.clipboard") }
                Button { showPhotos = true } label: { Label("照片或视频", systemImage: "photo.on.rectangle") }
                Button { showFiles = true } label: { Label("文件", systemImage: "folder") }
            } label: {
                Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(Brand.ink)
                    .frame(width: 40, height: 40).background(Brand.codeBg).clipShape(Circle())
            }
            .accessibilityLabel("添加照片、文件或剪贴板")
            TextField("发给电脑的文字或链接", text: $text, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Brand.codeBg)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button { Task { await sendText() } } label: {
                Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(canSend ? Brand.mint : Brand.sub.opacity(0.4)).clipShape(Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("发送")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: 动作
    private func load(quiet: Bool = false) async {
        guard Account.signedIn else { signedIn = false; return }
        do {
            let p = try await Drops.list()
            if p.items.map(\.id) != page.items.map(\.id) || p.used != page.used || !loaded { page = p }
            loaded = true
            if !quiet { err = "" }
            if p.unread > 0 { await Drops.markSeen() }
        } catch {
            loaded = true
            if !Account.signedIn { signedIn = false } else if !quiet { err = error.localizedDescription }
        }
    }

    private func sendText() async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        text = ""
        do {
            let d = try await Drops.sendText(t)
            page.items.append(d)
            err = ""
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            text = t
            err = error.localizedDescription
        }
    }

    private func pasteClipboard() {
        let pb = UIPasteboard.general
        if let img = pb.image, let data = img.jpegData(compressionQuality: 0.9) {
            let u = Self.tempURL("截图 " + Self.stamp() + ".jpg")
            if (try? data.write(to: u)) != nil { Task { await upload(u) } }
        } else if let s = pb.string ?? pb.url?.absoluteString, !s.isEmpty {
            text = s
            Task { await sendText() }
        } else {
            err = L10n.tr("剪贴板是空的")
        }
    }

    private func sendPhotos(_ items: [PhotosPickerItem]) async {
        for it in items {
            guard let data = try? await it.loadTransferable(type: Data.self) else { continue }
            let type = it.supportedContentTypes.first ?? .jpeg
            let u: URL
            // HEIC 在 Windows 上打不开：照片统一转成 JPG
            if type.conforms(to: .image), !type.conforms(to: .gif), !type.conforms(to: .png),
               let img = UIImage(data: data), let jpg = img.jpegData(compressionQuality: 0.9) {
                u = Self.tempURL("照片 " + Self.stamp() + "-\(Int.random(in: 100...999)).jpg")
                try? jpg.write(to: u)
            } else {
                let ext = type.preferredFilenameExtension ?? "bin"
                u = Self.tempURL((type.conforms(to: .movie) ? "视频 " : "照片 ") + Self.stamp() + "-\(Int.random(in: 100...999)).\(ext)")
                try? data.write(to: u)
            }
            await upload(u)
        }
    }

    private func sendFiles(_ urls: [URL]) async {
        for src in urls.prefix(20) {
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            let dst = Self.tempURL(src.lastPathComponent)
            try? FileManager.default.removeItem(at: dst)
            do { try FileManager.default.copyItem(at: src, to: dst) } catch { err = error.localizedDescription; continue }
            await upload(dst)
        }
    }

    private func upload(_ u: URL) async {
        let name = u.lastPathComponent
        uploading.append(name)
        defer {
            if let i = uploading.firstIndex(of: name) { uploading.remove(at: i) }
            try? FileManager.default.removeItem(at: u)
        }
        do {
            let d = try await Drops.sendFile(u)
            if d.isImage, let img = UIImage(contentsOfFile: u.path) { thumbs[d.id] = Self.shrink(img) }
            page.items.append(d)
            page.used += d.size
            err = ""
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            err = name + "：" + error.localizedDescription
        }
    }

    private func loadThumb(_ d: DropItem) async {
        guard thumbs[d.id] == nil, let u = try? await Drops.download(d), let img = UIImage(contentsOfFile: u.path) else { return }
        thumbs[d.id] = Self.shrink(img)
    }

    private func open(_ d: DropItem) async {
        opening = d.id
        defer { opening = nil }
        do { preview = try await Drops.download(d) } catch { err = error.localizedDescription }
    }

    private func shareFile(_ d: DropItem) async {
        opening = d.id
        defer { opening = nil }
        do {
            let u = try await Drops.download(d)
            _ = await Export.share([u])
        } catch { err = error.localizedDescription }
    }

    private func saveToPhotos(_ d: DropItem) async {
        do {
            let u = try await Drops.download(d)
            guard let img = UIImage(contentsOfFile: u.path) else { return }
            UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch { err = error.localizedDescription }
    }

    private static func shrink(_ img: UIImage) -> UIImage {
        let maxSide: CGFloat = 720
        let s = max(img.size.width, img.size.height)
        guard s > maxSide else { return img }
        let k = maxSide / s
        let size = CGSize(width: img.size.width * k, height: img.size.height * k)
        return UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    static func tempURL(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DropsOut", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
    }
}

// 对话里的「发到电脑」：文字或文件放进互传，结果用一个小提示告诉用户
@MainActor
enum DropsQuick {
    static func send(text: String? = nil, file: URL? = nil) {
        send(text: text, files: file.map { [$0] } ?? [])
    }

    static func send(text: String? = nil, files: [URL], done: (@MainActor () -> Void)? = nil) {
        Task {
            do {
                if let text, !text.isEmpty { _ = try await Drops.sendText(text) }
                for (i, f) in files.enumerated() {
                    if files.count > 1 { Toast.shared.show(L10n.tr("正在发送") + " \(i + 1)/\(files.count)") }
                    _ = try await Drops.sendFile(f)
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                done?()
                Toast.shared.show(L10n.tr("已发到电脑 · 网页版「互传」"))
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                Toast.shared.show(error.localizedDescription)
            }
        }
    }
}

@MainActor
final class Toast: ObservableObject {
    static let shared = Toast()
    @Published var text = ""
    func show(_ s: String) {
        text = s
        UIAccessibility.post(notification: .announcement, argument: s)
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if text == s { text = "" }
        }
    }
}

struct ToastOverlay: View {
    @ObservedObject var t = Toast.shared
    var body: some View {
        VStack {
            if !t.text.isEmpty { bubble }
        }
        .animation(.spring(duration: 0.3), value: t.text)
    }

    private var bubble: some View {
        Text(verbatim: t.text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
            .allowsHitTesting(false)
    }
}
