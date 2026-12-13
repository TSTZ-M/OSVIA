import Foundation
import Security

// MARK: 云端大脑（可选）
// 用户自己填一个免费的 AI 服务密钥，回答会明显更聪明。
// 请求由手机直接发给用户选的服务商，不经过任何开发者服务器；密钥只存在本机钥匙串。
// 没填密钥时一切照旧，使用本机模型。

enum SecretStore {
    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "OSVIA",
         kSecAttrAccount as String: account]
    }

    static func get(_ account: String) -> String {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    static func set(_ account: String, _ value: String) {
        SecItemDelete(base(account) as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base(account)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

struct CloudPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let base: String
    let model: String
    let note: String
    let keyURL: String
}

enum CloudError: LocalizedError {
    case config(String)
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .config(let s):
            return s
        case .http(let c, let body):
            switch c {
            case 401, 403: return "密钥不对或没有权限（\(c)）"
            case 404: return "接口地址或模型名不对（404）"
            case 429: return "请求太频繁，或免费额度用完了（429）"
            default: return "服务商返回错误 \(c)：" + String(body.prefix(120))
            }
        }
    }
}

@MainActor
enum CloudLLM {
    static var lastError = ""

    static let presets: [CloudPreset] = [
        CloudPreset(id: "zhipu", name: "智谱 GLM（免费，国内直连）",
                    base: "https://open.bigmodel.cn/api/paas/v4", model: "glm-4.7-flash",
                    note: "手机号注册即可，GLM-Flash 系列长期免费，中文很强。推荐大多数用户使用。",
                    keyURL: "https://bigmodel.cn/usercenter/proj-mgmt/apikeys"),
        CloudPreset(id: "silicon", name: "硅基流动（有免费模型，国内直连）",
                    base: "https://api.siliconflow.cn/v1", model: "Qwen/Qwen3-8B",
                    note: "手机号注册，有多个免费开源模型，也可换成它家的其他模型。",
                    keyURL: "https://cloud.siliconflow.cn/account/ak"),
        CloudPreset(id: "gemini", name: "Google Gemini（免费，需海外网络）",
                    base: "https://generativelanguage.googleapis.com/v1beta/openai", model: "gemini-3.8-flash",
                    note: "用 Google 账号免费申请，国外用户首选；中国大陆需要能访问 Google。",
                    keyURL: "https://aistudio.google.com/apikey"),
        CloudPreset(id: "groq", name: "Groq（免费，需海外网络）",
                    base: "https://api.groq.com/openai/v1", model: "llama-3.3-70b-versatile",
                    note: "速度极快，有免费额度；中国大陆需要海外网络。",
                    keyURL: "https://console.groq.com/keys"),
        CloudPreset(id: "deepseek", name: "DeepSeek（很便宜，国内直连）",
                    base: "https://api.deepseek.com", model: "deepseek-flash",
                    note: "新用户有赠送额度，之后按量付费，价格很低，推理和代码强。",
                    keyURL: "https://platform.deepseek.com/api_keys"),
        CloudPreset(id: "custom", name: "自定义（OpenAI 兼容接口）",
                    base: "", model: "",
                    note: "填写任意兼容 OpenAI 的接口地址和模型名。", keyURL: "")
    ]

    static var enabled: Bool { UserDefaults.standard.object(forKey: "cloudOn") as? Bool ?? true }
    static var presetID: String { UserDefaults.standard.string(forKey: "cloudPreset") ?? "zhipu" }
    static var preset: CloudPreset { presets.first { $0.id == presetID } ?? presets[0] }

    static var base: String {
        let custom = (UserDefaults.standard.string(forKey: "cloudBase") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return presetID == "custom" ? custom : preset.base
    }

    static var model: String {
        let m = (UserDefaults.standard.string(forKey: "cloudModel") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return m.isEmpty ? preset.model : m
    }

    static var key: String { SecretStore.get("cloudKey") }

    // 一条线路 = 服务商 + 接口 + 模型 + 密钥。主线路读设置页；备用线路是另一家预设服务商，有自己的密钥
    struct Route: Sendable, Equatable {
        let id: String
        let base: String
        let model: String
        let key: String
        let primary: Bool
    }

    static var route: Route { Route(id: presetID, base: base, model: model, key: key, primary: true) }

    // 备用线路：必须是另一家固定接口的预设、填了密钥、并且用户单独授权过。条件不全就当没有
    static func backupRoute(id: String, primaryID: String, key: String, consented: [String], model: String) -> Route? {
        guard !id.isEmpty, id != primaryID, id != "custom", !key.isEmpty, consented.contains(id),
              let p = presets.first(where: { $0.id == id }) else { return nil }
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines)
        return Route(id: id, base: p.base, model: m.isEmpty ? p.model : m, key: key, primary: false)
    }

    static var backupID: String { UserDefaults.standard.string(forKey: "cloudBackup") ?? "" }
    static func backupKeyAccount(_ id: String) -> String { "cloudKey." + id }

    static var backup: Route? {
        let id = backupID
        return backupRoute(id: id, primaryID: presetID, key: SecretStore.get(backupKeyAccount(id)),
                           consented: idList("cloudConsent"), model: UserDefaults.standard.string(forKey: "cloudModel." + id) ?? "")
    }
    static var configured: Bool { enabled && !key.isEmpty && !base.isEmpty && !model.isEmpty }
    // 只有「设置好了 + 用户明确同意把内容发给这家服务商」才会真正走云端
    static var ready: Bool { configured && consented }
    static var summary: String { ready ? providerName : (configured ? "待授权" : "未设置") }

    // MARK: 第三方 AI 授权（App Store 审核指南 5.1.2(i)）。按服务商记录，换了服务商要重新同意
    static var consentID: String { presetID == "custom" ? base : presetID }
    static var providerName: String {
        presetID == "custom" ? (URL(string: base)?.host ?? base) : preset.name.components(separatedBy: "（")[0]
    }
    static func idList(_ k: String) -> [String] {
        (UserDefaults.standard.string(forKey: k) ?? "").split(separator: "\n").map(String.init)
    }
    static var consented: Bool { idList("cloudConsent").contains(consentID) }
    // 设置好了但还没表过态：发消息前要问一次
    static var needsConsent: Bool { configured && !consented && !idList("cloudDeclined").contains(consentID) }
    static var mailAllowed: Bool { UserDefaults.standard.object(forKey: "cloudMail") as? Bool ?? true }

    static func setConsent(_ yes: Bool, id: String? = nil) {
        let id = id ?? consentID
        let granted = idList("cloudConsent").filter { $0 != id } + (yes ? [id] : [])
        let declined = idList("cloudDeclined").filter { $0 != id } + (yes ? [] : [id])
        UserDefaults.standard.set(granted.joined(separator: "\n"), forKey: "cloudConsent")
        UserDefaults.standard.set(declined.joined(separator: "\n"), forKey: "cloudDeclined")
    }

    // 用户在模型菜单里重新点了「云端」：下次发消息时再问一次
    static func askAgain() {
        let id = consentID
        UserDefaults.standard.set(idList("cloudDeclined").filter { $0 != id }.joined(separator: "\n"), forKey: "cloudDeclined")
    }

    // 向服务商查询当前账号能用的模型（OpenAI 兼容 GET /models）。服务商换了模型名也不用等应用更新。
    static func listModels(_ r: Route? = nil) async -> (ids: [String], error: String) {
        let r = r ?? route
        let root = r.base.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n"))
        guard let url = URL(string: root + "/models") else { return ([], "接口地址不正确") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("Bearer " + r.key, forHTTPHeaderField: "Authorization")
        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
                return ([], h.statusCode == 401 || h.statusCode == 403 ? "密钥不对或没有权限，请检查密钥" : "服务商没有提供模型列表（\(h.statusCode)），请手动填写模型名")
            }
            let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            let arr = (j?["data"] as? [[String: Any]]) ?? (j?["models"] as? [[String: Any]]) ?? []
            let ids = arr.compactMap { $0["id"] as? String ?? $0["name"] as? String }
                .map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
                .filter { !$0.lowercased().contains("embed") && !$0.lowercased().contains("whisper") && !$0.lowercased().contains("tts") && !$0.lowercased().contains("image") }
            return (Array(Set(ids)).sorted(), ids.isEmpty ? "没有读到可用模型，请手动填写模型名" : "")
        } catch {
            return ([], "读取失败：" + error.localizedDescription)
        }
    }

    // MARK: 请求体与自愈（纯函数，可单测）
    // 各家「关闭长篇思考」的参数不同；写错或模型不支持时服务商会报 400，下面的重试会自动去掉这些参数
    nonisolated static func extraBody(root: String, model: String) -> [String: Any] {
        let r = root.lowercased(), m = model.lowercased()
        var b: [String: Any] = [:]
        // 智谱 GLM-4.5 ~ 4.7 的混合思考可以关；GLM-5 起不能关，传了反而报错
        if r.contains("bigmodel.cn") || r.contains("api.z.ai") { if !m.contains("glm-5") { b["thinking"] = ["type": "disabled"] } }
        if r.contains("siliconflow") { b["enable_thinking"] = false }
        // DeepSeek V4 默认开启思考（high），聊天场景关掉，首字更快
        if r.contains("api.deepseek.com") { b["thinking"] = ["type": "disabled"]; b["stream_options"] = ["include_usage": true] }
        // Gemini：2.5 Flash 可关思考；3 系列关不掉，只能调到 low
        if r.contains("generativelanguage.googleapis.com") {
            b["reasoning_effort"] = m.contains("2.5") && !m.contains("pro") ? "none" : "low"
            b["stream_options"] = ["include_usage": true]
        }
        return b
    }

    // MARK: 用量统计（只存在本机，按天累计；用来看提示词缓存有没有命中）
    struct Usage: Equatable {
        var calls = 0
        var input = 0
        var output = 0
        var cached = 0
        var hitPercent: Int { input > 0 ? min(100, cached * 100 / input) : 0 }
    }

    // 各家字段不同：DeepSeek 是 prompt_cache_hit_tokens，OpenAI 兼容的是 prompt_tokens_details.cached_tokens
    nonisolated static func parseUsage(_ j: [String: Any]) -> (input: Int, output: Int, cached: Int)? {
        guard let u = j["usage"] as? [String: Any] else { return nil }
        func n(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
        let inp = n(u["prompt_tokens"]), out = n(u["completion_tokens"])
        guard inp > 0 || out > 0 else { return nil }
        var c = n(u["prompt_cache_hit_tokens"])
        if c == 0, let d = u["prompt_tokens_details"] as? [String: Any] { c = n(d["cached_tokens"]) }
        return (inp, out, min(max(c, 0), inp))
    }

    private static var usageDay: Int { Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0 }

    static func usageToday() -> Usage {
        guard let d = UserDefaults.standard.dictionary(forKey: "cloudUsage"), d["day"] as? Int == usageDay else { return Usage() }
        func n(_ k: String) -> Int { d[k] as? Int ?? 0 }
        return Usage(calls: n("calls"), input: n("input"), output: n("output"), cached: n("cached"))
    }

    static func record(_ u: (input: Int, output: Int, cached: Int)) {
        var t = usageToday()
        t.calls += 1; t.input += u.input; t.output += u.output; t.cached += u.cached
        UserDefaults.standard.set(["day": usageDay, "calls": t.calls, "input": t.input, "output": t.output, "cached": t.cached], forKey: "cloudUsage")
        Diag.mark("云端用量：输入 \(u.input)（缓存 \(u.cached)）输出 \(u.output)")
    }

    // MARK: 看图（多模态）
    // 图片以标记嵌在用户消息的文字里：\u{2}IMG:<base64 JPEG>\u{3}，这样消息类型不用改。
    // 发请求前按模型能力转成 OpenAI 的 content 数组，不支持看图就把标记去掉（只剩本机识别的文字）
    nonisolated static let imgOpen = "\u{2}IMG:"
    nonisolated static let imgClose = "\u{3}"

    nonisolated static func imageMarker(_ b64: String) -> String { imgOpen + b64 + imgClose }

    nonisolated static func splitImages(_ s: String) -> (text: String, images: [String]) {
        guard s.contains(imgOpen) else { return (s, []) }
        var text = "", images: [String] = []
        var rest = Substring(s)
        while let a = rest.range(of: imgOpen) {
            text += rest[rest.startIndex..<a.lowerBound]
            let after = rest[a.upperBound...]
            guard let b = after.range(of: imgClose) else { rest = ""; break }   // 标记没收尾：丢弃残片，不当文字发出去
            images.append(String(after[after.startIndex..<b.lowerBound]))
            rest = after[b.upperBound...]
        }
        text += rest
        return (text, images)
    }

    nonisolated static func hasImages(_ messages: [[String: String]]) -> Bool {
        messages.contains { ($0["content"] ?? "").contains(imgOpen) }
    }

    // 模型名是否看得懂图片。猜不准时没关系：服务商拒绝了会自动改回只用识别文字（见 streamRoute）
    nonisolated static func supportsVision(_ model: String) -> Bool {
        let m = model.lowercased()
        if m.isEmpty || ["embed", "tts", "whisper", "rerank", "-image", "image-"].contains(where: { m.contains($0) }) { return false }
        let hit = ["gemini", "gpt-4o", "gpt-4.1", "gpt-4.5", "gpt-5", "gpt-4-turbo", "claude", "vision", "-vl", "vl-", "llava",
                   "pixtral", "llama-4", "internvl", "minicpm-v", "kimi-k2.5", "kimi-k3", "mistral-medium", "mistral-large-3"]
        if hit.contains(where: { m.contains($0) }) { return true }
        // 智谱 glm-4v / glm-4.1v / glm-4.6v-flash / glm-5v；千问 3.5 起原生多模态
        return m.range(of: #"glm-\d(\.\d)?v"#, options: .regularExpression) != nil
            || m.range(of: #"qwen3\.[5-9]"#, options: .regularExpression) != nil
    }

    // 这个线路发图片时用哪个模型：当前模型看得懂就用它；智谱预设的文字模型旁边有免费的 glm-4.6v-flash；其余没有就不发图
    nonisolated static func visionModel(presetID: String, model: String, noVision: Set<String> = []) -> String? {
        if supportsVision(model), !noVision.contains(model) { return model }
        if presetID == "zhipu", !noVision.contains("glm-4.6v-flash") { return "glm-4.6v-flash" }
        return nil
    }

    // 智谱文档里 Base64 示例不带 data: 前缀；其余服务商按 OpenAI 的 data URL
    nonisolated static func imageURL(_ b64: String, root: String) -> String {
        let r = root.lowercased()
        return (r.contains("bigmodel.cn") || r.contains("api.z.ai")) ? b64 : "data:image/jpeg;base64," + b64
    }

    nonisolated static func wireMessages(_ messages: [[String: String]], vision: Bool, root: String = "") -> [[String: Any]] {
        messages.map { m in
            let c = m["content"] ?? ""
            guard c.contains(imgOpen) else { return ["role": m["role"] ?? "user", "content": c] }
            let (text, images) = splitImages(c)
            guard vision, !images.isEmpty else { return ["role": m["role"] ?? "user", "content": text] }
            var parts: [[String: Any]] = images.map { b64 -> [String: Any] in
                ["type": "image_url", "image_url": ["url": imageURL(b64, root: root)]]
            }
            parts.append(["type": "text", "text": text.isEmpty ? "请看这些图片" : text])
            return ["role": m["role"] ?? "user", "content": parts]
        }
    }

    // 服务商不接受图片：400 / 415 / 422 且报错点名了图片相关字样
    nonisolated static func rejectsImages(_ code: Int, _ body: String) -> Bool {
        guard [400, 415, 422].contains(code) else { return false }
        let b = body.lowercased()
        return ["image", "vision", "multimodal", "multi-modal", "modalit", "content type", "invalid content", "图片", "图像", "多模态", "视觉"].contains { b.contains($0) }
    }

    // 记住「这个模型看不了图」，本次运行内不再带图
    private static var noVision: Set<String> = []

    // 当前主线路发图时会用哪个模型；nil = 看不了图，只能依据本机识别的文字
    static var visionModelNow: String? {
        guard ready else { return nil }
        return visionModel(presetID: presetID, model: model, noVision: noVision)
    }

    nonisolated static func requestBody(root: String, model: String, messages: [[String: String]], maxTokens: Int,
                                        temperature: Double, extras: Bool, vision: Bool = false) -> [String: Any] {
        var body: [String: Any] = ["model": model, "messages": wireMessages(messages, vision: vision, root: root), "stream": true, "max_tokens": maxTokens]
        // Gemini 3 官方要求保持默认温度，调低会出现循环、质量下降
        if !model.lowercased().contains("gemini-3") { body["temperature"] = temperature }
        if extras { for (k, v) in extraBody(root: root, model: model) { body[k] = v } }
        return body
    }

    // 模型名已下线 / 不存在：404，或 400/422 且报错里点名了模型
    nonisolated static func modelGone(_ code: Int, _ body: String) -> Bool {
        if code == 404 { return true }
        guard code == 400 || code == 422 else { return false }
        let b = body.lowercased()
        guard b.contains("model") else { return false }
        return ["not found", "not exist", "does not exist", "unknown", "invalid model", "not supported", "no longer", "decommission", "deprecated", "retired", "不存在", "不支持", "下线", "无效"].contains { b.contains($0) }
    }

    // 额外参数被拒：400/422 且报错点名了这些参数
    nonisolated static func rejectsExtras(_ code: Int, _ body: String, keys: [String]) -> Bool {
        guard code == 400 || code == 422 else { return false }
        let b = body.lowercased()
        return (keys + ["thinking", "reasoning"]).contains { b.contains($0.lowercased()) }
    }

    // 从服务商当前的模型列表里挑一个替代：优先预设里列的，其次最新的 flash 系（不含视觉、轻量、付费加速等变体）
    nonisolated static func pickModel(ids: [String], current: String, prefer: [String]) -> String? {
        guard !ids.isEmpty, !ids.contains(current) else { return nil }
        if let p = prefer.first(where: { ids.contains($0) }) { return p }
        let skip = ["lite", "vision", "image", "tts", "embed", "audio", "live", "flashx", "thinking", "exp", "8b", "-vl", "ocr"]
        let c = ids.filter { id in
            let l = id.lowercased()
            return l.contains("flash") && !skip.contains { l.contains($0) }
        }
        return c.max { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    // 各预设的备选模型（按优先级）。列表里都没有时才按 flash 规则挑
    nonisolated static func fallbacks(_ presetID: String) -> [String] {
        switch presetID {
        case "zhipu": return ["glm-4.7-flash", "glm-4.5-flash"]
        case "silicon": return ["Qwen/Qwen3-8B", "Qwen/Qwen3-14B"]
        case "gemini": return ["gemini-3.8-flash", "gemini-2.5-flash"]
        case "groq": return ["llama-3.3-70b-versatile", "llama-3.1-8b-instant"]
        case "deepseek": return ["deepseek-flash", "deepseek-v4-pro"]
        default: return []
        }
    }

    // 记住「这个模型不吃额外参数」，本次运行内不再带
    private static var noExtras: Set<String> = []

    // 模型下线时自动换：读取账号当前可用模型，挑替代并记住。自定义接口不动用户填的名字
    @discardableResult
    private static func healModel(_ r: Route) async -> Bool {
        guard r.id != "custom" else { return false }
        let l = await listModels(r)
        guard let pick = pickModel(ids: l.ids, current: r.model, prefer: fallbacks(r.id)) else { return false }
        Diag.mark("云端模型 \(r.model) 已不可用，自动换成 \(pick)")
        UserDefaults.standard.set(pick, forKey: r.primary ? "cloudModel" : "cloudModel." + r.id)
        return true
    }

    // 主线路出错时是否值得换备用线路：限流、额度用完、服务故障、超时、密钥或模型失效。
    // 请求本身有问题（400）、没网、被取消都不换——换了也一样
    nonisolated static func failoverWorthy(_ error: Error) -> Bool {
        if let u = error as? URLError {
            return [.networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed].contains(u.code)
        }
        if case CloudError.http(let c, _) = error { return c == 404 || c >= 500 || [401, 402, 403, 408, 429].contains(c) }
        return false
    }

    // 流式对话（OpenAI 兼容 /chat/completions）。返回完整回答；onText 每次给出到目前为止的全文。
    // 主线路出错（限流、额度用完、故障、超时）且设置了备用服务商时，自动改走备用线路重新回答。
    // allowBackup 为 false 时只试主线路（设置页「测试连接」用，免得备用线路掩盖主线路的问题）
    static func stream(_ messages: [[String: String]], maxTokens: Int = 1000, temperature: Double = 0.4,
                       allowBackup: Bool = true, onText: @escaping (String) -> Void) async throws -> String {
        var got = false
        do {
            return try await streamRoute(route, messages, maxTokens: maxTokens, temperature: temperature) { t in
                got = true
                onText(t)
            }
        } catch {
            guard allowBackup, !got, !Task.isCancelled, failoverWorthy(error), let b = backup else { throw error }
            Diag.mark("云端主线路 \(presetID) 出错（\(String(error.localizedDescription.prefix(60)))），改走备用线路 \(b.id)")
            let primaryError = error
            do {
                return try await streamRoute(b, messages, maxTokens: maxTokens, temperature: temperature, onText: onText)
            } catch {
                throw primaryError   // 两条都不行：报用户主设置的那条的错
            }
        }
    }

    // 单条线路：还没收到任何文字时遇到网络抖动、服务繁忙（429 / 5xx）静默重试一次；
    // 模型名已下线就换成账号当前可用的；额外的「关闭思考」参数被拒就去掉再试。避免一次小问题就掉到别的模型
    private static func streamRoute(_ r: Route, _ messages: [[String: String]], maxTokens: Int, temperature: Double,
                                    onText: @escaping (String) -> Void) async throws -> String {
        var r = r
        var attempt = 0
        var healed = false
        // 带图时：用看得懂图片的模型（必要时临时换成同家的视觉模型，不改用户设置）；没有就只发识别出的文字
        let original = r
        var vision = false
        if hasImages(messages) {
            if let vm = visionModel(presetID: r.id, model: r.model, noVision: noVision) {
                vision = true
                if vm != r.model { r = Route(id: r.id, base: r.base, model: vm, key: r.key, primary: r.primary) }
            }
        }
        var extras = !noExtras.contains(r.model)
        while true {
            var got = false
            do {
                return try await streamOnce(r, messages, maxTokens: maxTokens, temperature: temperature, extras: extras, vision: vision) { t in
                    got = true
                    onText(t)
                }
            } catch {
                if !got, !Task.isCancelled, case CloudError.http(let c, let b) = error {
                    let root = r.base.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n"))
                    // 服务商不收图片（或临时换的视觉模型已下线）：记住，改回原模型、只发识别文字
                    if vision, rejectsImages(c, b) || (r.model != original.model && modelGone(c, b)) {
                        noVision.insert(r.model)
                        vision = false
                        r = original
                        extras = !noExtras.contains(r.model)
                        Diag.mark("云端模型 \(r.model) 不接受图片，改用识别文字")
                        continue
                    }
                    if extras, rejectsExtras(c, b, keys: Array(extraBody(root: root, model: r.model).keys)) {
                        extras = false
                        noExtras.insert(r.model)
                        continue
                    }
                    if !healed, modelGone(c, b) {
                        healed = true
                        if await healModel(r) {
                            // 主线路读设置里的新模型名；备用线路自己带着
                            let m = UserDefaults.standard.string(forKey: r.primary ? "cloudModel" : "cloudModel." + r.id) ?? r.model
                            r = Route(id: r.id, base: r.base, model: m.isEmpty ? r.model : m, key: r.key, primary: r.primary)
                            extras = !noExtras.contains(r.model)
                            continue
                        }
                    }
                }
                attempt += 1
                if attempt > 1 || got || Task.isCancelled || !transient(error) { throw error }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled { throw error }
            }
        }
    }

    private static func transient(_ error: Error) -> Bool {
        if let u = error as? URLError {
            return [.networkConnectionLost, .timedOut, .cannotConnectToHost, .notConnectedToInternet, .dnsLookupFailed].contains(u.code)
        }
        if case CloudError.http(let c, _) = error { return [429, 500, 502, 503, 504].contains(c) }
        return false
    }

    private static func streamOnce(_ r: Route, _ messages: [[String: String]], maxTokens: Int, temperature: Double, extras: Bool,
                                   vision: Bool = false, onText: @escaping (String) -> Void) async throws -> String {
        let root = r.base.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n"))
        guard let url = URL(string: root + "/chat/completions") else { throw CloudError.config("接口地址不正确") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + r.key, forHTTPHeaderField: "Authorization")
        // 混合思考模型：关闭长篇思考，回答更快（见 extraBody）
        let body = requestBody(root: root, model: r.model, messages: messages, maxTokens: maxTokens,
                               temperature: temperature, extras: extras, vision: vision)
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        if vision { req.timeoutInterval = 90 }   // 图片请求体大、模型读图慢

        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
            var err = ""
            for try await line in bytes.lines {
                err += line
                if err.count > 400 { break }
            }
            throw CloudError.http(h.statusCode, err)
        }
        var acc = ""
        var usage: (input: Int, output: Int, cached: Int)?
        defer { if let u = usage { record(u) } }
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let d = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if d == "[DONE]" { break }
            guard let data = d.data(using: .utf8),
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let u = parseUsage(j) { usage = u }   // 有的服务商每个块都带累计值，取最后一个
            guard let ch = (j["choices"] as? [[String: Any]])?.first,
                  let delta = ch["delta"] as? [String: Any],
                  let c = delta["content"] as? String, !c.isEmpty else { continue }
            acc += c
            onText(LocalLLM.clean(acc))
        }
        return LocalLLM.clean(acc)
    }

    static func test() async -> String { await test(route) }

    // 测试备用线路：只试备用，不会被主线路兜底
    static func testBackup() async -> String {
        guard let b = backup else { return "连接失败：请先填好备用服务商的密钥，并开启授权" }
        return await test(b)
    }

    private static func test(_ r: Route) async -> String {
        do {
            let t = try await streamRoute(r, [["role": "user", "content": "用一句话说你好"]], maxTokens: 60, temperature: 0.2) { _ in }
            return t.isEmpty ? "连接成功，但模型没有返回内容，请检查模型名" : "连接成功：" + String(t.prefix(80))
        } catch {
            return "连接失败：" + error.localizedDescription
        }
    }
}
