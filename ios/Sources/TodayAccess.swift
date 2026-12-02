import EventKit
import Foundation
import WidgetKit

// 「今日」小组件的权限入口：小组件里没有授权弹窗，点它会打开应用（osvia://allow）在这里申请日历和提醒事项。
enum TodayAccess {
    @MainActor static func request() async {
        let store = EKEventStore()
        _ = try? await store.requestFullAccessToEvents()
        _ = try? await store.requestFullAccessToReminders()
        reload()
    }

    // 应用回到前台、或授权状态变化后，让「今日」小组件重新取数
    static func reload() {
        WidgetCenter.shared.reloadTimelines(ofKind: "OSVIAToday")
    }
}
