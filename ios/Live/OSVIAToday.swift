import WidgetKit
import SwiftUI
import EventKit
import AppIntents

// 「今日」小组件：今天剩下的日程 + 到期 / 逾期的提醒事项，直接读系统日历和提醒事项（EventKit），
// 不依赖应用里的数据库，所以侧载版和上架版都能用。提醒事项可以在小组件上点圆圈直接勾掉。
// 日历 / 提醒权限在应用里授予（osvia://allow）；没有权限时显示引导，不会空白。

struct TodayItem: Hashable, Identifiable {
    enum Kind: Hashable { case event, reminder }
    let id: String
    let kind: Kind
    let title: String
    let time: Date?
    let allDay: Bool
    let overdue: Bool
}

struct TodayEntry: TimelineEntry {
    let date: Date
    let items: [TodayItem]
    let access: Bool

    // Smart Stack：一小时内有安排时更容易被排到前面
    var relevance: TimelineEntryRelevance? {
        let soon = items.contains { i in
            guard let t = i.time, !i.allDay else { return i.overdue }
            return t.timeIntervalSince(date) < 3600 && t.timeIntervalSince(date) > -1800
        }
        return TimelineEntryRelevance(score: soon ? 10 : 1, duration: 3600)
    }
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { Self.sample }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        if context.isPreview { completion(Self.sample); return }
        Task { completion(await Self.load()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        Task {
            let e = await Self.load()
            // 下一次刷新：下一件事开始前，最晚 30 分钟后；至少 5 分钟，避免频繁唤醒
            let soonest = e.items.compactMap { $0.allDay || $0.overdue ? nil : $0.time }.filter { $0 > e.date }.min()
            let next = min(soonest ?? .distantFuture, e.date.addingTimeInterval(1800))
            completion(Timeline(entries: [e], policy: .after(max(next, e.date.addingTimeInterval(300)))))
        }
    }

    static var sample: TodayEntry {
        let now = Date()
        return TodayEntry(date: now, items: [
            TodayItem(id: "1", kind: .event, title: "OSVIA", time: now.addingTimeInterval(1800), allDay: false, overdue: false),
            TodayItem(id: "2", kind: .reminder, title: "OSVIA", time: now.addingTimeInterval(7200), allDay: false, overdue: false),
            TodayItem(id: "3", kind: .event, title: "OSVIA", time: now.addingTimeInterval(14400), allDay: false, overdue: false),
        ], access: true)
    }

    static func load(now: Date = Date()) async -> TodayEntry {
        let store = EKEventStore()
        let cal = Calendar.current
        let endOfDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        var items: [TodayItem] = []
        var access = false

        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            access = true
            let p = store.predicateForEvents(withStart: now, end: endOfDay, calendars: nil)
            for e in store.events(matching: p) where e.status != .canceled {
                items.append(TodayItem(
                    id: "e-" + (e.eventIdentifier ?? UUID().uuidString), kind: .event,
                    title: e.title ?? "", time: e.startDate, allDay: e.isAllDay, overdue: false))
            }
        }

        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
            access = true
            let p = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: endOfDay, calendars: nil)
            let rs: [EKReminder] = await withCheckedContinuation { c in
                store.fetchReminders(matching: p) { c.resume(returning: $0 ?? []) }
            }
            for r in rs {
                let comps = r.dueDateComponents
                let due = comps.flatMap { cal.date(from: $0) }
                let hasTime = comps?.hour != nil
                items.append(TodayItem(
                    id: "r-" + r.calendarItemIdentifier, kind: .reminder,
                    title: r.title ?? "", time: due, allDay: due != nil && !hasTime,
                    overdue: due.map { $0 < (hasTime ? now : cal.startOfDay(for: now)) } ?? false))
            }
        }

        // 逾期的在最前，其次全天，再按时间
        items.sort {
            if $0.overdue != $1.overdue { return $0.overdue }
            if $0.allDay != $1.allDay { return $0.allDay }
            return ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture)
        }
        return TodayEntry(date: now, items: Array(items.prefix(12)), access: access)
    }
}

// 在小组件上勾掉一条提醒事项（在扩展进程里执行，写回系统提醒事项）
struct CompleteReminderIntent: AppIntent {
    static var title: LocalizedStringResource = "Complete"
    static var isDiscoverable = false

    @Parameter(title: "id") var id: String

    init() { id = "" }
    init(id: String) { self.id = id }

    func perform() async throws -> some IntentResult {
        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
            let store = EKEventStore()
            let key = id.hasPrefix("r-") ? String(id.dropFirst(2)) : id
            if let r = store.calendarItem(withIdentifier: key) as? EKReminder {
                r.isCompleted = true
                try? store.save(r, commit: true)
            }
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "OSVIAToday")
        return .result()
    }
}

private extension TodayItem {
    var isReminder: Bool { kind == .reminder }
}

private struct TimeLabel: View {
    let item: TodayItem

    var body: some View {
        if item.overdue {
            Text("Overdue").foregroundStyle(Color.red)
        } else if item.allDay {
            Text("All day")
        } else if let t = item.time {
            Text(t, style: .time)
        }
    }
}

private struct ItemRow: View {
    let item: TodayItem
    var interactive = true

    var body: some View {
        HStack(spacing: 9) {
            lead
            TimeLabel(item: item)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(BrandPalette.sub)
                .lineLimit(1)
                .frame(minWidth: 44, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            Text(item.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(BrandPalette.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var lead: some View {
        if item.isReminder {
            let ring = Image(systemName: "circle")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(item.overdue ? Color.red : BrandPalette.mint)
            if interactive {
                Button(intent: CompleteReminderIntent(id: item.id)) { ring }.buttonStyle(.plain)
            } else {
                ring
            }
        } else {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(BrandPalette.mint)
                .frame(width: 3, height: 16)
                .padding(.horizontal, 6.5)
        }
    }
}

struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    let e: TodayEntry

    private var url: URL { URL(string: e.access ? "osvia://tasks" : "osvia://allow")! }

    var body: some View {
        switch family {
        case .accessoryInline:
            Group {
                if let i = e.items.first {
                    if let t = i.time, !i.allDay, !i.overdue {
                        Text("\(t, style: .time) \(i.title)")
                    } else {
                        Text(i.title)
                    }
                } else {
                    Text("Nothing left today")
                }
            }
            .widgetURL(url)
            .containerBackground(.clear, for: .widget)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(e.items.count)").font(.system(size: 22, weight: .bold, design: .rounded)).widgetAccentable()
                    Image(systemName: "checklist").font(.system(size: 11, weight: .semibold))
                }
            }
            .widgetURL(url)
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    BrandGlyph(size: 12)
                    Text("Today").font(.system(size: 12, weight: .semibold))
                }
                .widgetAccentable()
                if let i = e.items.first {
                    Text(i.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    TimeLabel(item: i).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(e.access ? "Nothing left today" : "Open OSVIA")
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(url)
            .containerBackground(.clear, for: .widget)
        default:
            home
        }
    }

    private var limit: Int {
        switch family {
        case .systemSmall: return 2
        case .systemMedium: return 3
        default: return 7
        }
    }

    private var home: some View {
        let shown = Array(e.items.prefix(limit))
        let more = e.items.count - shown.count
        return VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 9) {
            HStack(spacing: 6) {
                BrandGlyph(size: 18).widgetAccentable()
                Text("Today")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(BrandPalette.mint)
                    .widgetAccentable()
                Spacer(minLength: 0)
                if !e.items.isEmpty {
                    Text("\(e.items.count)")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(BrandPalette.sub)
                }
            }
            if !e.access {
                Text("Allow Calendar and Reminders in OSVIA to see today here.")
                    .font(.system(size: 13))
                    .foregroundStyle(BrandPalette.sub)
                    .lineLimit(4)
                    .minimumScaleFactor(0.85)
            } else if shown.isEmpty {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle").foregroundStyle(BrandPalette.mint)
                    Text("Nothing left today").foregroundStyle(BrandPalette.ink)
                }
                .font(.system(size: 14, weight: .medium))
                Spacer(minLength: 0)
            } else {
                ForEach(shown) { i in
                    if family != .systemSmall, i.kind == .event, let t = i.time, let u = URL(string: "calshow:\(t.timeIntervalSinceReferenceDate)") {
                        Link(destination: u) { ItemRow(item: i) }
                    } else {
                        ItemRow(item: i, interactive: family != .systemSmall)
                    }
                }
                if more > 0 {
                    Text("+\(more) more")
                        .font(.system(size: 12))
                        .foregroundStyle(BrandPalette.sub)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(url)
        .containerBackground(BrandPalette.bg, for: .widget)
    }
}

struct OSVIATodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OSVIAToday", provider: TodayProvider()) { e in
            TodayView(e: e)
        }
        .configurationDisplayName("Today")
        .description(String(localized: "Today's events and reminders. Tap a circle to check one off."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
