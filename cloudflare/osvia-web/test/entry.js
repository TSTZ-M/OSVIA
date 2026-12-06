// 测试入口：给真实 Worker 注入假的 AI 绑定和假的网页抓取（本地 wrangler dev 无法使用线上 Workers AI，也不该依赖外网）
import worker from "../src/index.js";
import mock from "./mock-ai.js";
let PAGE = "初始内容。".repeat(30); // 通过 /__test/page 修改，模拟网页变化
const fakeFetchPage = async (url) => {
  if (PAGE === "FAIL") throw Object.assign(new Error("http"), { bad: "网页返回了 500" });
  return { title: "测试页", text: PAGE, url: url.href };
};
// 假的订阅源：/__test/feed?path=/x 写入内容，按网址路径返回
const FEEDS = {};
const fakeFetchRaw = async (url) => {
  if (!(url.pathname in FEEDS)) throw Object.assign(new Error("http"), { bad: "订阅地址返回了 404" });
  return { text: FEEDS[url.pathname], url };
};
// 假的推送服务：记下每一次「发给浏览器」的消息；endpoint 含 gone 时模拟 410，含 flaky 时模拟 503
const PUSHES = [];
const fakePush = async (sub, vapid, message, opts) => {
  PUSHES.push({ endpoint: sub.endpoint, title: message.title, body: message.body, url: message.url, origin: opts.origin, vapidPub: vapid.pub });
  if (sub.endpoint.includes("gone")) return { ok: false, status: 410, gone: true };
  if (sub.endpoint.includes("flaky")) return { ok: false, status: 503, gone: false };
  return { ok: true, status: 201, gone: false };
};
const wrap = (env) => ({ ...env, AI: mock, PAGE_FETCH: fakePage(), FEED_FETCH: fakeFetchRaw, PUSH_SEND: fakePush });
function fakePage() { return fakeFetchPage; }
export default {
  async fetch(req, env, ctx) {
    const u = new URL(req.url);
    if (u.pathname === "/__test/page" && req.method === "POST") { PAGE = await req.text(); return new Response("ok"); }
    if (u.pathname === "/__test/feed" && req.method === "POST") { FEEDS[u.searchParams.get("path")] = await req.text(); return new Response("ok"); }
    if (u.pathname === "/__test/sql" && req.method === "POST") { const b = await req.json(); await env.DB.prepare(b.sql).bind(...(b.args || [])).run(); return new Response("ok"); }
    if (u.pathname === "/__test/pushes") { const o = JSON.stringify(PUSHES); if (u.searchParams.get("clear")) PUSHES.length = 0; return new Response(o, { headers: { "content-type": "application/json" } }); }
    if (u.pathname === "/__test/cron") { await worker.scheduled({ scheduledTime: Date.now() }, wrap(env), ctx); return new Response("ok"); }
    return worker.fetch(req, wrap(env), ctx);
  },
  scheduled: (ev, env, ctx) => worker.scheduled(ev, wrap(env), ctx),
};
