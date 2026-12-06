// Web Push：浏览器提醒。RFC 8030（传输）+ RFC 8291（aes128gcm 加密）+ RFC 8292（VAPID）。
// 纯 WebCrypto，无依赖，Workers / Node 都能跑。Chrome、Edge、Firefox、Safari（macOS / iOS 主屏幕网页）、
// Android 上的各种浏览器、三星浏览器、Opera、Brave……只要支持 Push API，用的都是同一套协议。
// Safari 额外支持「声明式 Web Push」（payload 带 web_push: 8030，系统直接展示，不需要 Service Worker 运行）；
// 同一个 JSON 也会被我们的 Service Worker 解析，所以一条消息两边都能显示。

const enc = new TextEncoder();

export function b64u(buf) {
  const a = buf instanceof Uint8Array ? buf : new Uint8Array(buf);
  let s = "";
  for (let i = 0; i < a.length; i++) s += String.fromCharCode(a[i]);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
export function unb64u(s) {
  s = String(s).replace(/-/g, "+").replace(/_/g, "/");
  while (s.length % 4) s += "=";
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
const cat = (...xs) => {
  const out = new Uint8Array(xs.reduce((n, x) => n + x.length, 0));
  let o = 0;
  for (const x of xs) { out.set(x, o); o += x.length; }
  return out;
};

// ---------- VAPID 密钥（P-256）：公钥是 65 字节的未压缩点，私钥用 JWK 保存 ----------
export async function generateVapid() {
  const kp = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const jwk = await crypto.subtle.exportKey("jwk", kp.privateKey);
  const pub = new Uint8Array(await crypto.subtle.exportKey("raw", kp.publicKey));
  return { pub: b64u(pub), priv: JSON.stringify({ kty: jwk.kty, crv: jwk.crv, x: jwk.x, y: jwk.y, d: jwk.d }) };
}

// JWT（ES256）。WebCrypto 的 ECDSA 签名本来就是 r||s 的 64 字节，正好是 JWS 要的格式。
export async function vapidAuth(vapid, endpoint, expSec = 12 * 3600, nowSec = Math.floor(Date.now() / 1000)) {
  const aud = new URL(endpoint).origin;
  const head = b64u(enc.encode(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const claims = b64u(enc.encode(JSON.stringify({ aud, exp: nowSec + expSec, sub: vapid.sub })));
  const key = await crypto.subtle.importKey("jwk", JSON.parse(vapid.priv), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(`${head}.${claims}`)));
  return `vapid t=${head}.${claims}.${b64u(sig)}, k=${vapid.pub}`;
}

// ---------- 消息体加密（RFC 8291，单条记录） ----------
async function hkdf(salt, ikm, info, bytes) {
  const k = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, k, bytes * 8));
}

// sub: { p256dh, auth }（浏览器给的 Base64URL）；opts.salt / opts.asKeys 只给测试用
export async function encryptPayload(sub, plain, opts = {}) {
  const uaPub = unb64u(sub.p256dh);
  const auth = unb64u(sub.auth);
  if (uaPub.length !== 65 || uaPub[0] !== 4 || auth.length < 16) throw new Error("bad_subscription");
  const as = opts.asKeys || (await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]));
  const asPub = new Uint8Array(await crypto.subtle.exportKey("raw", as.publicKey));
  const uaKey = await crypto.subtle.importKey("raw", uaPub, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const ecdh = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: uaKey }, as.privateKey, 256));
  const ikm = await hkdf(auth, ecdh, cat(enc.encode("WebPush: info\0"), uaPub, asPub), 32);
  const salt = opts.salt || crypto.getRandomValues(new Uint8Array(16));
  const cek = await hkdf(salt, ikm, enc.encode("Content-Encoding: aes128gcm\0"), 16);
  const nonce = await hkdf(salt, ikm, enc.encode("Content-Encoding: nonce\0"), 12);
  const data = typeof plain === "string" ? enc.encode(plain) : plain;
  if (data.length > 3993) throw new Error("payload_too_large"); // 推送服务保证至少 4096 字节
  const key = await crypto.subtle.importKey("raw", cek, "AES-GCM", false, ["encrypt"]);
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, key, cat(data, new Uint8Array([2]))));
  const head = new Uint8Array(21);
  head.set(salt, 0);
  new DataView(head.buffer).setUint32(16, 4096);
  head[20] = asPub.length;
  return cat(head, asPub, ct);
}

// ---------- 消息内容 ----------
// 声明式 Web Push（Safari）+ 通用字段：同一个 JSON，Service Worker 也读 notification。
// navigate 必须是绝对网址；点通知就打开它。
export function messageBody(origin, m) {
  const nav = new URL(m.url || "/", origin).href;
  return JSON.stringify({
    web_push: 8030,
    notification: {
      title: String(m.title || "OSVIA").slice(0, 100),
      body: String(m.body || "").slice(0, 600),
      navigate: nav,
      tag: m.tag || undefined,
      icon: origin + "/icon-192.png",
      silent: false,
      lang: m.lang || undefined,
    },
  });
}

// 发一条。返回 { ok, status, gone }：gone = 订阅已失效（404 / 410），调用方应删除它。
export async function sendPush(sub, vapid, message, opts = {}) {
  const f = opts.fetch || fetch;
  let url;
  try { url = new URL(sub.endpoint); } catch { return { ok: false, status: 0, gone: true }; }
  let body;
  try {
    body = await encryptPayload(sub, messageBody(opts.origin, message));
  } catch {
    return { ok: false, status: 0, gone: true }; // 订阅里的密钥不对，留着也发不出去
  }
  const headers = {
    authorization: await vapidAuth(vapid, url.href),
    "content-encoding": "aes128gcm",
    "content-type": "application/octet-stream",
    ttl: String(opts.ttl ?? 86400),
    urgency: opts.urgency || "high",
  };
  if (message.topic) headers.topic = String(message.topic).replace(/[^A-Za-z0-9_-]/g, "").slice(0, 32);
  try {
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), opts.timeoutMs ?? 8000);
    const r = await f(url.href, { method: "POST", headers, body, redirect: "manual", signal: ctl.signal });
    clearTimeout(timer);
    return { ok: r.status >= 200 && r.status < 300, status: r.status, gone: r.status === 404 || r.status === 410 };
  } catch {
    return { ok: false, status: 0, gone: false };
  }
}
