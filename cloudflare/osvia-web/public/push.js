// 浏览器提醒（Web Push）：任何支持 Push API 的浏览器和设备都能收到提醒——Chrome、Edge、Firefox、Safari、Opera、Brave、三星浏览器、
// Android / Windows / macOS / Linux / ChromeOS，以及 iPhone / iPad 上「添加到主屏幕」的网页。
// 不支持的环境（微信等 App 内置浏览器、旧浏览器）给出清楚的原因，并提供 .ics 日历文件作为兜底：导入任何设备的日历就会到点提醒。
"use strict";

const PUSH = (() => {
  const ua = navigator.userAgent || "";
  const isIOS = /iPad|iPhone|iPod/.test(ua) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  const standalone = (window.matchMedia && window.matchMedia("(display-mode: standalone)").matches) || navigator.standalone === true;
  const supported = "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
  const KEY = "osvia.pushId";
  const unb64u = (s) => { s = s.replace(/-/g, "+").replace(/_/g, "/"); while (s.length % 4) s += "="; const b = atob(s), o = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) o[i] = b.charCodeAt(i); return o; };

  function browser() {
    if (/Edg(e|A|iOS)?\//.test(ua)) return "Edge";
    if (/OPR\/|Opera/.test(ua)) return "Opera";
    if (/SamsungBrowser/.test(ua)) return "Samsung Internet";
    if (/Firefox\/|FxiOS/.test(ua)) return "Firefox";
    if (/Vivaldi/.test(ua)) return "Vivaldi";
    if (/YaBrowser/.test(ua)) return "Yandex";
    if (/CriOS|Chrome\//.test(ua)) return "Chrome";
    if (/Safari\//.test(ua)) return "Safari";
    return "Browser";
  }
  function os() {
    if (/Android/.test(ua)) return "Android";
    if (/iPhone/.test(ua)) return "iPhone";
    if (/iPad/.test(ua) || (isIOS && /Macintosh/.test(ua))) return "iPad";
    if (/CrOS/.test(ua)) return "ChromeOS";
    if (/Windows/.test(ua)) return "Windows";
    if (/Mac OS X|Macintosh/.test(ua)) return "macOS";
    if (/Linux/.test(ua)) return "Linux";
    return "";
  }
  const label = () => [browser(), os()].filter(Boolean).join(" · ") + (standalone ? " · App" : "");
  const myId = () => { try { return localStorage.getItem(KEY) || ""; } catch { return ""; } };
  const setId = (v) => { try { v ? localStorage.setItem(KEY, v) : localStorage.removeItem(KEY); } catch { /* 隐私模式 */ } };

  async function subscription() {
    if (!supported) return null;
    const r = await navigator.serviceWorker.getRegistration();
    return r ? r.pushManager.getSubscription() : null;
  }

  // unsupported：浏览器没有推送能力；ios-install：iPhone / iPad 需要先添加到主屏幕；denied：权限被拒；off：还没开；on：已开
  async function status() {
    if (!supported) return isIOS && !standalone ? "ios-install" : "unsupported";
    if (Notification.permission === "denied") return "denied";
    const sub = await subscription();
    return sub && Notification.permission === "granted" ? "on" : "off";
  }

  // 必须在点击等用户操作里调用（浏览器要求权限弹窗由用户操作触发）
  async function enable() {
    if (!supported) throw { message: t("这个浏览器不支持网页推送") };
    const perm = await Notification.requestPermission();
    if (perm !== "granted") throw { message: t("没有获得通知权限。请在浏览器的网站设置里允许通知，再回来开启。") };
    const reg = await navigator.serviceWorker.ready;
    const { key } = await api("/api/webpush/key");
    const want = unb64u(key);
    let sub = await reg.pushManager.getSubscription();
    if (sub) { // 服务器密钥变过：旧订阅发不出去，重新订阅
      const have = sub.options && sub.options.applicationServerKey ? new Uint8Array(sub.options.applicationServerKey) : null;
      if (have && (have.length !== want.length || have.some((b, i) => b !== want[i]))) { await sub.unsubscribe(); sub = null; }
    }
    if (!sub) sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: want });
    const j = sub.toJSON();
    const { id } = await api("/api/webpush/subscribe", { method: "POST", body: { endpoint: j.endpoint, keys: j.keys, label: label() } });
    setId(id);
    return id;
  }

  async function disable() {
    const sub = await subscription();
    if (sub) {
      try { await api("/api/webpush/unsubscribe", { method: "POST", body: { endpoint: sub.endpoint } }); } catch { /* 离线也要能关 */ }
      await sub.unsubscribe().catch(() => {});
    }
    setId("");
  }

  // 每次打开页面：浏览器里有订阅但服务器不认识（例如换了账号、服务器清理过），悄悄补上
  async function sync() {
    try {
      if (!supported || Notification.permission !== "granted") return;
      const sub = await subscription();
      if (!sub) return;
      const j = sub.toJSON();
      const { id } = await api("/api/webpush/subscribe", { method: "POST", body: { endpoint: j.endpoint, keys: j.keys, label: label() } });
      setId(id);
    } catch { /* 下次再试 */ }
  }

  // ---------- .ics：导出到系统日历，不依赖任何推送能力 ----------
  const esc = (s) => String(s || "").replace(/\\/g, "\\\\").replace(/;/g, "\;").replace(/,/g, "\\,").replace(/\r?\n/g, "\\n");
  const stamp = (sec) => new Date(sec * 1000).toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
  function fold(line) { // RFC 5545：每行最多 75 字节，续行以空格开头；按字符切，保证不会切断多字节字符
    const enc = new TextEncoder(); if (enc.encode(line).length <= 75) return line;
    const out = []; let cur = "", n = 0;
    for (const ch of line) { const b = enc.encode(ch).length; if (n + b > (out.length ? 74 : 75)) { out.push(cur); cur = ""; n = 0; } cur += ch; n += b; }
    out.push(cur); return out.join("\r\n ");
  }
  function ics(items) {
    const L = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//OSVIA//Reminders//EN", "CALSCALE:GREGORIAN", "X-WR-CALNAME:OSVIA"];
    const nowS = Math.floor(Date.now() / 1000);
    for (const r of items) {
      L.push("BEGIN:VEVENT", `UID:${r.id}@osvia`, `DTSTAMP:${stamp(nowS)}`, `DTSTART:${stamp(r.due)}`, `DTEND:${stamp(r.due + 600)}`, `SUMMARY:${esc(r.title)}`);
      if (r.body) L.push(`DESCRIPTION:${esc(r.body)}`);
      if (r.rep) L.push(`RRULE:FREQ=${r.rep === 1 ? "DAILY" : "WEEKLY"}`);
      L.push("BEGIN:VALARM", "ACTION:DISPLAY", `DESCRIPTION:${esc(r.title)}`, "TRIGGER:PT0S", "END:VALARM", "END:VEVENT");
    }
    L.push("END:VCALENDAR");
    return L.map(fold).join("\r\n") + "\r\n";
  }
  async function exportIcs() {
    const { items } = await api("/api/reminders");
    const todo = items.filter((r) => !r.sent || r.rep);
    if (!todo.length) return toast(t("没有待提醒的事项"));
    const a = h("a", { href: URL.createObjectURL(new Blob([ics(todo)], { type: "text/calendar;charset=utf-8" })), download: "osvia-reminders.ics" });
    document.body.append(a); a.click(); a.remove();
  }

  // ---------- 界面 ----------
  const steps = (...xs) => h("ol", { class: "small steps" }, xs.map((x) => h("li", {}, x)));
  const icsBtn = () => h("button", { class: "btn ghost sm", onclick: () => exportIcs().catch((e) => toast(e.message || t("出错了"))) }, t("导出到日历（.ics）"));

  // 设置页里的卡片：随状态变化重新绘制
  function card() {
    const box = h("div", { class: "card", id: "push-card" });
    const say = h("p", { class: "small", role: "status" });
    const note = (ok, m) => { say.className = (ok ? "ok" : "err") + " small"; say.textContent = m; };
    async function draw() {
      const st = await status();
      let devices = [];
      try { devices = (await api("/api/webpush/subs")).items; } catch { /* 离线 */ }
      const me = myId();
      S.counts = Object.assign({}, S.counts, { push: devices.length });
      const body = [];
      if (st === "on") {
        body.push(h("p", {}, h("b", {}, t("这台设备已开启")), " ", h("span", { class: "tag" }, label())));
        body.push(h("div", { class: "row" },
          h("button", { class: "btn", onclick: async () => { try { await api("/api/webpush/test", { method: "POST" }); note(true, t("已发送，几秒内会收到通知")); } catch (e) { note(false, e.message || t("出错了")); } } }, t("发送测试通知")),
          h("button", { class: "btn ghost", onclick: async () => { await disable(); draw(); } }, t("在这台设备关闭"))));
      } else if (st === "off") {
        body.push(h("p", { class: "small" }, t("开启后，到点的提醒、互传消息和自动化结果会推送到这台设备的浏览器，网页关着也能收到。")));
        body.push(h("button", { class: "btn", onclick: async (ev) => {
          ev.target.disabled = true;
          try { await enable(); await api("/api/webpush/test", { method: "POST" }).catch(() => {}); } catch (e) { note(false, e.message || t("出错了")); }
          draw();
        } }, t("在这台设备开启")));
      } else if (st === "denied") {
        body.push(h("p", { class: "err small" }, t("这个网站的通知被浏览器拦截了。")));
        body.push(steps(t("点地址栏左侧的图标（锁或设置图标）"), t("找到「通知」，改为「允许」"), t("刷新页面后回到这里开启")));
      } else if (st === "ios-install") {
        body.push(h("p", { class: "small" }, t("iPhone 和 iPad 要先把 OSVIA 添加到主屏幕，才能接收网页推送（需要 iOS / iPadOS 16.4 或更高）：")));
        body.push(steps(t("在 Safari 里点底部的分享按钮"), t("选择「添加到主屏幕」"), t("从主屏幕打开 OSVIA，登录后回到这里开启")));
        body.push(icsBtn());
      } else {
        body.push(h("p", { class: "small" }, t("当前浏览器不支持网页推送（常见于 App 内置浏览器或较旧的浏览器）。可以换用 Chrome、Edge、Firefox 或 Safari 打开，或者把提醒导出到日历：")));
        body.push(icsBtn());
      }
      if (devices.length) {
        body.push(h("h4", { class: "mt" }, t("已开启的设备")));
        body.push(...devices.map((d) => h("div", { class: "item" },
          h("div", { class: "t" }, h("b", {}, d.label || t("未命名设备")), h("span", { class: "sub small" }, (d.lastOk ? t("上次送达") + " " + fmtTime(d.lastOk) : t("还没有送达过")) + (d.id === me ? " · " + t("这台设备") : ""))),
          h("button", { class: "btn ghost sm", onclick: async () => { await api("/api/webpush/subs/" + d.id, { method: "DELETE" }); if (d.id === me) await disable(); draw(); } }, t("移除")))));
      }
      box.replaceChildren(...body, say);
    }
    draw();
    return box;
  }

  // 提醒页顶部的提示：这台设备还没开启，到点就不会有推送
  async function banner() {
    const st = await status();
    if (st === "on") return null;
    let n = 0;
    try { n = (await api("/api/webpush/subs")).items.length; } catch { /* 离线 */ }
    if (n > 0 && st !== "unsupported" && st !== "ios-install") return null; // 别的设备已开启：这里不再打扰
    return h("div", { class: "banner" }, t("还没有开启浏览器提醒：到点时不会有推送。"), " ",
      h("button", { class: "link", onclick: () => go("me") }, t("去开启")), " · ", h("button", { class: "link", onclick: () => exportIcs().catch((e) => toast(e.message || t("出错了"))) }, t("导出到日历（.ics）")));
  }

  // 点通知后，如果网页已经开着：Service Worker 通知它切到对应页面
  const TABS = ["home", "assistant", "notes", "drops", "auto", "reminders", "me"];
  function openHash(h0) {
    const k = String(h0 || "").replace(/^#/, "");
    if (TABS.includes(k) && typeof go === "function" && S.user) go(k);
  }
  if ("serviceWorker" in navigator) navigator.serviceWorker.addEventListener("message", (e) => { if (e.data && e.data.type === "osvia-open") openHash(e.data.hash); });

  // 有没有别的设备能收到推送：开启了浏览器提醒的设备，或老用户已配置的 Bark
  window.pushReady = () => !!((S.counts && S.counts.push > 0) || (S.user && S.user.barkOn));
  return { supported, status, enable, disable, sync, card, banner, exportIcs, myId, openHash, ics };
})();
