// 浏览器提醒（Web Push）接口测试：node test/push.mjs <站点地址>。需要用 test/entry.js（带假推送服务）启动：wrangler dev -c test/wrangler.test.toml
import { pbkdf2Sync, createECDH, randomBytes } from "node:crypto";
const B = (process.argv[2] || "http://localhost:8787").replace(/\/+$/, "");
const key = (pw, em) => pbkdf2Sync(pw.normalize("NFKC"), "osvia-auth-v1:" + em.toLowerCase(), 210000, 32, "sha256").toString("base64url");
let tok = "", fails = 0;
async function call(m, p, body, headers = {}) {
  const h = { ...headers }; if (tok) h.authorization = "Bearer " + tok;
  if (body) h["content-type"] = "application/json";
  const r = await fetch(B + p, { method: m, headers: h, body: body ? JSON.stringify(body) : undefined });
  let j = {}; try { j = await r.json(); } catch {}
  return { s: r.status, ...j };
}
const ok = (n, c, x) => { console.log((c ? "PASS " : "FAIL ") + n + (c ? "" : " " + JSON.stringify(x))); if (!c) fails++; };
const pushes = async (clear) => (await (await fetch(B + "/__test/pushes" + (clear ? "?clear=1" : ""))).json());
const newSub = (host) => { const e = createECDH("prime256v1"); e.generateKeys(); return { endpoint: `https://${host}/push/${randomBytes(6).toString("hex")}`, keys: { p256dh: e.getPublicKey().toString("base64url"), auth: randomBytes(16).toString("base64url") } }; };
async function user(tag) {
  const em = `p${tag}${Date.now()}@Example.com`;
  const r = await call("POST", "/api/auth/register", { email: em, authKey: key("pw-" + tag + "-密码", em) });
  return r.token;
}
tok = await user("a");
let r = await call("GET", "/api/webpush/key");
ok("vapid key is 65 bytes", r.s === 200 && Buffer.from(r.key, "base64url").length === 65, r);
const k1 = r.key;
r = await call("GET", "/api/webpush/key"); ok("vapid key is stable", r.key === k1, r);
r = await call("POST", "/api/webpush/test"); ok("test with no device => 400 no_device", r.s === 400 && r.error === "no_device", r);

const a = newSub("fcm.googleapis.com"), b = newSub("updates.push.services.mozilla.com"), c = newSub("web.push.apple.com");
for (const [n, s] of [["chrome", a], ["firefox", b], ["safari", c]]) { r = await call("POST", "/api/webpush/subscribe", { ...s, label: n }); ok("subscribe " + n, r.s === 200 && r.id, r); }
r = await call("POST", "/api/webpush/subscribe", { ...a, label: "chrome again" }); ok("re-subscribe is idempotent", r.s === 200, r);
r = await call("GET", "/api/webpush/subs"); ok("3 devices listed, no secrets", r.s === 200 && r.items.length === 3 && !JSON.stringify(r).includes("endpoint") && !JSON.stringify(r).includes("p256dh"), r);
ok("label updated", r.items.some((i) => i.label === "chrome again"), r);
r = await call("POST", "/api/webpush/subscribe", { endpoint: "http://insecure.example/x", keys: a.keys }); ok("http endpoint rejected", r.s === 400, r);
r = await call("POST", "/api/webpush/subscribe", { endpoint: "https://127.0.0.1/x", keys: a.keys }); ok("ip endpoint rejected", r.s === 400, r);
r = await call("POST", "/api/webpush/subscribe", { endpoint: "https://internal.local/x", keys: a.keys }); ok(".local endpoint rejected", r.s === 400, r);
r = await call("POST", "/api/webpush/subscribe", { endpoint: a.endpoint, keys: { p256dh: "AAAA", auth: "AAAA" } }); ok("bad keys rejected", r.s === 400, r);

await pushes(true);
r = await call("POST", "/api/webpush/test"); ok("test push reaches 3 devices", r.s === 200 && r.sent === 3 && r.total === 3, r);
let p = await pushes(true); ok("mock saw 3 pushes with same vapid key", p.length === 3 && p.every((x) => x.vapidPub === k1), p);

// 到点提醒：Cron 触发后推到所有设备
const due = Math.floor(Date.now() / 1000) - 5;
r = await call("POST", "/api/reminders", { title: "喝水", due }); ok("add due reminder", r.s === 200, r);
await fetch(B + "/__test/cron");
p = await pushes(true); ok("cron pushes due reminder to all devices", p.length === 3 && p.every((x) => x.title === "喝水" && x.url === "/#reminders"), p);
await fetch(B + "/__test/cron"); p = await pushes(true); ok("reminder not pushed twice", p.length === 0, p);

// 失效的设备（410）会被自动清理
const g = newSub("gone.example.com");
await call("POST", "/api/webpush/subscribe", { ...g, label: "gone" });
r = await call("POST", "/api/webpush/test"); ok("partial success still ok", r.s === 200 && r.sent === 3 && r.total === 4, r);
r = await call("GET", "/api/webpush/subs"); ok("gone device removed", r.items.length === 3 && !r.items.some((i) => i.label === "gone"), r);
// 暂时失败（503）不删，记次数
const f = newSub("flaky.example.com"); await call("POST", "/api/webpush/subscribe", { ...f, label: "flaky" });
await call("POST", "/api/webpush/test");
r = await call("GET", "/api/webpush/subs"); const fl = r.items.find((i) => i.label === "flaky"); ok("flaky device kept with fail count", fl && fl.fails === 1, r);
await call("POST", "/api/webpush/unsubscribe", { endpoint: f.endpoint });

// 其他账号看不到、删不了
const mine = (await call("GET", "/api/webpush/subs")).items[0].id;
const tokA = tok; tok = await user("b");
r = await call("GET", "/api/webpush/subs"); ok("other account sees none", r.s === 200 && r.items.length === 0, r);
await call("DELETE", "/api/webpush/subs/" + mine); tok = tokA;
r = await call("GET", "/api/webpush/subs"); ok("other account cannot delete", r.items.length === 3, r);
// 同一台设备换账号登录：订阅归到新账号
tok = await user("c");
r = await call("POST", "/api/webpush/subscribe", { ...a, label: "moved" }); ok("device moves to new account", r.s === 200, r);
r = await call("GET", "/api/webpush/subs"); ok("new account has it", r.items.length === 1, r);
tok = tokA; r = await call("GET", "/api/webpush/subs"); ok("old account lost it", r.items.length === 2, r);

// 手机 App 的即时消息、发到手机、跳过发起设备
await pushes(true);
r = await call("POST", "/api/webpush/send", { title: "重要邮件", body: "老板发来的", url: "https://example.com/m/1" }); ok("send", r.s === 200 && r.sent === 2, r);
p = await pushes(true); ok("send carries url", p.every((x) => x.url === "https://example.com/m/1"), p);
r = await call("POST", "/api/webpush/send", { title: "n", body: "app", noBark: true }); ok("send with noBark from app", r.s === 200 && r.sent === 2, r);
await pushes(true);
r = await call("POST", "/api/webpush/send", { title: "x", body: "y", url: "http://bad" }); ok("send rejects non-https url", r.s === 400, r);
const ids = (await call("GET", "/api/webpush/subs")).items.map((i) => i.id);
r = await call("POST", "/api/push", { body: "hi", url: "https://example.com" }, { "x-push-skip": ids[0] }); ok("send-to-phone skips origin device", r.s === 200 && r.sent === 1, r);
await pushes(true);
r = await call("POST", "/api/drops", { text: "你好", side: "web" }, { "x-push-skip": ids[0] }); ok("drop from web", r.s === 200, r);
p = await pushes(true); ok("web drop notifies the other device only", p.length === 1 && p[0].title.startsWith("互传"), p);
r = await call("GET", "/api/me"); ok("me counts devices", r.counts?.push === 2, r);
r = await call("DELETE", "/api/me", { authKey: key("pw-a-密码", (await call("GET", "/api/me")).user.email) }); ok("delete account", r.s === 200, r);
console.log(fails ? `${fails} FAILED` : "ALL PASS"); process.exit(fails ? 1 : 0);
