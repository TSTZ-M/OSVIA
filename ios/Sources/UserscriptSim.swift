//
//  UserscriptSim.swift — 油猴脚本「网页试运行」
//  在看不见的网页引擎（WKWebView，不带 cookie）里加载真实页面，把脚本跑一遍：
//  抓运行时报错、写错的选择器（并给出页面里相近的 class）、编造的方法；页面跳转只记录不放行。
//  GM_xmlhttpRequest / GM.xmlHttpRequest 的 GET 请求会取回真实的公开接口数据（不带凭据）再触发回调，回调里字段路径写错也能抓到；
//  其他联网请求（POST、带凭据、非 https）只记录不放行。
//
import Foundation
import WebKit

enum UserscriptSim {
    struct Report {
        var issues: [String] = []   // 必须修
        var soft: [String] = []     // 可能有问题（页面要登录或靠交互才出现时会误报）：非最后一轮才交还模型，最后一轮只当提醒
        var notes: [String] = []
        var ran = false             // 脚本真的跑完了
        var real = false            // 是在真实页面（≥60 个元素）上跑的
        var els = 0
        var fetched: [String] = []  // 取回了真实数据并跑过回调的接口地址（不含参数）
        var netOK = false           // 回调用真实数据跑完，没出错
        var raw = ""               // 页面回传的原始结果（只给自测排错用）

        var summary: String {
            if netOK && real { return "网页试运行通过：在真实页面上把脚本跑了一遍，没有报错，用到的选择器都找到了元素；脚本请求的公开接口也用真实返回的内容跑过回调，字段路径没有出错（没有点击，不保证每个功能都符合预期）" }
            if netOK { return "试运行没发现报错（没有拿到真实页面，选择器能不能命中没法验证）；脚本请求的公开接口已用真实返回的内容跑过回调，字段路径没有出错" }
            if real { return "网页试运行通过：在真实页面上把脚本跑了一遍，没有报错，用到的选择器都找到了元素（没有点击、没有联网请求，不保证每个功能都符合预期）" }
            return "试运行没发现报错（没有拿到真实页面，选择器能不能命中没法验证）"
        }
    }

    // MARK: 元数据与网址匹配
    nonisolated static func patterns(_ code: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "(?m)^\\s*//\\s*@(?:match|include)\\s+(\\S+)") else { return [] }
        let ns = code as NSString
        return re.matches(in: code, range: NSRange(location: 0, length: ns.length)).compactMap { $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil }
    }

    nonisolated static func globRegex(_ p: String) -> NSRegularExpression? {
        if p.count > 2, p.hasPrefix("/"), p.hasSuffix("/") { return try? NSRegularExpression(pattern: String(p.dropFirst().dropLast())) }
        func esc(_ t: String) -> String {
            var o = ""
            for ch in t {
                if "\\.^$|?+()[]{}".contains(ch) { o.append("\\") }
                o.append(ch)
            }
            return o
        }
        var rest = p
        var head = ""
        if rest.hasPrefix("*://") { head = "https?://"; rest = String(rest.dropFirst(4)) }
        else if let r = rest.range(of: "://") { head = esc(String(rest[..<r.upperBound])); rest = String(rest[r.upperBound...]) }
        if rest.hasPrefix("*.") { head += "(?:[^/]*\\.)?"; rest = String(rest.dropFirst(2)) }
        var body = ""
        for ch in rest { body += ch == "*" ? ".*" : esc(String(ch)) }
        return try? NSRegularExpression(pattern: "^" + head + body + "$", options: [.caseInsensitive])
    }

    nonisolated static func covers(_ pats: [String], _ url: URL) -> Bool {
        var s = url.absoluteString
        if let h = s.firstIndex(of: "#") { s = String(s[..<h]) }
        if let u = URL(string: s), (u.path.isEmpty || u.path == "/"), !s.hasSuffix("/"), u.query == nil { s += "/" }
        for p in pats {
            if p == "<all_urls>" || p == "*" { return true }
            if let re = globRegex(p), re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil { return true }
        }
        return false
    }

    // 只放行公开的 https 网站：内网地址、本机、IP 直连都不碰
    nonisolated static func safeHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h.isEmpty || !h.contains(".") || h.contains(":") || h.contains(" ") { return false }
        if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".internal") || h.hasSuffix(".lan") || h.hasSuffix(".home") { return false }
        let parts = h.split(separator: ".")
        if parts.allSatisfy({ Int($0) != nil }) { return false }
        return true
    }

    // 试运行用哪个页面：需求里写的网址优先，其次是 @match 里写死的站点
    nonisolated static func pageURL(spec: String, code: String) -> URL? {
        for s in Skills.urls(in: spec) {
            if let u = URL(string: s), u.scheme == "https", let h = u.host, safeHost(h) { return u }
        }
        for p in patterns(code) {
            guard let r = p.range(of: "://") else { continue }
            let scheme = String(p[..<r.lowerBound])
            guard scheme == "*" || scheme == "https" || scheme == "http" else { continue }
            let rest = String(p[r.upperBound...])
            let hostEnd = rest.firstIndex(of: "/") ?? rest.endIndex
            var host = String(rest[..<hostEnd])
            if host.hasPrefix("*.") { host = String(host.dropFirst(2)) }
            if host.contains("*") || !safeHost(host) { continue }
            var path = hostEnd < rest.endIndex ? String(rest[hostEnd...]) : "/"
            if let star = path.firstIndex(of: "*") { path = String(path[..<star]) }
            if !path.hasPrefix("/") { path = "/" }
            if let slash = path.lastIndex(of: "/") { path = String(path[...slash]) }
            if let u = URL(string: "https://" + host + path) { return u }
        }
        return nil
    }

    // MARK: 解释页面里回传的结果（纯逻辑，可直接测试）
    nonisolated private static let libGlobals: Set<String> = ["$", "jQuery", "_", "Vue", "React", "axios", "dayjs", "moment", "Swal", "layui", "Zepto", "Sortable", "marked"]

    nonisolated static func mentions(_ msg: String, _ code: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: "[A-Za-z_$][\\w$]*(?:\\.[A-Za-z_$][\\w$]*)*") else { return false }
        let stop: Set<String> = ["can", "find", "variable", "undefined", "null", "not", "function", "object", "evaluating", "property", "properties",
                                 "reading", "setting", "constructor", "defined", "cannot", "read", "set", "the", "typeerror", "referenceerror",
                                 "syntaxerror", "error", "and", "for", "that", "with", "from"]
        let ns = msg as NSString
        for m in re.matches(in: msg, range: NSRange(location: 0, length: ns.length)) {
            let t = ns.substring(with: m.range)
            if t.count < 3 || stop.contains(t.lowercased()) { continue }
            if code.contains(t) { return true }
        }
        return false
    }

    nonisolated private static func varName(_ msg: String) -> String? {
        if let r = msg.range(of: "Can't find variable: ") { return String(msg[r.upperBound...]).trimmingCharacters(in: .whitespaces) }
        if let r = msg.range(of: " is not defined") { return String(msg[..<r.lowerBound]).trimmingCharacters(in: .whitespaces) }
        return nil
    }

    nonisolated static func interpret(_ json: String, code: String, blocked: Int = 0, blank: Bool) -> Report {
        var rep = Report()
        guard let data = json.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            rep.issues.append("脚本没能在网页里启动，多半是语法写错了或用了网页引擎不支持的写法")
            return rep
        }
        let els = o["els"] as? Int ?? 0
        rep.els = els
        rep.ran = (o["ran"] as? Int ?? 0) == 1
        let real = !blank && els >= 60
        rep.real = real
        let hasRequire = code.contains("@require")
        var nreal: [(f: String, u: String, sh: String)] = []
        for d in (o["nreal"] as? [[String: Any]]) ?? [] {
            nreal.append((f: (d["f"] as? String) ?? "", u: (d["u"] as? String) ?? "", sh: (d["sh"] as? String) ?? ""))
        }
        let netUsed = !nreal.isEmpty
        var netFail = false
        var seen = Set<String>()
        for e in (o["errs"] as? [[String: Any]]) ?? [] {
            let k = e["k"] as? String ?? ""
            let n = e["n"] as? String ?? ""
            let m = e["m"] as? String ?? ""
            if m.isEmpty || m == "Script error." { continue }
            // 同步报错一定是脚本自己的；异步报错可能来自页面本身，只认消息里提到了脚本里写过的名字的
            if k != "sync", k != "net", !mentions(m, code) { continue }
            let line = (n.isEmpty ? "" : n + "：") + m
            if !seen.insert(line).inserted { continue }
            if m.contains("脚本循环太久") { rep.issues.append("脚本里有死循环，或者循环的次数太多（要先判断条件，别无限循环；等页面变化用 MutationObserver）"); continue }
            let isFn = m.contains("is not a function") || m.contains("is not a constructor")
            let isRef = n == "ReferenceError" || m.contains("Can't find variable")
            // 接口回调里（或 await 取回数据之后）的报错：多半是字段路径和真实返回的结构对不上，只作软问题
            if netUsed, !isRef, n != "SyntaxError", k == "net" || (k == "reject" && n == "TypeError") {
                var hint = ""
                for r in nreal.prefix(2) { hint += "\n  " + r.u + " → " + String(r.sh.prefix(360)) }
                rep.soft.append("接口回调里报错（" + String(m.prefix(200)) + "）：字段路径和真实接口返回的结构对不上，或没处理空值。真实接口返回的结构：" + hint)
                netFail = true
                continue
            }
            if isRef, let v = varName(m), libGlobals.contains(v) {
                if hasRequire { continue }
                let msg = "用到了 \(v)，页面里没有这个库，元数据块要写 // @require 引入它，或者改用原生 DOM 写法"
                if real { rep.issues.append(msg) } else { rep.soft.append(msg) }
            } else if n == "SyntaxError" || n == "RangeError" || isFn || isRef {
                rep.issues.append("脚本在网页里运行时报错：" + line)
            } else if n == "TypeError", real {
                rep.issues.append("脚本在网页里运行时报错：" + line + "（多半是选择器没找到元素，拿到了空值就直接用；要先判断元素存在）")
            }
        }
        let bad = o["bad"] as? [String: String] ?? [:]
        for (s, msg) in bad.sorted(by: { $0.key < $1.key }) where code.contains(s) {
            rep.issues.append("选择器 \(s) 写法不合法：\(msg)")
        }
        let sel = o["sel"] as? [String: [Int]] ?? [:]
        let hint = o["hint"] as? [String: [String]] ?? [:]
        if real {
            for (s, v) in sel.sorted(by: { $0.key < $1.key }) where code.contains(s) && bad[s] == nil && (v.first ?? 1) == 0 {
                var t = "选择器 \(s) 在真实页面上没有匹配到任何元素"
                if let h = hint[s], !h.isEmpty { t += "；页面里相近的有：" + h.joined(separator: "、") }
                rep.soft.append(t)
                if rep.soft.count >= 4 { break }
            }
        }
        if rep.issues.count > 4 { rep.issues = Array(rep.issues.prefix(4)) }
        let net = (o["net"] as? [String]) ?? []
        let got = Set(nreal.map { $0.f })
        let hosts = Set(net.filter { !got.contains($0) }.compactMap { URL(string: $0)?.host }).sorted()
        if !hosts.isEmpty { rep.notes.append("脚本会向 " + hosts.joined(separator: "、") + " 发请求（试运行里没有真发，请求结果没法验证）") }
        rep.fetched = Array(Set(nreal.map { $0.u })).sorted()
        rep.netOK = netUsed && !netFail && rep.issues.isEmpty
        if blocked > 0 { rep.notes.append("脚本试图跳转到别的网址，试运行里已拦下。") }
        let gm = o["gm"] as? [String: Int] ?? [:]
        let muts = o["muts"] as? Int ?? 0
        let menu = o["menu"] as? Int ?? 0
        if rep.issues.isEmpty, rep.ran, muts == 0, menu == 0, net.isEmpty, gm["GM_addStyle"] == nil, gm["GM_addElement"] == nil {
            rep.notes.append("脚本跑完后页面没有任何变化（如果它要等点击、滚动或定时才动手，这是正常的）。")
        }
        return rep
    }

    // MARK: 在网页引擎里跑
    @MainActor
    static func simulate(_ code: String, spec: String, html: String? = nil, base: URL? = nil, settle: Double = 2.5, fetch: ScriptableSim.Fetcher? = nil) async -> Report {
        var rep = Report()
        let pats = patterns(code)
        var page = base ?? pageURL(spec: spec, code: code)
        if html != nil, page == nil { page = URL(string: "https://example.com/") }
        if let u = Skills.urls(in: spec).first.flatMap({ URL(string: $0) }), !pats.isEmpty, !covers(pats, u) {
            rep.soft.append("// @match 没有覆盖需求里的页面 \(u.absoluteString)，脚本在这个页面上不会运行；要在元数据块里加一条能覆盖它的 @match")
        }
        let src = shim.replacingOccurrences(of: "/*__USER__*/", with: LoopGuard.instrument(code))
        var blank = (page == nil && html == nil)
        var note: String?
        let limit = (html != nil) ? 10.0 : 24.0   // 本地给的页面不用等网络，卡住就早点放弃
        var out = await SimRunner().run(source: src, url: page ?? blankURL, html: html ?? (page == nil ? blankHTML : nil), settle: settle, limit: limit + (fetch == nil ? 0 : 8), fetch: fetch)
        if case .failed = out, html == nil, page != nil {
            blank = true
            note = "网页没能打开（可能没有网络或被网站拦截），只在空白页上试运行了一遍。"
            out = await SimRunner().run(source: src, url: blankURL, html: blankHTML, settle: settle, limit: 10 + (fetch == nil ? 0 : 8), fetch: fetch)
        }
        switch out {
        case .json(let j, let blocked):
            var r = interpret(j, code: code, blocked: blocked, blank: blank)
            r.raw = j
            r.soft = rep.soft + r.soft
            if let note { r.notes.insert(note, at: 0) }
            return r
        case .hung:
            rep.issues.append("脚本把页面卡住了（多半是死循环，或者在不停地改页面）")
            return rep
        case .failed:
            if let note { rep.notes.append(note) }
            return rep
        }
    }

    nonisolated private static let blankURL = URL(string: "https://example.com/")!
    nonisolated private static let blankHTML = "<!doctype html><html><head><meta charset=\"utf-8\"><title></title></head><body></body></html>"

    fileprivate enum Outcome { case json(String, Int), failed, hung }

    // 汇总页面里记录的结果（在脚本跑完、等页面稳定后执行）
    nonisolated fileprivate static let finalJS = #"""
(function(){
var R = window.__osvia_r;
if (!R) return 'null';
try {
  R.els = document.getElementsByTagName('*').length;
  R.title = String(document.title || '').slice(0, 80);
  var oqa = window.__osvia_oqa;
  var pool = {};
  var els = oqa.call(document, '[class],[id]');
  for (var i = 0; i < els.length && i < 4000; i++) {
    var e = els[i];
    if (e.id) pool['#' + e.id] = 1;
    var cl = e.classList;
    for (var j = 0; j < cl.length; j++) pool['.' + cl[j]] = 1;
  }
  var keys = Object.keys(pool);
  Object.keys(R.sel).forEach(function(s){
    if (R.sel[s][0] > 0) return;
    var toks = s.match(/[.#][A-Za-z_][\w-]*/g) || [];
    var out = [];
    toks.forEach(function(t){
      var parts = t.slice(1).toLowerCase().split(/[-_0-9]+/).filter(function(x){ return x.length >= 4; });
      keys.forEach(function(k){
        if (out.length >= 6 || out.indexOf(k) >= 0) return;
        var kl = k.toLowerCase();
        for (var p = 0; p < parts.length; p++) { if (kl.indexOf(parts[p]) >= 0) { out.push(k); break; } }
      });
    });
    if (out.length) R.hint[s] = out;
  });
} catch (_) {}
return JSON.stringify(R);
})()
"""#

    // 垫片 + 用户脚本：GM_* 接口在内存里实现，联网请求只记录，选择器查询计数
    nonisolated fileprivate static let shim = #"""
(function(){
var R = window.__osvia_r = {errs:[], sel:{}, bad:{}, muts:0, net:[], gm:{}, menu:0, ran:0, hint:{}, nreal:[], pend:0};
function msgOf(e){ try { return String(e && e.message !== undefined ? e.message : e).slice(0, 300); } catch(_) { return ''; } }
window.addEventListener('error', function(ev){
  try { var e = ev.error; R.errs.push({k:'async', n:String(e && e.name || ''), m:msgOf(e || ev.message), f:String(ev.filename || '')}); } catch(_) {}
});
window.addEventListener('unhandledrejection', function(ev){
  try { var r = ev.reason; R.errs.push({k:'reject', n:String(r && r.name || ''), m:msgOf(r), f:''}); } catch(_) {}
});
// 网页引擎会把注入脚本里的异步报错抹成「Script error.」，所以把定时器回调包一层，自己记下完整的报错再原样抛出
function wrapFn(f){
  if (typeof f !== 'function' || f.__osv) return f;
  var w = function(){
    try { return f.apply(this, arguments); }
    catch (e) { try { R.errs.push({k: 'cb', n: String(e && e.name || ''), m: msgOf(e), f: ''}); } catch(_) {} throw e; }
  };
  w.__osv = 1;
  return w;
}
['setTimeout', 'setInterval', 'requestAnimationFrame'].forEach(function(n){
  var o = window[n];
  if (typeof o !== 'function') return;
  window[n] = function(f){
    var a = Array.prototype.slice.call(arguments);
    a[0] = wrapFn(f);
    return o.apply(window, a);
  };
});
try {
  new MutationObserver(function(l){ R.muts += l.length; }).observe(document.documentElement, {childList:true, subtree:true, attributes:true, characterData:true});
} catch(_) {}
var oqa = Document.prototype.querySelectorAll;
Object.defineProperty(window, '__osvia_oqa', {value: oqa, enumerable: false});
function wrapQ(proto, name){
  var o = proto[name];
  if (typeof o !== 'function') return;
  proto[name] = function(s){
    var r;
    try { r = o.apply(this, arguments); }
    catch (e) { if (typeof s === 'string' && !R.bad[s]) R.bad[s] = msgOf(e); throw e; }
    if (typeof s === 'string') {
      var n = r == null ? 0 : (typeof r.length === 'number' ? r.length : 1);
      var q = R.sel[s] || (R.sel[s] = [0, 0]);
      q[1]++;
      if (n > q[0]) q[0] = n;
    }
    return r;
  };
}
['Document', 'Element', 'DocumentFragment'].forEach(function(c){
  var P = window[c] && window[c].prototype;
  if (!P) return;
  wrapQ(P, 'querySelector');
  wrapQ(P, 'querySelectorAll');
});
var __n = 0, __t0 = Date.now();
var __tick = function(){ if (++__n > 2000000 || (!(__n & 1023) && Date.now() - __t0 > 3000)) throw new Error('脚本循环太久，已中止（可能有死循环）'); };
function cnt(n){ R.gm[n] = (R.gm[n] || 0) + 1; }
var store = {};
var GM_addStyle = function(css){ cnt('GM_addStyle'); var s = document.createElement('style'); s.textContent = String(css); (document.head || document.documentElement).appendChild(s); return s; };
var GM_addElement = function(a, b, c){ cnt('GM_addElement'); var parent = typeof a === 'string' ? document.head || document.documentElement : a; var tag = typeof a === 'string' ? a : b; var attrs = typeof a === 'string' ? b : c; var el = document.createElement(tag); if (attrs) { for (var k in attrs) { if (k === 'textContent') el.textContent = attrs[k]; else el.setAttribute(k, attrs[k]); } } parent.appendChild(el); return el; };
var GM_getValue = function(k, d){ cnt('GM_getValue'); return Object.prototype.hasOwnProperty.call(store, k) ? store[k] : d; };
var GM_setValue = function(k, v){ cnt('GM_setValue'); store[k] = v; };
var GM_deleteValue = function(k){ cnt('GM_deleteValue'); delete store[k]; };
var GM_listValues = function(){ cnt('GM_listValues'); return Object.keys(store); };
var GM_getValues = function(a){ cnt('GM_getValues'); var o = {}; if (Array.isArray(a)) a.forEach(function(k){ o[k] = store[k]; }); else for (var k in (a || {})) o[k] = Object.prototype.hasOwnProperty.call(store, k) ? store[k] : a[k]; return o; };
var GM_setValues = function(o){ cnt('GM_setValues'); for (var k in (o || {})) store[k] = o[k]; };
var GM_deleteValues = function(a){ cnt('GM_deleteValues'); (a || []).forEach(function(k){ delete store[k]; }); };
var GM_addValueChangeListener = function(){ cnt('GM_addValueChangeListener'); return 1; };
var GM_removeValueChangeListener = function(){ cnt('GM_removeValueChangeListener'); };
var GM_getResourceText = function(){ cnt('GM_getResourceText'); return ''; };
var GM_getResourceURL = function(){ cnt('GM_getResourceURL'); return ''; };
// 联网请求：只放行「GET、https、不带凭据」的，由 App 取回真实数据再触发回调（回调里出错会记下来）；其余只记录
function shapeOf(v, d){
  if (v === null) return 'null';
  if (Array.isArray(v)) return v.length === 0 ? '[]' : '[' + shapeOf(v[0], d + 1) + ' x' + v.length + ']';
  var t = typeof v;
  if (t !== 'object') return t;
  if (d >= 3) return '{...}';
  var ks = Object.keys(v);
  return '{' + ks.slice(0, 14).map(function(k){ return k + ':' + shapeOf(v[k], d + 1); }).join(', ') + (ks.length > 14 ? ', ...(' + ks.length + ' keys)' : '') + '}';
}
function realOK(o){
  try {
    if (!o || typeof o.url !== 'string' || !/^https:\/\//i.test(o.url)) return false;
    if (String(o.method || 'GET').toUpperCase() !== 'GET') return false;
    if (o.data !== undefined && o.data !== null) return false;
    if (o.user || o.password) return false;
    var hs = ''; try { hs = JSON.stringify(o.headers || {}) || ''; } catch(_) { hs = 'x'; }
    if (/authorization|api[-_]?key|token|cookie|secret|bearer/i.test(hs)) return false;
    return !!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.osviaFetch);
  } catch(_) { return false; }
}
function netErr(e){ try { R.errs.push({k: 'net', n: String(e && e.name || ''), m: msgOf(e), f: ''}); } catch(_) {} }
var GM_xmlhttpRequest = function(o){
  cnt('GM_xmlhttpRequest');
  try { R.net.push(String(o && o.url || '')); } catch(_) {}
  if (realOK(o)) {
    R.pend++;
    window.webkit.messageHandlers.osviaFetch.postMessage({url: o.url}).then(function(r){
      R.pend--;
      if (!r || r.s !== 200 || typeof r.t !== 'string') return;
      var parsed, isJSON = true;
      try { parsed = JSON.parse(r.t); } catch(_) { isJSON = false; }
      R.nreal.push({f: o.url, u: o.url.split('?')[0], sh: isJSON ? shapeOf(parsed, 0) : 'text, ' + r.t.length + ' chars'});
      var resp = {readyState: 4, status: 200, statusText: 'OK', responseText: r.t, response: (o.responseType === 'json') ? (isJSON ? parsed : null) : r.t,
                  responseHeaders: 'content-type: ' + (isJSON ? 'application/json' : 'text/plain') + '\r\n', finalUrl: o.url, context: o.context};
      ['onload', 'onloadend'].forEach(function(n){
        var f = o[n];
        if (typeof f !== 'function') return;
        try { f.call(o, resp); } catch(e) { netErr(e); }
      });
    }, function(){ R.pend--; });
  }
  return {abort: function(){}};
};
var GM_registerMenuCommand = function(){ cnt('GM_registerMenuCommand'); R.menu++; return 1; };
var GM_unregisterMenuCommand = function(){ cnt('GM_unregisterMenuCommand'); };
var GM_notification = function(){ cnt('GM_notification'); };
var GM_openInTab = function(){ cnt('GM_openInTab'); return {close: function(){}}; };
var GM_setClipboard = function(){ cnt('GM_setClipboard'); };
var GM_log = function(){ cnt('GM_log'); };
var GM_download = function(){ cnt('GM_download'); return {abort: function(){}}; };
var GM_cookie = {list: function(){}, set: function(){}, delete: function(){}};
var GM_getTab = function(cb){ cnt('GM_getTab'); if (cb) cb({}); };
var GM_saveTab = function(){ cnt('GM_saveTab'); };
var GM_getTabs = function(cb){ cnt('GM_getTabs'); if (cb) cb({}); };
var GM_webRequest = function(){ cnt('GM_webRequest'); };
var GM_info = {script: {name: '', version: '1.0'}, scriptHandler: 'OSVIA', version: '1'};
var unsafeWindow = window;
var GM = {
  getValue: function(k, d){ return Promise.resolve(GM_getValue(k, d)); },
  setValue: function(k, v){ return Promise.resolve(GM_setValue(k, v)); },
  deleteValue: function(k){ return Promise.resolve(GM_deleteValue(k)); },
  listValues: function(){ return Promise.resolve(GM_listValues()); },
  getValues: function(a){ return Promise.resolve(GM_getValues(a)); },
  setValues: function(o){ return Promise.resolve(GM_setValues(o)); },
  deleteValues: function(a){ return Promise.resolve(GM_deleteValues(a)); },
  addStyle: function(c){ return Promise.resolve(GM_addStyle(c)); },
  addElement: function(a, b, c){ return Promise.resolve(GM_addElement(a, b, c)); },
  getResourceUrl: function(){ return Promise.resolve(''); },
  xmlHttpRequest: function(o){
    return new Promise(function(resolve){
      var o2 = {};
      for (var k in (o || {})) o2[k] = o[k];
      o2.onload = function(r){ if (o && typeof o.onload === 'function') o.onload(r); resolve(r); };
      GM_xmlhttpRequest(o2);
    });
  },
  registerMenuCommand: GM_registerMenuCommand,
  openInTab: GM_openInTab,
  notification: GM_notification,
  setClipboard: function(){ GM_setClipboard(); return Promise.resolve(); },
  download: GM_download,
  log: GM_log,
  info: GM_info
};
try {
  (function(){
/*__USER__*/
  }).call(window);
} catch (e) {
  R.errs.push({k: 'sync', n: String(e && e.name || ''), m: msgOf(e), f: ''});
}
R.ran = 1;
})();
"""#

    // 页面里的 GM_xmlhttpRequest 通过它向 App 要真实数据：最多 4 个不同的地址，同一个地址只取一次
    @MainActor
    fileprivate final class FetchBridge: NSObject, WKScriptMessageHandlerWithReply {
        private let fetch: ScriptableSim.Fetcher
        private var cache: [String: ScriptableSim.Resp?] = [:]

        init(_ f: @escaping ScriptableSim.Fetcher) { fetch = f }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
            guard let url = (message.body as? [String: Any])?["url"] as? String else { return (nil, "bad request") }
            var resp: ScriptableSim.Resp?
            if let hit = cache[url] {
                resp = hit
            } else if cache.count < 4 {
                let f = fetch
                resp = await Task.detached { f(url) }.value
                cache.updateValue(resp, forKey: url)
            }
            guard let r = resp else { return (nil, "no data") }
            return (["s": r.status, "t": r.text], nil)
        }
    }

    @MainActor
    fileprivate final class SimRunner: NSObject, WKNavigationDelegate, WKUIDelegate {
        private var web: WKWebView?
        private var ucc: WKUserContentController?
        private var cont: CheckedContinuation<Outcome, Never>?
        private var loaded = false
        private var blockedNav = 0
        private var settle = 2.5

        func run(source: String, url: URL, html: String?, settle: Double, limit: Double, fetch: ScriptableSim.Fetcher?) async -> Outcome {
            self.settle = settle
            return await withCheckedContinuation { (c: CheckedContinuation<Outcome, Never>) in
                cont = c
                let cfg = WKWebViewConfiguration()
                cfg.websiteDataStore = .nonPersistent()
                let uc = WKUserContentController()
                uc.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
                if let fetch { uc.addScriptMessageHandler(FetchBridge(fetch), contentWorld: .page, name: "osviaFetch") }
                ucc = uc
                cfg.userContentController = uc
                let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
                w.customUserAgent = Web.ua
                w.navigationDelegate = self
                w.uiDelegate = self
                web = w
                if let html { w.loadHTMLString(html, baseURL: url) } else { w.load(URLRequest(url: url, timeoutInterval: 12)) }
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
                    guard let self else { return }
                    self.end(self.loaded ? .hung : .failed)
                }
            }
        }

        private func end(_ o: Outcome) {
            guard let c = cont else { return }
            cont = nil
            ucc?.removeAllScriptMessageHandlers()
            ucc = nil
            web?.stopLoading()
            web?.navigationDelegate = nil
            web?.uiDelegate = nil
            web = nil
            c.resume(returning: o)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if loaded { return }
            loaded = true
            let wait = settle
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                // 还有接口请求没回来就多等一会儿（最多 8 秒）
                var extra = 0
                while extra < 32, let w = self?.web {
                    let pend = (try? await w.evaluateJavaScript("window.__osvia_r ? window.__osvia_r.pend : 0")) as? Int ?? 0
                    if pend <= 0 { break }
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    extra += 1
                }
                guard let self, let w = self.web else { return }
                Task { @MainActor [weak self] in
                    let r = (try? await w.evaluateJavaScript(UserscriptSim.finalJS)) as? String
                    self?.end(.json(r ?? "null", self?.blockedNav ?? 0))
                }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                self.end(.hung)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { if !loaded { end(.failed) } }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { if !loaded { end(.failed) } }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { end(loaded ? .hung : .failed) }

        // 加载完成后脚本自己发起的跳转一律拦下
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.targetFrame?.isMainFrame == false { return .allow }
            if loaded { blockedNav += 1; return .cancel }
            return .allow
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {}
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool { false }
        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? { nil }
    }
}
