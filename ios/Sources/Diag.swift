import SwiftUI
import MetricKit
import Darwin

// 崩溃现场：Swift 运行时陷阱（SIGTRAP）等信号发生时，把调用栈（含函数名）直接写进文件。
// 信号处理函数里只做最基本的写文件，写完恢复默认处理并重新抛出，让系统照常生成崩溃报告。
private var crashFD: Int32 = -1
private let crashFrames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 64)
private let crashHead = UnsafeMutablePointer<UInt8>.allocate(capacity: 8)

// 信号处理函数里不能分配内存（崩在 malloc 里时会死锁），所以头部用预先分配好的缓冲区。
private func crashHandler(_ sig: Int32) {
    if crashFD >= 0 {
        write(crashFD, "\n=== SIGNAL ", 12)
        crashHead[0] = UInt8(48 + (sig / 10) % 10)
        crashHead[1] = UInt8(48 + sig % 10)
        crashHead[2] = 10
        write(crashFD, crashHead, 3)
        let n = backtrace(crashFrames, 64)
        backtrace_symbols_fd(crashFrames, n, crashFD)
        fsync(crashFD)
    }
    signal(sig, SIG_DFL)
    raise(sig)
}

// Objective-C 异常：信号处理函数里拿不到原因，这里把名字、原因和调用栈写下来
private func crashException(_ e: NSException) {
    guard crashFD >= 0 else { return }
    let t = "\n=== EXCEPTION \(e.name.rawValue)\n\(e.reason ?? "")\n" + e.callStackSymbols.prefix(40).joined(separator: "\n") + "\n"
    let d = Array(t.utf8)
    _ = d.withUnsafeBufferPointer { write(crashFD, $0.baseAddress, $0.count) }
    fsync(crashFD)
}

// MARK: 诊断：记录关键步骤（崩溃后能看到最后做了什么）+ 接收系统的崩溃报告（MetricKit，次日送达）
enum Diag {
    private static let queue = DispatchQueue(label: "osvia.diag")
    private static var fileURL: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return d.appendingPathComponent("diag.log")
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    // 记一条。直接追加到文件，进程崩溃了也已经落盘
    static func mark(_ s: String) {
        let line = stamp.string(from: Date()) + " " + s + "\n"
        // 同步写：紧接着崩溃时，最后一条记录也已经落盘
        queue.sync {
            let u = fileURL
            if let h = try? FileHandle(forWritingTo: u) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                try? h.close()
            } else {
                try? Data(line.utf8).write(to: u)
            }
        }
    }

    static func tail(_ n: Int = 40) -> String {
        queue.sync {
            guard let t = try? String(contentsOf: fileURL, encoding: .utf8) else { return "" }
            return t.split(separator: "\n").suffix(n).joined(separator: "\n")
        }
    }

    // 上一次是不是在前台异常结束（崩溃或被系统杀掉）：启动时看标记
    private static let activeKey = "diag.active"
    static var lastAbnormal: String { UserDefaults.standard.string(forKey: "diag.abnormal") ?? "" }

    private static var traceURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("crash-trace.txt")
    }

    // 上一次崩溃留下的调用栈（没有就是空串）
    static func trace() -> String {
        guard let d = try? Data(contentsOf: traceURL), !d.isEmpty else { return "" }
        return String(String(decoding: d, as: UTF8.self).suffix(6000))
    }

    private static func installCrashHandler() {
        let u = traceURL
        // 保留上一次的现场，满 20KB 就重新开始
        if let a = try? FileManager.default.attributesOfItem(atPath: u.path), (a[.size] as? Int ?? 0) > 20_000 { try? FileManager.default.removeItem(at: u) }
        crashFD = open(u.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        // 备用栈：栈溢出导致的崩溃也能走到处理函数
        let size = 64 * 1024
        var ss = stack_t(ss_sp: UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16), ss_size: size, ss_flags: 0)
        sigaltstack(&ss, nil)
        for sg in [SIGTRAP, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE] {
            var act = sigaction()
            act.__sigaction_u.__sa_handler = crashHandler
            act.sa_flags = SA_ONSTACK
            sigemptyset(&act.sa_mask)
            sigaction(sg, &act, nil)
        }
        NSSetUncaughtExceptionHandler(crashException)
    }

    // 把标准错误输出存进文件：Swift 的 fatalError、数组越界、CheckedContinuation 重复 resume 等
    // 崩溃原因都是写到这里的，不存下来就永远看不到。每次启动把上一次的挪到 stderr-prev.log。
    private static func captureStderr(abnormal: Bool) {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let cur = d.appendingPathComponent("stderr.log")
        let prev = d.appendingPathComponent("stderr-prev.log")
        let keep = d.appendingPathComponent("crash-stderr.txt")
        let fm = FileManager.default
        try? fm.removeItem(at: prev)
        if fm.fileExists(atPath: cur.path) { try? fm.moveItem(at: cur, to: prev) }
        // 上次异常退出：把它的错误输出留下来，直到用户复制或忽略
        if abnormal, let data = try? Data(contentsOf: prev), !data.isEmpty {
            try? Data(data.suffix(8000)).write(to: keep)
        }
        // 接着调试器（Xcode）运行时保留控制台输出，不重定向
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        if sysctl(&mib, 4, &info, &size, nil, 0) == 0, (info.kp_proc.p_flag & P_TRACED) != 0 { return }
        let fd = open(cur.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        if fd >= 0 {
            dup2(fd, 2)
            close(fd)
        }
    }

    // 上一次异常退出时的错误输出（没有就是空串）
    static func stderrTail() -> String {
        let keep = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("crash-stderr.txt")
        guard let d = try? Data(contentsOf: keep), !d.isEmpty else { return "" }
        return String(String(decoding: d, as: UTF8.self).suffix(2500))
    }

    // 全新安装时 Application Support 目录还不存在：日志和崩溃现场文件都建不出来，第一次崩溃就什么线索也没有。启动第一件事先把目录建好。
    private static func ensureDir() {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    }

    // 有没有值得看的线索：崩溃现场、异常退出记录、系统崩溃报告
    static var hasLead: Bool { !trace().isEmpty || !lastAbnormal.isEmpty || !reports().isEmpty || !stderrTail().isEmpty }

    // 看过了（或已复制发给开发者）：清掉线索，横幅不再出现
    static func acknowledge() {
        UserDefaults.standard.removeObject(forKey: "diag.abnormal")
        if crashFD >= 0 { ftruncate(crashFD, 0) }
        try? FileManager.default.removeItem(at: traceURL)
        crashFD = open(traceURL.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        for u in reports() { try? FileManager.default.removeItem(at: u) }
        try? FileManager.default.removeItem(at: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("crash-stderr.txt"))
        SafetyState.shared.refresh()
    }

    // 整份诊断文字，一键复制用
    static func report() -> String {
        var s = "OSVIA 诊断（\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")，构建 \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")，\(ProcessInfo.processInfo.operatingSystemVersionString)，内存 \(ProcessInfo.processInfo.physicalMemory >> 30) GB）\n"
        let t = trace()
        if !t.isEmpty { s += "\n崩溃现场：\n" + t + "\n" }
        let er = stderrTail()
        if !er.isEmpty { s += "\n上次异常退出时的错误输出：\n" + er + "\n" }
        let a = lastAbnormal
        if !a.isEmpty { s += "\n" + a + "\n" }
        for r in reports().prefix(2) { s += "\n系统崩溃报告 " + r.lastPathComponent + "\n" + summary(r) }
        s += "\n最近记录：\n" + tail(60)
        return s
    }

    static func launch() {
        ensureDir()
        let ud = UserDefaults.standard
        #if targetEnvironment(simulator)
        // 云端界面测试反复启动 / 终止应用，会把它们记成「异常退出」，弹出横幅甚至进入安全模式，干扰测试。只在模拟器里认这个开关
        if ProcessInfo.processInfo.environment["OSVIA_CLEAN_START"] == "1" {
            ud.set(false, forKey: activeKey)
            ud.removeObject(forKey: "diag.abnormal")
            ud.set(0, forKey: "safety.crashes")
        }
        #endif
        let abnormal = ud.bool(forKey: activeKey)
        if abnormal {
            let t = tail(14)
            ud.set(stamp.string(from: Date()) + " 上次在前台异常结束，最后的记录：\n" + t, forKey: "diag.abnormal")
        }
        captureStderr(abnormal: abnormal)
        installCrashHandler()
        ud.set(false, forKey: activeKey)
        trimLog()
        mark("—— 启动 v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"))
        Safety.launch(abnormal: abnormal)
        MXMetricManager.shared.add(Subscriber.shared)
        // 用户从多任务界面划掉 App 属于正常退出，不要下次启动报「异常退出」
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            UserDefaults.standard.set(false, forKey: Diag.activeKey)
            Diag.mark("正常退出")
        }
    }

    static func phase(active: Bool) {
        UserDefaults.standard.set(active, forKey: activeKey)
        mark((active ? "回到前台" : "进入后台") + "，内存余量 \(Safety.availableBytes() >> 20) MB")
        if active { Safety.foreground() } else { Safety.background() }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: "diag.abnormal")
        queue.sync { try? FileManager.default.removeItem(at: fileURL) }
        if crashFD >= 0 { ftruncate(crashFD, 0) }
        try? FileManager.default.removeItem(at: traceURL)
        crashFD = open(traceURL.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        for u in reports() { try? FileManager.default.removeItem(at: u) }
        SafetyState.shared.refresh()
    }

    private static func trimLog() {
        queue.sync {
            guard let t = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
            let lines = t.split(separator: "\n")
            if lines.count > 400 { try? lines.suffix(200).joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8) }
        }
    }

    // 系统送来的崩溃报告
    static func reports() -> [URL] {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let all = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix("crash-") && $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    // 把崩溃报告里最有用的部分提出来：异常类型、信号、终止原因、调用栈前几帧
    static func summary(_ u: URL) -> String {
        guard let d = try? Data(contentsOf: u), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return "" }
        var out = ""
        for (i, c) in ((j["crashDiagnostics"] as? [[String: Any]]) ?? []).prefix(2).enumerated() {
            if let m = c["diagnosticMetaData"] as? [String: Any] {
                out += "崩溃 \(i + 1)：" + ["exceptionType", "signal", "terminationReason", "appVersion", "osVersion"].compactMap { k in m[k].map { "\(k)=\($0)" } }.joined(separator: "，") + "\n"
            }
            if let tree = c["callStackTree"] as? [String: Any], let stacks = tree["callStacks"] as? [[String: Any]] {
                for st in stacks where (st["threadAttributed"] as? Bool) == true {
                    var frames: [String] = []
                    var cur = (st["callStackRootFrames"] as? [[String: Any]])?.first
                    while let f = cur, frames.count < 14 {
                        let name = (f["symbolName"] as? String) ?? "\(f["binaryName"] ?? "?")+\(f["offsetIntoBinaryTextSegment"] ?? "")"
                        frames.append(name)
                        cur = (f["subFrames"] as? [[String: Any]])?.first
                    }
                    out += frames.joined(separator: "\n") + "\n"
                }
            }
        }
        return out
    }

    final class Subscriber: NSObject, MXMetricManagerSubscriber {
        static let shared = Subscriber()
        func didReceive(_ payloads: [MXDiagnosticPayload]) {
            let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            for p in payloads where !(p.crashDiagnostics ?? []).isEmpty {
                let f = DateFormatter()
                f.dateFormat = "yyyyMMdd-HHmmss"
                try? p.jsonRepresentation().write(to: d.appendingPathComponent("crash-" + f.string(from: p.timeStampEnd) + ".json"))
            }
        }
    }
}

// MARK: 设置里的「诊断」页：上次异常退出的线索、系统崩溃报告、最近记录
struct DiagView: View {
    @State private var abnormal = Diag.lastAbnormal
    @State private var reports: [URL] = Diag.reports()
    @State private var log = Diag.tail(60)
    @State private var trace = Diag.trace()

    private var all: String { Diag.report() }

    var body: some View {
        List {
            Section {
                Text("遇到闪退或异常时，这里会留下线索。点「复制全部」发给开发者，就能快速定位问题。系统的崩溃报告通常在崩溃后一天内送达。")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button { UIPasteboard.general.string = all } label: { Label("复制全部", systemImage: "doc.on.doc") }
                Button(role: .destructive) {
                    Diag.clear()
                    abnormal = ""
                    reports = []
                    log = ""
                    trace = ""
                } label: { Label("清除记录", systemImage: "trash") }
            }
            if !trace.isEmpty {
                Section("崩溃现场") {
                    Text(verbatim: trace).fontSz(10.5, design: .monospaced).textSelection(.enabled)
                }
            }
            if !abnormal.isEmpty {
                Section("上次异常退出") {
                    Text(verbatim: abnormal).fontSz(12, design: .monospaced).textSelection(.enabled)
                }
            }
            ForEach(reports, id: \.self) { r in
                Section(r.lastPathComponent) {
                    Text(verbatim: Diag.summary(r)).fontSz(12, design: .monospaced).textSelection(.enabled)
                }
            }
            Section("最近记录") {
                Text(verbatim: log.isEmpty ? "（没有记录）" : log).fontSz(11.5, design: .monospaced).textSelection(.enabled)
            }
        }
        .navigationTitle("诊断")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            abnormal = Diag.lastAbnormal
            reports = Diag.reports()
            log = Diag.tail(60)
            trace = Diag.trace()
        }
    }
}
