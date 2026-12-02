import ActivityKit
import AppIntents
import Foundation

// 灵动岛 / 锁屏实时活动的数据，应用与扩展共用
// phase：listening 聆听 / thinking 思考 / searching 搜索 / working 执行 / done 完成 / timer 倒计时
// started：这次请求的开始时间，岛上用系统计时器显示已用时（系统自己走，不用频繁更新）
// step / stepIcon：正在做的这一步（如「联网搜索」），stepCount：已经走到第几步
// result：完成时的一句话摘要。新增字段都有默认值，旧状态仍能解码
struct BotActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String
        var subtitle: String
        var end: Date?
        var phase: String = "thinking"
        var detail: String? = nil
        var started: Date? = nil
        var step: String? = nil
        var stepIcon: String? = nil
        var stepCount: Int? = nil
        var result: String? = nil
    }
    var kind: String
}

// 应用在启动时挂上真正的停止动作；扩展里只需要这个类型来画按钮
enum LiveHooks {
    static var stop: (() async -> Void)?
}

// 灵动岛 / 锁屏上的「停止」：由系统在应用进程里执行，直接中断正在回答的任务
struct StopAssistantIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop"
    init() {}
    func perform() async throws -> some IntentResult {
        await LiveHooks.stop?()
        return .result()
    }
}
