// 1.4 冒烟测试：互传（文字/文件/已读/删除/配额）、RSS 订阅自动化。node test/smoke3.mjs <站点地址>
import { pbkdf2Sync } from "node:crypto";
const B = (process.argv[2] || "http://localhost:8787").replace(/\/+$/, "");
const local = /localhost|127\.0\.0\.1/.test(B);
const key = (pw, em) => pbkdf2Sync(pw.normalize("NFKC"), "osvia-auth-v1:" + em.toLowerCase(), 210000, 32, "sha256").toString("base64url");
let tok = "", fails = 0;
async function call(m, p, body, raw) {
  const h = {}; if (tok) h.authorization = "Bearer " + tok;
  let b = body;
  if (raw) b = raw; else if (body !== undefined) { b = JSON.stringify(body); h["content-type"] = "application/json"; }
  const r = await fetch(B + p, { method: m, headers: h, body: b });
  let j = {}; try { j = await r.json(); } catch {}
  return { s: r.status, ...j };
}
const ok = (n, c, x) => { console.log((c ? "PASS " : "FAIL ") + n + (c ? "" : " " + JSON.stringify(x))); if (!c) fails++; };
const em = `d${Date.now()}@example.com`, pw = "password-123";
let r = await call("POST", "/api/auth/register", { email: em, authKey: key(pw, em) });
if (r.s === 429) { console.log("SKIP 注册被限流（同一 IP 每小时 5 次），本次不测"); process.exit(0); }
ok("register", r.s === 200 && r.token, r); tok = r.token;
r = await call("GET", "/api/config"); ok("version 1.4", /^1\.4/.test(r.version), r);

// ---------- 互传 ----------
r = await call("GET", "/api/drops?side=web"); ok("drops empty", r.s === 200 && r.items.length === 0 && r.unread === 0 && r.max > 0 && r.days === 7, r);
r = await call("POST", "/api/drops", { text: "  ", side: "web" }); ok("empty text rejected", r.s === 400, r);
r = await call("POST", "/api/drops", { text: "来自 iPhone 的文字 https://example.com/a", side: "app", device: "iPhone" });
ok("app → text", r.s === 200 && r.item?.src === "app" && r.item.kind === "text" && r.item.device === "iPhone", r);
r = await call("POST", "/api/drops", { text: "网页发出 <b>x</b>", side: "web", device: "Chrome" }); ok("web → text", r.s === 200 && r.item?.src === "web", r);
r = await call("GET", "/api/drops?side=web"); ok("web sees 1 unread from app", r.unread === 1 && r.items.length === 2 && r.items[0].src === "app", r);
r = await call("GET", "/api/drops?side=app"); ok("app sees 1 unread from web", r.unread === 1, r);
await call("POST", "/api/drops/seen", { side: "web" });
r = await call("GET", "/api/drops?side=web"); ok("web marked seen", r.unread === 0, r);
r = await call("GET", "/api/drops?side=app"); ok("app unread untouched", r.unread === 1, r);

const bytes = new Uint8Array(3000).map((_, i) => i % 251);
r = await call("PUT", "/api/drops/file?name=" + encodeURIComponent("报告/../a.pdf") + "&side=app&device=iPhone&type=application/pdf", undefined, bytes);
ok("file upload", r.s === 200 && r.item?.kind === "file" && r.item.size === 3000 && !r.item.name.includes("/") && r.item.mime === "application/pdf", r);
const fid = r.item?.id;
let res = await fetch(B + `/api/drops/${fid}/file`, { headers: { authorization: "Bearer " + tok } });
const got = new Uint8Array(await res.arrayBuffer());
ok("file download intact", res.status === 200 && got.length === 3000 && got[250] === 250 && got[251] === 0, res.status);
ok("download is attachment + sandbox", /attachment/.test(res.headers.get("content-disposition")) && /sandbox/.test(res.headers.get("content-security-policy") || ""), [...res.headers]);
res = await fetch(B + `/api/drops/${fid}/file`); ok("download needs auth", res.status === 401, res.status);
r = await call("PUT", "/api/drops/file?name=x.bin&side=web&type=<script>", undefined, new Uint8Array(10));
ok("bad mime sanitized", r.s === 200 && r.item.mime === "application/octet-stream", r);
r = await call("PUT", "/api/drops/file?name=x&side=web", undefined, new Uint8Array(0)); ok("empty file rejected", r.s === 411 || r.s === 400, r);
r = await call("GET", "/api/drops?side=web"); ok("used bytes counted", r.used === 3010, r.used);
r = await call("GET", "/api/me"); ok("me counts drops", r.counts?.drops === 4, r.counts);
r = await call("DELETE", `/api/drops/${fid}`); ok("delete file", r.s === 200, r);
res = await fetch(B + `/api/drops/${fid}/file`, { headers: { authorization: "Bearer " + tok } }); ok("deleted file gone", res.status === 404, res.status);
r = await call("DELETE", "/api/drops"); r = await call("GET", "/api/drops?side=web"); ok("clear all", r.items.length === 0 && r.used === 0, r);

// ---------- RSS 订阅 ----------
if (local) {
  const rss = (items) => `<?xml version="1.0"?><rss version="2.0"><channel><title>测试 &amp; 博客</title><link>https://blog.example.com/</link>${items.map((i) =>
    `<item><title><![CDATA[${i}]]></title><link>https://blog.example.com/p/${encodeURIComponent(i)}</link><guid>g-${i}</guid><description>&lt;p&gt;关于 ${i} 的内容&lt;/p&gt;</description></item>`).join("")}</channel></rss>`;
  const feedPost = (path, text) => fetch(B + "/__test/feed?path=" + encodeURIComponent(path), { method: "POST", body: text });
  await feedPost("/feed.xml", rss(["第一篇", "第二篇"]));
  await feedPost("/", `<html><head><link rel="alternate" type="application/rss+xml" href="/feed.xml"></head><body>blog</body></html>`);
  r = await call("POST", "/api/autos", { kind: "rss", url: "https://127.0.0.1/feed" }); ok("rss ssrf rejected", r.s === 400, r);
  r = await call("POST", "/api/autos", { kind: "rss", url: "blog.example.com/nope" }); ok("rss 404 → error, not created", r.s === 502, r);
  r = await call("POST", "/api/autos", { kind: "rss", url: "blog.example.com", period: 60 }); ok("rss via autodiscovery", r.s === 200 && r.id, r);
  const rid = r.id;
  r = await call("GET", "/api/autos"); const a = r.items.find((x) => x.id === rid);
  ok("rss listed", a?.kind === "rss" && a.title === "测试 & 博客" && a.url.endsWith("/feed.xml") && a.period === 60 && a.ai === false, a);
  r = await call("GET", "/api/feed"); ok("rss baseline event", r.items[0]?.title.includes("开始订阅") && r.items[0].body.includes("2 篇"), r.items[0]);
  r = await call("POST", `/api/autos/${rid}/run`); ok("rss no new", r.s === 200 && r.event === null, r);
  await feedPost("/feed.xml", rss(["第三篇 (新)", "第一篇", "第二篇"]));
  r = await call("POST", `/api/autos/${rid}/run`);
  ok("rss new item → event with link", r.event?.title.includes("1 篇新内容") && r.event.body.includes("[第三篇 (新)](https://blog.example.com/p/") && r.event.url.includes("/p/"), r);
  r = await call("POST", `/api/autos/${rid}/run`); ok("rss same again → nothing", r.event === null, r);
  r = await call("PUT", `/api/autos/${rid}`, { kw: "苹果, iPhone", ai: true }); ok("rss edit kw+ai", r.s === 200, r);
  await feedPost("/feed.xml", rss(["香蕉新闻", "iPhone 发布", "第三篇 (新)"]));
  r = await call("POST", `/api/autos/${rid}/run`);
  ok("rss keyword filter + AI digest", r.event?.title.includes("1 篇") && r.event.body.includes("iPhone 发布") && !r.event.body.includes("香蕉") && r.event.body.startsWith("【摘要】"), r);
  r = await call("GET", "/api/autos"); ok("rss kw saved", r.items.find((x) => x.id === rid).kw === "苹果, iPhone", r.items);
  // Atom
  await feedPost("/atom", `<feed xmlns="http://www.w3.org/2005/Atom"><title>Atom 站</title><link href="https://a.example.com/"/><entry><title>A1</title><link rel="alternate" href="https://a.example.com/1"/><id>tag:1</id><summary>s</summary></entry></feed>`);
  r = await call("POST", "/api/autos", { kind: "rss", url: "https://a.example.com/atom", title: "我的 Atom" }); ok("atom create", r.s === 200, r);
  r = await call("GET", "/api/autos"); ok("atom default period 6h + custom title", r.items.find((x) => x.id === r.items.at(-1).id).period === 360 && r.items.at(-1).title === "我的 Atom", r.items.at(-1));
  await feedPost("/notfeed", "<html><body>no feed here</body></html>");
  r = await call("POST", "/api/autos", { kind: "rss", url: "https://x.example.com/notfeed" }); ok("html without feed → friendly error", r.s === 502 && r.message.includes("RSS"), r);

}

// 删除账号清掉互传
await call("POST", "/api/drops", { text: "x", side: "web" });
r = await call("DELETE", "/api/me", { authKey: key(pw, em) }); ok("delete account", r.s === 200, r);
console.log(fails ? `${fails} FAILED` : "ALL PASS");
process.exit(fails ? 1 : 0);
