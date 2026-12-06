// 互传：手机 ↔ 电脑传文字、链接和文件。网页和 iPhone 上的 OSVIA 共用一条时间线（左边是手机发来的，右边是这里发出的）。
// 文字直接发；文件可以点「＋」选择、拖进页面，或直接 ⌘/Ctrl+V 粘贴截图。7 天后自动清理。与 app.js / web.js 共用全局。

Object.assign(EN, {
  "互传": "Transfer", "在手机和电脑之间传文字、链接和文件。iPhone 上打开 OSVIA，从侧栏进入「互传」收发。": "Send text, links and files between your phone and computer. On iPhone, open OSVIA → Transfer in the sidebar.",
  "输入文字或链接，Enter 发送": "Type text or a link, Enter to send", "输入文字或链接": "Text or link", "选择文件": "Choose files", "来自手机": "From phone", "这台电脑": "This computer",
  "下载": "Download", "打开链接": "Open link", "还没有内容": "Nothing here yet", "把文件拖到这里，或粘贴截图": "Drop files here or paste a screenshot",
  "松开即可发送": "Drop to send", "已发送": "Sent", "正在上传": "Uploading", "上传失败": "Upload failed", "清空互传？手机上也会一起清空。": "Clear all transfers? This also clears them on your phone.",
  "已用": "Used", "天后自动清理": "days until auto-cleanup", "已放进互传": "Added to Transfer", "图片": "Image", "文件": "File",
  "收到来自手机的内容": "New from your phone",
});
Object.assign(ICONS, {
  drops: ST('<path d="M7 20V5M3.5 8.5 7 5l3.5 3.5M17 4v15M13.5 15.5 17 19l3.5-3.5"/>'),
  plus: ST('<path d="M12 5v14M5 12h14"/>'),
  file: ST('<path d="M6 3h8l5 5v13H6zM14 3v5h5"/>'),
});

S.dropUnread = 0;
const DEVICE = (() => {
  const ua = navigator.userAgent;
  const os = /iPhone|iPad/.test(ua) ? "iOS" : /Windows/.test(ua) ? "Windows" : /Mac OS X/.test(ua) ? "Mac" : /Android/.test(ua) ? "Android" : /CrOS/.test(ua) ? "ChromeOS" : /Linux/.test(ua) ? "Linux" : "";
  const br = /Edg\//.test(ua) ? "Edge" : /Firefox\//.test(ua) ? "Firefox" : /Chrome\//.test(ua) ? "Chrome" : /Safari\//.test(ua) ? "Safari" : "";
  return [br, os].filter(Boolean).join(" · ") || "Web";
})();
const isUrl = (s) => /^https?:\/\/\S+$/i.test(String(s).trim());
const thumbs = new Map(); // id → objectURL（同一会话里只下载一次）

// 发到手机：放进互传（手机 App 里能看到、能复制），设置了 Bark 时服务器顺带推送通知
async function pushPhone(title, body, url) {
  const text = [title && title !== "OSVIA" ? title : "", String(body || "").trim(), url || ""].filter(Boolean).join("\n\n").slice(0, 20000);
  try {
    await api("/api/drops", { method: "POST", body: { text, side: "web", device: DEVICE } });
    toast(t(S.user && S.user.barkOn ? "已发到手机" : "已放进互传"));
    return true;
  } catch (e) { toast(e.message || t("出错了")); return false; }
}

function uploadDrop(file, onProgress) {
  return new Promise((resolve, reject) => {
    const x = new XMLHttpRequest();
    const q = new URLSearchParams({ name: file.name || "file", side: "web", device: DEVICE, type: file.type || "" });
    x.open("PUT", "/api/drops/file?" + q);
    x.setRequestHeader("authorization", "Bearer " + S.token);
    x.upload.onprogress = (e) => { if (e.lengthComputable) onProgress(e.loaded / e.total); };
    x.onload = () => {
      let j = {};
      try { j = JSON.parse(x.responseText); } catch { /* 空 */ }
      if (x.status === 401) { signOut(true); return reject(j); }
      if (x.status >= 200 && x.status < 300 && j.item) resolve(j.item); else reject(j);
    };
    x.onerror = () => reject({ message: t("网络不通，请检查连接") });
    x.send(file);
  });
}
async function dropBlob(d, inline) {
  const r = await api(`/api/drops/${d.id}/file${inline ? "?inline=1" : ""}`, { raw: true });
  if (!r.ok) { let j = {}; try { j = await r.json(); } catch { /* 空 */ } throw j; }
  return r.blob();
}
async function saveDrop(d) {
  try {
    const b = await dropBlob(d, false);
    const a = h("a", { href: URL.createObjectURL(b), download: d.name || "file" });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 60000);
  } catch (e) { toast(e.message || t("出错了")); }
}

async function refreshDrops() {
  if (!S.user) return;
  try { S.dropUnread = (await api("/api/drops?side=web")).unread || 0; } catch { /* 保持 */ }
  paintBadge();
}

async function viewDrops() {
  const mine = content;
  let items = [], meta = { used: 0, max: 300e6, days: 7, fileMax: 50e6 }, lastKey = "";
  const pending = []; // 上传中的文件
  const list = h("div", { class: "drops", role: "log", "aria-live": "polite", "aria-label": t("互传") });
  const input = h("textarea", { rows: "1", placeholder: t("输入文字或链接"), "aria-label": t("输入文字或链接，Enter 发送"),
    oninput: () => autosize(), onkeydown: (e) => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); sendText(); } } });
  const fileIn = h("input", { type: "file", multiple: true, class: "hidden", "aria-hidden": "true", tabindex: "-1", onchange: () => { sendFiles(fileIn.files); fileIn.value = ""; } });
  const foot = h("p", { class: "sub small center drop-foot" });
  function autosize() { input.style.height = "auto"; input.style.height = Math.min(input.scrollHeight, 160) + "px"; }

  addc(h("div", { class: "top" }, h("h2", {}, t("互传")), h("button", { class: "btn ghost sm", onclick: clearAll }, t("清空"))),
    h("p", { class: "sub" }, t("在手机和电脑之间传文字、链接和文件。iPhone 上打开 OSVIA，从侧栏进入「互传」收发。")),
    list,
    h("div", { class: "composer" },
      h("button", { class: "btn ghost icon", title: t("选择文件"), "aria-label": t("选择文件"), onclick: () => fileIn.click() }, svg("plus")),
      input, h("button", { class: "btn", onclick: sendText }, t("发送"))),
    fileIn, foot);

  function bubble(d) {
    const mineSide = d.src === "web";
    const el = h("div", { class: "drop " + (mineSide ? "me" : "them") + (!mineSide && !d.seen ? " fresh" : "") });
    const who = h("div", { class: "sub small who" }, (mineSide ? t("这台电脑") : t("来自手机")) + (d.device ? " · " + d.device : "") + " · " + fmtTime(d.created));
    let body;
    if (d.kind === "text") {
      body = h("div", { class: "dtext" });
      // 文字原样显示，网址变成可点的链接（逐段建节点，不拼 HTML）
      String(d.text).split(/(https?:\/\/[^\s<>"']+)/g).forEach((part, i) => {
        if (i % 2) body.append(h("a", { href: part, target: "_blank", rel: "noopener noreferrer" }, part)); else if (part) body.append(part);
      });
    } else if (/^image\//.test(d.mime) && d.size <= 15e6) {
      const img = h("img", { alt: d.name, loading: "lazy", onclick: () => saveDrop(d) });
      body = h("div", { class: "dimg" }, img, h("div", { class: "sub small" }, d.name + " · " + fmtSize(d.size)));
      const cached = thumbs.get(d.id);
      if (cached) img.src = cached;
      else dropBlob(d, true).then((b) => { const u = URL.createObjectURL(b); thumbs.set(d.id, u); img.src = u; }).catch(() => { img.replaceWith(h("span", { class: "sub small" }, t("图片"))); });
    } else {
      body = h("button", { class: "dfile", onclick: () => saveDrop(d) }, svg("file"),
        h("span", { class: "t" }, h("b", {}, d.name), h("span", { class: "sub small" }, fmtSize(d.size))));
    }
    const acts = h("div", { class: "mact" },
      d.kind === "text" ? h("button", { onclick: () => copyText(d.text) }, t("复制")) : h("button", { onclick: () => saveDrop(d) }, t("下载")),
      d.kind === "text" && isUrl(d.text) ? h("a", { href: d.text.trim(), target: "_blank", rel: "noopener noreferrer" }, t("打开链接")) : null,
      d.kind === "text" ? h("button", { onclick: () => saveAsNote(d.text.split("\n")[0].slice(0, 40), d.text) }, t("存为笔记")) : null,
      h("button", { onclick: async () => {
        await api("/api/drops/" + d.id, { method: "DELETE" }).catch(() => {});
        items = items.filter((x) => x.id !== d.id); draw(true);
      } }, t("删除")));
    el.append(who, body, acts);
    return el;
  }
  function pendRow(p) {
    const bar = h("i", {});
    bar.style.width = Math.round(p.pct * 100) + "%"; // 用 CSSOM 设置，CSP 不允许 style 属性
    return h("div", { class: "drop me pend" }, h("div", { class: "sub small who" }, t(p.err ? "上传失败" : "正在上传") + " · " + p.name),
      p.err ? h("div", { class: "err small" }, p.err) : h("div", { class: "prog", role: "progressbar", "aria-valuenow": String(Math.round(p.pct * 100)) }, bar));
  }
  function draw(keepScroll) {
    if (content !== mine) return;
    const atEnd = window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 160;
    list.replaceChildren(...(items.length || pending.length ? [...items.map(bubble), ...pending.map(pendRow)]
      : [h("div", { class: "empty" }, t("还没有内容"), h("div", { class: "small" }, t("把文件拖到这里，或粘贴截图")))]));
    foot.textContent = `${t("已用")} ${fmtSize(meta.used || 0)} / ${fmtSize(meta.max)} · ${meta.days} ${t("天后自动清理")}`;
    if (!keepScroll || atEnd) window.scrollTo(0, document.documentElement.scrollHeight);
  }
  async function load(first) {
    try {
      const r = await api("/api/drops?side=web");
      if (content !== mine) return;
      meta = r;
      const key = r.items.map((x) => x.id + (x.seen ? 1 : 0)).join();
      if (key !== lastKey || first) { lastKey = key; items = r.items; draw(!first); }
      if (r.unread) { api("/api/drops/seen", { method: "POST", body: { side: "web" } }).catch(() => {}); }
      S.dropUnread = 0; paintBadge();
    } catch (e) { if (first) list.replaceChildren(h("div", { class: "empty" }, e.message || t("出错了"))); }
  }
  async function sendText() {
    const text = input.value.trim();
    if (!text) return;
    input.value = ""; autosize();
    try {
      const r = await api("/api/drops", { method: "POST", body: { text, side: "web", device: DEVICE } });
      items.push(r.item); lastKey = ""; draw();
    } catch (e) { input.value = text; autosize(); toast(e.message || t("出错了")); }
  }
  async function sendFiles(files) {
    for (const f0 of [...files].slice(0, 20)) {
      let f = f0;
      // 粘贴的截图都叫 image.png：换成带时间的名字，方便在手机上区分
      if (/^image\.(png|jpe?g|gif|webp)$/i.test(f.name)) {
        const d = new Date(), p2 = (n) => String(n).padStart(2, "0");
        f = new File([f], `截图 ${d.getFullYear()}${p2(d.getMonth() + 1)}${p2(d.getDate())}-${p2(d.getHours())}${p2(d.getMinutes())}${p2(d.getSeconds())}.${f.name.split(".").pop()}`, { type: f.type });
      }
      const p = { name: f.name, pct: 0, err: "" };
      if (f.size > (meta.fileMax || 50e6)) { toast(`${f.name}：${fmtSize(f.size)} > ${fmtSize(meta.fileMax || 50e6)}`); continue; }
      pending.push(p); draw();
      try {
        const item = await uploadDrop(f, (x) => { p.pct = x; const el = list.querySelector(".pend:last-child .prog i"); if (el) el.style.width = Math.round(x * 100) + "%"; });
        pending.splice(pending.indexOf(p), 1);
        if (/^image\//.test(item.mime)) thumbs.set(item.id, URL.createObjectURL(f));
        items.push(item); meta.used = (meta.used || 0) + item.size; lastKey = ""; draw();
      } catch (e) {
        p.err = e.message || t("出错了"); draw();
        setTimeout(() => { const i = pending.indexOf(p); if (i >= 0) { pending.splice(i, 1); draw(true); } }, 6000);
      }
    }
  }
  async function clearAll() {
    if (!confirm(t("清空互传？手机上也会一起清空。"))) return;
    await api("/api/drops", { method: "DELETE" }).catch(() => {});
    items = []; meta.used = 0; draw();
  }

  // 拖文件、粘贴截图/文件：直接发送
  let n = 0;
  content.dataset.drop = t("松开即可发送");
  content.addEventListener("dragenter", (e) => { if (hasFiles(e)) { e.preventDefault(); n++; content.classList.add("dropping"); } });
  content.addEventListener("dragover", (e) => { if (hasFiles(e)) e.preventDefault(); });
  content.addEventListener("dragleave", () => { if (--n <= 0) { n = 0; content.classList.remove("dropping"); } });
  content.addEventListener("drop", (e) => { if (!hasFiles(e)) return; e.preventDefault(); n = 0; content.classList.remove("dropping"); sendFiles(e.dataTransfer.files); });
  const onPaste = (e) => {
    if (content !== mine) return document.removeEventListener("paste", onPaste);
    const files = [...(e.clipboardData?.files || [])];
    if (files.length) { e.preventDefault(); sendFiles(files); }
  };
  document.addEventListener("paste", onPaste);

  // 停在这一页时轮询（看得见才查），切走就停
  const timer = setInterval(() => { if (content !== mine) return clearInterval(timer); if (!document.hidden) load(false); }, 6000);
  await load(true);
  input.focus();
}

// 首页：手机发来的新内容
function homeDrops() {
  const box = h("div", {});
  api("/api/drops?side=web").then((r) => {
    S.dropUnread = r.unread || 0; paintBadge();
    const fresh = r.items.filter((d) => d.src === "app" && !d.seen).slice(-2).reverse();
    if (fresh.length && document.body.contains(box)) box.replaceChildren(h("h3", {}, t("收到来自手机的内容")), ...fresh.map((d) => h("div", { class: "item go fresh", onclick: () => go("drops") },
      svg(d.kind === "text" ? "drops" : "file"),
      h("div", { class: "t" }, h("b", {}, d.kind === "text" ? d.text.replace(/\s+/g, " ").slice(0, 80) : d.name), h("span", { class: "sub small" }, (d.device || t("来自手机")) + " · " + fmtTime(d.created))))));
  }).catch(() => {});
  return box;
}

setInterval(() => { if (!document.hidden && S.user && S.tab !== "drops") refreshDrops(); }, 60000);
document.addEventListener("visibilitychange", () => { if (!document.hidden && S.user && S.tab !== "drops") refreshDrops(); });
