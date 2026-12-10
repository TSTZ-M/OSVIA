import SwiftUI
import UIKit
import UserNotifications

// 通知：前台照常弹出；点一下直接打开对应内容（邮件打开那一封，任务/提醒打开全文），长按可稍后再提醒。
struct NotifItem {
    let key: String     // 原始通知编号：决定打开什么（稍后提醒会沿用它）
    let title: String
    let body: String
    let date: Date

    var isMail: Bool { key.hasPrefix("mail.") }

    // mail.<账号>.<uid> → 邮件列表里的行号
    var mailRow: Int? {
        let p = key.split(separator: ".")
        guard p.count == 3, let acct = Int(p[1]), let uid = Int(p[2]) else { return nil }
        return DB.shared.rows("SELECT id FROM mail_triage WHERE acct=? AND uid=? ORDER BY validity DESC LIMIT 1", [acct, uid]).first?.i("id")
    }

    // 旧通知里只带了前 160 字：定时任务的完整内容还在库里就用完整的
    var fullBody: String {
        guard key.hasPrefix("task-"), let id = Int(key.dropFirst(5)),
              let r = DB.shared.rows("SELECT result FROM task WHERE id=?", [id]).first else { return body }
        let res = r.s("result")
        return res.count > body.count && res.hasPrefix(String(body.prefix(40))) ? res : body
    }
}

// 权限请求同一时间只能有一个：并发的第二个会直接返回「未同意」，那条通知就丢了。这里统一排队，有结果后一起回调
final class NotifPermission: @unchecked Sendable {
    static let shared = NotifPermission()
    private let queue = DispatchQueue(label: "osvia.notif.permission")
    private var waiting: [(Bool) -> Void] = []

    func request(_ done: @escaping (Bool) -> Void) {
        queue.async {
            self.waiting.append(done)
            guard self.waiting.count == 1 else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                self.queue.async {
                    let all = self.waiting
                    self.waiting = []
                    all.forEach { $0(ok) }
                }
            }
        }
    }
}

final class NotifDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotifDelegate()
    static let category = "osvia.later"
    private static let snooze10 = "osvia.snooze10"
    private static let snooze60 = "osvia.snooze60"

    // 长按通知出现的两个按钮；标题跟随应用语言，所以每次回到前台都重新登记
    static func registerActions() {
        let a = UNNotificationAction(identifier: snooze10, title: L10n.tr("10 分钟后再提醒"), options: [])
        let b = UNNotificationAction(identifier: snooze60, title: L10n.tr("1 小时后再提醒"), options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [a, b], intentIdentifiers: [], options: [])
        ])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let n = response.notification
        let c = n.request.content
        let item = NotifItem(key: c.userInfo["origin"] as? String ?? n.request.identifier, title: c.title,
                             body: c.userInfo["full"] as? String ?? c.body, date: n.date)
        let action = response.actionIdentifier
        Task { @MainActor in
            switch action {
            case Self.snooze10: NotifRouter.snooze(item, at: Date().addingTimeInterval(600))
            case Self.snooze60: NotifRouter.snooze(item, at: Date().addingTimeInterval(3600))
            case UNNotificationDefaultActionIdentifier: NotifRouter.open(item)
            default: break
            }
            completionHandler()
        }
    }
}

// 用 UIKit 弹在最上层页面之上：无论当时开着设置、邮件还是别的弹窗都能打开，也不会打断没写完的内容
@MainActor
enum NotifRouter {
    private static weak var shown: UIViewController?
    private static var shownKey = ""

    private static var root: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return nil }
        return (scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first)?.rootViewController
    }

    static func snooze(_ item: NotifItem, at d: Date) {
        Sys.notify(id: "remind-snooze-" + UUID().uuidString, title: item.title, body: String(item.body.prefix(160)),
                   at: d, full: item.body, origin: item.key)
    }

    static func open(_ item: NotifItem, tries: Int = 0) {
        var top = root
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        // 冷启动时窗口还没建好，或正在转场、停在系统弹窗上：稍等再弹
        guard UIApplication.shared.applicationState != .background, let top, top.view.window != nil,
              !top.isBeingPresented, !top.isBeingDismissed, !(top is UIAlertController) else {
            guard tries < 100 else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 150_000_000)
                open(item, tries: tries + 1)
            }
            return
        }
        if shownKey == item.key, shown?.presentingViewController != nil { return }
        hideKeyboard()
        let host = UIHostingController(rootView: NotifSheet(item: item)
            .environment(\.isPageRoot, true)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .tint(Brand.accent))
        host.overrideUserInterfaceStyle = AppTheme.style(UserDefaults.standard.integer(forKey: "appearance"))
        // 半透明的弹窗底会让文字落在后面的对话内容上，读起来费劲：用不透明底色
        host.view.backgroundColor = .systemBackground
        if !item.isMail { host.sheetPresentationController?.detents = [.medium(), .large()] }
        host.sheetPresentationController?.prefersGrabberVisible = true
        shown = host
        shownKey = item.key
        top.present(host, animated: true)
    }

    // 关掉所有弹窗回到对话页
    static func backToChat() {
        AppState.shared.drawer = false
        AppState.shared.page = nil
        AppState.shared.tool = nil
        root?.dismiss(animated: true)
    }

    // 打开某个功能页：已有别的弹窗时先收掉，否则系统会直接忽略新的弹出
    static func show(_ page: AppPage) {
        Diag.mark("打开页面 \(page.rawValue)：已有弹窗=\(root?.presentedViewController != nil)，窗口=\(root != nil)")
        guard root?.presentedViewController != nil else {
            AppState.shared.drawer = false
            AppState.shared.page = page
            return
        }
        backToChat()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            AppState.shared.page = page
        }
    }
}

struct NotifSheet: View {
    let item: NotifItem

    var body: some View {
        if item.isMail {
            NavigationStack {
                if let id = item.mailRow {
                    MailDetailView(id: id, onChange: {})
                } else {
                    MailView()
                }
            }
        } else {
            NotifDetail(item: item)
        }
    }
}

struct NotifDetail: View {
    let item: NotifItem
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dts
    @State private var done = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: item.title).font(.title3.weight(.semibold)).foregroundStyle(Brand.ink)
                    Text(verbatim: Stamp.full(item.date)).font(.footnote).foregroundStyle(Brand.sub)
                    MarkdownText(text: item.fullBody)
                    if !done.isEmpty {
                        Label { Text(verbatim: done) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint) }
                            .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .safeAreaBar(edge: .bottom) {
                let layout = dts.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Menu {
                        Button("10 分钟后") { later(Date().addingTimeInterval(600)) }
                        Button("1 小时后") { later(Date().addingTimeInterval(3600)) }
                        Button("明天早上 9 点") { later(tomorrow9) }
                    } label: {
                        Label("稍后提醒", systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    Button {
                        NotifRouter.backToChat()
                        Agent.shared.seed(item.title, item.fullBody)
                    } label: {
                        Label("继续聊", systemImage: "bubble.left").frame(maxWidth: .infinity)
                            .foregroundStyle(Brand.onAccent)   // 深色模式下按钮底色近白，字要反色
                    }
                    .buttonStyle(.glassProminent)
                }
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle("通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        UIPasteboard.general.string = item.title + "\n" + item.fullBody
                        done = L10n.tr("已拷贝")
                    } label: { Image(systemName: "doc.on.doc") }
                    .accessibilityLabel("拷贝")
                    Button { NotifRouter.show(.tasks) } label: { Image(systemName: "checklist") }
                        .accessibilityLabel("全部任务")
                }
            }
        }
    }

    private var tomorrow9: Date {
        let cal = Calendar.current
        let d = cal.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400)
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: d) ?? d
    }

    private func later(_ d: Date) {
        NotifRouter.snooze(item, at: d)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        done = L10n.f("好的，{} 再提醒你", Sys.friendly(d))
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            dismiss()
        }
    }
}

// 时间戳：侧栏对话列表、聊天时间分隔、通知详情共用
enum Stamp {
    private static func make(_ d: Date, zh: String, template: String) -> String {
        let f = DateFormatter()
        f.locale = L10n.locale
        if L10n.code == "zh-Hans" || L10n.code == "zh-Hant" { f.dateFormat = zh } else { f.setLocalizedDateFormatFromTemplate(template) }
        return f.string(from: d)
    }

    private static func time(_ d: Date) -> String { make(d, zh: "HH:mm", template: "jm") }

    private static func daysAgo(_ d: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 0
    }

    private static func sameYear(_ d: Date) -> Bool { Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) }

    // 列表右侧的短时间。dayShown：这一行已经在「昨天」分组下，不用再写一遍
    static func short(_ d: Date, dayShown: Bool = false) -> String {
        switch daysAgo(d) {
        case ...0: return time(d)
        case 1: return dayShown ? time(d) : L10n.tr("昨天") + " " + time(d)
        case 2...6: return make(d, zh: "EEE", template: "EEE") + " " + time(d)
        default: return sameYear(d) ? make(d, zh: "M月d日", template: "MMMd") : make(d, zh: "yyyy/M/d", template: "yMd")
        }
    }

    static func full(_ d: Date) -> String {
        switch daysAgo(d) {
        case 0: return L10n.tr("今天") + " " + time(d)
        case 1: return L10n.tr("昨天") + " " + time(d)
        default:
            let day = sameYear(d) ? make(d, zh: "M月d日 EEE", template: "MMMd EEE") : make(d, zh: "yyyy年M月d日", template: "yMMMd")
            return day + " " + time(d)
        }
    }
}

// 还没发出的提醒通知（稍后提醒、快捷指令和脚本排的提醒）。任务、闹钟、邮件各有自己的列表，不在这里
struct PendingNotif: Identifiable {
    let id: String
    let text: String
    let date: Date?
    let repeats: Bool

    var when: String { date.map { (repeats ? L10n.tr("重复") + " · " : "") + Sys.friendly($0) } ?? "" }

    static func all() async -> [PendingNotif] {
        let reqs = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return reqs.compactMap { r -> PendingNotif? in
            if ["task-", "alarm-", "mail."].contains(where: { r.identifier.hasPrefix($0) }) { return nil }
            let next = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
                ?? (r.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
            return PendingNotif(id: r.identifier, text: r.content.body.isEmpty ? r.content.title : r.content.body,
                                date: next, repeats: r.trigger?.repeats ?? false)
        }
        .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    static func cancel(_ id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        Bark.cancel(id)
    }
}
