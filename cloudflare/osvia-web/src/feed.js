// RSS / Atom 订阅：抓取（只允许公开 https，限制大小与跳转）、解析（正则，不依赖 DOM）、网页里自动发现订阅地址

const MAX_BYTES = 2_000_000;

export async function fetchRaw(startUrl, publicHttps, selfHost) {
  let url = startUrl;
  let res;
  for (let hop = 0; hop < 4; hop++) {
    if (url.hostname === selfHost) throw Object.assign(new Error("self"), { bad: "不能订阅本站" });
    res = await fetch(url.href, {
      redirect: "manual",
      headers: {
        "user-agent": "Mozilla/5.0 (compatible; OSVIA-Reader/1.0)",
        accept: "application/rss+xml,application/atom+xml,application/xml;q=0.9,text/xml;q=0.9,text/html;q=0.8,*/*;q=0.5",
      },
      signal: AbortSignal.timeout(10000),
    });
    if (res.status >= 300 && res.status < 400 && res.headers.get("location")) {
      const next = publicHttps(new URL(res.headers.get("location"), url).href);
      if (!next) throw Object.assign(new Error("redirect"), { bad: "订阅地址跳转到了不允许的地址" });
      url = next;
      continue;
    }
    break;
  }
  if (!res.ok) throw Object.assign(new Error("http"), { bad: `订阅地址返回了 ${res.status}` });
  const reader = res.body.getReader();
  const chunks = [];
  let n = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    n += value.byteLength;
    if (n > MAX_BYTES) { reader.cancel(); break; }
    chunks.push(value);
  }
  const buf = new Uint8Array(Math.min(n, MAX_BYTES));
  let o = 0;
  for (const c of chunks) { const k = c.subarray(0, buf.length - o); buf.set(k, o); o += k.length; if (o >= buf.length) break; }
  return { text: new TextDecoder().decode(buf), url };
}

const ENT = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " " };
export function decode(s) {
  return String(s || "")
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1")
    .replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e) => {
      if (e[0] === "#") {
        const c = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
        return Number.isFinite(c) && c > 0 && c < 0x110000 ? String.fromCodePoint(c) : "";
      }
      return ENT[e.toLowerCase()] ?? m;
    });
}
const strip = (s) => decode(decode(s).replace(/<[^>]+>/g, " ")).replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
const tag = (block, names) => {
  for (const n of names) {
    const m = new RegExp(`<${n}(?:\\s[^>]*)?>([\\s\\S]*?)</${n}>`, "i").exec(block);
    if (m && m[1].trim()) return m[1];
  }
  return "";
};
const attr = (el, name) => {
  const m = new RegExp(`\\s${name}\\s*=\\s*("([^"]*)"|'([^']*)')`, "i").exec(el);
  return m ? decode(m[2] ?? m[3] ?? "") : "";
};
const abs = (u, base) => { try { return new URL(u, base).href; } catch { return ""; } };

export const isFeed = (s) => /<(rss|feed|rdf:RDF)[\s>]/i.test(String(s).slice(0, 4000));

// 网页里找 <link rel="alternate" type="application/rss+xml" href="…">
export function discover(html, base) {
  for (const m of String(html).matchAll(/<link\b[^>]*>/gi)) {
    const el = m[0];
    if (/application\/(rss|atom)\+xml/i.test(attr(el, "type")) && /alternate/i.test(attr(el, "rel") || "alternate")) {
      const u = abs(attr(el, "href"), base);
      if (u) return u;
    }
  }
  return "";
}

export function parseFeed(xml, base) {
  const src = String(xml);
  const atom = /<feed[\s>]/i.test(src) && !/<rss[\s>]/i.test(src);
  const head = src.split(/<(item|entry)[\s>]/i)[0];
  const title = strip(tag(head, ["title"])).slice(0, 80);
  let site = "";
  if (atom) {
    for (const m of head.matchAll(/<link\b[^>]*>/gi)) {
      const rel = attr(m[0], "rel") || "alternate";
      if (rel === "alternate") { site = abs(attr(m[0], "href"), base); break; }
    }
  } else site = abs(strip(tag(head, ["link"])), base);
  const items = [];
  const re = atom ? /<entry[\s>][\s\S]*?<\/entry>/gi : /<item[\s>][\s\S]*?<\/item>/gi;
  for (const m of src.matchAll(re)) {
    const b = m[0];
    let link = "";
    if (atom) {
      for (const l of b.matchAll(/<link\b[^>]*>/gi)) {
        const rel = attr(l[0], "rel") || "alternate";
        if (rel === "alternate") { link = attr(l[0], "href"); break; }
      }
    } else {
      link = strip(tag(b, ["link"])) || (/isPermaLink\s*=\s*["']?true/i.test(b) ? strip(tag(b, ["guid"])) : "");
    }
    link = abs(link, base);
    if (!/^https?:\/\//i.test(link)) link = "";
    const t = strip(tag(b, ["title"])).slice(0, 200);
    const id = strip(tag(b, ["guid", "id"])) || link || t;
    if (!id) continue;
    items.push({
      id: id.slice(0, 300),
      title: t || "（无标题）",
      link,
      date: strip(tag(b, ["pubDate", "published", "updated", "dc:date"])).slice(0, 40),
      summary: strip(tag(b, ["description", "summary", "content:encoded", "content"])).slice(0, 300),
    });
    if (items.length >= 60) break;
  }
  return { title, site, items };
}

// 打开订阅：直接是订阅源，或从网页里自动发现
export async function load(startUrl, deps, selfHost, fetchFn = fetchRaw) {
  let r = await fetchFn(startUrl, deps.publicHttps, selfHost);
  if (!isFeed(r.text)) {
    const found = discover(r.text, r.url.href);
    const u = found && deps.publicHttps(found);
    if (!u) throw { bad: "这个地址不是 RSS/Atom 订阅源，网页里也没找到订阅地址" };
    r = await fetchFn(u, deps.publicHttps, selfHost);
    if (!isFeed(r.text)) throw { bad: "找到的订阅地址打不开" };
  }
  const f = parseFeed(r.text, r.url.href);
  return { ...f, url: r.url.href };
}

export const matches = (it, kws) => !kws.length || kws.some((k) => (it.title + " " + it.summary).toLowerCase().includes(k));
export const keywords = (s) => String(s || "").split(/[,，、\s]+/).map((x) => x.trim().toLowerCase()).filter(Boolean).slice(0, 10);
