import AppIntents
import Foundation
import UniformTypeIdentifiers

// 这些动作会自动出现在系统「快捷指令」App 里，可配合「自动化」定时触发，也可被其他应用调用
struct AddToKB: AppIntent {
    static let title: LocalizedStringResource = "加入知识库"
    @Parameter(title: "名称") var name: String
    @Parameter(title: "内容") var text: String
    func perform() async throws -> some IntentResult {
        KB.shared.upsert(name, text)
        return .result()
    }
}

struct SearchKB: AppIntent {
    static let title: LocalizedStringResource = "检索知识库"
    @Parameter(title: "查询") var query: String
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        .result(value: KB.shared.search(query, k: 3))
    }
}

struct AskAgent: AppIntent {
    static let title: LocalizedStringResource = "询问助理"
    static let openAppWhenRun = true
    @Parameter(title: "问题") var question: String
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: await Agent.shared.quick(question))
    }
}

#if !APPSTORE
// 旧版：手动输入技能名（保留，已有的快捷指令不会失效）
struct RunSkillIntent: AppIntent {
    static let title: LocalizedStringResource = "按名称运行脚本技能"
    @Parameter(title: "技能名") var name: String
    @Parameter(title: "输入") var input: String
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: Skills.run(name, input).1)
    }
}

// 快捷指令里的「技能」选择器：列出已保存的脚本技能（名称 + 用途）
struct SkillEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "脚本技能")
    static let defaultQuery = SkillQuery()
    var id: String
    var desc: String
    var displayRepresentation: DisplayRepresentation {
        var sub: LocalizedStringResource?
        if !desc.isEmpty { sub = "\(desc)" }
        return DisplayRepresentation(title: "\(id)", subtitle: sub)
    }
}

struct SkillQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [SkillEntity] {
        Skills.list().filter { identifiers.contains($0.s("name")) }.map { SkillEntity(id: $0.s("name"), desc: $0.s("desc")) }
    }
    func suggestedEntities() async throws -> [SkillEntity] {
        Skills.list().map { SkillEntity(id: $0.s("name"), desc: $0.s("desc")) }
    }
}

struct SkillRunError: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

// 在「快捷指令」里选一个技能运行：配合「自动化」可在到家、充电、闹钟响起等时刻自动触发（后台运行，不打开 App）；
// 输出可以接给后面的动作，对 Siri 也会朗读结果。技能出错会让这一步失败，自动化里能看到原因
struct RunSkillPickIntent: AppIntent {
    static let title: LocalizedStringResource = "运行脚本技能"
    static let description = IntentDescription("运行你在 OSVIA 里保存的脚本技能，返回它的输出文字。")
    @Parameter(title: "技能") var skill: SkillEntity
    @Parameter(title: "输入", default: "") var input: String
    static var parameterSummary: some ParameterSummary {
        Summary("运行 \(\.$skill)，输入 \(\.$input)")
    }
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let r = await Skills.runAsyncFull(skill.id, input, timeout: 25)
        let out = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard r.ok else { throw SkillRunError(text: out.isEmpty ? String(localized: "脚本运行失败") : String(out.prefix(300))) }
        let said = out.isEmpty ? String(localized: "已运行") : String(out.prefix(300))
        return .result(value: out, dialog: IntentDialog("\(said)"))
    }
}
#endif

struct QuickReminder: AppIntent {
    static let title: LocalizedStringResource = "N 分钟后提醒"
    @Parameter(title: "分钟") var minutes: Int
    @Parameter(title: "内容") var text: String
    func perform() async throws -> some IntentResult {
        Sys.notify(id: UUID().uuidString, title: "提醒", body: text, at: Date().addingTimeInterval(Double(max(minutes, 1)) * 60))
        return .result()
    }
}

// 翻译屏幕：接收「截屏」动作的结果；不传图片时翻译相册里最新的一张截图
struct TranslateScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "翻译屏幕"
    static let openAppWhenRun = true
    @Parameter(title: "截屏", supportedContentTypes: [.image]) var image: IntentFile?
    @MainActor func perform() async throws -> some IntentResult {
        ScreenTranslator.shared.request(data: image?.data)
        return .result()
    }
}

struct AgentShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskAgent(), phrases: ["Ask \(.applicationName)"], shortTitle: "询问助理", systemImageName: "sparkles")
        AppShortcut(intent: SearchKB(), phrases: ["Search \(.applicationName)"], shortTitle: "检索知识库", systemImageName: "magnifyingglass")
        AppShortcut(intent: TranslateScreenIntent(), phrases: ["Translate screen with \(.applicationName)"], shortTitle: "翻译屏幕", systemImageName: "character.bubble")
        AppShortcut(intent: OCRImageIntent(), phrases: ["Read text from image with \(.applicationName)", "\(.applicationName) OCR"], shortTitle: "识别图片文字", systemImageName: "text.viewfinder")
        AppShortcut(intent: WebTextIntent(), phrases: ["Extract web text with \(.applicationName)"], shortTitle: "提取网页文字", systemImageName: "doc.plaintext")
        AppShortcut(intent: CompressImageIntent(), phrases: ["Compress image with \(.applicationName)"], shortTitle: "压缩图片", systemImageName: "arrow.down.right.and.arrow.up.left")
        AppShortcut(intent: RemoveBackgroundIntent(), phrases: ["Remove background with \(.applicationName)"], shortTitle: "抠图换底色", systemImageName: "person.crop.rectangle")
        AppShortcut(intent: SendTextToComputerIntent(), phrases: ["Send to computer with \(.applicationName)", "\(.applicationName) send to computer"], shortTitle: "发到电脑", systemImageName: "laptopcomputer")
        AppShortcut(intent: ConvertFileIntent(), phrases: ["Convert file with \(.applicationName)"], shortTitle: "转换文件格式", systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(intent: TranscribeIntent(), phrases: ["Transcribe audio with \(.applicationName)"], shortTitle: "录音转文字", systemImageName: "waveform")
    }
}
