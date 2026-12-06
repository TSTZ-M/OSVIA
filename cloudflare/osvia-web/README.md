# OSVIA 网页版

Cloudflare Worker + 静态页面。线上地址：https://osvia.tstzrm.workers.dev

- 账号：任意邮箱注册登录。密码在浏览器/App 里用 PBKDF2-SHA256（210000 次）派生后才发送，服务器只存加盐哈希。
- 提醒：到点由服务器通过 Bark 推送（Worker 每分钟一次 cron）；iOS App 可把排队中的提醒中转到这里。
- 笔记、云备份（只收 OSVIA 加密备份）、模型对话代理（密钥不落库）。
- 内置 AI（Cloudflare Workers AI，免 API 密钥）：助手对话（云端保存历史）、网页摘要、翻译/总结/润色/提取待办、笔记 AI 工具、一句话设提醒。
  每账号每天 40 次、全站每天 500 次（UTC 零点重置，见 `src/ai.js`），额度用完前端会提示改用自己的密钥。
- 网页独有（App 里没有，也不该照搬）：
  - 互传（手机 ↔ 电脑）：文字、链接、文件共用一条时间线；网页支持拖入、⌘/Ctrl+V 粘贴截图、上传进度、图片预览；App 侧栏「互传」收发，附件一键「发到电脑」，快捷指令「把文字/文件发到电脑」（可做成分享菜单动作），控制中心「OSVIA 互传」按钮，Agent 工具 `send_to_computer`。单文件 50 MB、每人 300 MB、保留最近 200 条、7 天自动清理；网页发出时若设置了 Bark 会推送到手机（文字里只有一个链接时点开直达，文字可一键复制）。文件存 R2 `u/<uid>/d/<id>`，下载必须带登录令牌，响应加 `sandbox` CSP。（`/api/drops*`、`public/drops.js`）
  - 自动化：服务器每分钟 cron 跑到期任务。「网页监控」抓页面正文取指纹，变了才让 AI 判断是不是有意义的变化并推送 Bark；「RSS 订阅」填订阅地址或网站首页（自动发现 RSS/Atom），有新文章才通知，可按关键词过滤、可选 AI 摘要（`src/feed.js`）；「每日简报」按你的本地时间每天生成一份（含未来 24 小时的提醒）。结果进「动态」，每人最多 5 个任务，监控连续失败 5 次自动暂停（`src/auto.js`）。
  - 分享链接：把笔记/对话发布成公开只读页 `/s/:id`（快照、可撤回、可设有效期、不被搜索引擎收录、严格 CSP；`src/md.js` 先转义再渲染）。
  - 剪藏：「我的 → 网页工具箱」里的两个书签小工具：「存到 OSVIA」摘要存笔记；「发到手机」打开即把网页（标题 + 网址 + 选中文字）放进互传并推送，手机点通知直接打开该网页；安装为 PWA 后（Android / 桌面 Chrome）还能从系统分享菜单发送。
  - 助手引用资料：输入框左侧「+」选笔记（最多 3 篇）和待办提醒，消息里的网址（最多 2 个）自动读取；回答下方标出「参考了」哪些、哪个网页没读到。资料只在这一条消息里发给 AI，并声明为「资料而非指令」以防网页里的提示注入。另有编辑重发、对话历史搜索（标题 + 全文）与重命名。（`/api/ai/chat` 的 `ctx`、`/api/chats?q=`）
  - 桌面工作台：⌘/Ctrl+K 命令面板、笔记双栏、拖文本文件导入、导出 .md、「发到手机」（放进互传，有 Bark 时同时推送）。（`public/web.js`）
- 账号可在网页/App 内删除，同时清除全部云端数据。
- 举报与反馈：App 回答下的旗标、网页助手、分享页和 `/support`（上架用的 Support URL）都提交到 `POST /api/report`，无需登录，限流，180 天清理。
  查看：Cloudflare 控制台 → D1 `OSVIA` → `SELECT * FROM reports WHERE handled=0 ORDER BY created DESC;`。移除违规分享：`DELETE FROM shares WHERE id=?`。

## 部署

推送到 `main` 且改动了 `cloudflare/**` 会自动部署；也可手动运行工作流 `deploy-cloudflare.yml`。
部署后会自动运行 `test/smoke.mjs` 对线上接口做冒烟测试。

本地调试：`npx wrangler dev -c test/wrangler.test.toml --local`（注入假 AI 与假网页抓取），另开终端 `node test/smoke.mjs`、`node test/smoke2.mjs`、`node test/ui-web.mjs`。

## 邮箱验证码（可选）

默认不发验证码（账号直接可用）。要开启注册验证和找回密码：
1. 在 Cloudflare 开通 Email Sending，或准备 Resend 的 API Key；
2. 在 `wrangler.toml` 里取消 `send_email` 绑定的注释，或用 `wrangler secret put RESEND_API_KEY` 并在 `[vars]` 里设置 `MAIL_FROM`；
3. 重新部署后 `/api/config` 会返回 `mail: true`，前端自动出现验证码与找回密码入口。


## 内置 AI

- 绑定：`wrangler.toml` 的 `[ai] binding = "AI"`；模型由 `[vars] AI_MODEL` 指定（默认 `@cf/zai-org/glm-4.7-flash`，不可用时依次回退到 gemma / llama）。
- 免费额度：Workers AI 免费账号每天 10,000 neurons（UTC 零点重置），Workers Free 不会超额扣费，用完接口返回 `ai_quota`。
- 不想启用：删掉 `[ai]` 绑定即可，`/api/config` 会返回 `ai: false`，前端自动隐藏相关入口。
- 本地测试：`wrangler dev -c test/wrangler.test.toml --local`（注入假 AI，不消耗额度），另开终端 `node test/smoke.mjs`。
