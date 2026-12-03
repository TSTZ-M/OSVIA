import WidgetKit
import SwiftUI
import ActivityKit

// 扩展里的固定文案放在 Shared/Localizable.xcstrings（源语言英文，跟随系统语言，缺语种回退英文）。
// 应用内的状态文字由应用按应用语言翻译后传进来。

// 状态图标（按 OSVIA 设计包）：聆听=声波，思考/执行=开口圆环，搜索=放大镜，完成=对勾圆圈
struct PhaseIcon: View {
    let phase: String
    var size: CGFloat = 26

    private let bars: [CGFloat] = [0.38, 0.72, 0.5, 1.0, 0.45]

    var body: some View {
        switch phase {
        case "listening":
            HStack(spacing: size * 0.12) {
                ForEach(bars.indices, id: \.self) { i in
                    Capsule().fill(BrandPalette.mint).frame(width: size * 0.13, height: size * bars[i])
                }
            }
            .frame(height: size)
        case "searching":
            Image(systemName: "magnifyingglass")
                .font(.system(size: size * 0.85, weight: .regular))
                .foregroundStyle(BrandPalette.mint)
        case "done":
            Image(systemName: "checkmark.circle")
                .font(.system(size: size * 0.95, weight: .regular))
                .foregroundStyle(BrandPalette.mint)
        default:
            BrandGlyph(size: size, dot: false, weight: 0.1)
        }
    }
}

// 四格进度：思考 → 搜索 → 执行 → 完成。一眼看出做到哪一步，当前这一格高亮
struct StepBar: View {
    let phase: String

    private var index: Int {
        switch phase {
        case "searching": return 2
        case "working": return 3
        case "done": return 4
        default: return 1
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { i in
                Capsule()
                    .fill(i < index ? BrandPalette.mint.opacity(i == index - 1 && phase != "done" ? 1 : 0.55) : BrandPalette.line)
                    .frame(height: 3)
            }
        }
        .animation(.smooth, value: index)
    }
}

// 已用时：系统自己走字，不需要应用不断更新
struct Elapsed: View {
    let start: Date?
    let phase: String

    var body: some View {
        if let s = start, phase != "done" {
            Text(s, style: .timer)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(BrandPalette.sub)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 46, alignment: .trailing)
        }
    }
}

// 「停止」小按钮：灵动岛和锁屏上直接中断正在回答的任务（系统在应用进程里执行）
private struct StopButton: View {
    var body: some View {
        Button(intent: StopAssistantIntent()) {
            Label { Text("Stop") } icon: { Image(systemName: "stop.fill") }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(BrandPalette.mint.opacity(0.18), in: Capsule())
                .foregroundStyle(BrandPalette.mint)
        }
        .buttonStyle(.plain)
    }
}

private extension BotActivityAttributes.ContentState {
    // 在跑的阶段才有「停止」；聆听时系统自己管，完成后没有可停的
    var running: Bool { phase == "thinking" || phase == "searching" || phase == "working" }
}

// 进度条 + 已用时（完成后换成「共几步 · 用时」）+ 停止，放在最下面一行
private struct ProgressRow: View {
    let state: BotActivityAttributes.ContentState
    var stale = false

    var body: some View {
        HStack(spacing: 10) {
            if state.phase != "listening" {
                StepBar(phase: state.phase).accessibilityHidden(true)
            } else {
                Spacer(minLength: 0)
            }
            if state.phase == "done", let r = state.result, !stale {
                Text(r)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandPalette.sub)
                    .lineLimit(1)
                    .fixedSize()
            } else {
                Elapsed(start: state.started, phase: state.phase)
            }
            if state.running && !stale { StopButton() }
        }
    }
}

// 主标题：优先显示这次请求的一句话概述，没有就显示当前步骤或状态；步骤（带图标）作为副标题。超时没更新时提示一下
private struct Heading: View {
    let state: BotActivityAttributes.ContentState
    var stale = false
    var big: CGFloat = 16

    var body: some View {
        let hasDetail = !(state.detail ?? "").isEmpty && !stale
        let step = (!stale && state.phase != "done") ? (state.step ?? "") : ""
        let sub = stale ? String(localized: "Timed out - open the app") : state.subtitle
        VStack(alignment: .leading, spacing: 2) {
            Text("OSVIA")
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(BrandPalette.mint)
            Text(hasDetail ? (state.detail ?? "") : (step.isEmpty ? sub : step))
                .font(.system(size: big, weight: .semibold))
                .foregroundStyle(BrandPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.opacity)
            if hasDetail {
                HStack(spacing: 5) {
                    if !step.isEmpty, let icon = state.stepIcon {
                        Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundStyle(BrandPalette.mint)
                    }
                    Text(step.isEmpty ? sub : step)
                        .font(.system(size: 12.5))
                        .foregroundStyle(BrandPalette.sub)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// 锁屏、通知中心；Apple Watch 智能叠放 / CarPlay 走 .small 紧凑版；常亮屏（降低亮度）时去掉彩色强调，避免烧屏和刺眼
private struct LockView: View {
    let ctx: ActivityViewContext<BotActivityAttributes>
    @Environment(\.activityFamily) private var family
    @Environment(\.isLuminanceReduced) private var dim

    var body: some View {
        Group {
            if family == .small {
                HStack(spacing: 8) {
                    PhaseIcon(phase: ctx.state.phase, size: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ctx.isStale ? String(localized: "Timed out - open the app") : (ctx.state.step ?? ctx.state.subtitle))
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Elapsed(start: ctx.state.started, phase: ctx.state.phase)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BrandPalette.panel)
                            BrandGlyph(size: 26)
                        }
                        .frame(width: 42, height: 42)
                        Heading(state: ctx.state, stale: ctx.isStale)
                        Spacer(minLength: 8)
                        PhaseIcon(phase: ctx.state.phase, size: 28)
                    }
                    ProgressRow(state: ctx.state, stale: ctx.isStale)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            }
        }
        .opacity(ctx.isStale ? 0.6 : (dim ? 0.75 : 1))
        .saturation(dim ? 0.4 : 1)
        .activityBackgroundTint(BrandPalette.bg)
        .activitySystemActionForegroundColor(BrandPalette.mint)
    }
}

struct OSVIALiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BotActivityAttributes.self) { ctx in
            LockView(ctx: ctx)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    BrandGlyph(size: 32).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PhaseIcon(phase: ctx.state.phase, size: 28).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Heading(state: ctx.state, stale: ctx.isStale, big: 15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressRow(state: ctx.state, stale: ctx.isStale)
                        .padding(.top, 6)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                BrandGlyph(size: 20)
            } compactTrailing: {
                if let icon = ctx.state.stepIcon, ctx.state.running, !ctx.isStale {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(BrandPalette.mint)
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    PhaseIcon(phase: ctx.state.phase, size: 16)
                }
            } minimal: {
                // 多个活动同时占岛时只露这一小格：完成时给对勾，其余显示品牌圆环
                if ctx.state.phase == "done" {
                    PhaseIcon(phase: "done", size: 16)
                } else {
                    BrandGlyph(size: 18)
                }
            }
            .keylineTint(BrandPalette.mint)
        }
        .supplementalActivityFamilies([.small, .medium])
    }
}
