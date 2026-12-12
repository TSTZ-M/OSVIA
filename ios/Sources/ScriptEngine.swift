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
    var tools = 0
    var writes = 0
    var notes = 0
    var slept = 0
    var subs = 0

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
    var ok = true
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
    // 脚本能调用的本机工具：只放读取类和少数写入类。邮件、MCP、网络请求、删除类不开放
    static let scriptTools: Set<String> = ["now", "calc", "agenda", "weather", "device", "search_memory", "list_files", "read_file",
                                           "create_file", "add_reminder", "add_event", "set_alarm", "copy_text"]
    static let writeTools: Set<String> = ["create_file", "add_reminder", "add_event", "set_alarm", "copy_text"]
    static let maxTools = 10    // 一次运行最多调用工具的次数
    static let maxWrites = 3    // 其中写入类最多几次

    // 在主线程上执行工具并取回文字结果。不是对话在跑时，顺手收掉工具弄出来的灵动岛
    @MainActor private static func runTool(_ n: String, json: String) async -> (String, Bool) {
        let args = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        let wasBusy = Agent.shared.busy
        let r = await AgentTools.run(ToolCall(name: n, args: args), trace: Tracer(UUID()), cloud: false)
        if !wasBusy { Live.sweep() }
        return (r.text, r.ok)
    }
    static let maxNotify = 3
    static let maxDepth = 2     // 技能调用技能：最多嵌套两层
    static let maxSubs = 5      // 一次运行最多调用其他技能的次数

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
      h=String(h==null?'':h).slice(0,600000);
      h=h.replace(/<(script|style|noscript|template|svg)[\s\S]*?<\/\1>/gi,' ').replace(/<!--[\s\S]*?-->/g,' ');
      h=h.replace(/<\/(?:p|div|li|tr|h[1-6]|section|article|blockquote|pre|ul|ol|table)>|<br\s*\/?>/gi,'\n').replace(/<[^<>]*>/g,' ');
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

    // 网页选择器：htmlSelect / htmlFirst / htmlTables / htmlMeta（宽松 HTML 解析 + CSS 选择器），依赖 prelude2 里的 __ent / __resolve
    private static let prelude3 = #"""
    var __VOID={area:1,base:1,br:1,col:1,embed:1,hr:1,img:1,input:1,link:1,meta:1,param:1,source:1,track:1,wbr:1};
    var __RAWT={script:1,style:1,textarea:1,title:1};
    var __PCLOSE={address:1,article:1,aside:1,blockquote:1,div:1,dl:1,fieldset:1,figure:1,footer:1,form:1,h1:1,h2:1,h3:1,h4:1,h5:1,h6:1,header:1,hr:1,main:1,nav:1,ol:1,pre:1,section:1,table:1,ul:1};
    var __CLOSES={li:{li:1},dt:{dt:1,dd:1},dd:{dt:1,dd:1},p:{p:1},tr:{td:1,th:1,tr:1},td:{td:1,th:1},th:{td:1,th:1},option:{option:1},thead:{tbody:1,tr:1,td:1,th:1},tbody:{thead:1,tbody:1,tr:1,td:1,th:1}};
    var __BLOCK={address:1,article:1,aside:1,blockquote:1,dd:1,div:1,dl:1,dt:1,fieldset:1,figcaption:1,figure:1,footer:1,form:1,h1:1,h2:1,h3:1,h4:1,h5:1,h6:1,header:1,hr:1,li:1,main:1,nav:1,ol:1,p:1,pre:1,section:1,table:1,tr:1,ul:1};
    function __attrs(s){
      var a={},m,re=/([^\s=\/"'<>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/g;
      while((m=re.exec(s))){var k=m[1].toLowerCase();if(!a.hasOwnProperty(k))a[k]=__ent(m[2]!==undefined?m[2]:(m[3]!==undefined?m[3]:(m[4]!==undefined?m[4]:'')))}
      return a;
    }
    // 宽松的 HTML 解析：返回根节点。元素 {t,a,c,e,p,k,i0,i1}，文本 {t:'#text',x}。最多 20000 个节点
    function __dom(src){
      src=String(src==null?'':src);if(src.length>800000)src=src.slice(0,800000);
      var root={t:'#root',a:{},c:[],e:[],p:null,k:0,d:0,i0:0,i1:src.length,src:src},cur=root,nodes=0;
      var re=/<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<![^>]*>|<\?[^>]*>|<\/([a-zA-Z][^\s>\/]*)\s*>|<([a-zA-Z][^\s>\/]*)((?:"[^"]*"|'[^']*'|[^>"']){0,800}?)(\/?)>|([^<]+|<)/g,m;
      while((m=re.exec(src))&&nodes<20000){
        if(m[5]!==undefined){cur.c.push({t:'#text',x:m[5]});continue}
        if(m[1]){
          var cn=m[1].toLowerCase(),q=cur;
          while(q&&q.t!==cn&&q.t!=='#root')q=q.p;
          if(q&&q.t===cn){
            for(var z=cur;z!==q.p&&z;z=z.p)z.i1=m.index;
            cur=q.p||root;
          }
          continue;
        }
        if(!m[2])continue;
        var tn=m[2].toLowerCase(),cl=__CLOSES[tn]||(__PCLOSE[tn]?__CLOSES.p:null);
        if(cl)while(cur.t!=='#root'&&cl[cur.t]){cur.i1=m.index;cur=cur.p}
        var nd={t:tn,a:__attrs(m[3]),c:[],e:[],p:cur,k:cur.e.length+1,d:cur.d+1,i0:re.lastIndex,i1:src.length};
        cur.c.push(nd);cur.e.push(nd);nodes++;
        if(__VOID[tn]||m[4]){nd.i1=nd.i0;continue}
        if(__RAWT[tn]){
          var low=src.toLowerCase(),end=low.indexOf('</'+tn,re.lastIndex);
          if(end<0)end=src.length;
          if(end>re.lastIndex)nd.c.push({t:'#text',x:src.slice(re.lastIndex,end)});
          nd.i1=end;re.lastIndex=end;
          var gt=src.indexOf('>',end);re.lastIndex=gt<0?src.length:gt+1;
          continue;
        }
        if(nd.d<200)cur=nd;
      }
      return root;
    }
    function __nodeText(n,raw){
      var out=[];
      (function w(x){
        if(x.t==='#text'){out.push(raw?x.x:__ent(x.x));return}
        if(x.t==='script'||x.t==='style'||x.t==='noscript'||x.t==='template')return;
        if(x.t==='br'){out.push('\n');return}
        var b=__BLOCK[x.t];if(b)out.push('\n');
        for(var i=0;i<x.c.length;i++)w(x.c[i]);
        if(b)out.push('\n');
      })(n);
      return out.join('').replace(/[ \t\r ]+/g,' ').replace(/ *\n */g,'\n').replace(/\n{2,}/g,'\n').trim();
    }
    function __flat(n){return __nodeText(n).replace(/\s+/g,' ')}
    function __cls(n){return(n.a['class']||'').split(/\s+/).filter(Boolean)}
    // —— CSS 选择器：标签、#id、.class、[属性]、[属性=值]（^= $= *= ~= |=）、:not() :first-child :last-child :nth-child() :empty :contains()，组合符 空格 > + ~，逗号并列
    function __parseSel(s){
      var i=0,n=s.length,groups=[],parts=[],comp=null,comb=' ';
      function ws(){while(i<n&&/\s/.test(s.charAt(i)))i++}
      function ident(){var j=i;while(i<n&&/[\w\-\u00a0-\uffff]/.test(s.charAt(i)))i++;if(i===j)throw new SyntaxError('选择器无法解析：'+s);return s.slice(j,i)}
      function endComp(){if(comp){parts.push({b:comb,c:comp});comp=null}}
      while(true){
        var j0=i;ws();var sp=i>j0;
        if(i>=n)break;
        var ch=s.charAt(i);
        if(ch===','){endComp();if(parts.length)groups.push(parts);parts=[];comb=' ';i++;continue}
        if(ch==='>'||ch==='+'||ch==='~'){endComp();comb=ch;i++;continue}
        if(sp&&comp){endComp();comb=' '}
        if(!comp)comp={tag:null,id:null,cls:[],at:[],ps:[]};
        if(ch==='*'){i++;comp.tag='*'}
        else if(ch==='#'){i++;comp.id=ident()}
        else if(ch==='.'){i++;comp.cls.push(ident())}
        else if(ch==='['){
          i++;ws();var an=ident().toLowerCase(),op=null,av='';ws();
          if(s.charAt(i)!==']'){
            var o=s.charAt(i);
            if('~|^$*'.indexOf(o)>=0){op=o+'=';i+=2}else if(o==='='){op='=';i++}else throw new SyntaxError('选择器无法解析：'+s);
            ws();var qc=s.charAt(i);
            if(qc==='"'||qc==="'"){var e=s.indexOf(qc,i+1);if(e<0)throw new SyntaxError('选择器无法解析：'+s);av=s.slice(i+1,e);i=e+1}
            else{var jj=i;while(i<n&&s.charAt(i)!==']'&&!/\s/.test(s.charAt(i)))i++;av=s.slice(jj,i)}
            ws();
          }
          if(s.charAt(i)!==']')throw new SyntaxError('选择器无法解析：'+s);
          i++;comp.at.push({n:an,o:op,v:av});
        }
        else if(ch===':'){
          i++;var pn=ident().toLowerCase(),arg=null;
          if(s.charAt(i)==='('){
            var d=1,j2=i+1;i++;
            while(i<n&&d>0){var c2=s.charAt(i);if(c2==='(')d++;else if(c2===')')d--;i++}
            arg=s.slice(j2,i-1);
          }
          comp.ps.push({n:pn,a:arg,g:pn==='not'&&arg!=null?__parseSel(arg):null});
        }
        else if(/[\w\-\u00a0-\uffff]/.test(ch)){comp.tag=ident().toLowerCase()}
        else throw new SyntaxError('选择器无法解析：'+s);
      }
      endComp();if(parts.length)groups.push(parts);
      return groups;
    }
    function __nth(a,k){
      a=String(a).replace(/\s+/g,'').toLowerCase();
      if(a==='odd')return k%2===1;if(a==='even')return k%2===0;
      var m=/^([+-]?\d*)n([+-]\d+)?$/.exec(a);
      if(m){var A=m[1]===''||m[1]==='+'?1:(m[1]==='-'?-1:parseInt(m[1],10)),B=m[2]?parseInt(m[2],10):0;
        if(A===0)return k===B;var q=(k-B)/A;return q>=0&&q===Math.floor(q)}
      return k===parseInt(a,10);
    }
    function __comp(n,c){
      if(n.t.charAt(0)==='#')return false;
      if(c.tag&&c.tag!=='*'&&c.tag!==n.t)return false;
      if(c.id!==null&&n.a.id!==c.id)return false;
      if(c.cls.length){var cl=__cls(n);for(var i=0;i<c.cls.length;i++)if(cl.indexOf(c.cls[i])<0)return false}
      for(var j=0;j<c.at.length;j++){
        var t=c.at[j],v=n.a[t.n];
        if(v===undefined)return false;
        if(t.o===null)continue;
        if(t.o==='='&&v!==t.v)return false;
        if(t.o==='^='&&(t.v===''||v.indexOf(t.v)!==0))return false;
        if(t.o==='$='&&(t.v===''||v.slice(-t.v.length)!==t.v))return false;
        if(t.o==='*='&&(t.v===''||v.indexOf(t.v)<0))return false;
        if(t.o==='~='&&v.split(/\s+/).indexOf(t.v)<0)return false;
        if(t.o==='|='&&v!==t.v&&v.indexOf(t.v+'-')!==0)return false;
      }
      for(var p=0;p<c.ps.length;p++){
        var ps=c.ps[p],sib=n.p?n.p.e:[n];
        if(ps.n==='first-child'){if(n.k!==1)return false}
        else if(ps.n==='last-child'){if(n.k!==sib.length)return false}
        else if(ps.n==='only-child'){if(sib.length!==1)return false}
        else if(ps.n==='nth-child'){if(!__nth(ps.a,n.k))return false}
        else if(ps.n==='nth-last-child'){if(!__nth(ps.a,sib.length-n.k+1))return false}
        else if(ps.n==='empty'){if(n.c.length)return false}
        else if(ps.n==='contains'){var w=String(ps.a).replace(/^\s*["']|["']\s*$/g,'');if(__flat(n).indexOf(w)<0)return false}
        else if(ps.n==='not'){for(var g=0;g<ps.g.length;g++)if(__matchAt(n,ps.g[g],ps.g[g].length-1))return false}
        else throw new SyntaxError('不支持的伪类 :'+ps.n);
      }
      return true;
    }
    function __matchAt(n,parts,k){
      if(!__comp(n,parts[k].c))return false;
      if(k===0)return true;
      var b=parts[k].b,p;
      if(b==='>'){p=n.p;return !!p&&p.t!=='#root'&&__matchAt(p,parts,k-1)}
      if(b===' '||b===''){for(p=n.p;p&&p.t!=='#root';p=p.p)if(__matchAt(p,parts,k-1))return true;return false}
      var sib=n.p?n.p.e:[];
      if(b==='+'){var q=sib[n.k-2];return !!q&&__matchAt(q,parts,k-1)}
      for(var i=n.k-2;i>=0;i--)if(__matchAt(sib[i],parts,k-1))return true;
      return false;
    }
    function __all(root,out){var st=[],i,j;for(i=root.e.length-1;i>=0;i--)st.push(root.e[i]);while(st.length){var x=st.pop();out.push(x);for(j=x.e.length-1;j>=0;j--)st.push(x.e[j])}return out}
    function __pick(root,sel){
      var gs=__parseSel(String(sel)),all=__all(root,[]),res=[];
      for(var i=0;i<all.length;i++)for(var g=0;g<gs.length;g++)if(__matchAt(all[i],gs[g],gs[g].length-1)){res.push(all[i]);break}
      return res;
    }
    function __el(n,root,base){
      var e={tag:n.t,id:n.a.id||'',cls:n.a['class']||'',attrs:n.a,text:__flat(n),html:root.src.slice(n.i0,n.i1).trim()};
      e.href=n.a.href?__resolve(n.a.href,base):'';e.src=n.a.src?__resolve(n.a.src,base):'';
      return e;
    }
    function htmlSelect(h,sel,base,limit){
      var root=__dom(h),res=__pick(root,sel),out=[],max=limit||500;
      for(var i=0;i<res.length&&out.length<max;i++)out.push(__el(res[i],root,base));
      return out;
    }
    function htmlFirst(h,sel,base){var r=htmlSelect(h,sel,base,1);return r.length?r[0]:null}
    function htmlTables(h){
      var root=__dom(h),out=[];
      __pick(root,'table').slice(0,30).forEach(function(t){
        var rows=[];
        (function w(x){
          x.e.forEach(function(c){
            if(c.t==='table')return;
            if(c.t==='tr'){rows.push(c.e.filter(function(d){return d.t==='td'||d.t==='th'}).map(__flat))}
            else w(c);
          });
        })(t);
        out.push(rows);
      });
      return out;
    }
    function htmlMeta(h){
      var root=__dom(h),m={title:'',description:'',image:'',url:'',site:'',type:'',lang:'',author:''},t=__pick(root,'title')[0];
      m.title=t?__flat(t):'';
      var hl=__pick(root,'html')[0];if(hl&&hl.a.lang)m.lang=hl.a.lang;
      __pick(root,'meta').forEach(function(x){
        var k=(x.a.property||x.a.name||'').toLowerCase(),v=x.a.content||'';
        if(!v)return;
        if(k==='og:title'&&!m.ogTitle)m.ogTitle=v;
        if((k==='description'||k==='og:description')&&!m.description)m.description=v;
        if(k==='og:image'&&!m.image)m.image=v;
        if(k==='og:url'&&!m.url)m.url=v;
        if(k==='og:site_name')m.site=v;
        if(k==='og:type')m.type=v;
        if(k==='author'&&!m.author)m.author=v;
      });
      if(!m.title&&m.ogTitle)m.title=m.ogTitle;delete m.ogTitle;
      var cn=__pick(root,'link[rel=canonical]')[0];if(cn&&cn.a.href&&!m.url)m.url=cn.a.href;
      return m;
    }
    function tool(n,a){return __tool(String(n),a==null?'{}':(typeof a==='string'?a:JSON.stringify(a)))}
    function runSkill(n,i){return __runSkill(String(n),i==null?'':(typeof i==='string'?i:JSON.stringify(i)))}
    var env=Object.assign({now:Date.now()},__env);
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
    static func run(code: String, input: String, name: String, mode: Mode = .skill, depth: Int = 0) -> Outcome {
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

        // 技能调用技能：runSkill("名称", 输入) 返回对方的输出文本；对方出错会在这里抛出，可以 try/catch
        let subB: @convention(block) (String, String) -> String = { n, i in
            func raise(_ m: String) -> String {
                if let c = JSContext.current() { c.exception = JSValue(newErrorFromMessage: m, in: c) }
                return ""
            }
            guard Flavor.scripting else { return raise("此版本不支持脚本技能") }
            guard depth < maxDepth else { return raise("技能嵌套太深（最多 \(maxDepth) 层）") }
            guard box.subs < maxSubs else { return raise("一次运行最多调用 \(maxSubs) 个其他技能") }
            box.subs += 1
            guard n != name else { return raise("技能不能调用自己") }
            guard !n.hasPrefix("~"), let row = Skills.get(n) else { return raise("找不到技能「\(n)」") }
            let r = run(code: row.s("code"), input: String(i.prefix(100_000)), name: n, depth: depth + 1)
            for l in r.logs.prefix(20) { box.log("[\(n)] " + l) }
            return r.ok ? r.output : raise("技能「\(n)」出错：" + r.output)
        }
        // 调用本机工具：tool("agenda", {days: 3}) 返回文字结果；不在白名单、超次数、工具报错都会抛异常
        let toolB: @convention(block) (String, String) -> String = { n, j in
            func raise(_ m: String) -> String {
                if let c = JSContext.current() { c.exception = JSValue(newErrorFromMessage: m, in: c) }
                return ""
            }
            guard Flavor.scripting else { return raise("此版本不支持脚本技能") }
            guard scriptTools.contains(n) else { return raise("脚本不能调用工具「\(n)」。可用：" + scriptTools.sorted().joined(separator: "、")) }
            guard box.tools < maxTools else { return raise("一次运行最多调用 \(maxTools) 次工具") }
            let isWrite = writeTools.contains(n)
            if isWrite {
                guard box.writes < maxWrites else { return raise("一次运行最多执行 \(maxWrites) 次写入类工具（\(writeTools.sorted().joined(separator: "、"))）") }
                box.writes += 1
            }
            box.tools += 1
            // 试运行不真的写入（不会建出日程、提醒、文件）
            if isWrite, name == Skills.testName { return "（试运行：没有真正执行 \(n)）" }
            let slot = Slot()
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                let r = await runTool(n, json: String(j.prefix(20_000)))
                slot.text = r.0
                slot.ok = r.1
                sem.signal()
            }
            guard sem.wait(timeout: .now() + 40) == .success else { return raise("工具「\(n)」超时") }
            return slot.ok ? slot.text : raise("工具「\(n)」出错：" + slot.text)
        }
        // 运行环境：语言、时区、App 版本、当前技能名
        let envD: [String: Any] = [
            "lang": Locale.preferredLanguages.first ?? "zh-Hans",
            "tz": TimeZone.current.identifier,
            "platform": "iOS",
            "app": (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "",
            "skill": name == Skills.testName ? "(试运行)" : name,
            "depth": depth
        ]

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
        set("__runSkill", subB); set("__env", envD); set("__tool", toolB)
        set("__input", input); set("__chk", chkB)
        ctx.evaluateScript(prelude, withSourceURL: URL(string: preludeSrc))
        ctx.evaluateScript(prelude2, withSourceURL: URL(string: preludeSrc))
        ctx.evaluateScript(prelude3, withSourceURL: URL(string: preludeSrc))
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
