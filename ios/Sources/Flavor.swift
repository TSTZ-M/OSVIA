// 发行版本差异。默认是侧载版（功能全开）。
// 上架版：编译时传 OSVIA_FLAVOR=APPSTORE（或写进 Config/Local.xcconfig）。
// 审核指南 2.5.2 / 4.7.2：关闭运行代码与脚本技能；5.2：移除去水印；1.2：不带开源本地模型。
// 上架归档用 `xcodegen generate --spec project-store.yml`（连 MLX 依赖都不链接）。
enum Flavor {
#if APPSTORE
    static let appStore = true
#else
    static let appStore = false
#endif
    static var scripting: Bool { !appStore }
    static var watermarkRemoval: Bool { !appStore }
    // 审核指南 1.2 要求能过滤不当内容：开源本地模型没有应用层过滤，上架版不带
    static var localModels: Bool { !appStore }
}
