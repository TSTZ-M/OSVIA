import CoreSpotlight
import UniformTypeIdentifiers

// 系统搜索（Spotlight）里能搜到对话：标题和最近的内容，点结果直接打开那段对话。
// 索引只存在本机，由系统管理；设置里可以关掉，关掉会把已建的索引全部清除。
enum SpotlightIndex {
    static let domain = "osvia.conv"
    static let prefix = "osvia.conv."
    static let maxItems = 300
    static let maxText = 3000
    private static let onKey = "spotlight.on"
    private static let lastKey = "spotlight.last"

    static var enabled: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }

    static func identifier(_ id: Int) -> String { prefix + String(id) }
    static func convId(_ uid: String) -> Int? { uid.hasPrefix(prefix) ? Int(uid.dropFirst(prefix.count)) : nil }

    // MARK: 构造索引项（纯函数，自检用例直接测它）

    static func attributes(title: String, texts: [String], ts: Double) -> CSSearchableItemAttributeSet {
        let a = CSSearchableItemAttributeSet(contentType: .content)
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        a.title = t.isEmpty ? "OSVIA" : t
        a.displayName = a.title
        let clean = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        // texts 是新到旧：摘要取最新一条，正文按时间顺序拼
        a.contentDescription = clean.first.map { String($0.replacingOccurrences(of: "\n", with: " ").prefix(120)) }
        // 太长时留最近的部分
        a.textContent = String(clean.reversed().joined(separator: "\n").suffix(maxText))
        a.keywords = ["OSVIA", "AI"]
        a.contentModificationDate = Date(timeIntervalSince1970: ts)
        return a
    }

    private static func item(for id: Int) -> CSSearchableItem? {
        guard let c = DB.shared.rows("SELECT title,ts FROM conv WHERE id=?", [id]).first else { return nil }
        let texts = DB.shared.rows("SELECT text FROM msg WHERE conv=? AND role IN ('user','assistant') ORDER BY id DESC LIMIT 12", [id]).map { $0.s("text") }
        let it = CSSearchableItem(uniqueIdentifier: identifier(id), domainIdentifier: domain,
                                  attributeSet: attributes(title: c.s("title"), texts: texts, ts: c.d("ts")))
        // 系统默认一个月后让索引项过期；对话是长期的，不让它过期
        it.expirationDate = .distantFuture
        return it
    }

    // MARK: 增量更新（对话有新消息、改名时调用；4 秒内的多次更新合并成一次）

    private static let lock = NSLock()
    private static var dirty = Set<Int>()
    private static var pending: DispatchWorkItem?

    static func touch(_ id: Int) {
        guard enabled, id > 0 else { return }
        lock.lock()
        dirty.insert(id)
        pending?.cancel()
        let w = DispatchWorkItem { flush() }
        pending = w
        lock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: w)
    }

    private static func flush() {
        lock.lock()
        let ids = dirty.sorted()
        dirty = []
        lock.unlock()
        index(ids)
    }

    private static func index(_ ids: [Int]) {
        let items = ids.compactMap { item(for: $0) }
        guard !items.isEmpty else { return }
        CSSearchableIndex.default().indexSearchableItems(items) { e in
            if let e { Diag.mark("系统搜索索引失败：" + e.localizedDescription) }
        }
    }

    static func remove(_ id: Int) {
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [identifier(id)]) { _ in }
    }

    static func removeAll() {
        lock.lock()
        dirty = []
        pending?.cancel()
        lock.unlock()
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in }
    }

    // MARK: 整体重建：启动时超过 12 小时没建过就建一次（顺便清掉恢复备份、云端同步等绕过增量更新留下的残项）

    static func reindexIfDue(force: Bool = false) {
        guard enabled else { return }
        let ud = UserDefaults.standard
        if !force, Date().timeIntervalSince1970 - ud.double(forKey: lastKey) < 12 * 3600 { return }
        ud.set(Date().timeIntervalSince1970, forKey: lastKey)
        DispatchQueue.global(qos: .utility).async {
            let ids = DB.shared.rows("SELECT id FROM conv ORDER BY ts DESC LIMIT \(maxItems)").map { $0.i("id") }
            CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
                for chunk in stride(from: 0, to: ids.count, by: 50).map({ Array(ids[$0..<min($0 + 50, ids.count)]) }) {
                    index(chunk)
                }
                Diag.mark("系统搜索索引已重建：\(ids.count) 个对话")
            }
        }
    }

    // 设置里开关
    static func apply(_ on: Bool) {
        if on { reindexIfDue(force: true) } else { removeAll() }
    }

    // MARK: 点搜索结果：回到对话页并打开那段对话（对话已被删除就什么也不做）

    @MainActor static func open(_ a: NSUserActivity) {
        guard let uid = a.userInfo?[CSSearchableItemActivityIdentifier] as? String, let id = convId(uid),
              !DB.shared.rows("SELECT id FROM conv WHERE id=?", [id]).isEmpty else { return }
        Diag.mark("系统搜索打开对话 \(id)")
        NotifRouter.backToChat()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            Agent.shared.open(id)
        }
    }
}
