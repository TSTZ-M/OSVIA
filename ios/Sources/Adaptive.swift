import SwiftUI

// 自适应布局：只看「窗口实际宽度」，不按机型判断。iPhone、折叠屏 iPhone 的外屏 / 内屏 / 半折叠、iPad、Mac 都走同一套，
// 旋转、折叠、展开、分屏多任务时窗口大小变了，界面自己跟着变。
enum Adaptive {
    // 窗口宽于这个值：侧栏常驻在左边，右边是对话（折叠屏内屏、iPad、横屏的大屏 iPhone）；窄于它：侧栏是抽屉
    static let splitWidth: CGFloat = 640
    // 对话内容的最大宽度：再宽的屏幕（iPad、Mac）两边留白，一行字不会拉得太长
    static let readable: CGFloat = 760

    static func sidebarWidth(_ total: CGFloat) -> CGFloat { min(max(total * 0.34, 280), 360) }

    // 折叠屏（iPhone 内屏）半折叠、铰链竖在中间时：返回铰链保留区的左右边界（窗口坐标）。其他情况返回 nil。
    // 需要 iOS 27.1 SDK（Xcode 27.1+）；用旧 SDK 编译时这里恒为 nil，退回按宽度分栏，行为不变。
    static func seam(_ proxy: GeometryProxy) -> (minX: CGFloat, maxX: CGFloat)? {
        #if OSVIA_SDK27
        if #available(iOS 27.1, *) {
            for r in proxy.reservedRegions(kind: .division) where r.isActive {
                let f = r.frame
                // 竖向铰链：几乎和窗口一样高、又比较窄。横向铰链（桌面姿势）不分栏：输入框本来就在下半屏
                if f.height >= proxy.size.height * 0.9, f.width <= proxy.size.width * 0.25 { return (f.minX, f.maxX) }
            }
        }
        #endif
        return nil
    }
}

// 侧栏是否常驻（宽屏分栏时对话页不再需要「菜单」按钮）
private struct PinnedSidebarKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var pinnedSidebar: Bool {
        get { self[PinnedSidebarKey.self] }
        set { self[PinnedSidebarKey.self] = newValue }
    }
}
