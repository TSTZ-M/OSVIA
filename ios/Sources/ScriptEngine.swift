import Foundation
import JavaScriptCore
import CryptoKit

// MARK: 脚本引擎：系统自带的 JavaScriptCore 沙盒 + 一组受限的原生函数
// 脚本看不到屏幕、文件和别的 App；联网只允许 https 公开地址；存储、通知、调用大模型都有次数上限。
final class ScriptBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var http = 0
    var asks = 0
    var notes = 0
    var slept = 0

    func log(_ s: String) {
        lock.lock()
        if lines.count < 200 { lines.append(String(s.prefix(2000))) }
        lock.unlock()
    }

    var logs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}

// 跨线程交接结果用，避免闭包直接修改外面的变量
private final class Slot: @unchecked Sendable {
    var text = ""
    var hits: [[String: String]] = []
    var data: Data?
    var resp: URLResponse?
    var error: Error?
}

enum ScriptEngine {
    struct Outcome {
        var ok: Bool
        var output: String
        var logs: [String]
        var ms: Int
    }

    static let maxHTTP = 20
    static let maxAsk = 3
    static let maxNotify = 3

    // MARK: 一段 JS 里把原生函数包装成顺手的写法
    private static let prelude = """
    var console={log:__log,info:__log,warn:__log,error:__log,debug:__log};
    var window={};
    var __n=0;function __tick(){if((++__n&1023)===0)__chk(__n)}
    var setTimeout=function(f){try{f()}catch(e){};return 0};
    var setInterval=function(){return 0};
    var clearTimeout=function(){};
    function httpGet(u,h){return __http('GET',String(u),'',h||{})}
    function httpPost(u,b,h){return __http('POST',String(u),(typeof b==='string')?b:JSON.stringify(b==null?{}:b),h||{})}
    function httpPut(u,b,h){return __http('PUT',String(u),(typeof b==='string')?b:JSON.stringify(b==null?{}:b),h||{})}
    function httpDelete(u,h){return __http('DELETE',String(u),'',h||{})}
    function fetchJSON(u,h){var r=httpGet(u,h);try{return JSON.parse(r.body)}catch(e){return null}}
    function ask(p,s){return __ask(String(p),s?String(s):'')}
    var store={
      get:function(k,d){var v=__storeGet(String(k));if(v===null||v===undefined)return d===undefined?null:d;try{return JSON.parse(v)}catch(e){return v}},
      set:function(k,v){return __storeSet(String(k),JSON.stringify(v))},
      remove:function(k){return __storeDel(String(k))},
      keys:function(){return __storeKeys()}
    };
    var params={};
    try{var __p=JSON.parse(__input);if(__p&&typeof __p==='object')params=__p}catch(e){}
    """

    // 纯 JS 的补充函数：网页/订阅解析、URL、宽松 JSON。放在原生函数之后加载
    private static let prelude2 = #"""
    function atob(s){return unbase64(String(s))}
    function btoa(s){return base64(String(s))}
    function structuredClone(o){return o===undefined?undefined:JSON.parse(JSON.stringify(o))}
    function __ent(s){
      var T={amp:'&',lt:'<',gt:'>',quot:'"',apos:"'",nbsp:' ',hellip:'…',mdash:'—',ndash:'–',lsquo:'‘',rsquo:'’',ldquo:'“',rdquo:'”',copy:'©',middot:'·',times:'×'};
      return String(s).replace(/&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/g,function(m,e){
        if(e.charAt(0)==='#'){var n=(e.charAt(1)==='x'||e.charAt(1)==='X')?parseInt(e.slice(2),16):parseInt(e.slice(1),10);return(n>0&&n<1114112)?String.fromCodePoint(n):m}
        return T.hasOwnProperty(e)?T[e]:m});
    }
    function htmlText(h){
      h=String(h==null?'':h);
      h=h.replace(/<(script|style|noscript|template|svg)[\s\S]*?<\/\1>/gi,' ').replace(/<!--[\s\S]*?-->/g,' ');
      h=h.replace(/<\/(?:p|div|li|tr|h[1-6]|section|article|blockquote|pre|ul|ol|table)>|<br\s*\/?>/gi,'\n').replace(/<[^>]+>/g,' ');
      return __ent(h).replace(/[ \t ]+/g,' ').replace(/ *\n */g,'\n').replace(/\n{3,}/g,'\n\n').trim();
    }
    function __dots(p){
      var q='',i=p.search(/[?#]/);if(i>=0){q=p.slice(i);p=p.slice(0,i)}
      var out=[],seg=p.split('/');
      for(var k=0;k<seg.length;k++){var s=seg[k];if(s==='..'){if(out.length>1)out.pop()}else if(s!=='.'){out.push(s)}}
      return out.join('/')+q;
    }
    function __resolve(h,base){
      h=String(h).trim();
      if(/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(h)||!base)return h;
      var m=/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^\/?#]*)([^?#]*)/.exec(base);
      if(!m)return h;
      var origin=m[1]+'//'+m[2];
      if(h.indexOf('//')===0)return m[1]+h;
      if(h.charAt(0)==='/')return origin+__dots(h);
      if(h.charAt(0)==='?')return origin+m[3]+h;
      if(h.charAt(0)==='#')return origin+m[3]+((/\?[^#]*/.exec(base)||[''])[0])+h;
      return origin+__dots(m[3].replace(/[^\/]*$/,'')+h);
    }
    function htmlLinks(h,base){
      var out=[],seen={},m,re=/<a\s[^>]*?href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))[^>]*>([\s\S]*?)<\/a>/gi;
      h=String(h==null?'':h);
      while((m=re.exec(h))&&out.length<500){
        var href=__ent(m[1]||m[2]||m[3]||'').trim();
        if(!href||/^(#|javascript:|mailto:|tel:)/i.test(href))continue;
        href=__resolve(href,base);
        if(seen[href])continue;seen[href]=1;
        out.push({text:htmlText(m[4]).replace(/\s+/g,' '),href:href});
      }
      return out;
    }
    function parseFeed(x){
      x=String(x||'');var out=[],m,re=/<(item|entry)(?:\s[^>]*)?>([\s\S]*?)<\/\1>/gi;
      function tag(b,t){var r=new RegExp('<'+t+'(?:\\s[^>]*)?>([\\s\\S]*?)</'+t+'>','i').exec(b);
        return r?htmlText(__ent(r[1].replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g,'$1'))):''}
      while((m=re.exec(x))&&out.length<50){
        var b=m[2],link=tag(b,'link');
        if(!link){var a=/<link\b[^>]*?href\s*=\s*["']([^"']+)["']/i.exec(b);link=a?__ent(a[1]):''}
        var ds=tag(b,'pubDate')||tag(b,'published')||tag(b,'updated')||tag(b,'dc:date'),ts=ds?new Date(ds).getTime():NaN;
        out.push({title:tag(b,'title'),link:link,date:isNaN(ts)?null:ts,summary:(tag(b,'description')||tag(b,'summary')||tag(b,'content')).slice(0,500)});
      }
      return out;
    }
    function URLSearchParams(init){
      var L=[];
      function dec(x){try{return decodeURIComponent(String(x).replace(/\+/g,' '))}catch(e){return String(x)}}
      if(typeof init==='string'){
        init.replace(/^\?/,'').split('&').forEach(function(p){if(!p)return;var i=p.indexOf('=');L.push(i<0?[dec(p),'']:[dec(p.slice(0,i)),dec(p.slice(i+1))])});
      }else if(init&&typeof init==='object'){
        Object.keys(init).forEach(function(k){L.push([k,String(init[k])])});
      }
      this.get=function(k){for(var i=0;i<L.length;i++)if(L[i][0]===k)return L[i][1];return null};
      this.getAll=function(k){return L.filter(function(p){return p[0]===k}).map(function(p){return p[1]})};
      this.has=function(k){return L.some(function(p){return p[0]===k})};
      this.append=function(k,v){L.push([String(k),String(v)])};
      this.set=function(k,v){var d=false;L=L.filter(function(p){if(p[0]!==k)return true;if(d)return false;d=true;p[1]=String(v);return true});if(!d)L.push([String(k),String(v)])};
      this['delete']=function(k){L=L.filter(function(p){return p[0]!==k})};
      this.forEach=function(f){L.forEach(function(p){f(p[1],p[0])})};
      this.keys=function(){return L.map(function(p){return p[0]})};
      this.entries=function(){return L.map(function(p){return[p[0],p[1]]})};
      this.toString=function(){return L.map(function(p){return encodeURIComponent(p[0])+'='+encodeURIComponent(p[1])}).join('&')};
    }
    function URL(u,base){
      u=__resolve(String(u),base?String(base):'');
      var m=/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/(?:([^\/?#@]*)@)?([^\/?#:]*)(?::(\d+))?([^?#]*)(\?[^#]*)?(#.*)?$/.exec(u);
      if(!m)throw new TypeError('Invalid URL: '+u);
      this.protocol=m[1].toLowerCase();
      this.username=(m[2]||'').split(':')[0];
      this.hostname=m[3].toLowerCase();
      this.port=m[4]||'';
      this.host=this.hostname+(this.port?':'+this.port:'');
      this.origin=this.protocol+'//'+this.host;
      this.pathname=m[5]||'/';
      this.search=(m[6]&&m[6]!=='?')?m[6]:'';
      this.hash=(m[7]&&m[7]!=='#')?m[7]:'';
      this.searchParams=new URLSearchParams(this.search);
      this.href=this.origin+this.pathname+this.search+this.hash;
      this.toString=function(){return this.href};
    }
    function fetch(u,o){
      o=o||{};var m=String(o.method||'GET').toUpperCase(),h=o.headers||{};
      if(typeof h.forEach==='function'&&!Array.isArray(h)){var hh={};h.forEach(function(v,k){hh[k]=v});h=hh}
      var b=o.body==null?'':(typeof o.body==='string'?o.body:JSON.stringify(o.body));
      if(o.body!=null&&typeof o.body!=='string'&&!Object.keys(h).some(function(k){return k.toLowerCase()==='content-type'}))h=Object.assign({'Content-Type':'application/json'},h);
      var r=__http(m,String(u),b,h);
      if(!r||r.status===0)return Promise.reject(new TypeError((r&&r.error)||'Network request failed'));
      var text=r.body==null?'':String(r.body);
      return Promise.resolve({ok:r.ok,status:r.status,statusText:r.ok?'OK':'',url:String(u),
        headers:{get:function(k){var hs=r.headers||{};for(var x in hs)if(x.toLowerCase()===String(k).toLowerCase())return hs[x];return null}},
        text:function(){return Promise.resolve(text)},
        json:function(){try{return Promise.resolve(JSON.parse(text))}catch(e){return Promise.reject(e)}}});
    }
    var performance={now:function(){return Date.now()}};
    var crypto={randomUUID:function(){return uuid()}};
    var localStorage={getItem:function(k){var v=store.get(String(k));return v==null?null:String(v)},setItem:function(k,v){store.set(String(k),String(v))},removeItem:function(k){store.remove(String(k))}};
    function queueMicrotask(f){Promise.resolve().then(f)}
    function parseJSON(t){
      t=String(t==null?'':t).replace(/^\s*```(?:json)?\s*/i,'').replace(/\s*```\s*$/,'').trim();
      try{return JSON.parse(t)}catch(e){}
      var a=t.search(/[\[{]/);if(a<0)return null;
      var b=t.lastIndexOf(t.charAt(a)==='{'?'}':']');if(b<=a)return null;
      try{return JSON.parse(t.slice(a,b+1))}catch(e){return null}
    }
    function askJSON(p,s){return parseJSON(ask(String(p)+'\n只输出一个合法的 JSON，不要解释，不要 Markdown 代码块。',s||'你是严谨的数据提取助手，只输出 JSON。'))}
    """#

    private static let userSrc = "osvia-user.js"
    private static let preludeSrc = "osvia-prelude.js"

    // 报错说清楚：类别 + 行号 + 引擎原话（让用户和自动修复的模型都知道错在哪）
    static func describe(_ raw: String, line: Int?) -> String {
        let label = friendly(raw)
        let loc = line.map { "（第 \($0) 行）" } ?? ""
        let detail = String(raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces).prefix(160))
        if detail.isEmpty { return label + loc }
        // 没有归类的报错本身就是人话（例如运行过久被中止）
        if label == String(raw.prefix(80)) { return detail + loc }
        return label + loc + "：" + detail
    }

    static func blockedHost(_ h: String) -> Bool {
        let host = h.lowercased()
        if host == "localhost" || !host.contains(".") || host.contains(":") { return true }
        for s in [".local", ".internal", ".lan", ".home.arpa", ".localdomain"] where host.hasSuffix(s) { return true }
        let p = host.split(separator: ".").compactMap { Int($0) }
        if p.count == 4 {
            if p[0] == 10 || p[0] == 127 || p[0] == 0 || p[0] >= 224 { return true }
            if p[0] == 169 && p[1] == 254 { return true }
            if p[0] == 192 && p[1] == 168 { return true }
            if p[0] == 172 && (16...31).contains(p[1]) { return true }
            if p[0] == 100 && (64...127).contains(p[1]) { return true }
        }
        return false
    }

    private static func failDict(_ msg: String) -> [String: Any] {
        ["ok": false, "status": 0, "body": "", "error": msg, "headers": [String: String]()]
    }

    // 同步请求：脚本是同步写法，所以这里阻塞当前（后台）线程，最多 12 秒
    static func request(_ method: String, _ urlStr: String, body: String, headers: [String: Any], box: ScriptBox) -> [String: Any] {
        box.http += 1
        guard box.http <= maxHTTP else { return failDict("联网次数太多：每次运行最多 \(maxHTTP) 次") }
        guard let url = URL(string: urlStr), url.scheme == "https", let host = url.host, !blockedHost(host) else {
            return failDict("只能访问公开的 https 地址")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 10
        req.setValue("OSVIA-Script/1.0", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers {
            let key = k.trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !["host", "content-length"].contains(key.lowercased()), let s = v as? String else { continue }
            req.setValue(s, forHTTPHeaderField: key)
        }
        if method != "GET" && !body.isEmpty {
            req.httpBody = Data(body.utf8)
            if req.value(forHTTPHeaderField: "Content-Type") == nil {
                let t = body.trimmingCharacters(in: .whitespaces)
                req.setValue(t.hasPrefix("{") || t.hasPrefix("[") ? "application/json" : "application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            }
        }
        let slot = Slot()
        let sem = DispatchSemaphore(value: 0)
        let task = URLSession.shared.dataTask(with: req) { d, r, e in
            slot.data = d
            slot.resp = r
            slot.error = e
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + 12) == .timedOut {
            task.cancel()
            return failDict("请求超时")
        }
        if let e = slot.error { return failDict(e.localizedDescription) }
        let code = (slot.resp as? HTTPURLResponse)?.statusCode ?? 0
        var hs: [String: String] = [:]
        for (k, v) in (slot.resp as? HTTPURLResponse)?.allHeaderFields ?? [:] {
            if let k = k as? String, let v = v as? String { hs[k.lowercased()] = v }
        }
        let text = String(decoding: (slot.data ?? Data()).prefix(400_000), as: UTF8.self)
        return ["ok": (200..<300).contains(code), "status": code, "body": text, "headers": hs]
    }

    // MARK: 脚本私有存储（数据库 kv 表）：每个脚本最多 200 项，每项最多 64KB
    private static func kvPrefix(_ name: String) -> String { "skill.kv.\(name)." }

    static func storeKeys(_ name: String) -> [String] {
        let p = kvPrefix(name)
        return DB.shared.rows("SELECT k FROM kv WHERE substr(k,1,?)=?", [p.unicodeScalars.count, p]).map { String($0.s("k").dropFirst(p.count)) }
    }

    static func clearStore(_ name: String) {
        let p = kvPrefix(name)
        DB.shared.run("DELETE FROM kv WHERE substr(k,1,?)=?", [p.unicodeScalars.count, p])
        DB.shared.run("DELETE FROM kv WHERE k=?", ["skill.last." + name])
    }

    // MARK: 文本化：对象转 JSON
    private static func jsText(_ v: JSValue) -> String {
        if v.isString { return v.toString() ?? "" }
        if v.isUndefined { return "undefined" }
        if v.isNull { return "null" }
        if v.isObject, let j = v.context.objectForKeyedSubscript("JSON")?.invokeMethod("stringify", withArguments: [v]), j.isString {
            return j.toString() ?? ""
        }
        return v.toString() ?? ""
    }

    private static func hex<D: Sequence>(_ d: D) -> String where D.Element == UInt8 {
        d.map { String(format: "%02x", $0) }.joined()
    }

    private static func looksLikeFunction(_ code: String) -> Bool {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("function") || t.hasPrefix("(") || t.hasPrefix("async") || t.range(of: "^[A-Za-z_$][A-Za-z0-9_$]*\\s*=>", options: .regularExpression) != nil
    }

    enum Mode {
        case skill      // function(input){…} 或函数体，返回字符串/对象
        case snippet    // 一段语句（agent 的 run_js）：console.log 输出 + 最后一个表达式的值
    }

    // 对话里 agent 临时写的代码：和技能同一套环境（store、ask、readPage、解析函数都能用）
    static func runSnippet(_ code: String) -> Outcome {
        run(code: code, input: "", name: agentStore, mode: .snippet)
    }

    static let agentStore = "~agent"

    private static func snippetText(_ r: JSValue?) -> String {
        guard let r, !r.isUndefined, !r.isNull else { return "" }
        return r.isString ? (r.toString() ?? "") : (r.isObject ? jsText(r) : (r.toString() ?? ""))
    }

    // MARK: 运行（阻塞，调用方放到后台线程）
    static func run(code: String, input: String, name: String, mode: Mode = .skill) -> Outcome {
        let t0 = Date()
        let box = ScriptBox()
        func done(_ ok: Bool, _ out: String) -> Outcome {
            Outcome(ok: ok, output: out, logs: box.logs, ms: Int(Date().timeIntervalSince(t0) * 1000))
        }
        guard let ctx = JSContext() else { return done(false, "脚本环境创建失败") }
        var err = ""
        var errLine: Int?
        var shift = 0   // 包装代码占掉的行数，报错行号要减掉
        // 行号只认用户代码里的（来自预置函数的不算）
        ctx.exceptionHandler = { _, e in
            err = e?.toString() ?? ""
            errLine = nil
            guard let e, e.isObject else { return }
            let src = e.objectForKeyedSubscript("sourceURL")
            let from = (src?.isString == true) ? (src?.toString() ?? "") : ""
            guard from.isEmpty || from.hasSuffix(userSrc), let ln = e.objectForKeyedSubscript("line"), ln.isNumber else { return }
            errLine = Int(ln.toInt32())
        }
        let userURL = URL(string: userSrc)
        func fail(_ raw: String, prefix: String = "", note: String = "") -> Outcome {
            let msg = describe(raw, line: errLine.map { max(1, $0 - shift) })
            return done(false, prefix + msg + note)
        }

        // 日志与联网
        let logB: @convention(block) () -> Void = {
            let args = (JSContext.currentArguments() as? [JSValue]) ?? []
            box.log(args.map { jsText($0) }.joined(separator: " "))
        }
        let httpB: @convention(block) (String, String, String, JSValue) -> [String: Any] = { m, u, b, h in
            request(m, u, body: b, headers: (h.toDictionary() as? [String: Any]) ?? [:], box: box)
        }
        let fetchB: @convention(block) (String) -> String = { u in
            let r = request("GET", u, body: "", headers: [:], box: box)
            return (r["body"] as? String) ?? ""
        }
        let pageB: @convention(block) (String) -> String = { u in
            box.http += 1
            guard box.http <= maxHTTP, let url = URL(string: u), url.scheme == "https", let host = url.host, !blockedHost(host) else { return "" }
            let slot = Slot()
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                let r = await WebText.extract(url, limit: 60_000)
                slot.text = (r.title.isEmpty ? "" : r.title + "\n\n") + r.text
                sem.signal()
            }
            return sem.wait(timeout: .now() + 20) == .timedOut ? "" : slot.text
        }
        let kbB: @convention(block) (String) -> [String] = { KB.shared.search($0, k: 3) }
        let searchB: @convention(block) (String) -> [[String: String]] = { q in
            box.http += 1
            guard box.http <= maxHTTP else { return [] }
            let slot = Slot()
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                let hits = await WebSearch.search(String(q.prefix(200)))
                slot.hits = hits.map { ["title": $0.title, "url": $0.url, "snippet": $0.snippet] }
                sem.signal()
            }
            return sem.wait(timeout: .now() + 20) == .timedOut ? [] : slot.hits
        }
        // 自然语言时间：「明早9点」「30分钟后」「每周一下午3点」→ {ts 毫秒, repeat 0/1/7, clock, rest}，认不出返回 null
        let timeB: @convention(block) (String) -> Any = { s in
            let p = Nlp.parse(s)
            guard let d = p.date else { return NSNull() }
            let out: [String: Any] = ["ts": d.timeIntervalSince1970 * 1000, "repeat": p.rep, "clock": p.clock,
                                      "rest": p.rest.trimmingCharacters(in: .whitespacesAndNewlines)]
            return out
        }
        // 设一条本机提醒：同一脚本、同一标题重复运行只会覆盖，不会越积越多。和通知共用每次运行 3 条的额度
        let remindB: @convention(block) (String, String) -> Bool = { title, when in
            let p = Nlp.parse(when)
            guard box.notes < maxNotify, let d = p.date, p.rep > 0 || d > Date() else { return false }
            box.notes += 1
            // 技能创建时的试运行不真的留下提醒
            if name == Skills.testName { return true }
            let t = String(title.prefix(300))
            let id = "script-remind-\(name)-" + hex(SHA256.hash(data: Data(t.utf8)).prefix(6))
            Task {
                await Sys.ensureNotif()
                Sys.notify(id: id, title: "提醒", body: t, at: d, rep: p.rep)
            }
            return true
        }

        // 存储
        let sGet: @convention(block) (String) -> String? = { k in
            DB.shared.kv("skill.kv.\(name).\(k)")
        }
        let sSet: @convention(block) (String, String) -> Bool = { k, v in
            guard !k.isEmpty, k.count <= 100, v.utf8.count <= 65_536 else { return false }
            let full = "skill.kv.\(name).\(k)"
            if DB.shared.kv(full) == nil, storeKeys(name).count >= 200 { return false }
            DB.shared.setKV(full, v)
            return true
        }
        let sDel: @convention(block) (String) -> Bool = { k in
            DB.shared.run("DELETE FROM kv WHERE k=?", ["skill.kv.\(name).\(k)"])
            return true
        }
        let sKeys: @convention(block) () -> [String] = { storeKeys(name) }

        // 通知、Bark、大模型、计算
        let notifyB: @convention(block) (String, String) -> Bool = { t, b in
            guard box.notes < maxNotify else { return false }
            box.notes += 1
            let title = String(t.prefix(60)), body = String(b.prefix(300))
            Task {
                await Sys.ensureNotif()
                Sys.notify(id: "script-\(UUID().uuidString)", title: title, body: body, at: Date().addingTimeInterval(2))
            }
            return true
        }
        let barkB: @convention(block) (String, String) -> Bool = { t, b in
            guard Bark.ready, box.notes < maxNotify else { return false }
            box.notes += 1
            let title = String(t.prefix(60)), body = String(b.prefix(300))
            Task { _ = await Bark.send(.agent, title: title, body: body) }
            return true
        }
        let askB: @convention(block) (String, String) -> String = { p, s in
            guard box.asks < maxAsk else { return "（一次运行最多调用 \(maxAsk) 次 ask）" }
            box.asks += 1
            let slot = Slot()
            let sem = DispatchSemaphore(value: 0)
            let ins = s.isEmpty ? "你是简洁的助手，用用户使用的语言直接回答，不要寒暄。" : s
            Task.detached {
                slot.text = await AI.oneShot(ins, String(p.prefix(12_000)), maxTokens: 700, local: false) ?? ""
                sem.signal()
            }
            return sem.wait(timeout: .now() + 45) == .timedOut ? "" : slot.text
        }
        let calcB: @convention(block) (String) -> String = { e in
            guard let v = Calc.eval(e) else { return "" }
            return Calc.format(v)
        }

        // 工具函数
        let md5B: @convention(block) (String) -> String = { hex(Insecure.MD5.hash(data: Data($0.utf8))) }
        let sha1B: @convention(block) (String) -> String = { hex(Insecure.SHA1.hash(data: Data($0.utf8))) }
        let sha256B: @convention(block) (String) -> String = { hex(SHA256.hash(data: Data($0.utf8))) }
        let hmacB: @convention(block) (String, String) -> String = { k, m in
            hex(HMAC<SHA256>.authenticationCode(for: Data(m.utf8), using: SymmetricKey(data: Data(k.utf8))))
        }
        let b64B: @convention(block) (String) -> String = { Data($0.utf8).base64EncodedString() }
        let unb64B: @convention(block) (String) -> String = { s in
            guard let d = Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines)) else { return "" }
            return String(decoding: d, as: UTF8.self)
        }
        let uuidB: @convention(block) () -> String = { UUID().uuidString.lowercased() }
        let randB: @convention(block) (Int) -> Int = { n in n > 0 ? Int.random(in: 0..<n) : 0 }
        let dateB: @convention(block) (Double, String) -> String = { ms, f in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = f.isEmpty ? "yyyy-MM-dd HH:mm:ss" : f
            return df.string(from: Date(timeIntervalSince1970: ms / 1000))
        }
        let csvInB: @convention(block) (String) -> [[String]] = { Convert.csvParse($0, ",") }
        let csvOutB: @convention(block) (JSValue) -> String = { v in
            let rows = ((v.toArray() as? [[Any]]) ?? []).map { $0.map { "\($0)" } }
            return Convert.csvOut(rows, ",")
        }
        let sleepB: @convention(block) (Int) -> Void = { ms in
            let n = min(max(ms, 0), 2000)
            guard box.slept + n <= 5000 else { return }
            box.slept += n
            Thread.sleep(forTimeInterval: Double(n) / 1000)
        }

        // 循环计数：次数或时间超限就在脚本里抛错，让死循环自己停下
        let chkB: @convention(block) (Int) -> Void = { n in
            guard n > LoopGuard.maxTicks || Date().timeIntervalSince(t0) > LoopGuard.maxSeconds, let c = JSContext.current() else { return }
            c.exception = JSValue(newErrorFromMessage: "脚本运行时间过长，已中止（可能有死循环）", in: c)
        }

        func set(_ n: String, _ v: Any) { ctx.setObject(v, forKeyedSubscript: n as NSString) }
        set("__log", logB); set("__http", httpB); set("fetchText", fetchB); set("readPage", pageB); set("kbSearch", kbB)
        set("__storeGet", sGet); set("__storeSet", sSet); set("__storeDel", sDel); set("__storeKeys", sKeys)
        set("notify", notifyB); set("bark", barkB); set("__ask", askB); set("calc", calcB)
        set("md5", md5B); set("sha1", sha1B); set("sha256", sha256B); set("hmac", hmacB)
        set("base64", b64B); set("unbase64", unb64B); set("uuid", uuidB); set("secureRandom", randB)
        set("formatDate", dateB); set("csvParse", csvInB); set("csvStringify", csvOutB); set("sleep", sleepB)
        set("webSearch", searchB); set("parseTime", timeB); set("remind", remindB)
        set("__input", input); set("__chk", chkB)
        ctx.evaluateScript(prelude, withSourceURL: URL(string: preludeSrc))
        ctx.evaluateScript(prelude2, withSourceURL: URL(string: preludeSrc))
        err = ""
        errLine = nil

        // Promise：这里的原生函数都是同步的，微任务在每次执行后会自动跑完
        func settle(_ v: JSValue) -> (value: JSValue?, error: String?) {
            ctx.evaluateScript("var __pd=false,__pv,__pe;")
            let okFn = ctx.evaluateScript("(function(v){__pv=v;__pd=true})")
            let badFn = ctx.evaluateScript("(function(e){__pe=e;__pd=true})")
            v.invokeMethod("then", withArguments: [okFn as Any, badFn as Any])
            for _ in 0..<60 where ctx.objectForKeyedSubscript("__pd")?.toBool() != true { ctx.evaluateScript("0") }
            guard ctx.objectForKeyedSubscript("__pd")?.toBool() == true else {
                return (nil, "脚本里的异步操作没有完成。这里没有定时器，请改成同步写法。")
            }
            if let e = ctx.objectForKeyedSubscript("__pe"), !e.isUndefined { return (nil, e.toString() ?? "脚本出错") }
            return (ctx.objectForKeyedSubscript("__pv"), nil)
        }

        if mode == .snippet {
            let guarded = LoopGuard.instrument(code)
            // 包一层 { } 让 const / let 不和预置名字冲突，同时保留「最后一个表达式的值」
            shift = 1
            func block(_ c: String) -> JSValue? {
                err = ""
                errLine = nil
                return ctx.evaluateScript("{\n\(c)\n}", withSourceURL: userURL)
            }
            var v = block(guarded)
            // 只有「写法错误」（还没开始执行）才重试，运行期的错误不能重跑，免得联网、通知做两遍
            if err.hasPrefix("SyntaxError"), guarded != code { v = block(code) }
            // 顶层写了 return 或 await：当作（异步）函数体再试一次，结果用 return 给出
            if err.hasPrefix("SyntaxError"), code.contains("await") || err.lowercased().contains("return") {
                let kw = code.contains("await") ? "async " : ""
                err = ""
                errLine = nil
                ctx.evaluateScript("var __ret = (\(kw)function(input){\n\(guarded)\n})(__input);", withSourceURL: userURL)
                v = ctx.objectForKeyedSubscript("__ret")
            }
            let logsNote: () -> String = { box.logs.isEmpty ? "" : "\n已输出：\n" + box.logs.joined(separator: "\n") }
            if !err.isEmpty { return fail(err, prefix: "代码出错：", note: logsNote()) }
            // 写成了函数表达式：直接调用
            if let rv = v, rv.isObject {
                ctx.setObject(rv, forKeyedSubscript: "__r" as NSString)
                if ctx.evaluateScript("typeof __r==='function'")?.toBool() == true {
                    v = rv.call(withArguments: [input])
                    if !err.isEmpty { return fail(err, prefix: "代码出错：", note: logsNote()) }
                }
            }
            if let rv = v, rv.isObject, rv.hasProperty("then") {
                let s = settle(rv)
                if let e = s.error { err = e; errLine = nil; return fail(e, prefix: "代码出错：", note: logsNote()) }
                v = s.value
            }
            if !err.isEmpty { return fail(err, prefix: "代码出错：", note: logsNote()) }
            let res = snippetText(v)
            var out = box.logs.joined(separator: "\n")
            if !res.isEmpty { out += (out.isEmpty ? "" : "\n") + "返回值：" + res }
            return done(true, out.isEmpty ? "代码运行完了，没有输出（用 console.log 输出结果）。" : out)
        }

        // 代码可以是函数表达式，也可以是直接写函数体（用 input 和 return）
        // 先用带循环保护的版本编译，失败再退回原代码。shift：函数体写法在代码前多包了一行
        func compile(_ c: String) -> String? {
            err = ""
            errLine = nil
            ctx.evaluateScript("var skill = (\(c));", withSourceURL: userURL)
            if err.isEmpty { shift = 0; return nil }
            let first = err, firstLine = errLine
            err = ""
            errLine = nil
            ctx.evaluateScript("var skill = (function(input){\n\(c)\n});", withSourceURL: userURL)
            if err.isEmpty { shift = 1; return nil }
            if looksLikeFunction(c) { err = first; errLine = firstLine; shift = 0 } else { shift = 1 }
            return err
        }
        let guarded = LoopGuard.instrument(code)
        var failure = compile(guarded)
        if failure != nil, guarded != code { failure = compile(code) }
        if let failure { return fail(failure) }
        err = ""
        errLine = nil
        guard let fn = ctx.objectForKeyedSubscript("skill"), !fn.isUndefined, !fn.isNull else { return done(false, "脚本里没有找到函数") }
        var r = fn.call(withArguments: [input])
        if !err.isEmpty { return fail(err) }

        if let v = r, v.isObject, v.hasProperty("then") {
            let s = settle(v)
            if let e = s.error { errLine = nil; return fail(e) }
            r = s.value
        }
        if !err.isEmpty { return fail(err) }

        let out = snippetText(r)
        return out.isEmpty ? done(false, "脚本没有返回结果") : done(true, out)
    }
}
