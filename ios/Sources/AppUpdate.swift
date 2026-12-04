import SwiftUI
import UIKit

// 侧载版的「检查更新」：直接读 SideStore 用的源文件，对比当前版本，告诉你有没有新版、源能不能连上。
// 应用自己不能安装更新，安装仍在 SideStore 里点「更新」；这里只是让你一眼看清状态，并在有新版时提醒一次。
enum AppUpdate {
    struct Latest: Equatable {
        var version: String
        var build: Int
        var date: String
        var notes: String
    }

    struct Probe: Identifiable {
        let id = UUID()
        let name: String
        let ok: Bool
        let ms: Int
        let note: String
        let latest: Latest?
    }

    // SideStore 里添加的源就是这个地址
    static let sourceURL = "https://raw.githubusercontent.com/TSTZ-M/OSVIA/main/OSVIA-source.json"
    // 备用地址只用来测连通性：jsDelivr 的分支文件会缓存一段时间，版本以各地址里最新的为准
    // SideStore 官方支持的链接：sidestore://source?url=… 一点就把源加进去（不用手敲地址，也就不会填错）
    static var addSourceLink: URL? {
        var c = URLComponents()
        c.scheme = "sidestore"
        c.host = "source"
        c.queryItems = [URLQueryItem(name: "url", value: sourceURL)]
        return c.url
    }

    static let probes: [(name: String, url: String)] = [
        ("GitHub", sourceURL),
        ("jsDelivr", "https://testingcf.jsdelivr.net/gh/TSTZ-M/OSVIA@main/OSVIA-source.json"),
    ]

    static var installedVersion: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "" }
    static var installedBuild: Int { Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "") ?? 0 }

    static func parse(_ d: Data) -> Latest? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let app = (o["apps"] as? [[String: Any]])?.first else { return nil }
        let v0 = (app["versions"] as? [[String: Any]])?.first
        let ver = (v0?["version"] as? String) ?? (app["version"] as? String) ?? ""
        let build = Int((v0?["buildVersion"] as? String) ?? "") ?? Int(ver.split(separator: ".").last ?? "") ?? 0
        guard !ver.isEmpty else { return nil }
        return Latest(version: ver,
                      build: build,
                      date: (v0?["date"] as? String) ?? (app["versionDate"] as? String) ?? "",
                      notes: (v0?["localizedDescription"] as? String) ?? (app["versionDescription"] as? String) ?? "")
    }

    private static func probe(_ name: String, _ urlString: String) async -> Probe {
        guard let u = URL(string: urlString) else { return Probe(name: name, ok: false, ms: 0, note: "地址无效", latest: nil) }
        var req = URLRequest(url: u, timeoutInterval: 12)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let t0 = Date()
        func ms() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { return Probe(name: name, ok: false, ms: ms(), note: "HTTP \(code)", latest: nil) }
            guard let l = parse(d) else { return Probe(name: name, ok: false, ms: ms(), note: "内容无法识别", latest: nil) }
            return Probe(name: name, ok: true, ms: ms(), note: "", latest: l)
        } catch {
            return Probe(name: name, ok: false, ms: ms(), note: (error as NSError).code == NSURLErrorTimedOut ? "超时" : error.localizedDescription, latest: nil)
        }
    }

    // 所有地址一起探测，取其中最新的一版
    static func check() async -> (latest: Latest?, probes: [Probe]) {
        var out: [Probe] = []
        await withTaskGroup(of: (Int, Probe).self) { g in
            for (i, p) in probes.enumerated() { g.addTask { (i, await probe(p.name, p.url)) } }
            var tmp: [(Int, Probe)] = []
            for await r in g { tmp.append(r) }
            out = tmp.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        let best = out.compactMap(\.latest).max { $0.build < $1.build }
        return (best, out)
    }

    // 只有 CI 打出来的安装包 build 号才是运行序号；Xcode / 模拟器构建固定是 1，不拿来比较（也不弹提醒、不干扰自动化测试）
    static var isRelease: Bool { installedBuild > 1 }

    static func isNewer(_ l: Latest?) -> Bool { isRelease && (l?.build ?? 0) > installedBuild }

    // 启动时每 6 小时静默查一次；有新版就提醒一次（同一个版本只提醒一次）。上架版没有 SideStore，不查
    static func autoCheck() async {
        guard !Flavor.appStore, isRelease else { return }
        let d = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        guard now - d.double(forKey: "update.lastCheck") > 6 * 3600 else { return }
        d.set(now, forKey: "update.lastCheck")
        let r = await check()
        guard let l = r.latest, isNewer(l), d.integer(forKey: "update.notified") != l.build else { return }
        d.set(l.build, forKey: "update.notified")
        Sys.notify(id: "app.update", title: L10n.f("OSVIA 有新版本 {}", l.version),
                   body: "打开 SideStore，在「我的 App」里点 OSVIA 的「更新」。", at: Date().addingTimeInterval(2), sound: false)
    }
}

struct UpdatePage: View {
    @State private var running = true
    @State private var latest: AppUpdate.Latest?
    @State private var probes: [AppUpdate.Probe] = []
    @State private var copied = false

    private var newer: Bool { AppUpdate.isNewer(latest) }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("当前版本")
                    Spacer()
                    Text(verbatim: "\(AppUpdate.installedVersion)（\(AppUpdate.installedBuild)）").foregroundStyle(Brand.sub)
                }
                HStack {
                    Text("最新版本")
                    Spacer()
                    if running {
                        ProgressView()
                    } else if let l = latest {
                        Text(verbatim: "\(l.version)（\(l.build)）").foregroundStyle(newer ? Brand.mint : Brand.sub)
                    } else {
                        Text("没连上").foregroundStyle(.orange)
                    }
                }
                if !running, latest != nil {
                    Label {
                        Text(verbatim: L10n.tr(newer ? "有新版本。到 SideStore 的「我的 App」里点「更新」。" : "已是最新版本。"))
                    } icon: {
                        Image(systemName: newer ? "arrow.down.circle.fill" : "checkmark.circle.fill").foregroundStyle(newer ? Brand.mint : .green)
                    }
                    .font(.subheadline)
                }
                if let l = latest, newer, !l.notes.isEmpty {
                    Text(verbatim: l.notes).font(.footnote).foregroundStyle(Brand.sub)
                }
            }

            if !probes.isEmpty {
                Section {
                    ForEach(probes) { p in
                        HStack(spacing: 10) {
                            Image(systemName: p.ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(p.ok ? .green : .red)
                            Text(verbatim: p.name)
                            Spacer()
                            Text(verbatim: p.ok ? "\(p.ms) ms" : L10n.tr(p.note)).font(.footnote).foregroundStyle(Brand.sub).lineLimit(1)
                        }
                    }
                } header: {
                    Text("源的连通性")
                } footer: {
                    Text("SideStore 用 GitHub 这个地址读取更新。如果它连不上，SideStore 会一直显示旧版本；换个网络，或开着代理再在 SideStore 里下拉刷新「源」。")
                }
            }

            Section {
                Button {
                    UIPasteboard.general.string = AppUpdate.sourceURL
                    copied = true
                } label: {
                    Label(copied ? "已复制" : "复制源地址", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                if let u = AppUpdate.addSourceLink {
                    Link(destination: u) { Label("一键添加到 SideStore", systemImage: "plus.app") }
                }
                if let u = URL(string: "sidestore://") {
                    Link(destination: u) { Label("打开 SideStore", systemImage: "arrow.up.forward.app") }
                }
                Button { Task { await run() } } label: { Label("重新检查", systemImage: "arrow.clockwise") }.disabled(running)
            } footer: {
                Text("SideStore 不会自动安装更新：打开 SideStore →「源」下拉刷新 →「我的 App」点 OSVIA 的「更新」。如果 OSVIA 是用 Xcode 或导入 IPA 装的，SideStore 不认它来自这个源，需要从源里重新安装一次。")
            }
        }
        .navigationTitle("检查更新")
        .navigationBarTitleDisplayMode(.inline)
        .task { await run() }
    }

    private func run() async {
        running = true
        let r = await AppUpdate.check()
        latest = r.latest
        probes = r.probes
        running = false
    }
}
