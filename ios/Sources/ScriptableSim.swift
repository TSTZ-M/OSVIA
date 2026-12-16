import Foundation
import JavaScriptCore

// Scriptable 模拟运行：生成的 Scriptable 脚本在交付前，先在本机沙盒里按官方 API 声明真跑一遍（跑两次，布尔值取真和假各一次）。
// 沙盒里每个类、全局对象都按官方声明（@types/scriptable-ios 1.7.9，从 docs.scriptable.app 整理）造出来：
// 不存在的成员读出来是 undefined（和真机一样），调用就抛 TypeError；不存在的全局变量抛 ReferenceError；给对象设置官方没有的属性会被记下来。
// 联网、文件、界面都是空实现，返回值按声明的类型给占位值。所以它能抓出「模型编造的 API、拼错的方法名、new 了不能 new 的类」。
// 第二轮「真实数据试跑」：上面没问题后，把 Request 的 loadJSON / loadString 接到真实的公开接口（只 GET、https、不带任何凭据、最多 4 个地址），
// 脚本按真实返回的结构再跑一遍，字段路径写错（读到 undefined 再取属性）就会报出来，并带上真实返回的结构让模型照着改。
enum ScriptableSim {
    struct Report {
        var issues: [String] = []
        var completed = false   // 脚本从头跑到了尾（没有被异步等待或自己抛的错打断）
        var soft: [String] = []   // 真实数据试跑时出的错：可能是接口今天返回的内容和脚本假设的不一样，只在还有修复机会时反馈
        var real: [String] = []   // 用到了真实返回数据的接口地址（不含参数）
        var verified = false      // 真实数据试跑从头跑到尾，没有出错
    }

    struct Resp: Sendable {
        var status: Int
        var text: String
    }
    typealias Fetcher = @Sendable (String) -> Resp?

    // 真实数据试跑的取数缓存：同一个地址只请求一次，地址种类有上限，取数花的时间不计入「模拟运行时间过长」
    private final class FetchBox: @unchecked Sendable {
        let fetch: Fetcher
        var cache: [String: Resp?] = [:]
        var spent: TimeInterval = 0
        init(_ f: @escaping Fetcher) { fetch = f }
        func get(_ url: String) -> Resp? {
            if let hit = cache[url] { return hit }
            if cache.count >= 4 { return nil }
            let t = Date()
            let r = fetch(url)
            spent += Date().timeIntervalSince(t)
            cache.updateValue(r, forKey: url)
            return r
        }
    }

    private final class SimOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }

    // 后台线程跑，放弃时限：只有本机沙盒 12 秒（循环另有保护，通常几毫秒就结束），要取真实数据时 30 秒
    static func simulate(_ code: String, fetch: Fetcher? = ScriptableSim.liveFetch) async -> Report {
        await withCheckedContinuation { (c: CheckedContinuation<Report, Never>) in
            let once = SimOnce()
            DispatchQueue.global(qos: .userInitiated).async {
                let r = dryRun(code, fetch: fetch)
                if once.claim() { c.resume(returning: r) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + (fetch == nil ? 12 : 30)) {
                if once.claim() { c.resume(returning: Report()) }
            }
        }
    }

    nonisolated static func dryRun(_ code: String, fetch: Fetcher? = nil) -> Report {
        var all = Report(issues: [], completed: true)
        for flag in [true, false] {
            let r = runOnce(code, flag: flag, box: nil)
            for m in r.issues where !all.issues.contains(m) { all.issues.append(m) }
            if !r.completed { all.completed = false }
            if !all.issues.isEmpty { break }
        }
        all.issues = Array(all.issues.prefix(4))
        // 第二轮：本机沙盒没有发现 API 用法问题，再用真实接口返回的数据跑（代码里没有 Request 就不用跑）
        if all.issues.isEmpty, let fetch, code.contains("Request") {
            let box = FetchBox(fetch)
            var ok = true
            for flag in [true, false] {
                let r = runOnce(code, flag: flag, box: box)
                if r.real.isEmpty { ok = false; break }
                for u in r.real where !all.real.contains(u) { all.real.append(u) }
                for m in r.soft where !all.soft.contains(m) { all.soft.append(m) }
                if !r.completed { ok = false }
                if !all.soft.isEmpty { break }
            }
            all.verified = ok && all.soft.isEmpty && !all.real.isEmpty
            all.soft = Array(all.soft.prefix(2))
        }
        return all
    }

    nonisolated private static func runOnce(_ code: String, flag: Bool, box: FetchBox?) -> Report {
        guard let ctx = JSContext() else { return Report() }
        let t0 = Date()
        let spent0 = box?.spent ?? 0
        ctx.exceptionHandler = { _, _ in }
        let chk: @convention(block) (Int) -> Void = { n in
            guard n > 400_000 || Date().timeIntervalSince(t0) - ((box?.spent ?? 0) - spent0) > 4, let c = JSContext.current() else { return }
            c.exception = JSValue(newErrorFromMessage: "模拟运行时间过长", in: c)
        }
        ctx.setObject(chk, forKeyedSubscript: "__chk" as NSString)
        ctx.setObject(flag, forKeyedSubscript: "__flag" as NSString)
        ctx.setObject(api, forKeyedSubscript: "__apiJSON" as NSString)
        if let box {
            let bridge: @convention(block) (String) -> String = { url in
                guard let r = box.get(url),
                      let d = try? JSONSerialization.data(withJSONObject: ["s": r.status, "t": r.text]),
                      let j = String(data: d, encoding: .utf8) else { return "" }
                return j
            }
            ctx.setObject(bridge, forKeyedSubscript: "__fetch" as NSString)
        }
        ctx.evaluateScript(harness)
        guard let up = ctx.objectForKeyedSubscript("__unk"), up.isObject else { return Report() }
        let src = LoopGuard.instrument(code)
        let wrapped = "var __pd=false,__res=null;(async function(){\n" + src + "\n})().then(function(){__pd=true},function(e){__pd=true;__res={name:String(e&&e.name),message:String(e&&e.message),line:(e&&e.line)||0,src:String(e&&e.sourceURL||'')}});"
        _ = ctx.evaluateScript(wrapped, withSourceURL: URL(string: "scriptable-user.js"))
        guard let js = ctx.evaluateScript("JSON.stringify({done:__pd,err:__res,unk:__unk,real:__real})")?.toString(),
              let data = js.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return Report() }
        var rep = Report()
        let done = (obj["done"] as? Bool) ?? false
        let err = obj["err"] as? [String: Any]
        rep.completed = done && err == nil
        if let err {
            let name = (err["name"] as? String) ?? ""
            let msg = (err["message"] as? String) ?? ""
            let line = (err["line"] as? NSNumber)?.intValue ?? 0
            let from = (err["src"] as? String) ?? ""
            let at = (line > 1 && from.hasSuffix("scriptable-user.js")) ? "第 \(line - 1) 行：" : ""
            if box != nil {
                // 真实数据试跑：本机沙盒那一轮已经过了，这里的 TypeError / ReferenceError 基本是字段路径和真实返回的结构对不上
                if name == "TypeError" || name == "ReferenceError", let real = obj["real"] as? [[String: Any]], !real.isEmpty {
                    var hint = ""
                    for r in real.prefix(2) {
                        hint += "\n  " + ((r["u"] as? String) ?? "") + " → " + String((r["sh"] as? String ?? "").prefix(360))
                    }
                    rep.soft.append(at + "报错（" + String(msg.prefix(200)) + "）：字段路径和真实接口返回的结构对不上，或没处理空值。真实接口返回的结构：" + hint)
                }
            } else if name == "ReferenceError" {
                rep.issues.append(at + "用了 Scriptable 里不存在的变量或函数（" + String(msg.prefix(160)) + "）")
            } else if name == "TypeError", msg.contains("is not a function") || msg.contains("is not a constructor") {
                rep.issues.append(at + "调用了官方文档里没有的方法，或这个类不能这样创建（" + String(msg.prefix(200)) + "）")
            }
        }
        if let real = obj["real"] as? [[String: Any]] {
            for r in real { if let u = r["u"] as? String, !rep.real.contains(u) { rep.real.append(u) } }
        }
        if box != nil { return rep }
        if let unk = obj["unk"] as? [String] {
            for u in Set(unk).sorted().prefix(3) {
                rep.issues.append("给 " + u + " 赋值，但官方文档里没有这个属性：赋值会被忽略，多半是拼错了名字")
            }
        }
        return rep
    }

    // MARK: 真实取数（只在 App 里用；自检用替身，不联网）
    // 只 GET、只 https、不带 Cookie 和任何头里的凭据；地址里带密钥参数的不请求；重定向只允许去公网 https；响应超过 300 KB 或 5 秒没回来都当没取到
    nonisolated static func liveFetch(_ s: String) -> Resp? {
        guard let u = URL(string: s), u.scheme == "https", let host = u.host?.lowercased(),
              UserscriptSim.safeHost(host), !ScriptLinks.fakeHost(host), !hasSecretParam(u) else { return nil }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5
        cfg.timeoutIntervalForResource = 6
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        let d = FetchDelegate()
        let session = URLSession(configuration: cfg, delegate: d, delegateQueue: nil)
        var req = URLRequest(url: u)
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        session.dataTask(with: req).resume()
        let finished = d.sem.wait(timeout: .now() + 7) == .success
        session.invalidateAndCancel()
        guard finished, let r = d.result() else { return nil }
        return r
    }

    nonisolated static func hasSecretParam(_ u: URL) -> Bool {
        guard let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems else { return false }
        let names: Set<String> = ["key", "apikey", "api_key", "api-key", "token", "secret", "auth", "password", "pwd", "sig", "signature", "appid", "app_id", "authorization", "cookie", "session", "sid"]
        for i in items {
            let n = i.name.lowercased()
            if names.contains(n) || n.hasSuffix("key") || n.hasSuffix("token") || n.hasSuffix("secret") { return true }
        }
        return false
    }

    private final class FetchDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let sem = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var data = Data()
        private var status = 0
        private var failed = false
        private var tooBig = false
        static let cap = 300_000

        func result() -> Resp? {
            lock.lock()
            defer { lock.unlock() }
            if failed || tooBig || status == 0 { return nil }
            return Resp(status: status, text: String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self))
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            lock.lock()
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let len = response.expectedContentLength
            if len > Int64(Self.cap) { tooBig = true }
            let stop = tooBig
            lock.unlock()
            if stop { completionHandler(.cancel); sem.signal() } else { completionHandler(.allow) }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) {
            lock.lock()
            data.append(d)
            if data.count > Self.cap { tooBig = true }
            let stop = tooBig
            lock.unlock()
            if stop { dataTask.cancel(); sem.signal() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if error != nil { lock.lock(); failed = true; lock.unlock() }
            sem.signal()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            if let u = request.url, u.scheme == "https", let h = u.host?.lowercased(), UserscriptSim.safeHost(h) { completionHandler(request) } else { completionHandler(nil) }
        }
    }

    // 官方 API 声明（紧凑 JSON）：c 类（n 能否 new，i 实例成员，s 静态成员），o 全局对象，f 全局函数。
    // 成员值：() 开头是方法，后面是返回类型；s 字符串 n 数字 b 布尔 v 无 D 日期 a 任意，[x] 数组，其余是类名
    private static let api = #"""
{"c":{"Alert":{"i":{"addAction":"()v","addCancelAction":"()v","addDestructiveAction":"()v","addSecureTextField":"()TextField","addTextField":"()TextField","message":"s","present":"()n","presentAlert":"()n","presentSheet":"()n","textFieldValue":"()s","title":"s"},"n":1,"s":{}},"Calendar":{"i":{"allowsContentModifications":"b","color":"Color","identifier":"s","isSubscribed":"b","remove":"()v","save":"()v","supportsAvailability":"()b","title":"s"},"n":0,"s":{"createForReminders":"()Calendar","defaultForEvents":"()Calendar","defaultForReminders":"()Calendar","findOrCreateForReminders":"()Calendar","forEvents":"()[Calendar]","forEventsByTitle":"()Calendar","forReminders":"()[Calendar]","forRemindersByTitle":"()Calendar","presentPicker":"()[Calendar]"}},"CalendarEvent":{"i":{"addRecurrenceRule":"()v","attendees":"[]","availability":"a","calendar":"Calendar","endDate":"D","identifier":"s","isAllDay":"b","location":"s","notes":"s","presentEdit":"()CalendarEvent","remove":"()v","removeAllRecurrenceRules":"()v","save":"()v","startDate":"D","timeZone":"s","title":"s"},"n":1,"s":{"between":"()[CalendarEvent]","lastWeek":"()[CalendarEvent]","nextWeek":"()[CalendarEvent]","presentCreate":"()CalendarEvent","thisWeek":"()[CalendarEvent]","today":"()[CalendarEvent]","tomorrow":"()[CalendarEvent]","yesterday":"()[CalendarEvent]"}},"CallbackURL":{"i":{"addParameter":"()v","getURL":"()s","open":"()a"},"n":1,"s":{}},"Color":{"i":{"alpha":"n","blue":"n","green":"n","hex":"s","red":"n"},"n":1,"s":{"black":"()Color","blue":"()Color","brown":"()Color","clear":"()Color","cyan":"()Color","darkGray":"()Color","dynamic":"()Color","gray":"()Color","green":"()Color","lightGray":"()Color","magenta":"()Color","orange":"()Color","purple":"()Color","red":"()Color","white":"()Color","yellow":"()Color"}},"Contact":{"i":{"birthday":"D","dates":"a","departmentName":"s","emailAddresses":"[]","familyName":"s","givenName":"s","identifier":"s","image":"Image","isBirthdayAvailable":"b","isDatesAvailable":"b","isDepartmentNameAvailable":"b","isEmailAddressesAvailable":"b","isFamilyNameAvailable":"b","isGiveNameAvailable":"b","isImageAvailable":"b","isJobTitleAvailable":"b","isMiddleNameAvailable":"b","isNamePrefixAvailable":"b","isNicknameAvailable":"b","isNoteAvailable":"b","isOrganizationNameAvailable":"b","isPhoneNumbersAvailable":"b","isPostalAddressesAvailable":"b","isSocialProfilesAvailable":"b","isURLAddressesAvailable":"b","jobTitle":"s","middleName":"s","namePrefix":"s","nickname":"s","note":"s","organizationName":"s","phoneNumbers":"[]","postalAddresses":"[]","socialProfiles":"[]","urlAddresses":"a"},"n":1,"s":{"add":"()v","all":"()[Contact]","delete":"()v","inGroups":"()[Contact]","persistChanges":"()v","update":"()v"}},"ContactsContainer":{"i":{"identifier":"s","name":"s"},"n":0,"s":{"all":"()[ContactsContainer]","default":"()ContactsContainer","withIdentifier":"()ContactsContainer"}},"ContactsGroup":{"i":{"addMember":"()v","identifier":"s","name":"s","removeMember":"()v"},"n":1,"s":{"add":"()v","all":"()[ContactsGroup]","delete":"()v","update":"()v"}},"Data":{"i":{"getBytes":"()[n]","toBase64String":"()s","toRawString":"()s"},"n":0,"s":{"fromBase64String":"()Data","fromBytes":"()Data","fromFile":"()Data","fromJPEG":"()Data","fromPNG":"()Data","fromString":"()Data"}},"DateFormatter":{"i":{"date":"()D","dateFormat":"s","locale":"s","string":"()s","useFullDateStyle":"()v","useFullTimeStyle":"()v","useLongDateStyle":"()v","useLongTimeStyle":"()v","useMediumDateStyle":"()v","useMediumTimeStyle":"()v","useNoDateStyle":"()v","useNoTimeStyle":"()v","useShortDateStyle":"()v","useShortTimeStyle":"()v"},"n":1,"s":{}},"DatePicker":{"i":{"countdownDuration":"n","initialDate":"D","maximumDate":"D","minimumDate":"D","minuteInterval":"n","pickCountdownDuration":"()n","pickDate":"()D","pickDateAndTime":"()D","pickTime":"()D"},"n":1,"s":{}},"DrawContext":{"i":{"addPath":"()v","drawImageAtPoint":"()v","drawImageInRect":"()v","drawText":"()v","drawTextInRect":"()v","fill":"()v","fillEllipse":"()v","fillPath":"()v","fillRect":"()v","getImage":"()Image","opaque":"b","respectScreenScale":"b","setFillColor":"()v","setFont":"()v","setLineWidth":"()v","setStrokeColor":"()v","setTextAlignedCenter":"()v","setTextAlignedLeft":"()v","setTextAlignedRight":"()v","setTextColor":"()v","size":"Size","stroke":"()v","strokeEllipse":"()v","strokePath":"()v","strokeRect":"()v"},"n":1,"s":{}},"FileManager":{"i":{"addTag":"()v","allExtendedAttributes":"()[s]","allFileBookmarks":"()[]","allTags":"()[s]","bookmarkExists":"()b","bookmarkedPath":"()s","cacheDirectory":"()s","copy":"()v","createDirectory":"()v","creationDate":"()D","documentsDirectory":"()s","downloadFileFromiCloud":"()v","fileExists":"()b","fileExtension":"()s","fileName":"()s","fileSize":"()n","getUTI":"()s","isDirectory":"()b","isFileDownloaded":"()b","isFileStoredIniCloud":"()b","joinPath":"()s","libraryDirectory":"()s","listContents":"()[s]","modificationDate":"()D","move":"()v","read":"()Data","readExtendedAttribute":"()s","readImage":"()Image","readString":"()s","remove":"()v","removeExtendedAttribute":"()v","removeTag":"()v","temporaryDirectory":"()s","write":"()v","writeExtendedAttribute":"()v","writeImage":"()v","writeString":"()v"},"n":0,"s":{"iCloud":"()FileManager","local":"()FileManager"}},"Font":{"i":{},"n":1,"s":{"blackMonospacedSystemFont":"()Font","blackRoundedSystemFont":"()Font","blackSystemFont":"()Font","body":"()Font","boldMonospacedSystemFont":"()Font","boldRoundedSystemFont":"()Font","boldSystemFont":"()Font","callout":"()Font","caption1":"()Font","caption2":"()Font","footnote":"()Font","headline":"()Font","heavyMonospacedSystemFont":"()Font","heavyRoundedSystemFont":"()Font","heavySystemFont":"()Font","italicSystemFont":"()Font","largeTitle":"()Font","lightMonospacedSystemFont":"()Font","lightRoundedSystemFont":"()Font","lightSystemFont":"()Font","mediumMonospacedSystemFont":"()Font","mediumRoundedSystemFont":"()Font","mediumSystemFont":"()Font","regularMonospacedSystemFont":"()Font","regularRoundedSystemFont":"()Font","regularSystemFont":"()Font","semiboldMonospacedSystemFont":"()Font","semiboldRoundedSystemFont":"()Font","semiboldSystemFont":"()Font","subheadline":"()Font","systemFont":"()Font","thinMonospacedSystemFont":"()Font","thinRoundedSystemFont":"()Font","thinSystemFont":"()Font","title1":"()Font","title2":"()Font","title3":"()Font","ultraLightMonospacedSystemFont":"()Font","ultraLightRoundedSystemFont":"()Font","ultraLightSystemFont":"()Font"}},"Image":{"i":{"size":"Size"},"n":0,"s":{"fromData":"()Image","fromFile":"()Image"}},"LinearGradient":{"i":{"colors":"[Color]","endPoint":"Point","locations":"[n]","startPoint":"Point"},"n":1,"s":{}},"ListWidget":{"i":{"addAccessoryWidgetBackground":"b","addDate":"()WidgetDate","addImage":"()WidgetImage","addSpacer":"()WidgetSpacer","addStack":"()WidgetStack","addText":"()WidgetText","backgroundColor":"Color","backgroundGradient":"LinearGradient","backgroundImage":"Image","presentAccessoryCircular":"()v","presentAccessoryInline":"()v","presentAccessoryRectangular":"()v","presentExtraLarge":"()v","presentLarge":"()v","presentMedium":"()v","presentSmall":"()v","refreshAfterDate":"D","setPadding":"()v","spacing":"n","url":"s","useDefaultPadding":"()v"},"n":1,"s":{}},"Mail":{"i":{"addDataAttachment":"()v","addFileAttachment":"()v","addImageAttachment":"()v","bccRecipients":"[s]","body":"s","ccRecipients":"[s]","isBodyHTML":"b","preferredSendingEmailAddress":"s","send":"()v","subject":"s","toRecipients":"[s]"},"n":1,"s":{}},"Message":{"i":{"addDataAttachment":"()v","addFileAttachment":"()v","addImageAttachment":"()v","body":"s","recipients":"[s]","send":"()v"},"n":1,"s":{}},"Notification":{"i":{"actions":"[]","addAction":"()v","badge":"n","body":"s","deliveryDate":"D","identifier":"s","nextTriggerDate":"D","openURL":"s","preferredContentHeight":"n","remove":"()v","schedule":"()v","scriptName":"s","setDailyTrigger":"()v","setTriggerDate":"()v","setWeeklyTrigger":"()v","sound":"a","subtitle":"s","threadIdentifier":"s","title":"s","userInfo":"a"},"n":1,"s":{"allDelivered":"()[Notification]","allPending":"()[Notification]","removeAllDelivered":"()v","removeAllPending":"()v","removeDelivered":"()v","removePending":"()v","resetCurrent":"()v"}},"Path":{"i":{"addCurve":"()v","addEllipse":"()v","addLine":"()v","addLines":"()v","addQuadCurve":"()v","addRect":"()v","addRects":"()v","addRoundedRect":"()v","closeSubpath":"()v","move":"()v"},"n":1,"s":{}},"Point":{"i":{"x":"n","y":"n"},"n":1,"s":{}},"Rect":{"i":{"height":"n","maxX":"n","maxY":"n","minX":"n","minY":"n","origin":"Point","size":"Size","width":"n","x":"n","y":"n"},"n":1,"s":{}},"RecurrenceRule":{"i":{},"n":0,"s":{"complexMonthly":"()RecurrenceRule","complexMonthlyEndDate":"()RecurrenceRule","complexMonthlyOccurrenceCount":"()RecurrenceRule","complexWeekly":"()RecurrenceRule","complexWeeklyEndDate":"()RecurrenceRule","complexWeeklyOccurrenceCount":"()RecurrenceRule","complexYearly":"()RecurrenceRule","complexYearlyEndDate":"()RecurrenceRule","complexYearlyOccurrenceCount":"()RecurrenceRule","daily":"()RecurrenceRule","dailyEndDate":"()RecurrenceRule","dailyOccurrenceCount":"()RecurrenceRule","monthly":"()RecurrenceRule","monthlyEndDate":"()RecurrenceRule","monthlyOccurrenceCount":"()RecurrenceRule","weekly":"()RecurrenceRule","weeklyEndDate":"()RecurrenceRule","weeklyOccurrenceCount":"()RecurrenceRule","yearly":"()RecurrenceRule","yearlyEndDate":"()RecurrenceRule","yearlyOccurrenceCount":"()RecurrenceRule"}},"RelativeDateTimeFormatter":{"i":{"locale":"s","string":"()s","useNamedDateTimeStyle":"()v","useNumericDateTimeStyle":"()v"},"n":1,"s":{}},"Reminder":{"i":{"addRecurrenceRule":"()v","calendar":"Calendar","completionDate":"D","creationDate":"D","dueDate":"D","dueDateIncludesTime":"b","identifier":"s","isCompleted":"b","isOverdue":"b","notes":"s","priority":"n","remove":"()v","removeAllRecurrenceRules":"()v","save":"()v","title":"s"},"n":1,"s":{"all":"()[Reminder]","allCompleted":"()[Reminder]","allDueBetween":"()[Reminder]","allDueLastWeek":"()[Reminder]","allDueNextWeek":"()[Reminder]","allDueThisWeek":"()[Reminder]","allDueToday":"()[Reminder]","allDueTomorrow":"()[Reminder]","allDueYesterday":"()[Reminder]","allIncomplete":"()[Reminder]","completedBetween":"()[Reminder]","completedDueBetween":"()[Reminder]","completedDueLastWeek":"()[Reminder]","completedDueNextWeek":"()[Reminder]","completedDueThisWeek":"()[Reminder]","completedDueToday":"()[Reminder]","completedDueTomorrow":"()[Reminder]","completedDueYesterday":"()[Reminder]","completedLastWeek":"()[Reminder]","completedThisWeek":"()[Reminder]","completedToday":"()[Reminder]","incompleteDueBetween":"()[Reminder]","incompleteDueLastWeek":"()[Reminder]","incompleteDueNextWeek":"()[Reminder]","incompleteDueThisWeek":"()[Reminder]","incompleteDueToday":"()[Reminder]","incompleteDueTomorrow":"()[Reminder]","incompleteDueYesterday":"()[Reminder]","scheduled":"()[Reminder]"}},"Request":{"i":{"addFileDataToMultipart":"()v","addFileToMultipart":"()v","addImageToMultipart":"()v","addParameterToMultipart":"()v","allowInsecureRequest":"b","body":"a","headers":"a","load":"()Data","loadImage":"()Image","loadJSON":"()a","loadString":"()s","method":"s","onRedirect":"a","response":"a","timeoutInterval":"n","url":"s"},"n":1,"s":{}},"SFSymbol":{"i":{"applyBlackWeight":"()v","applyBoldWeight":"()v","applyFont":"()v","applyHeavyWeight":"()v","applyLightWeight":"()v","applyMediumWeight":"()v","applyRegularWeight":"()v","applySemiboldWeight":"()v","applyThinWeight":"()v","applyUltraLightWeight":"()v","image":"Image"},"n":0,"s":{"named":"()SFSymbol"}},"Size":{"i":{"height":"n","width":"n"},"n":1,"s":{}},"TextField":{"i":{"centerAlignText":"()v","font":"Font","isSecure":"b","leftAlignText":"()v","placeholder":"s","rightAlignText":"()v","setDecimalPadKeyboard":"()v","setDefaultKeyboard":"()v","setEmailAddressKeyboard":"()v","setNumberPadKeyboard":"()v","setNumbersAndPunctuationKeyboard":"()v","setPhonePadKeyboard":"()v","setTwitterKeyboard":"()v","setURLKeyboard":"()v","setWebSearchKeyboard":"()v","text":"s","textColor":"Color"},"n":0,"s":{}},"Timer":{"i":{"repeats":"b","timeInterval":"n"},"n":1,"s":{"schedule":"()a"}},"UITable":{"i":{"addRow":"()v","present":"()v","reload":"()v","removeAllRows":"()v","removeRow":"()v","showSeparators":"b"},"n":1,"s":{}},"UITableCell":{"i":{"centerAligned":"()v","dismissOnTap":"b","leftAligned":"()v","onTap":"a","rightAligned":"()v","subtitleColor":"Color","subtitleFont":"Font","titleColor":"Color","titleFont":"Font","widthWeight":"n"},"n":0,"s":{"button":"()UITableCell","image":"()UITableCell","imageAtURL":"()UITableCell","text":"()UITableCell"}},"UITableRow":{"i":{"addButton":"()UITableCell","addCell":"()v","addImage":"()UITableCell","addImageAtURL":"()UITableCell","addText":"()UITableCell","backgroundColor":"Color","cellSpacing":"n","dismissOnSelect":"b","height":"n","isHeader":"b","onSelect":"a"},"n":1,"s":{}},"WebView":{"i":{"evaluateJavaScript":"()a","getHTML":"()a","loadFile":"()v","loadHTML":"()v","loadRequest":"()v","loadURL":"()v","present":"()v","shouldAllowRequest":"a","waitForLoad":"()a"},"n":1,"s":{"loadFile":"()v","loadHTML":"()v","loadURL":"()v"}},"WidgetDate":{"i":{"applyDateStyle":"()v","applyOffsetStyle":"()v","applyRelativeStyle":"()v","applyTimeStyle":"()v","applyTimerStyle":"()v","centerAlignText":"()v","date":"D","font":"Font","leftAlignText":"()v","lineLimit":"n","minimumScaleFactor":"n","rightAlignText":"()v","shadowColor":"Color","shadowOffset":"Point","shadowRadius":"n","textColor":"Color","textOpacity":"n","url":"s"},"n":0,"s":{}},"WidgetImage":{"i":{"applyFillingContentMode":"()v","applyFittingContentMode":"()v","borderColor":"Color","borderWidth":"n","centerAlignImage":"()v","containerRelativeShape":"b","cornerRadius":"n","image":"Image","imageOpacity":"n","imageSize":"Size","leftAlignImage":"()v","resizable":"b","rightAlignImage":"()v","tintColor":"Color","url":"s"},"n":0,"s":{}},"WidgetSpacer":{"i":{"length":"n"},"n":0,"s":{}},"WidgetStack":{"i":{"addDate":"()WidgetDate","addImage":"()WidgetImage","addSpacer":"()WidgetSpacer","addStack":"()WidgetStack","addText":"()WidgetText","backgroundColor":"Color","backgroundGradient":"LinearGradient","backgroundImage":"Image","borderColor":"Color","borderWidth":"n","bottomAlignContent":"()v","centerAlignContent":"()v","cornerRadius":"n","layoutHorizontally":"()v","layoutVertically":"()v","setPadding":"()v","size":"Size","spacing":"n","topAlignContent":"()v","url":"s","useDefaultPadding":"()v"},"n":0,"s":{}},"WidgetText":{"i":{"centerAlignText":"()v","font":"Font","leftAlignText":"()v","lineLimit":"n","minimumScaleFactor":"n","rightAlignText":"()v","shadowColor":"Color","shadowOffset":"Point","shadowRadius":"n","text":"s","textColor":"Color","textOpacity":"n","url":"s"},"n":0,"s":{}},"XMLParser":{"i":{"didStartDocument":"a","parse":"()b","string":"s"},"n":1,"s":{}}},"f":{"atob":"s","btoa":"s","importModule":"a","log":"v","logError":"v","logWarning":"v"},"o":{"Device":{"batteryLevel":"()n","isCharging":"()b","isDischarging":"()b","isFaceDown":"()b","isFaceUp":"()b","isFullyCharged":"()b","isInLandscapeLeft":"()b","isInLandscapeRight":"()b","isInPortrait":"()b","isInPortraitUpsideDown":"()b","isPad":"()b","isPhone":"()b","isUsingDarkAppearance":"()b","language":"()s","locale":"()s","model":"()s","name":"()s","preferredLanguages":"()[s]","screenBrightness":"()n","screenResolution":"()Size","screenScale":"()n","screenSize":"()Size","setScreenBrightness":"()v","systemName":"()s","systemVersion":"()s","volume":"()n"},"Dictation":{"start":"()s"},"DocumentPicker":{"export":"()[s]","exportData":"()[s]","exportImage":"()[s]","exportString":"()[s]","open":"()[s]","openFile":"()s","openFolder":"()s"},"Keychain":{"contains":"()b","get":"()s","remove":"()v","set":"()v"},"Location":{"current":"()a","reverseGeocode":"()[]","setAccuracyToBest":"()v","setAccuracyToHundredMeters":"()v","setAccuracyToKilometer":"()v","setAccuracyToTenMeters":"()v","setAccuracyToThreeKilometers":"()v"},"Pasteboard":{"copy":"()v","copyImage":"()v","copyString":"()v","paste":"()s","pasteImage":"()Image","pasteString":"()s"},"Photos":{"fromCamera":"()Image","fromLibrary":"()Image","latestPhoto":"()Image","latestPhotos":"()[Image]","latestScreenshot":"()Image","latestScreenshots":"()[Image]","removeLatestPhoto":"()v","removeLatestPhotos":"()v","removeLatestScreenshot":"()v","removeLatestScreenshots":"()v","save":"()v"},"QuickLook":{"present":"()v"},"Safari":{"open":"()v","openInApp":"()v"},"Script":{"complete":"()v","name":"()s","setShortcutOutput":"()v","setWidget":"()v"},"ShareSheet":{"present":"()a"},"Speech":{"speak":"()v"},"URLScheme":{"forOpeningScript":"()s","forOpeningScriptSettings":"()s","forRunningScript":"()s"},"UUID":{"string":"()s"},"args":{"fileURLs":"[s]","images":"[Image]","notification":"Notification","plainTexts":"[s]","queryParameters":"a","shortcutParameter":"a","urls":"[s]","widgetParameter":"a"},"config":{"runsFromHomeScreen":"b","runsInAccessoryWidget":"b","runsInActionExtension":"b","runsInApp":"b","runsInNotification":"b","runsInWidget":"b","runsWithSiri":"b","widgetFamily":"a"},"console":{"error":"()v","log":"()v","warn":"()v"},"module":{"exports":"a","filename":"s"}}}
"""#

    private static let harness = #"""
// Scriptable 模拟环境：按官方 API 声明（@types/scriptable-ios 1.7.9）造出每个类和全局对象，
// 不存在的成员读出来是 undefined（和真机一样），调用就会抛 TypeError；联网、文件、界面都是空实现。
(function () {
  var G = (function () { return this; })();
  var API = JSON.parse(__apiJSON);
  var FLAG = __flag;
  var unknownSets = [];
  G.__unk = unknownSets;
  var PASS = { then: 1, toString: 1, valueOf: 1, toJSON: 1, constructor: 1, inspect: 1, hasOwnProperty: 1, isPrototypeOf: 1, propertyIsEnumerable: 1, toLocaleString: 1 };
  var ctors = {};

  // 宽松占位：什么都能读、能调、能迭代，用于类型是 any 的结果（比如 loadJSON 的返回值）
  function lenient() {
    var f = function () {};
    var p = new Proxy(f, {
      get: function (t, k) {
        if (k === "then") return undefined;
        if (k === Symbol.toPrimitive) return function (h) { return h === "number" ? 1 : "stub"; };
        if (k === Symbol.iterator) return function () { var d = false; return { next: function () { if (d) return { done: true }; d = true; return { value: p, done: false }; } }; };
        if (k === "length") return 1;
        if (k === "toString") return function () { return "stub"; };
        if (k === "valueOf") return function () { return 1; };
        if (k === "toJSON") return function () { return "stub"; };
        if (typeof k === "symbol") return undefined;
        return p;
      },
      apply: function () { return p; },
      construct: function () { return p; },
      has: function () { return true; },
      set: function () { return true; }
    });
    return p;
  }

  function mk(t) {
    if (!t || t === "a") return lenient();
    if (t === "s") return "stub";
    if (t === "n") return 1;
    if (t === "b") return FLAG;
    if (t === "v") return undefined;
    if (t === "D") return new Date();
    if (t.charAt(0) === "[") { var e = t.slice(1, -1); return [e ? mk(e) : lenient()]; }
    if (API.c[t]) return inst(t);
    return lenient();
  }

  function handler(name, members, store, base) {
    return {
      get: function (o, k) {
        if (typeof k === "symbol") return Reflect.get(o, k);
        if (Object.prototype.hasOwnProperty.call(store, k)) return store[k];
        var m = members[k];
        if (m === undefined || !Object.prototype.hasOwnProperty.call(members, k)) {
          return (k in PASS) ? Reflect.get(o, k) : undefined;
        }
        if (m.slice(0, 2) === "()") {
          var rt = m.slice(2);
          var f = function () { return mk(rt); };
          store[k] = f;
          return f;
        }
        var v = mk(m);
        store[k] = v;
        return v;
      },
      set: function (o, k, v) {
        if (typeof k !== "symbol" && !Object.prototype.hasOwnProperty.call(members, k) && !Object.prototype.hasOwnProperty.call(store, k)) unknownSets.push(name + "." + String(k));
        store[k] = v;
        return true;
      },
      has: function (o, k) { return Object.prototype.hasOwnProperty.call(store, k) || Object.prototype.hasOwnProperty.call(members, k) || (k in o); }
    };
  }

  function inst(t) {
    var target = Object.create(ctors[t].prototype);
    return new Proxy(target, handler(t, API.c[t].i, {}));
  }

  Object.keys(API.c).forEach(function (name) {
    var C = API.c[name];
    var F;
    if (C.n) {
      F = function () { return inst(name); };
    } else {
      F = function () { throw new TypeError(name + " is not a constructor"); };
    }
    Object.keys(C.s).forEach(function (k) {
      var m = C.s[k];
      if (m.slice(0, 2) === "()") {
        var rt = m.slice(2);
        F[k] = function () { return mk(rt); };
      } else {
        Object.defineProperty(F, k, { get: function () { return mk(m); }, configurable: true });
      }
    });
    ctors[name] = F;
    G[name] = F;
  });
  Object.keys(API.o).forEach(function (name) {
    G[name] = new Proxy({}, handler(name, API.o[name], {}));
  });
  Object.keys(API.f).forEach(function (n) {
    var rt = API.f[n];
    G[n] = function () { return mk(rt); };
  });
  // 这些网页环境里常见的全局：不确定 Scriptable 有没有，就放行，不当成错误
  ["URL", "URLSearchParams", "TextEncoder", "TextDecoder", "structuredClone", "performance", "exports"].forEach(function (n) { if (!(n in G)) G[n] = lenient(); });
  // ---- 真实数据试跑：只有 App 提供了 __fetch 才启用 ----
  var REAL = [];
  G.__real = REAL;
  function shape(v, d) {
    if (v === null) return "null";
    if (Array.isArray(v)) return v.length === 0 ? "[]" : "[" + shape(v[0], d + 1) + " x" + v.length + "]";
    var t = typeof v;
    if (t !== "object") return t;
    if (d >= 3) return "{...}";
    var ks = Object.keys(v);
    var out = ks.slice(0, 14).map(function (k) { return k + ":" + shape(v[k], d + 1); });
    return "{" + out.join(", ") + (ks.length > 14 ? ", ...(" + ks.length + " keys)" : "") + "}";
  }
  function noteReal(url, sh) {
    var u = String(url).split("?")[0];
    for (var i = 0; i < REAL.length; i++) if (REAL[i].u === u) return;
    REAL.push({ u: u, sh: sh });
  }
  function realLoad(store, kind) {
    var fb = function () { return kind === "json" ? lenient() : "stub"; };
    var url = store.url;
    if (typeof url !== "string" || !/^https:\/\//i.test(url)) return fb();
    if (String(store.method).toUpperCase() !== "GET" || store.body !== undefined) return fb();
    if (store.headers !== undefined) {
      var hs = "";
      try { hs = JSON.stringify(store.headers) || ""; } catch (e) { hs = "x"; }
      if (/authorization|api[-_]?key|token|cookie|secret|bearer/i.test(hs)) return fb();
    }
    var raw = __fetch(url);
    if (!raw) return fb();
    var o;
    try { o = JSON.parse(raw); } catch (e) { return fb(); }
    if (o.s !== 200 || typeof o.t !== "string") return fb();
    var parsed, isJSON = true;
    try { parsed = JSON.parse(o.t); } catch (e) { isJSON = false; }
    if (kind === "json" && !isJSON) return fb();
    store.response = { url: url, statusCode: 200, mimeType: isJSON ? "application/json" : "text/plain", textEncodingName: "utf-8", headers: {} };
    noteReal(url, isJSON ? shape(parsed, 0) : "text, " + o.t.length + " chars");
    return kind === "json" ? parsed : o.t;
  }
  if (typeof __fetch === "function" && ctors.Request) {
    var RF = function (url) {
      var store = {};
      var o = new Proxy(Object.create(ctors.Request.prototype), handler("Request", API.c.Request.i, store));
      store.url = typeof url === "string" ? url : "https://stub.invalid/";
      store.method = "GET";
      store.loadJSON = function () { return realLoad(store, "json"); };
      store.loadString = function () { return realLoad(store, "string"); };
      return o;
    };
    RF.prototype = ctors.Request.prototype;
    ctors.Request = G.Request = RF;
  }
  G.setTimeout = function (f) { Promise.resolve().then(f); return 1; };
  G.setInterval = function () { return 1; };
  G.clearTimeout = G.clearInterval = function () {};
  G.queueMicrotask = function (f) { Promise.resolve().then(f); };
  var __n = 0;
  G.__tick = function () { if ((++__n & 1023) === 0) __chk(__n); };
})();

"""#
}
