// 浏览器提醒界面测试（真实 Chromium）：node test/ui-push.mjs [地址]，依赖 test/entry.js
import { createRequire } from "node:module";
const require = createRequire(import.meta.url);
let chromium; try { ({ chromium } = require("playwright")); } catch { ({ chromium } = require(require("node:child_process").execSync("npm root -g").toString().trim() + "/playwright")); }
const B = (process.argv[2] || "http://localhost:8787").replace(/\/+$/, "");
let fails = 0;
const ok = (n, c, x) => { console.log((c ? "PASS " : "FAIL ") + n + (c ? "" : " " + JSON.stringify(x ?? ""))); if (!c) fails++; };
const browser = await chromium.launch();
const errs = [];

// 本地注册限流是每小时 5 个：只注册一个账号，各场景用同一个登录状态
import { pbkdf2Sync } from "node:crypto";
const em = `up${Date.now()}@example.com`;
const authKey = pbkdf2Sync("password123", "osvia-auth-v1:" + em, 210000, 32, "sha256").toString("base64url");
const reg = await (await fetch(B + "/api/auth/register", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ email: em, authKey }) })).json();
if (!reg.token) { console.log("FAIL register", reg); process.exit(1); }
async function login(ctx, init) {
  const p = await ctx.newPage();
  await p.addInitScript((tok) => { try { localStorage.setItem("osvia.token", tok); } catch {} }, reg.token);
  if (init) await p.addInitScript(init);
  p.on("pageerror", (e) => errs.push("PAGEERR " + e.message));
  await p.goto(B + "/", { waitUntil: "load" });
  await p.waitForSelector(".tiles");
  return p;
}
const goMe = async (p) => { await p.click(".nav button[data-tab=me]"); await p.waitForSelector("#push-card"); await p.waitForTimeout(300); };
const cardText = async (p) => (await p.textContent("#push-card")).replace(/\s+/g, " ").trim();

// 1) 不支持推送的浏览器（例如 App 内置浏览器）：说明原因 + 日历导出兜底
{
  const ctx = await browser.newContext({ locale: "zh-CN", viewport: { width: 1000, height: 800 } });
  const p = await login(ctx, () => { delete window.PushManager; });
  await goMe(p);
  const t = await cardText(p);
  ok("unsupported: explains + offers .ics", t.includes("不支持网页推送") && t.includes("导出到日历"), t);
  // .ics 兜底：先建一条提醒再导出
  await p.click(".nav button[data-tab=reminders]");
  await p.waitForSelector(".banner");
  ok("reminders banner when no push", (await p.textContent(".banner")).includes("还没有开启浏览器提醒"));
  await p.fill("input[type=datetime-local]", "2030-05-06T07:08");
  await p.fill("input[maxlength='120']", "交房租, 记得; 带发票\n第二行");
  await p.click("button:has-text('添加提醒')");
  await p.waitForSelector(".item b");
  const [dl] = await Promise.all([p.waitForEvent("download"), p.click(".banner button:has-text('导出到日历')")]);
  const path = await dl.path();
  const ics = (await import("node:fs")).readFileSync(path, "utf8");
  ok("ics: valid structure", ics.startsWith("BEGIN:VCALENDAR\r\n") && ics.includes("BEGIN:VALARM") && ics.includes("TRIGGER:PT0S") && ics.endsWith("END:VCALENDAR\r\n"), ics);
  ok("ics: text escaped", ics.includes("SUMMARY:交房租\\, 记得\; 带发票"), ics);
  ok("ics: UTC start", /DTSTART:20300505T\d{6}Z/.test(ics) || /DTSTART:20300506T\d{6}Z/.test(ics), ics);
  ok("ics: lines ≤ 75 bytes", ics.split("\r\n").every((l) => Buffer.byteLength(l) <= 75), ics.split("\r\n").filter((l) => Buffer.byteLength(l) > 75));
  await ctx.close();
}
// 2) iPhone Safari 标签页：没有 PushManager，要求先添加到主屏幕
{
  const ctx = await browser.newContext({ locale: "zh-CN", userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1", viewport: { width: 390, height: 844 }, hasTouch: true });
  const p = await login(ctx, () => { delete window.PushManager; });
  await p.click(".nav button[data-tab=me]"); await p.waitForSelector("#push-card"); await p.waitForTimeout(300);
  const t = await cardText(p);
  ok("iOS tab: add-to-home-screen steps", t.includes("添加到主屏幕") && t.includes("分享按钮") && t.includes("16.4"), t);
  await ctx.close();
}
// 3) 支持推送的浏览器：开启 → 测试通知 → 设备列表 → 关闭（用假的 PushManager 订阅，沙箱里连不上真正的推送服务）
{
  const ctx = await browser.newContext({ locale: "en-US", viewport: { width: 1000, height: 800 }, permissions: ["notifications"] });
  const p = await login(ctx, () => {
    const key = (n) => { const a = new Uint8Array(n); crypto.getRandomValues(a); return a; };
    const kp = new Uint8Array(65); kp[0] = 4; crypto.getRandomValues(kp.subarray(1));
    const b64 = (u) => btoa(String.fromCharCode(...u)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    let sub = null, perm = "default";
    Object.defineProperty(Notification, "permission", { get: () => perm });
    Notification.requestPermission = async () => (perm = "granted");
    const fake = () => ({ endpoint: "https://fcm.googleapis.com/fcm/send/" + b64(key(12)), options: { applicationServerKey: window.__want }, toJSON() { return { endpoint: this.endpoint, keys: { p256dh: b64(kp), auth: b64(key(16)) } }; }, async unsubscribe() { sub = null; return true; } });
    Object.defineProperty(PushManager.prototype, "getSubscription", { value: async () => sub });
    Object.defineProperty(PushManager.prototype, "subscribe", { value: async (o) => { window.__want = o.applicationServerKey; sub = fake(); return sub; } });
  });
  await goMe(p);
  let t = await cardText(p);
  ok("supported: offers to turn on", t.includes("Turn on for this device"), t);
  await p.click("button:has-text('Turn on for this device')");
  await p.waitForSelector("text=Enabled on this device");
  t = await cardText(p);
  ok("enabled: device listed as this device", t.includes("Chrome") && t.includes("This device") && t.includes("Devices with reminders on"), t);
  ok("subscription id remembered", !!(await p.evaluate(() => localStorage.getItem("osvia.pushId"))));
  const before = await (await fetch(B + "/__test/pushes?clear=1")).json();
  await p.click("button:has-text('Send a test notification')");
  await p.waitForSelector("text=Sent");
  const got = await (await fetch(B + "/__test/pushes")).json();
  ok("server pushed the test notification", got.length >= 1 && got.at(-1).title === "OSVIA" && got.at(-1).url === "/#reminders", got);
  // 提醒页：已开启就不再显示提示
  await p.click(".nav button[data-tab=reminders]"); await p.waitForTimeout(500);
  ok("no banner once on", !(await p.$(".banner")));
  // 关闭
  await goMe(p);
  await p.click("button:has-text('Turn off on this device')");
  await p.waitForSelector("button:has-text('Turn on for this device')");
  ok("disabled: server list empty", !(await cardText(p)).includes("Devices with reminders on"));
  await ctx.close();
}
// 4) 权限被拒
{
  const ctx = await browser.newContext({ locale: "zh-CN", viewport: { width: 1000, height: 800 } });
  const p = await login(ctx, () => {
    Object.defineProperty(Notification, "permission", { get: () => "denied" });
    Object.defineProperty(PushManager.prototype, "getSubscription", { value: async () => null });
  });
  await goMe(p);
  const t = await cardText(p);
  ok("denied: shows how to unblock", t.includes("被浏览器拦截") && t.includes("允许"), t);
  await ctx.close();
}
// 5) Service Worker：收到推送显示通知，点击打开对应页面。headless 浏览器没有通知权限，所以在 SW 里替换 showNotification 记录调用
{
  const ctx = await browser.newContext({ locale: "zh-CN", viewport: { width: 1000, height: 800 } });
  const p = await login(ctx);
  await p.waitForFunction(async () => (await navigator.serviceWorker.getRegistration())?.active?.state === "activated");
  const sw = ctx.serviceWorkers().find((w) => w.url().endsWith("/sw.js"));
  await sw.evaluate(() => { self.__shown = []; self.registration.showNotification = async (t, o) => { self.__shown.push({ t, o }); }; self.__closed = 0; });
  const push = (data) => sw.evaluate((d) => {
    const ev = new Event("push"); ev.data = { json: () => JSON.parse(d), text: () => d }; let pr; ev.waitUntil = (x) => { pr = x; };
    self.dispatchEvent(ev); return pr;
  }, data);
  await push(JSON.stringify({ web_push: 8030, notification: { title: "喝水", body: "该喝水了", navigate: B + "/#reminders", tag: "r-1", icon: B + "/icon-192.png", lang: "zh-CN" } }));
  let shown = await sw.evaluate(() => self.__shown);
  ok("SW shows declarative payload", shown.length === 1 && shown[0].t === "喝水" && shown[0].o.body === "该喝水了" && shown[0].o.tag === "r-1" && shown[0].o.renotify === true && shown[0].o.data.url === B + "/#reminders", shown);
  await push("纯文本也要能显示");
  shown = await sw.evaluate(() => self.__shown);
  ok("SW survives non-JSON payload", shown.length === 2 && shown[1].t === "OSVIA" && shown[1].o.body === "纯文本也要能显示", shown);
  // 点击：本站页面已打开 → 聚焦并通知页面切换；外部链接 → 新开窗口
  const click = (url) => sw.evaluate(async (u) => {
    const calls = { focus: 0, msgs: [], opened: [] };
    const fakeClient = { url: location.origin + "/", focus: async () => { calls.focus++; }, postMessage: (m) => calls.msgs.push(m) };
    self.clients.matchAll = async () => [fakeClient];
    self.clients.openWindow = async (x) => { calls.opened.push(x); };
    const ev = new Event("notificationclick"); ev.notification = { close() {}, data: { url: u } }; let pr; ev.waitUntil = (x) => { pr = x; };
    self.dispatchEvent(ev); await pr; return calls;
  }, url);
  let c = await click(B + "/#drops");
  ok("click on own page focuses + messages tab", c.focus === 1 && c.msgs[0]?.hash === "#drops" && c.opened.length === 0, c);
  c = await click("https://example.com/article");
  ok("click on external link opens new window", c.opened[0] === "https://example.com/article" && c.focus === 0, c);
  // 页面已打开：SW 的消息切换到对应标签页
  await p.evaluate(() => navigator.serviceWorker.dispatchEvent(new MessageEvent("message", { data: { type: "osvia-open", hash: "#drops" } })));
  await p.waitForTimeout(300);
  ok("open hash switches tab", (await p.getAttribute(".nav button[aria-current=page]", "data-tab")) === "drops");
  await ctx.close();
}
ok("no page errors", errs.length === 0, errs);
await browser.close();
console.log(fails ? `${fails} FAILED` : "ALL PASS"); process.exit(fails ? 1 : 0);
