// 离线外壳：优先走网络（保证总是最新），断网时用缓存打开界面。接口请求一律不缓存。
const V = "osvia-v7";
const SHELL = ["/", "/style.css", "/app.js", "/web.js", "/drops.js", "/push.js", "/icon-192.png", "/icon-512.png", "/manifest.webmanifest"];

self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(V).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting()));
});

self.addEventListener("activate", (e) => {
  e.waitUntil(
    caches.keys()
      .then((ks) => Promise.all(ks.filter((k) => k !== V).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== "GET" || u.origin !== location.origin || u.pathname.startsWith("/api/")) return;
  e.respondWith(
    fetch(e.request)
      .then((r) => {
        if (r.ok) { const copy = r.clone(); caches.open(V).then((c) => c.put(e.request, copy)); }
        return r;
      })
      .catch(() => caches.match(e.request).then((m) => m || caches.match("/")))
  );
});

// ---------- 浏览器提醒（Web Push） ----------
// 服务器发来的 JSON 同时满足「声明式 Web Push」（Safari 直接展示）和这里的常规处理：两边显示的是同一条通知。
self.addEventListener("push", (e) => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch { d = { notification: { title: "OSVIA", body: e.data ? e.data.text() : "" } }; }
  const n = d.notification || d;
  const opts = {
    body: n.body || "",
    icon: n.icon || "/icon-192.png",
    badge: "/icon-192.png",
    data: { url: n.navigate || n.url || "/" },
  };
  if (n.tag) { opts.tag = n.tag; opts.renotify = true; }
  if (n.lang) opts.lang = n.lang;
  // userVisibleOnly：每条推送都必须显示一条通知，否则浏览器会撤销权限
  e.waitUntil(self.registration.showNotification(n.title || "OSVIA", opts));
});

self.addEventListener("notificationclick", (e) => {
  e.notification.close();
  let url;
  try { url = new URL((e.notification.data && e.notification.data.url) || "/", self.location.origin); } catch { url = new URL("/", self.location.origin); }
  e.waitUntil((async () => {
    // 外部网页（例如互传里的链接）直接新开；本站的页面复用已打开的窗口
    if (url.origin !== self.location.origin) return self.clients.openWindow(url.href);
    const cs = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const c of cs) {
      if (new URL(c.url).origin !== self.location.origin) continue;
      try { await c.focus(); } catch { /* 忽略 */ }
      c.postMessage({ type: "osvia-open", hash: url.hash || "" });
      return;
    }
    return self.clients.openWindow(url.href);
  })());
});
