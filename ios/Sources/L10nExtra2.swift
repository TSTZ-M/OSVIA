import Foundation

// 英文译文表的第二份补充：AI 记忆、MCP 服务、回答过程、新的对话页文字。格式：中文 ⇒ English，{} 是占位符。
extension L10nTable {
    static let extraRaw2 = #"""
今天有什么重要的科技新闻？ ⇒ What’s the important tech news today?
房贷 120 万，30 年，利率 3.1%，月供多少？ ⇒ Mortgage of 1.2 million over 30 years at 3.1% — what’s the monthly payment?
明早十点叫我起床 ⇒ Wake me up at 10 tomorrow morning
一周后下午三点提醒我交报告 ⇒ Remind me to hand in the report at 3 pm in a week
拒绝 ⇒ Deny
允许 ⇒ Allow
能联网查证、读网页、精确计算，记得你的偏好，还能连接 MCP 工具。 ⇒ I can search the web to verify facts, read pages, calculate precisely, remember your preferences, and connect to MCP tools.
AI 记忆 ⇒ AI Memory
已记住 {} 条 ⇒ {} remembered
从其他 AI 带来你的记忆 ⇒ Bring your memory from other AIs
MCP 服务 ⇒ MCP Servers
已启用 {} 个 ⇒ {} enabled
连接外部工具与数据 ⇒ Connect external tools and data
试试这样说 ⇒ Try saying
AI 记忆中心 ⇒ AI Memory Hub
导入其他 AI 的记忆，让助理越用越懂你 ⇒ Import memory from other AIs so your assistant knows you better over time
连接外部工具与数据，让助理能做更多事 ⇒ Connect external tools and data so your assistant can do more
个人 ⇒ Personal
偏好 ⇒ Preferences
工作 ⇒ Work
项目 ⇒ Projects
人际 ⇒ People
其他 ⇒ Other
复制导出提示词，跳转到其他 AI ⇒ Copy the export prompt and jump to another AI
ChatGPT、Claude、Gemini、豆包、Kimi 等 30 个主流 AI，也能填任意网址 ⇒ 30 major AIs including ChatGPT, Claude, Gemini, Doubao and Kimi — or any URL
选择要导出记忆的 AI ⇒ Choose an AI to export memory from
点一个 AI：导出提示词会自动复制并打开它。在那边发送，等它输出一个代码块，复制回复，再回来点「粘贴并导入」。 ⇒ Tap an AI: the export prompt is copied and the AI opens. Send it there, wait for the code block, copy the reply, then come back and import it.
粘贴那个 AI 的回复并导入 ⇒ Paste that AI’s reply and import
自动识别列表、Markdown、JSON，导入前可逐条确认 ⇒ Lists, Markdown and JSON are recognized; review each item before importing
从其他 AI 带来记忆 ⇒ Bring memory from other AIs
也适用于任何没有预设的 AI：复制提示词，去那里发送，再把回复粘贴回来。 ⇒ Works with any AI not in the list: copy the prompt, send it there, then paste the reply back.
粘贴或输入文字 ⇒ Paste or type text
选择文件 ⇒ Choose a file
手动添加一条 ⇒ Add one manually
手动导入 ⇒ Manual import
手动 ⇒ Manual
支持 txt、md、json，也支持 ChatGPT、Claude 的对话记录导出（conversations.json，ChatGPT 导出的 zip 需先解压）。 ⇒ Supports txt, md and json, plus chat exports from ChatGPT and Claude (conversations.json — unzip a ChatGPT export first).
管理 ⇒ Manage
全部记忆 ⇒ All memories
带着记忆去其他 AI ⇒ Take your memory to another AI
把你的背景与偏好整理成一段介绍，复制并打开选中的 AI，粘贴发送后它就了解你了。 ⇒ Your background and preferences are packed into a short intro, copied, and the chosen AI opens. Paste and send it so the AI knows you.
带去其他 AI ⇒ Take to another AI
导出为文本 ⇒ Export as text
正在整理… ⇒ Tidying up…
AI 整理（合并重复、修正分类） ⇒ AI tidy-up (merge duplicates, fix categories)
已撤销上次整理 ⇒ Last tidy-up undone
没有可撤销的整理 ⇒ Nothing to undo
撤销上次整理 ⇒ Undo last tidy-up
清空所有记忆 ⇒ Clear all memories
清空所有记忆？此操作无法撤销。 ⇒ Clear all memories? This can’t be undone.
清空 ⇒ Clear
已清空 ⇒ Cleared
进化记录 ⇒ Evolution log
记忆只保存在这台手机上。使用云端大脑时，与当前问题相关的记忆会随对话一起发给你配置的服务。 ⇒ Memories are stored only on this phone. With a cloud brain, memories relevant to the question are sent along with the conversation to the service you configured.
已导入 {} 条 ⇒ Imported {}
，{} 条已存在，已跳过 ⇒ , {} already existed and were skipped
这个文件里没有可识别的文字 ⇒ No readable text in this file
正在读取… ⇒ Reading…
条记忆，每次对话都会自然地用上 ⇒ memories, used naturally in every conversation
剪贴板是空的：先去那个 AI 复制它的回复 ⇒ The clipboard is empty — copy that AI’s reply first
其他 AI ⇒ Other AI
查看将发送的内容 ⇒ View what will be sent
已复制，可以粘贴到任何地方 ⇒ Copied — paste it anywhere
只复制，不跳转 ⇒ Copy only, don’t jump
其他 AI 的网址，例如 chat.example.com ⇒ URL of another AI, e.g. chat.example.com
打开 ⇒ Open
已复制提示词并打开。到输入框长按粘贴并发送 ⇒ Prompt copied and page opened. Long-press the input box to paste and send
网址不正确 ⇒ That URL isn’t valid
已打开 {}，提示词已填好，直接发送即可 ⇒ {} opened with the prompt filled in — just send it
已复制提示词。打开 {} 后，在输入框长按粘贴并发送 ⇒ Prompt copied. In {}, long-press the input box to paste and send
确认导入 ⇒ Confirm import
导入记忆 ⇒ Import memories
导入 {} 条 ⇒ Import {}
来源 ⇒ Source
例如 ChatGPT ⇒ e.g. ChatGPT
检测到对话记录：找到你发出的 {} 条消息。会用 AI 从中提炼关于你的长期信息，再让你逐条确认。 ⇒ Chat export detected: found {} messages from you. AI will distill long-term facts about you, then you confirm each one.
粘贴其他 AI 导出的记忆，或直接写：每条一行 ⇒ Paste memories exported from another AI, or type one per line
每行一条，可带 [类别] 前缀；Markdown 列表、JSON 也行。 ⇒ One per line, optionally prefixed with [category]; Markdown lists and JSON work too.
直接解析 ⇒ Parse directly
正在提炼… ⇒ Distilling…
正在提炼 {}/{}… ⇒ Distilling {}/{}…
AI 提炼（去重、去闲聊、归类） ⇒ AI distill (dedupe, drop small talk, categorize)
识别出 {} 条，已选 {} 条 ⇒ {} found, {} selected
全不选 ⇒ Select none
全选 ⇒ Select all
已存在的相似记忆会自动跳过。 ⇒ Similar memories that already exist are skipped automatically.
没有识别出可导入的内容，可以试试「AI 提炼」 ⇒ Nothing recognizable to import — try “AI distill”
需要先在设置里配置云端大脑或下载本地模型，才能 AI 提炼 ⇒ Set up a cloud brain or download a local model in Settings to use AI distill
没有提炼出可保留的内容 ⇒ Nothing worth keeping was found
还没有记忆。去「AI 记忆」导入，或在对话里说「记住……」。 ⇒ No memories yet. Import in “AI Memory”, or say “remember…” in chat.
没有匹配的记忆 ⇒ No matching memories
搜索记忆 ⇒ Search memories
取消置顶 ⇒ Unpin
置顶 ⇒ Pin
例如：我是 iOS 工程师，常用 SwiftUI ⇒ e.g. I’m an iOS engineer and use SwiftUI daily
类别 ⇒ Category
置顶（每次对话都会带上） ⇒ Pin (included in every conversation)
删除这条记忆 ⇒ Delete this memory
添加记忆 ⇒ Add memory
编辑记忆 ⇒ Edit memory
记忆还不多，不需要整理。 ⇒ Not many memories yet — no need to tidy up.
需要先配置云端大脑或本地模型。 ⇒ Set up a cloud brain or a local model first.
模型没有返回结果，稍后再试。 ⇒ The model returned nothing. Try again later.
整理结果异常，已放弃，原有记忆没有改动。 ⇒ The result looked wrong, so it was discarded. Your memories are unchanged.
整理完成：{} 条 → {} 条。可在下方撤销。 ⇒ Tidy-up done: {} → {}. You can undo it below.
MCP 让助理连接外部工具和数据：查官方文档、读代码仓库、调用你自己的服务。添加后，助理会在需要时自动使用；会改变外部状态的工具，每次都会先问你。 ⇒ MCP lets the assistant connect to external tools and data: look up official docs, read code repositories, call your own services. Once added, it is used automatically when needed; tools that change external state always ask you first.
还没有服务器。从下面挑一个，或添加自己的。 ⇒ No servers yet. Pick one below or add your own.
已添加 ⇒ Added
推荐（无需登录） ⇒ Recommended (no sign-in)
都是只读的文档与检索服务，添加后即可使用。 ⇒ Read-only documentation and search services that work right after adding.
添加 ⇒ Add
添加自定义服务器 ⇒ Add a custom server
支持 Streamable HTTP（新旧版本协议自动适配）。需要登录的服务请填访问令牌；暂不支持 OAuth 网页登录和旧式 SSE 地址。 ⇒ Supports Streamable HTTP (old and new protocol versions are detected automatically). For services that need sign-in, enter an access token; OAuth web sign-in and legacy SSE URLs aren’t supported yet.
已停用 ⇒ Disabled
{} 个工具 ⇒ {} tools
未连接 ⇒ Not connected
已连接 {} ⇒ Connected to {}
{} 已添加，但连接失败：{} ⇒ {} was added but the connection failed: {}
名称（可选） ⇒ Name (optional)
服务器地址，如 https://example.com/mcp ⇒ Server URL, e.g. https://example.com/mcp
服务器 ⇒ Server
必须是 https 开头的 Streamable HTTP 地址，通常以 /mcp 结尾。 ⇒ Must be an https Streamable HTTP URL, usually ending in /mcp.
访问令牌（可选） ⇒ Access token (optional)
其他请求头，每行一个，如 X-Api-Key: … ⇒ Other headers, one per line, e.g. X-Api-Key: …
授权 ⇒ Authorization
令牌会加上 Bearer 前缀作为 Authorization 发送，并保存在系统钥匙串里。 ⇒ The token is sent as an Authorization Bearer header and stored in the system Keychain.
自动允许所有工具 ⇒ Auto-allow all tools
关闭时，会改变外部状态的工具每次调用前都会先问你；声明为只读的工具不需要确认。 ⇒ When off, tools that change external state ask you before every call; tools declared read-only don’t need confirmation.
关闭「自动允许」时，会改变外部状态的工具每次调用前都会先问你；声明为只读的工具不需要确认。 ⇒ When “Auto-allow” is off, tools that change external state ask you before every call; tools declared read-only don’t need confirmation.
正在连接… ⇒ Connecting…
连接并保存 ⇒ Connect and save
添加服务器 ⇒ Add server
没能获取工具列表。 ⇒ Couldn’t get the tool list.
启用 ⇒ Enable
连接 ⇒ Connection
重新连接并刷新工具 ⇒ Reconnect and refresh tools
访问授权 ⇒ Access
访问令牌 ⇒ Access token
其他请求头，每行一个 ⇒ Other headers, one per line
保存并重新连接 ⇒ Save and reconnect
工具（{}） ⇒ Tools ({})
还没有获取到工具 ⇒ No tools yet
只读 ⇒ Read-only
删除这个服务器 ⇒ Delete this server
删除这个服务器？ ⇒ Delete this server?
已连接，{} 个工具可用 ⇒ Connected — {} tools available
读懂任意 GitHub 仓库：结构、文档、问答 ⇒ Understand any GitHub repo: structure, docs, Q&A
检索微软官方技术文档与示例代码 ⇒ Search official Microsoft docs and code samples
检索 Cloudflare 官方文档 ⇒ Search official Cloudflare docs
查询各种开发库的最新文档 ⇒ Up-to-date docs for all kinds of libraries
请填写 https 开头的服务器地址。 ⇒ Enter a server URL starting with https.
已经有同名的服务器了。 ⇒ A server with that name already exists.
服务器地址不正确。 ⇒ The server URL isn’t valid.
已连接，但服务器没有提供任何工具。 ⇒ Connected, but the server offers no tools.
服务器不支持新版协议 ⇒ The server doesn’t support the new protocol
服务器要求额外的交互输入，本应用暂不支持。 ⇒ The server needs extra interactive input, which isn’t supported yet.
服务器拒绝了请求（HTTP 400/404/405）。 ⇒ The server rejected the request (HTTP 400/404/405).
会话已失效，重新连接失败。 ⇒ The session expired and reconnecting failed.
没有收到响应 ⇒ No response received
未知错误 ⇒ Unknown error
MCP 错误： ⇒ MCP error: 
服务器没有返回有效的 MCP 响应。 ⇒ The server didn’t return a valid MCP response.
正在回答 ⇒ Answering
正在整理回答 ⇒ Composing the answer
秒 ⇒ s
已完成 {} 个步骤 ⇒ Done in {} steps
回忆 ⇒ Recall
用到 {} 条相关记忆 ⇒ Used {} relevant memories
联网搜索 ⇒ Web search
{} 条结果 ⇒ {} results
没有结果 ⇒ No results
读取网页 ⇒ Reading page
没读到内容 ⇒ Nothing readable
查询记忆 ⇒ Searching memory
{} 条 ⇒ {} items
写入记忆 ⇒ Saving memory
计算 ⇒ Calculating
查看当前时间 ⇒ Checking the time
运行技能 ⇒ Running skill
调用连接器 ⇒ Calling connector
查看 MCP 工具 ⇒ Browsing MCP tools
调用 MCP ⇒ Calling MCP
设置闹钟 ⇒ Setting alarm
添加提醒 ⇒ Adding reminder
添加日程 ⇒ Adding event
允许调用外部工具？ ⇒ Allow this external tool call?
好的，已经记住了。 ⇒ Got it — remembered.
这个我已经记过了。 ⇒ I already remembered that.
云端出错： ⇒ Cloud error: 
这次没能完成，可以点「重新生成」。 ⇒ Couldn’t finish this time. Tap “Regenerate”.
这次没能完成，可以换个说法再试。 ⇒ Couldn’t finish this time. Try rephrasing.
代码 ⇒ Code
已复制 ⇒ Copied
国际 ⇒ International
中国 ⇒ China
其他地区 ⇒ Other regions
制定计划 ⇒ Making a plan
查询天气 ⇒ Checking weather
运行代码 ⇒ Running code
创建技能 ⇒ Creating skill
调用接口 ⇒ Calling API
生成文件 ⇒ Creating file
读取文件 ⇒ Reading file
查看工作区 ⇒ Viewing workspace
删除文件 ⇒ Deleting file
查看日程 ⇒ Checking schedule
设置倒计时 ⇒ Setting timer
地图导航 ⇒ Map directions
地图搜索 ⇒ Map search
打开应用 ⇒ Opening app
打开网页 ⇒ Opening web page
短信草稿 ⇒ Message draft
邮件草稿 ⇒ Email draft
拨号 ⇒ Dialing
运行快捷指令 ⇒ Running shortcut
查看设备状态 ⇒ Checking device status
打开手电筒 ⇒ Turning on flashlight
关闭手电筒 ⇒ Turning off flashlight
复制到剪贴板 ⇒ Copying to clipboard
没找到这个地点 ⇒ Couldn’t find that place
没有安装或无法打开 ⇒ Not installed or can’t be opened
没有结果 ⇒ No results
允许发送网络请求？ ⇒ Allow this network request?
允许删除文件？ ⇒ Allow deleting this file?
允许运行快捷指令？ ⇒ Allow running this shortcut?
{} 个文件 ⇒ {} files
未来 {} 天 ⇒ Next {} days
邮箱 ⇒ Mail
需要你处理 ⇒ Needs your attention
了解即可 ⇒ For your information
通知 ⇒ Notifications
订阅与营销 ⇒ Newsletters & promotions
需要处理 ⇒ To handle
未读 ⇒ Unread
已分拣 ⇒ Sorted
紧急 ⇒ Urgent
待回复 ⇒ Awaiting reply
订阅 ⇒ Newsletter
了解 ⇒ FYI
连接你的邮箱，助理帮你盯收件箱： ⇒ Connect your mailbox and let the assistant watch your inbox:
按紧急程度分拣，每封一句话摘要 ⇒ Sorted by urgency, one-line summary for each
按你的意思起草回复，确认后才发送 ⇒ Drafts replies your way; sends only after you confirm
订阅和营销邮件自动归档（可选） ⇒ Auto-files newsletters and promotions (optional)
直接在对话里说：「看看有什么要紧邮件」 ⇒ Or just say in chat: “Check my important emails”
添加邮箱 ⇒ Add mailbox
支持 Gmail、iCloud、QQ、网易 163 / 126 / yeah、阿里、新浪、139、Yahoo、Zoho、Fastmail，以及任何支持 IMAP 的邮箱。使用「应用专用密码 / 授权码」登录，不会接触你的登录密码。 ⇒ Works with Gmail, iCloud, QQ, NetEase 163 / 126 / yeah, Aliyun, Sina, 139, Yahoo, Zoho, Fastmail and any IMAP mailbox. Sign in with an app-specific password / authorization code — your real password is never used.
收件箱里还没有同步到邮件。下拉刷新试试。 ⇒ No mail synced yet. Pull down to refresh.
邮箱账号与自动处理 ⇒ Accounts & auto-processing
分拣和摘要会把每封邮件开头的内容发给你设置的 AI 模型；想完全留在本机，请在设置里使用本机模型。 ⇒ Sorting and summaries send the beginning of each email to the AI model you configured. To keep everything on this device, use the on-device model in Settings.
（无主题） ⇒ (No subject)
建议： ⇒ Suggestion: 
正在读取邮件… ⇒ Loading email…
（这封邮件没有可显示的文字内容） ⇒ (This email has no displayable text)
删除这封邮件？ ⇒ Delete this email?
收件人 ⇒ To
主题 ⇒ Subject
想怎么回？一句话，如「同意，周四下午可以」 ⇒ How to reply? One line, e.g. “Yes, Thursday afternoon works”
AI 起草回复 ⇒ Draft reply with AI
正在起草… ⇒ Drafting…
原邮件的内容会发给你设置的 AI 模型。起草的内容请先看一遍再发。 ⇒ The original email is sent to your configured AI model. Review the draft before sending.
正文 ⇒ Body
回复 ⇒ Reply
发送 ⇒ Send
发送给 {}？ ⇒ Send to {}?
{} 之前没有和你往来过，请确认地址无误。 ⇒ You haven’t corresponded with {} before. Please double-check the address.
没能起草。请检查 AI 模型设置后再试，或直接手写。 ⇒ Couldn’t draft. Check your AI model settings and try again, or write it yourself.
收件人地址不正确。 ⇒ The recipient address isn’t valid.
自动处理 ⇒ Auto-process
上次同步 ⇒ Last synced
还没有 ⇒ Never
移除这个邮箱 ⇒ Remove this mailbox
开启「自动处理」后，每次打开 OSVIA（系统允许时也会在后台）会：把订阅与营销邮件标为已读并归到「OSVIA-Newsletters」文件夹；紧急和待回复的邮件发通知。不会自动回复、删除或发送任何邮件。iOS 不允许应用一直在后台运行，所以后台处理只是尽力而为。 ⇒ With “Auto-process” on, each time you open OSVIA (and in the background when the system allows) it marks newsletters and promotions as read and files them into the “OSVIA-Newsletters” folder, and notifies you of urgent mail and mail awaiting a reply. It never replies to, deletes or sends any mail automatically. iOS doesn’t let apps run in the background continuously, so background processing is best-effort.
自动处理记录 ⇒ Auto-processing log
邮箱账号 ⇒ Mail accounts
移除这个邮箱？ ⇒ Remove this mailbox?
移除 ⇒ Remove
只会删除这台设备上保存的账号和缓存，邮箱里的邮件不受影响。 ⇒ Only the account and cache stored on this device are removed. Mail in your mailbox is not affected.
邮箱地址 ⇒ Email address
显示名称（可选，写在发出的邮件上） ⇒ Display name (optional, shown on sent mail)
没有这个邮箱的预设，请在下面手动填写服务器（在邮箱网页的设置里能找到 IMAP / SMTP 服务器地址）。 ⇒ No preset for this mailbox. Enter the servers below (IMAP / SMTP addresses are in your mailbox’s web settings).
密码 / 授权码 ⇒ Password / authorization code
只保存在这台设备的系统钥匙串里，只用来连接你的邮箱服务器。 ⇒ Stored only in this device’s Keychain and used only to connect to your mail server.
IMAP 服务器，如 imap.example.com ⇒ IMAP server, e.g. imap.example.com
SMTP 服务器，如 smtp.example.com ⇒ SMTP server, e.g. smtp.example.com
SMTP 端口（465 或 587） ⇒ SMTP port (465 or 587)
服务器 ⇒ Servers
IMAP 使用 993 端口（SSL）。SMTP 465 为 SSL，587 为 STARTTLS。 ⇒ IMAP uses port 993 (SSL). SMTP 465 is SSL, 587 is STARTTLS.
正在连接… ⇒ Connecting…
连接并保存 ⇒ Connect and save
邮箱地址不正确。 ⇒ The email address isn’t valid.
打开 {} 的设置页 ⇒ Open {} settings
应用专用密码 ⇒ App-specific password
应用密码 ⇒ App password
授权码 ⇒ Authorization code
登录密码或授权码 ⇒ Password or authorization code
查看邮件 ⇒ Checking mail
阅读邮件 ⇒ Reading email
搜索邮件 ⇒ Searching mail
标为已读 ⇒ Marking as read
标为未读 ⇒ Marking as unread
加星标 ⇒ Starring
取消星标 ⇒ Removing star
归档邮件 ⇒ Archiving email
删除邮件 ⇒ Deleting email
移到垃圾邮件 ⇒ Moving to spam
整理邮件 ⇒ Organizing email
发送邮件 ⇒ Sending email
发送这封邮件？ ⇒ Send this email?
{} 封 ⇒ {} emails
打开 OSVIA 查看 ⇒ Open OSVIA to view
紧急邮件 ·  ⇒ Urgent mail · 
待回复 ·  ⇒ Awaiting reply · 
做一份本周学习计划，导出成 PDF ⇒ Make a study plan for this week and export it as a PDF
看看有什么要紧的邮件，该回的帮我起草 ⇒ Check my important emails and draft replies where needed
Gmail ⇒ Gmail
先在 Google 账号里开启两步验证，再生成「应用专用密码」（16 位），填到下面。 ⇒ Turn on 2-Step Verification in your Google account, then generate a 16-character “App password” and enter it below.
登录 Apple 账户 → 登录与安全 → 应用专用密码，生成一个填到下面。 ⇒ Sign in to your Apple Account → Sign-In & Security → App-Specific Passwords, generate one and enter it below.
微软正在逐步停用个人邮箱的密码登录。如果提示登录失败，说明你的账号已强制使用 OAuth，暂时无法连接。 ⇒ Microsoft is phasing out password sign-in for personal mailboxes. If login fails, your account requires OAuth, which isn’t supported yet.
网页版 QQ 邮箱 → 设置 → 账号 → 开启「IMAP/SMTP 服务」，按提示生成授权码。 ⇒ QQ Mail web → Settings → Account → turn on “IMAP/SMTP service” and generate an authorization code.
网页版 → 设置 → POP3/SMTP/IMAP → 开启 IMAP，并设置「客户端授权码」。 ⇒ Web mail → Settings → POP3/SMTP/IMAP → turn on IMAP and set a “client authorization code”.
确认邮箱已开启 IMAP；若开启了二次验证，请使用授权码。 ⇒ Make sure IMAP is enabled; if two-step verification is on, use an authorization code.
网页版 → 设置 → 客户端 POP/IMAP/SMTP，开启 IMAP 并获取授权码。 ⇒ Web mail → Settings → Client POP/IMAP/SMTP, turn on IMAP and get an authorization code.
网页版 → 设置 → 邮箱设置 → 客户端设置，开启 IMAP 并获取授权码。 ⇒ Web mail → Settings → Mailbox settings → Client settings, turn on IMAP and get an authorization code.
Yahoo 账号安全页 → 生成应用密码，填到下面。 ⇒ Yahoo account security page → generate an app password and enter it below.
Zoho 账号 → 安全 → 应用专用密码，并确认已开启 IMAP。 ⇒ Zoho account → Security → App-Specific Passwords, and make sure IMAP is enabled.
设置 → 密码与安全 → 应用密码，权限选「邮件（IMAP/SMTP）」。 ⇒ Settings → Password & Security → App passwords, choose “Mail (IMAP/SMTP)” access.
登录被拒绝：请确认填的是「应用专用密码 / 授权码」而不是登录密码，并且已在邮箱设置里开启 IMAP。 ⇒ Login rejected: make sure you entered an app-specific password / authorization code (not your login password) and that IMAP is enabled in your mailbox settings.
服务器认为这是不安全的登录。请在邮箱网页设置里开启 IMAP 并使用授权码。 ⇒ The server considers this login unsafe. Enable IMAP in your mailbox web settings and use an authorization code.
服务器断开了连接 ⇒ The server closed the connection
智能体 ⇒ Agents
国内 ⇒ China
陪伴 ⇒ Companions
搜索 AI、智能体、Bot… ⇒ Search AIs, agents, bots…
没有找到。可以在下面输入网址直接打开任意 AI。 ⇒ No match. Enter a URL below to open any AI directly.
刚才复制的内容可以一键导入 ⇒ What you just copied can be imported in one tap
正在导入… ⇒ Importing…
助理已读取这些记忆，并更新了对你的理解，下次对话就会用上。 ⇒ Your assistant has read these memories and updated its understanding of you. It will use them from the next chat.
撤销这次导入 ⇒ Undo this import
① 选一个 AI，我会复制导出指令并打开它，你在那边发送\n② 复制它的回复，回来点「粘贴」，自动导入 ⇒ ① Pick an AI — I copy the export prompt and open it; send it there\n② Copy its reply, come back and tap Paste to import automatically
选择 AI 导出 ⇒ Pick an AI to export from
点一个 AI：导出指令会自动复制并打开它。在那边发送，等它输出，复制回复，再回到这里。 ⇒ Tap an AI: the export prompt is copied and the AI opens. Send it there, wait for the reply, copy it, then come back here.
粘贴即导入：自动识别列表、Markdown、JSON，杂乱文字会用 AI 提炼；已有的相似内容自动跳过，导入后可撤销。也适用于没有预设的 AI。 ⇒ Paste to import: lists, Markdown and JSON are detected automatically, messy text is distilled by AI, similar existing items are skipped, and you can undo. Works for AIs not in the list too.
助理眼中的你 ⇒ How your assistant sees you
根据记忆重新生成 ⇒ Regenerate from memory
由你的记忆自动总结，每次对话都会带上。 ⇒ Summarized from your memory and included in every chat.
更多方式 ⇒ More ways
这些内容都已经在记忆里了 ⇒ All of this is already in memory
没有识别出可导入的内容。 ⇒ No importable content was recognized.
需要先在设置里配置云端大脑或下载本地模型，才能从对话记录里提炼。 ⇒ Set up a cloud brain or download a local model in Settings first to distill from chat history.
载入 {} 条记忆，{} 条与问题相关 ⇒ Loaded {} memories, {} relevant to the question
根据 {} 条记忆更新了助理对你的理解 ⇒ Updated the assistant’s understanding of you from {} memories
没有精确匹配，以下是关于用户的概览： ⇒ No exact match; here is an overview of the user:
诊断 ⇒ Diagnostics
诊断连接 ⇒ Test connection
诊断结果 ⇒ Test results
复制全部 ⇒ Copy all
清除记录 ⇒ Clear records
上次异常退出 ⇒ Last abnormal exit
最近记录 ⇒ Recent records
（没有记录） ⇒ (no records)
有记录 ⇒ Has records
遇到闪退或异常时，这里会留下线索。点「复制全部」发给开发者，就能快速定位问题。系统的崩溃报告通常在崩溃后一天内送达。 ⇒ When a crash or problem happens, clues are left here. Tap Copy all and send it to the developer to pinpoint the issue. System crash reports usually arrive within a day.
收件箱 {} 封 · 已同步 {} 封 · 新增 {} 封 ⇒ Inbox {} · synced {} · new {}
备忘录 / 其他 App… ⇒ Notes / other apps…
存为文件（Markdown） ⇒ Save as file (Markdown)
以文件发送到 Pages / Word… ⇒ Send as file to Pages / Word…
当前位置 ⇒ Current location
获取当前位置 ⇒ Getting current location
查通讯录 ⇒ Searching contacts
查看通讯录：{} ⇒ View contacts: {}
助理想读取这个联系人的电话和邮箱，用来完成你的请求。 ⇒ Your assistant wants to read this contact’s phone number and email to complete your request.
没有通讯录权限 ⇒ No contacts permission
{} 位联系人 ⇒ {} contacts
检查已安装的 App ⇒ Checking installed apps
读取剪贴板 ⇒ Reading clipboard
存到「文件」 ⇒ Save to Files
打开分享面板 ⇒ Open share sheet
已取消 ⇒ Cancelled
没有定位权限。请到「设置 › OSVIA › 位置」里选择「使用 App 期间」。 ⇒ No location permission. Go to Settings › OSVIA › Location and choose While Using the App.
暂时定位不到，请确认定位服务已开启，并到室外或窗边再试。 ⇒ Can’t get a fix right now. Make sure Location Services is on and try near a window or outdoors.
官方服务（网页登录） ⇒ Official services (web sign-in)
点「登录」会打开系统登录页，授权一次后自动连接，令牌只保存在这台手机的钥匙串里。 ⇒ Tap Sign in to open the system sign-in page. Authorize once and it connects automatically; tokens are kept only in this phone’s Keychain.
网页登录授权 ⇒ Sign in with web
重新登录授权 ⇒ Sign in again
{} 已添加，但登录未完成：{} ⇒ {} was added but sign-in did not finish: {}
支持 Streamable HTTP（新旧版本协议自动适配）和 OAuth 网页登录；也可以手动填访问令牌。暂不支持旧式 SSE 地址。 ⇒ Supports Streamable HTTP (old and new protocol versions are adapted automatically) and OAuth web sign-in; you can also enter an access token manually. Legacy SSE URLs are not supported.
服务器要求授权（HTTP {}）。请在服务器设置里点「网页登录授权」，或填写访问令牌。 ⇒ The server requires authorization (HTTP {}). Tap Sign in with web in the server settings, or enter an access token.
已取消登录。 ⇒ Sign-in cancelled.
这个服务没有公开标准的网页登录入口。请在「访问授权」里手动填写访问令牌。 ⇒ This service has no standard web sign-in. Enter an access token under Access.
这个服务不支持自动注册登录。请在「访问授权」里手动填写访问令牌。 ⇒ This service doesn’t support automatic sign-in registration. Enter an access token under Access.
服务器拒绝了自动注册。请在「访问授权」里手动填写访问令牌。 ⇒ The server refused automatic registration. Enter an access token under Access.
搜索、读取、创建你的 Notion 页面和数据库 ⇒ Search, read and create your Notion pages and databases
查看和创建 Linear 的任务、项目 ⇒ View and create Linear issues and projects
仓库、Issue、PR、代码搜索 ⇒ Repositories, issues, PRs and code search
Jira 工单与 Confluence 文档 ⇒ Jira tickets and Confluence docs
任务与项目管理 ⇒ Tasks and project management
查询收款、客户和订阅 ⇒ Look up payments, customers and subscriptions
客户与销售数据 ⇒ Customer and sales data
管理 Workers、D1、KV、R2 等 Cloudflare 资源 ⇒ Manage Cloudflare resources such as Workers, D1, KV and R2
搜索和读取 Box 里的文件 ⇒ Search and read files in Box
Qwen3.5 4B（新） ⇒ Qwen3.5 4B (new)
Qwen3.5 2B（新） ⇒ Qwen3.5 2B (new)
新一代 Qwen3.5，推理与工具调用更强；社区转换的纯文本版，若加载失败请换回默认 ⇒ Next-gen Qwen3.5 with stronger reasoning and tool use; a community text-only conversion — switch back to the default if it fails to load
新一代小模型，比 Qwen2.5 1.5B 聪明且更省内存；社区转换的纯文本版 ⇒ Next-gen small model, smarter than Qwen2.5 1.5B and light on memory; a community text-only conversion
崩溃现场 ⇒ Crash trace
搜索发件人、主题、内容 ⇒ Search sender, subject, content
全部 ⇒ All
需处理 ⇒ To do
星标 ⇒ Starred
没有符合条件的邮件。 ⇒ No matching emails.
{} 封 ⇒ {} emails
取消星标 ⇒ Unstar
归档 ⇒ Archive
昨天 ⇒ Yesterday
复制发件人地址 ⇒ Copy sender address
退订 ⇒ Unsubscribe
退订 {} ⇒ Unsubscribe from {}
退订这个发件人？ ⇒ Unsubscribe from this sender?
会按邮件里的退订方式向发件人提出退订： ⇒ Will send an unsubscribe request using the method in the email: 
标为垃圾邮件 ⇒ Mark as junk
移到垃圾邮件 ⇒ Move to junk
移到垃圾邮件？ ⇒ Move to junk?
还有 {} 个附件 ⇒ {} more attachments
请在打开的网页上确认退订。 ⇒ Please confirm the unsubscribe on the page that opened.
这封邮件没有提供退订方式。 ⇒ This email doesn’t offer an unsubscribe method.
已退订（发件人服务器已确认）。 ⇒ Unsubscribed (confirmed by the sender’s server).
这个发件人需要在网页上确认退订。 ⇒ This sender needs you to confirm the unsubscribe on a web page.
没能自动退订。 ⇒ Couldn’t unsubscribe automatically.
退订邮件 ⇒ Unsubscribe from email
已识别（{}）：{} ⇒ Detected ({}): {}
正在识别邮箱服务器… ⇒ Detecting the mail server…
没能自动识别这个邮箱的服务器。请在下面填写（在邮箱网页的设置里能找到 IMAP / SMTP 服务器地址）。 ⇒ Couldn’t detect this mailbox’s servers automatically. Enter them below (you can find the IMAP / SMTP addresses in the webmail settings).
收起服务器设置 ⇒ Hide server settings
修改服务器设置 ⇒ Edit server settings
正在连接收信服务器… ⇒ Connecting to the incoming server…
正在读取文件夹… ⇒ Reading folders…
正在测试发信服务器… ⇒ Testing the outgoing server…
域名自带配置 ⇒ Domain’s own configuration
Mozilla 邮箱配置库 ⇒ Mozilla mail configuration database
腾讯企业邮箱 ⇒ Tencent Exmail
阿里企业邮箱 ⇒ Alibaba Mail (Business)
网易企业邮箱 ⇒ NetEase Mail (Business)
iCloud 自定义域名 ⇒ iCloud custom domain
客户端专用密码 ⇒ Client-specific password
登录密码或客户端专用密码 ⇒ Login password or client-specific password
客户端授权码 ⇒ Client authorization code
企业邮箱网页版 → 设置 → 邮箱绑定 → 开启「安全登录」并生成客户端专用密码；管理员需允许 IMAP/SMTP。 ⇒ Webmail → Settings → Account binding → turn on “Secure login” and generate a client-specific password; the admin must allow IMAP/SMTP.
确认管理员已开启 IMAP/SMTP；若开启了二次验证，请使用客户端专用密码。 ⇒ Make sure the admin has enabled IMAP/SMTP; if two-step verification is on, use a client-specific password.
企业邮箱网页版 → 设置 → 客户端设置，开启 IMAP 并设置客户端授权码。 ⇒ Webmail → Settings → Client settings: turn on IMAP and set a client authorization code.
显示发件人图标 ⇒ Show sender icons
清除图标缓存 ⇒ Clear icon cache
已清除 ⇒ Cleared
开启后，企业和品牌发件人会显示官网图标（只联网获取域名对应的图标，不会发送邮件内容）；个人邮箱和取不到图标时显示首字母头像。 ⇒ When on, company and brand senders show their website icon (only the domain is used to fetch it; no email content is sent). Personal addresses and senders without an icon show an initials avatar.
支持 Gmail、iCloud、QQ、网易 163 / 126 / yeah、阿里、新浪、139、Yahoo、Zoho、Fastmail，企业邮箱和自己域名的邮箱会自动识别服务器，其他任何支持 IMAP 的邮箱也可以。使用「应用专用密码 / 授权码」登录，不会接触你的登录密码。 ⇒ Supports Gmail, iCloud, QQ, NetEase 163 / 126 / yeah, Alibaba, Sina, 139, Yahoo, Zoho and Fastmail. Business and custom-domain mailboxes are detected automatically, and any other IMAP mailbox works too. You sign in with an app-specific password / authorization code, so your real password is never used.
收件箱里有新邮件，但服务器没有返回正文（可能是临时故障）。稍后下拉刷新再试。 ⇒ There are new emails, but the server returned no content (possibly a temporary glitch). Pull to refresh again later.
剪贴板 ⇒ Clipboard
未来 {} 天 · 至少 {} 分钟 ⇒ Next {} days · at least {} min
没有日历权限 ⇒ No calendar access
{} 个空档 ⇒ {} free slots
{} 字 ⇒ {} chars
{} 处 ⇒ {} matches
朗读 ⇒ Read aloud
生成二维码 ⇒ Generate QR code
识别图片文字 ⇒ Recognize text in image
查找空闲时间 ⇒ Find free time
搜索文件 ⇒ Search files
暂停 ⇒ Pause
继续 ⇒ Resume
已暂停 ⇒ Paused
倒计时 ⇒ Countdown
最近 {} 天 ⇒ Last {} days
没有照片 ⇒ No photos
没有找到 ⇒ Not found
{} 张 ⇒ {} photos
查找照片 ⇒ Find photos
获取可用模型列表 ⇒ Load available models
选择模型 ⇒ Choose model
默认 ⇒ Default
服务商更新了模型名、或想换更强的模型时，先填好密钥，点这里读取你账号当前能用的模型。 ⇒ If the provider renamed models or you want a stronger one, enter your key first, then tap here to load the models your account can use.
密钥不对或没有权限，请检查密钥 ⇒ The key is wrong or lacks permission — please check it
没有读到可用模型，请手动填写模型名 ⇒ No models found — please enter the model name manually
1 小时后再提醒 ⇒ Remind me in 1 hour
10 分钟后 ⇒ In 10 minutes
10 分钟后再提醒 ⇒ Remind me in 10 minutes
下载文件 ⇒ Download file
不开启则只用本机模型 ⇒ If off, only the on-device model is used
你的提问、对话历史、相关记忆、附件文字和你让它看的图片（缩小后）会直接从手机发给该服务商用于生成回答 ⇒ Your questions, chat history, related memories, attachment text and images you ask it to look at (downscaled) are sent directly from your phone to this provider to generate replies
你的提问、对话历史、相关记忆、附件文字和你让它看的图片（缩小后）会直接从手机发给该服务商用于生成回答。可随时在 设置 → 云端大脑 里关闭。 ⇒ Your questions, chat history, related memories, attachment text and images you ask it to look at (downscaled) are sent directly from your phone to this provider to generate replies. You can turn this off anytime in Settings → Cloud Brain.
允许把内容发给 {} ⇒ Allow sending content to {}
全部任务 ⇒ All tasks
删除这个闹钟？ ⇒ Delete this alarm?
删除闹钟 ⇒ Delete alarm
只用本机回答 ⇒ Answer on device only
可随时在 设置 → 云端大脑 里关闭 ⇒ You can turn this off anytime in Settings → Cloud Brain
同意并发送 ⇒ Agree and send
好的，{} 再提醒你 ⇒ OK, I’ll remind you again {}
存进知识库 ⇒ Save to knowledge base
已拷贝 ⇒ Copied
开启后，你的提问、对话历史、相关记忆、附件文字、你让它看的图片（缩小后）和联网结果会直接从手机发给该服务商用于生成回答，记忆整理和对话标题也会用到 ⇒ When on, your questions, chat history, related memories, attachment text, images you ask it to look at (downscaled) and web results are sent directly from your phone to this provider to generate replies, and also used for memory cleanup and chat titles
开启后，你的提问、对话历史、相关记忆、附件文字、你让它看的图片（缩小后）和联网结果会直接从手机发给该服务商用于生成回答，记忆整理和对话标题也会用到。不开启则只用本机模型。 ⇒ When on, your questions, chat history, related memories, attachment text, images you ask it to look at (downscaled) and web results are sent directly from your phone to this provider to generate replies, and also used for memory cleanup and chat titles. When off, only the on-device model is used.
待授权 ⇒ Needs permission
把内容发给 {}？ ⇒ Send content to {}?
拷贝 ⇒ Copy
接着上一条回答继续写，不要重复已经说过的内容 ⇒ Continue your last answer without repeating what you already said
数据授权 ⇒ Data permission
明天早上 9 点 ⇒ Tomorrow at 9 am
未设置 ⇒ Not set
查找历史对话 ⇒ Search past chats
稍后提醒 ⇒ Remind later
继续写 ⇒ Keep writing
继续聊 ⇒ Discuss
读取历史对话 ⇒ Read past chat
邮件分拣、摘要、代写也用云端 ⇒ Also use cloud for mail sorting, summaries and drafting
待发提醒 · {} ⇒ Pending reminders · {}
左滑可取消。 ⇒ Swipe left to cancel.
重复 ⇒ Repeats
取消这条提醒？ ⇒ Cancel this reminder?
取消提醒 ⇒ Cancel reminder
举报内容 ⇒ Report content
反馈与举报 ⇒ Feedback & report
有害或不当内容 ⇒ Harmful or inappropriate
错误或误导 ⇒ Wrong or misleading
侵犯权利 ⇒ Infringes rights
涉及隐私 ⇒ Privacy concern
附上这条回答 ⇒ Attach this answer
原因 ⇒ Reason
说明 ⇒ Details
提交 ⇒ Submit
已收到 ⇒ Received
谢谢反馈，开发者会尽快处理。 ⇒ Thanks. The developer will look into it soon.
哪里有问题（选填） ⇒ What's wrong? (optional)
想告诉开发者什么 ⇒ Tell the developer
邮箱或微信（选填，方便回复你） ⇒ Email or WeChat (optional, for a reply)
点「提交」后，上面的内容会发送到 OSVIA 服务器，仅用于开发者处理，最多保存 180 天。 ⇒ When you tap Submit, the content above is sent to the OSVIA server, used only by the developer, and kept for at most 180 days.
工具箱：网页提取、识别、转换 ⇒ Toolbox: web text, recognition, conversion
此版本不支持运行脚本 ⇒ This version can't run scripts
此版本不支持脚本技能 ⇒ This version doesn't support script skills
检测到连续闪退，已进入安全模式：暂停自动任务，聊天仍可正常使用。 ⇒ Repeated crashes detected. Safe mode is on: automatic tasks are paused; chat still works.
也可以在 设置 → 云端大脑 填入密钥后使用。 ⇒ You can also add an API key in Settings → Cloud brain.
清理「生成的文件」和「导入的文件」后，对话里引用过的这些文件将无法再预览。 ⇒ After clearing generated and imported files, those referenced in chats can no longer be previewed.
备份包含对话、记忆、知识库、定时任务、连接器、邮箱账号和偏好设置，不含生成的文件。 ⇒ Backups include chats, memory, knowledge base, scheduled tasks, connectors, mail accounts and preferences, but not generated files.
需要先配置云端大脑。 ⇒ Set up a cloud brain first.
需要先在设置里配置云端大脑，才能从对话记录里提炼。 ⇒ Set up a cloud brain in Settings before extracting from chat history.
需要先在设置里配置云端大脑，才能 AI 提炼 ⇒ Set up a cloud brain in Settings to use AI extraction
还没有可用的 AI 模型 ⇒ No AI model available yet
聊天要先接一个模型，点这里设置 ⇒ Tap to set one up before chatting
接一个模型 ⇒ Add a model
改用自动选择 ⇒ Switch to automatic
你已经接好了别的模型，现在固定用的是系统模型。 ⇒ Another model is ready, but the app is locked to the system model.
填一个云端密钥 ⇒ Add a cloud API key
密钥已经填好，还需要在云端大脑里打开「数据授权」开关。 ⇒ The key is saved. Turn on data permission in Cloud brain.
智谱、硅基流动有免费模型，国内可直连。填好后回到聊天即可使用。 ⇒ Zhipu and SiliconFlow offer free models. Add a key, then go back to chat.
下载本地模型 ⇒ Download an on-device model
下载后可离线使用。文件较大，建议连 Wi‑Fi。 ⇒ Works offline after download. Large file; use Wi‑Fi.
系统自带模型 ⇒ Built-in system model
共 {} 步 · 用时 {} 秒 ⇒ {} steps · {} s
自动翻译外语邮件 ⇒ Auto-translate foreign-language mail
在邮件列表里翻译主题 ⇒ Translate subjects in the mail list
翻译成 ⇒ Translate to
跟随应用语言 ⇒ Follow app language
邮件语言和你的语言不同时，用系统翻译在本机把主题和正文译成你选的语言，不上传邮件内容。译文只保存在本机，读信时随时可以切回原文。邮件列表里只翻译已经下载过语言包的语言。 ⇒ When a message isn’t in your language, its subject and body are translated on this device by system translation — nothing is uploaded. Translations stay on this device and you can switch back to the original any time. The mail list only translates languages whose language pack is already downloaded.
显示原文 ⇒ Show original
显示译文 ⇒ Show translation
翻译 ⇒ Translate
正在把{}翻译成{}… ⇒ Translating from {} to {}…
已从{}翻译成{} ⇒ Translated from {} to {}
这封邮件是{} ⇒ This message is in {}
内容较长，只翻译了前面一部分。 ⇒ Long message — only the first part was translated.
翻译失败：{} ⇒ Translation failed: {}
核对译文 ⇒ Check translation
不翻译的语言 ⇒ Languages not translated
勾选的语言，邮件不会被翻译（比如你能直接读英文）。你的目标语言本来就不会翻译。 ⇒ Mail in the checked languages isn’t translated (for example, if you read English). Your target language is never translated.
以后不翻译{} ⇒ Never translate {}
无 ⇒ None
检查更新 ⇒ Check for updates
当前版本 ⇒ Current version
最新版本 ⇒ Latest version
没连上 ⇒ Can’t connect
有新版本。到 SideStore 的「我的 App」里点「更新」。 ⇒ A new version is available. In SideStore, open “My Apps” and tap “Update”.
已是最新版本。 ⇒ You’re up to date.
源的连通性 ⇒ Source connectivity
SideStore 用 GitHub 这个地址读取更新。如果它连不上，SideStore 会一直显示旧版本；换个网络，或开着代理再在 SideStore 里下拉刷新「源」。 ⇒ SideStore reads updates from the GitHub address. If it can’t connect, SideStore keeps showing the old version — switch networks or turn on a proxy, then pull down to refresh the source in SideStore.
复制源地址 ⇒ Copy source address
打开 SideStore ⇒ Open SideStore
一键添加到 SideStore ⇒ Add source to SideStore
重新检查 ⇒ Check again
SideStore 不会自动安装更新：打开 SideStore →「源」下拉刷新 →「我的 App」点 OSVIA 的「更新」。如果 OSVIA 是用 Xcode 或导入 IPA 装的，SideStore 不认它来自这个源，需要从源里重新安装一次。 ⇒ SideStore doesn’t install updates automatically: open SideStore, pull down to refresh “Sources”, then tap “Update” next to OSVIA in “My Apps”. If OSVIA was installed with Xcode or by importing an IPA, SideStore doesn’t know it came from this source — reinstall it once from the source.
OSVIA 有新版本 {} ⇒ OSVIA {} is available
打开 SideStore，在「我的 App」里点 OSVIA 的「更新」。 ⇒ Open SideStore and tap “Update” next to OSVIA in “My Apps”.
地址无效 ⇒ Invalid address
内容无法识别 ⇒ Unrecognized content
超时 ⇒ Timed out
译文（仅供核对，不会发送） ⇒ Translation (for checking only — not sent)
互传 ⇒ Transfer
自动化 ⇒ Automations
云端自动化 ⇒ Cloud automations
手机和电脑互传 ⇒ Phone ↔ computer
在 iPhone 和任何电脑（Windows、Mac、Linux）之间传文字、链接、照片和文件。电脑上用浏览器打开 OSVIA 网页版，登录同一个账号即可收发，不用装任何软件。 ⇒ Send text, links, photos and files between your iPhone and any computer (Windows, Mac, Linux). Open the OSVIA web app in a browser and sign in to the same account — nothing to install.
内容保存在 OSVIA 服务器上，只有登录同一账号的设备能看到，7 天后自动删除。 ⇒ Items are stored on the OSVIA server, visible only to devices signed in to the same account, and deleted automatically after 7 days.
登录 OSVIA 账号 ⇒ Sign in to OSVIA
还没有内容 ⇒ Nothing here yet
电脑上用浏览器打开 OSVIA 网页版，登录同一账号，进入「互传」。 ⇒ On your computer, open the OSVIA web app, sign in to the same account and go to “Transfer”.
已用 ⇒ Used
天后自动清理 ⇒ days until auto-cleanup
这台手机 ⇒ This phone
来自电脑 ⇒ From computer
存储到「文件」或分享 ⇒ Save to Files or Share
存到相册 ⇒ Save to Photos
打开链接 ⇒ Open Link
交给 AI 处理 ⇒ Ask AI
正在上传 ⇒ Uploading
发送剪贴板 ⇒ Send Clipboard
照片或视频 ⇒ Photos or Videos
添加照片、文件或剪贴板 ⇒ Add photos, files or clipboard
发给电脑的文字或链接 ⇒ Text or link for your computer
复制网页版地址 ⇒ Copy Web App Address
清空互传 ⇒ Clear Transfer
清空互传？电脑上也会一起清空。 ⇒ Clear Transfer? It will also be cleared on your computer.
文件是空的 ⇒ The file is empty
单个文件最大 50 MB ⇒ Files can be up to 50 MB
已发到电脑 · 网页版「互传」 ⇒ Sent to computer · web app “Transfer”
发到电脑（互传） ⇒ Send to Computer (Transfer)
网页监控 ⇒ Page Watch
RSS 订阅 ⇒ RSS Feed
每日简报 ⇒ Daily Brief
每小时 ⇒ Hourly
每 6 小时 ⇒ Every 6 hours
我的自动化 ⇒ My Automations
新建自动化 ⇒ New Automation
编辑自动化 ⇒ Edit Automation
动态 ⇒ Updates
清空动态 ⇒ Clear Updates
清空所有动态？ ⇒ Clear all updates?
在网页版打开 ⇒ Open in Web App
删除这个自动化？它的动态也会一起删除。 ⇒ Delete this automation? Its updates will be deleted too.
网页监控：网页内容变了就提醒；RSS 订阅：博客、新闻有新文章就推送，可按关键词过滤并用 AI 摘要；每日简报：每天定时收到 AI 写的简报。 ⇒ Page Watch alerts you when a page changes; RSS Feed pushes new posts from blogs and news, with optional keyword filter and AI summary; Daily Brief sends an AI-written brief at a set time every day.
让 OSVIA 在服务器上替你盯着：网页有变化、订阅的博客或新闻有新文章、每天早上的简报，都会推送到手机（需在设置里配好 Bark），手机关机也照常运行。 ⇒ Let OSVIA keep watch on the server: page changes, new posts from your feeds and a morning brief are pushed to your phone (set up Bark in Settings) — even when your phone is off.
上次运行 ⇒ Last run
立即运行 ⇒ Run Now
打开网址 ⇒ Open URL
打开原网页 ⇒ Open Original Page
有新内容，已加到动态 ⇒ New content added to Updates
运行完成，没有新内容 ⇒ Done — nothing new
定时打开网页，内容有变化就提醒你，AI 会说清楚变了什么。 ⇒ Checks a page on a schedule and alerts you when it changes, with an AI summary of what changed.
博客、新闻、播客有新文章就推送。填网站首页也行，会自动找订阅地址。 ⇒ Get notified of new posts from blogs, news and podcasts. A site’s home page works too — the feed is found automatically.
每天定时让 AI 写一份简报推送给你。 ⇒ Get an AI-written brief pushed to you at a set time every day.
订阅地址或网站 ⇒ Feed or website address
网页地址 ⇒ Page address
地址 ⇒ Address
关注什么（可选，例如：有没有降价） ⇒ What to watch for (optional, e.g. a price drop)
关键词（可选，逗号分隔） ⇒ Keywords (optional, comma-separated)
AI 摘要 ⇒ AI Summary
想每天收到什么？例如：总结今天的科技新闻，再给一条学习建议 ⇒ What would you like every day? E.g. summarize today’s tech news and add one learning tip
推送时间 ⇒ Delivery time
检查频率 ⇒ Check every
AI 摘要会占用内置 AI 的每日额度。 ⇒ AI summaries count toward the built-in AI’s daily quota.
编辑 ⇒ Edit
出错了 ⇒ Something went wrong
发到电脑 ⇒ Send to Computer
把文件发到电脑 ⇒ Send Files to Computer
把文字发到电脑 ⇒ Send Text to Computer
把文字或链接发到电脑上的 OSVIA 网页版「互传」（登录同一账号的浏览器能收到） ⇒ Send text or a link to OSVIA Transfer on your computer (any browser signed in to the same account)
把照片或文件发到电脑上的 OSVIA 网页版「互传」，单个最大 50 MB，7 天后自动清理 ⇒ Send photos or files to OSVIA Transfer on your computer; up to 50 MB each, removed after 7 days
文字或链接 ⇒ Text or link
正在发送 ⇒ Sending
没有要发送的内容 ⇒ Nothing to send
请先在 OSVIA 里登录账号：设置 → 隐私与数据 → OSVIA 账号 ⇒ Sign in first in OSVIA: Settings → Privacy & Data → OSVIA Account
前往 ⇒ Go
聚焦输入框 ⇒ Focus message field
停止生成 ⇒ Stop generating
重新生成 ⇒ Regenerate
显示 / 隐藏侧栏 ⇒ Show / Hide sidebar
松开即可添加 ⇒ Release to add
读取失败 ⇒ Couldn’t read it
无法添加拖入的内容：{} ⇒ Couldn’t add the dropped item: {}
拖入的文字保存失败（{}） ⇒ Failed to save the dropped text ({})
在系统搜索中查找对话 ⇒ Find chats in system search
备用服务商（主线路出错时自动切换） ⇒ Backup provider (switches automatically when the main one fails)
备用服务商 ⇒ Backup provider
不设置 ⇒ None
粘贴备用服务商的 API Key ⇒ Paste the backup provider’s API key
测试备用线路 ⇒ Test backup route
主线路遇到限流、额度用完、服务故障或超时，会自动改用这里的服务商重新回答，不用你操作。密钥只保存在本机钥匙串；开启授权后内容才会发给它。 ⇒ If the main provider hits a rate limit, runs out of quota, fails or times out, the answer is retried with this provider automatically. The key stays in this phone’s Keychain; content is sent to it only after you grant permission.
连接失败：请先填好备用服务商的密钥，并开启授权 ⇒ Connection failed: enter the backup provider’s key and grant permission first
想怎么改？比如：失败时重试一次、结果按时间排序 ⇒ What to change? e.g. retry once on failure, sort by time
让 AI 修改并试运行 ⇒ Edit with AI and test
让 AI 帮你改 ⇒ Edit with AI
撤销这次修改 ⇒ Undo this change
改完会自动试运行，通过才替换上面的代码（不会自动保存）；不满意可以撤销。 ⇒ The edit is test-run automatically and only replaces the code above if it passes (nothing is saved automatically). You can undo it.
正在修改脚本… ⇒ Editing the script…
正在修复脚本（第 {} 次尝试）… ⇒ Fixing the script (attempt {})…
正在测试运行… ⇒ Test running…
没改成功，原脚本没有变： ⇒ Couldn't make the change; the original script is unchanged: 
模型没有返回内容 ⇒ The model returned nothing
模型没有返回代码 ⇒ The model returned no code
网页抓取 ⇒ Web scraper
按 CSS 选择器取网页内容：「网址 | 选择器」 ⇒ Extract page content by CSS selector: "URL | selector"
网页表格提取 ⇒ Web table extractor
把网页里的第一个表格取出来，转成 CSV ⇒ Pull the first table from a page as CSV
订阅新内容提醒 ⇒ New-post alerts
RSS / Atom 有新文章就通知（配合定时运行） ⇒ Notify on new RSS / Atom posts (use with scheduled runs)
搜索并总结 ⇒ Search and summarize
联网搜索，读前两个结果，让大模型归纳要点 ⇒ Search the web, read the top two results, and let the model summarize
链接预览 ⇒ Link preview
取网页的标题、描述、站点和封面图 ⇒ Get a page's title, description, site and cover image
每日简报 ⇒ Daily brief
读取日程和天气，整理成一条通知（配合定时运行） ⇒ Read today's agenda and weather and turn them into one notification (use with scheduled runs)
④ 在「快捷指令」App 里添加「运行脚本技能」动作并选这个技能，配合「自动化」可在到家、充电、闹钟响起等时刻自动运行（后台运行，输出能接给后面的动作）。 ⇒ ④ In the Shortcuts app, add the “Run Script Skill” action and pick this skill. With an Automation it can run on its own when you arrive home, start charging, an alarm goes off, etc. (runs in the background; its output can feed later actions).
注意：调用链接是给别的 App 用的，不要粘贴到上面的输入框里。 ⇒ Note: the call link is for other apps — don't paste it into the input box above.
请求次数 ⇒ Requests
输入 tokens ⇒ Input tokens
其中缓存命中 ⇒ Of which cache hits
输出 tokens ⇒ Output tokens
今日用量（仅在本机统计） ⇒ Today's usage (counted on this device only)
缓存命中的输入通常按更低的价格计费，响应也更快。是否命中取决于服务商，部分服务商不返回这项数据。 ⇒ Cached input is usually billed at a lower price and answered faster. Hits depend on the provider, and some providers don't report this.
打开并运行 ⇒ Open and run
保存草稿，去编辑器里继续改 ⇒ Save the draft and keep editing
每天早上告诉我天气和今天的日程 ⇒ Every morning, tell me the weather and today's agenda
把输入的网址文章总结成三个要点 ⇒ Summarize the article at the given URL into three key points
统计输入文字的字数和大约阅读时长 ⇒ Count the words in the input and estimate reading time
输入一个城市名，查它现在的天气 ⇒ Given a city name, look up its current weather
监控一个网页，内容变了就通知我 ⇒ Watch a web page and notify me when it changes
把输入的一段话翻译成英文并润色 ⇒ Translate the input into English and polish it
已设为{}自动运行，结果会用通知送达；可在脚本页取消。 ⇒ Set to run automatically {}; results arrive as notifications. You can cancel it on the script page.
设为 {} 自动运行 ⇒ Run automatically {}
正在读取网页… ⇒ Reading the web page…
正在检查输出… ⇒ Checking the output…
让 AI 修复这个脚本 ⇒ Fix this script with AI
撤销上一次修改 ⇒ Undo the last change
已切换到另一个版本。再点一次可以换回来。 ⇒ Switched to the other version. Tap again to switch back.
会用上面的输入重现问题，把错误和网页现在的真实内容交给模型修改，试运行通过才替换原脚本，旧版本留着可以撤销。 ⇒ It reproduces the problem with the input above, gives the error and the page's current real content to the model, and only replaces the script if the test run passes. The old version is kept so you can undo.
正在重现问题… ⇒ Reproducing the problem…
已修复，并通过试运行。 ⇒ Fixed, and the test run passed.
现在运行正常，没有改动。 ⇒ It runs fine now, nothing changed.
没能修好（{}），原脚本没有改动。 ⇒ Couldn't fix it ({}); the original script is unchanged.
（脚本「{}」出了问题，已自动修复；原来的版本可在脚本页撤销） ⇒ (Script "{}" had a problem and was fixed automatically; the old version can be undone on the script page)
可以打开 脚本技能，点「让 AI 修复这个脚本」。 ⇒ Open Script Skills and tap "Fix this script with AI".
定时脚本出错时自动修复 ⇒ Auto-fix scheduled scripts when they fail
只在已填云端密钥时生效：定时脚本提前运行发现出错或没有输出，会让云端大脑尝试修复，试运行通过才替换，旧版本可在脚本页撤销。每个脚本每天最多尝试一次。 ⇒ Only works when a cloud key is set: if a scheduled script fails or returns nothing on its advance run, the cloud brain tries to fix it, replaces it only if the test run passes, and the old version can be undone on the script page. At most one attempt per script per day.
想要能在别处用的脚本（Scriptable、油猴、Python、Shell…）：在下面选好类型，或直接在描述里写出来，生成后可以复制、导出文件。 ⇒ Want a script you can use elsewhere (Scriptable, userscript, Python, Shell…)? Pick the type below, or just name it in your description. You can copy it or export it as a file.
自动判断 ⇒ Auto-detect
OSVIA 技能（在本 App 内运行） ⇒ OSVIA skill (runs inside this app)
生成脚本 ⇒ Generate script
已生成「{}」 ⇒ Generated "{}"
已生成「{}」，但还有问题没解决 ⇒ Generated "{}", but some problems remain
没能生成脚本（{}） ⇒ Couldn't generate the script ({})
查看、复制、导出 ⇒ View, copy, export
我的脚本文件 ⇒ My script files
检查结果 ⇒ Checks
复制代码 ⇒ Copy code
导出为文件 ⇒ Export as file
让 AI 改一下 ⇒ Ask AI to change it
例如：加上失败重试；输出改成英文 ⇒ e.g. add retry on failure; make the output English
修改 ⇒ Change
删除这个脚本 ⇒ Delete this script
找不到这个脚本 ⇒ Script not found
已修改，检查通过。不满意可以撤销。 ⇒ Changed, and the checks passed. You can undo it if you're not happy.
没能改好（{}），原脚本没有动。 ⇒ Couldn't make the change ({}); the original script is untouched.
已撤销。再点一次可以恢复。 ⇒ Undone. Tap again to restore.
没有可以撤销的修改。 ⇒ Nothing to undo.
点「导出为文件」，在分享菜单里选 Scriptable 即可导入；也可以存到「文件」里的 Scriptable 文件夹。要在快捷指令里用，添加「运行脚本」动作选它。 ⇒ Tap "Export as file" and choose Scriptable in the share sheet to import it, or save it to the Scriptable folder in Files. To use it in Shortcuts, add a "Run Script" action and pick it.
把文件放进 Userscripts（Safari 扩展）的脚本文件夹，或在 Tampermonkey 的「实用工具」里导入；电脑上的 Tampermonkey 也可以直接新建脚本后粘贴。 ⇒ Put the file in the Userscripts (Safari extension) script folder, or import it from Tampermonkey's Utilities. In desktop Tampermonkey you can also create a new script and paste it.
在电脑终端运行：node 文件名.js（需要 Node.js 20 或更新）。 ⇒ Run in a terminal: node file.js (needs Node.js 20 or newer).
在电脑终端运行：python3 文件名.py；iPhone 上可以用 Pyto 或 Pythonista 打开。 ⇒ Run in a terminal: python3 file.py. On iPhone, open it in Pyto or Pythonista.
在 Mac 的终端运行：osascript 文件名.applescript，或在「脚本编辑器」里打开。 ⇒ On a Mac, run in Terminal: osascript file.applescript, or open it in Script Editor.
在 Mac 的终端运行：swift 文件名.swift（需要安装 Xcode 或命令行工具）。 ⇒ On a Mac, run in Terminal: swift file.swift (needs Xcode or the command line tools).
在 PowerShell 中运行：./文件名.ps1（可能需要先执行 Set-ExecutionPolicy -Scope Process Bypass）。 ⇒ Run in PowerShell: ./file.ps1 (you may need Set-ExecutionPolicy -Scope Process Bypass first).
在 Windows 上双击运行，或在 cmd 里执行：文件名.bat。 ⇒ Double-click it on Windows, or run file.bat in cmd.
在终端运行：chmod +x 文件名.sh && ./文件名.sh；iPhone 上可以在 a-Shell 或 iSH 里运行。 ⇒ Run in a terminal: chmod +x file.sh && ./file.sh. On iPhone, run it in a-Shell or iSH.
语法检查通过（已用 JavaScriptCore 编译，没有实际运行） ⇒ Syntax check passed (compiled with JavaScriptCore, not actually run)
写法检查通过（没有在手机上运行，手机上没有这个运行环境） ⇒ Style checks passed (not run on the phone, which has no runtime for it)
模型复查：没发现会导致运行失败的问题 ⇒ Model review: found nothing that would make it fail
匹配范围是所有网站，建议改成具体站点，避免在不相关的页面运行。 ⇒ It matches every website; narrow it to specific sites so it doesn't run on unrelated pages.
脚本里有需要你自己填的密钥或账号，先按「怎么用」里的说明填好。 ⇒ The script has keys or accounts you need to fill in yourself; follow the usage notes first.
这份脚本由本机模型写成，复杂需求更容易出错；在 设置 → 云端大脑 填入密钥后会多一轮复查，质量更稳。 ⇒ This script was written by the on-device model, which is more error-prone on complex requests. Add a key under Settings → Cloud Brain to get an extra review pass and steadier quality.
这类脚本我不会写（涉及作弊、盗取或破坏）。换一个正当的需求试试。 ⇒ I won't write this kind of script (cheating, theft or damage). Try a legitimate request instead.
此版本不支持脚本 ⇒ Scripts aren't supported in this version
正在检查… ⇒ Checking…
正在复查… ⇒ Reviewing…
正在修复… ⇒ Fixing…
没能生成脚本： ⇒ Couldn't generate the script: 
已生成 {} 脚本「{}」：{} ⇒ Generated {} script "{}": {}
用法： ⇒ Usage:
上面这些问题我没能自动解决，可以在 脚本技能 → 我的脚本文件 里让 AI 继续改。 ⇒ I couldn't resolve the problems above automatically; you can ask the AI to keep working on it under Script Skills → My script files.
文件已附在下面，可以分享或存到「文件」；也保存在 脚本技能 → 我的脚本文件，可以继续让 AI 修改。 ⇒ The file is attached below; share it or save it to Files. It's also kept under Script Skills → My script files, where you can keep asking the AI to change it.
需要先安装依赖：pip install ⇒ Install dependencies first: pip install
写一个 Scriptable 脚本，把剪贴板里的链接去掉跟踪参数 ⇒ Write a Scriptable script that strips tracking parameters from the link on the clipboard
写一个 Python 脚本，把文件夹里的图片按拍摄日期重命名 ⇒ Write a Python script that renames the images in a folder by capture date
模拟运行通过：按官方 API 声明在沙盒里从头跑到尾，API 名字和调用方式没有问题（没有联网、没有真实数据，不保证结果正是你要的） ⇒ Simulated run passed: the script ran start to finish in a sandbox built from the official API declarations, with no wrong API names or calls (no network, no real data, so it doesn't guarantee the result is what you wanted)
模拟运行没发现 API 用法问题（脚本有些步骤要真实数据，没能在沙盒里跑完） ⇒ Simulated run found no API problems (some steps need real data, so it couldn't finish in the sandbox)
正在模拟运行… ⇒ Simulating a run…
想改的话直接接着说，比如「加上失败重试」「输出改成英文」；改坏了说「撤销」。 ⇒ To change it, just keep talking, e.g. "add retry on failure" or "make the output English"; if it gets worse, say "undo".
已撤销，「{}」回到上一版。再说一次「撤销」可以恢复。 ⇒ Undone: "{}" is back to the previous version. Say "undo" again to restore.
没能改好（{}），原脚本没有动。可以把想要的效果说得更具体些。 ⇒ Couldn't make the change ({}); the original script is untouched. Try describing the effect you want more specifically.
已修改「{}」，检查通过： ⇒ Changed "{}"; checks passed:
修改脚本 ⇒ Edit script
正在网页里试运行… ⇒ Test-running in a web page…
网页试运行通过：在真实页面上把脚本跑了一遍，没有报错，用到的选择器都找到了元素（没有点击、没有联网请求，不保证每个功能都符合预期） ⇒ Web test run passed: the script ran on a real page with no errors and every selector it uses found elements (no clicks and no network requests, so not every feature is guaranteed to work as intended)
试运行没发现报错（没有拿到真实页面，选择器能不能命中没法验证） ⇒ Test run found no errors (no real page was available, so whether the selectors match couldn't be verified)
网页没能打开（可能没有网络或被网站拦截），只在空白页上试运行了一遍。 ⇒ The page couldn't be opened (no network, or the site blocked it), so the script was only test-run on a blank page.
脚本试图跳转到别的网址，试运行里已拦下。 ⇒ The script tried to navigate to another address; the test run blocked it.
脚本跑完后页面没有任何变化（如果它要等点击、滚动或定时才动手，这是正常的）。 ⇒ The page didn't change at all after the script ran (normal if it waits for a click, scroll or timer).
正在检查接口地址… ⇒ Checking the URLs in the script…
接口地址检查通过：脚本里写死的网址都能访问到（只确认地址存在，不保证参数和返回内容正确） ⇒ URL check passed: every hard-coded address in the script is reachable (only confirms the address exists, not that parameters or responses are right)
真实数据试跑通过：脚本请求的公开接口已按真实返回的内容跑完，字段路径没有出错（接口内容随时间变化，不保证显示的结果正是你要的） ⇒ Real-data test run passed: the script ran to the end on what the public API actually returned, with no field-path errors (API content changes over time, so the displayed result may still differ from what you want)
{} 封未读 ⇒ {} unread
「以后自动归档」在开了「自动处理」的邮箱里生效：新邮件同步到时，直接标为已读并归档。可以在 邮箱 → 重要联系人与屏蔽 里取消。 ⇒ “Always archive” works in mailboxes with “Auto-process” turned on: new mail is marked as read and archived as it syncs. You can undo it in Mail → VIPs & Blocked.
一键归档 {} 封（不含删除） ⇒ Archive all {} (nothing is deleted)
会移到邮箱的「已删除」文件夹。 ⇒ They will be moved to the mailbox’s Deleted folder.
会移到邮箱的归档文件夹，不会被删除。 ⇒ They will be moved to the mailbox’s archive folder, not deleted.
会议与日程 ⇒ Meetings & Events
会议 ⇒ Meetings
全部归档（{} 封） ⇒ Archive all ({})
共 {} 封邮件可以整理 ⇒ {} emails can be tidied
删除这 {} 封邮件？ ⇒ Delete these {} emails?
可以整理 {} 封邮件 ⇒ {} emails to tidy
屏蔽这个发件人 ⇒ Block this sender
已屏蔽 {}，他们的来信不会再出现在收件箱里。 ⇒ Blocked {}. Their mail will no longer show up in your inbox.
已整理 {} 封邮件 ⇒ Tidied {} emails
已读的旧通知 ⇒ Old read notifications
归档 {} 封「{}」？ ⇒ Archive {} emails in “{}”?
归档这些邮件 ⇒ Archive these emails
归档，以后自动归档 ⇒ Archive and always archive from now on
整理 ⇒ Tidy
整理邮箱 ⇒ Tidy Mailbox
旧通知 ⇒ Old notices
旧邮件 ⇒ Old mail
收件箱很干净 ⇒ Your inbox is tidy
来自 {} 的邮件 ⇒ Mail from {}
现在没有需要整理的邮件。 ⇒ Nothing to tidy right now.
星标邮件、重要联系人和需要你处理的邮件不会被动。归档只是移到邮箱的归档文件夹，随时能找回。 ⇒ Starred mail, VIPs and mail that needs your action are never touched. Archiving only moves mail to the archive folder, so you can always find it again.
自动归档的发件人 ⇒ Senders to auto-archive
在开了「自动处理」的邮箱里，他们的新邮件会直接标为已读并归档。星标、重要联系人、需要你处理的邮件不受影响。左滑可以取消。 ⇒ In mailboxes with “Auto-process” turned on, new mail from them is marked as read and archived right away. Starred mail, VIPs and mail that needs your action are not affected. Swipe left to remove.
订阅与营销邮件 ⇒ Newsletters & promotions
超过 30 天的已读邮件 ⇒ Read mail older than 30 days
过期的验证码邮件 ⇒ Expired verification codes
账单与收据 ⇒ Bills & Receipts
账单 ⇒ Bills
行程与预订 ⇒ Trips & Bookings
行程 ⇒ Trips
验证码 ⇒ Codes
网页试运行通过：在真实页面上把脚本跑了一遍，没有报错，用到的选择器都找到了元素；脚本请求的公开接口也用真实返回的内容跑过回调，字段路径没有出错（没有点击，不保证每个功能都符合预期） ⇒ Web test run passed: the script ran on the real page with no errors and every selector it uses found elements; the public APIs it calls also ran through their callbacks on real responses with no field-path errors (nothing was clicked, so not every feature is guaranteed to behave as intended)
试运行没发现报错（没有拿到真实页面，选择器能不能命中没法验证）；脚本请求的公开接口已用真实返回的内容跑过回调，字段路径没有出错 ⇒ Test run found no errors (no real page was available, so whether the selectors match couldn't be verified); the public APIs the script calls ran through their callbacks on real responses with no field-path errors
没有订阅邮件 ⇒ No subscriptions
收件箱里没有订阅或营销邮件。 ⇒ There are no newsletters or promotions in your inbox.
退订后归档他们的旧邮件 ⇒ Archive their old mail after unsubscribing
星标的邮件不动。 ⇒ Starred mail is left alone.
订阅发件人 · {} ⇒ Subscription senders · {}
「一键退订」直接由发件人服务器确认；「发邮件退订」会用你的邮箱发一封退订邮件；「网页确认」要在打开的网页上点一下。验证没通过的发件人可能是钓鱼邮件，不会退订，建议直接标为垃圾邮件。 ⇒ “One-tap” is confirmed directly by the sender’s server; “By email” sends an unsubscribe email from your mailbox; “On the web” needs one tap on the page that opens. Senders that failed verification may be phishing — they are not unsubscribed; mark them as junk instead.
退订后仍在发送 ⇒ Still sending after unsubscribing
这些发件人退订满一周后还在发邮件，可以直接屏蔽，他们的来信就不会再出现在收件箱里。 ⇒ These senders kept mailing you more than a week after you unsubscribed. Block them and their mail will stop showing up in your inbox.
已退订 · {} ⇒ Unsubscribed · {}
左滑可以删除记录，该发件人会重新出现在订阅列表里。 ⇒ Swipe left to delete a record; the sender will reappear in the subscription list.
订阅管理 ⇒ Subscriptions
订阅管理：一键退订 ⇒ Subscriptions: unsubscribe in one tap
取消全选 ⇒ Deselect all
退订所选（{}） ⇒ Unsubscribe selected ({})
退订 {} 个发件人？ ⇒ Unsubscribe from {} senders?
会按每个发件人邮件里的退订方式处理，并归档他们的旧邮件（星标的不动）。 ⇒ Each sender is handled with the unsubscribe method in their mail, and their old mail is archived (starred mail is left alone).
会按每个发件人邮件里的退订方式处理。 ⇒ Each sender is handled with the unsubscribe method in their mail.
退订 {}？ ⇒ Unsubscribe from {}?
移到垃圾邮件并屏蔽？ ⇒ Move to junk and block?
移到垃圾邮件并屏蔽 ⇒ Move to junk and block
这个发件人没有通过身份验证，可能是冒充的。退订会让对方确认你的地址有人在用，所以不退订，直接丢进垃圾邮件并屏蔽。 ⇒ This sender failed authentication and may be spoofed. Unsubscribing would tell them your address is active, so skip it: move the mail to junk and block them.
一键退订 ⇒ One-tap
发邮件退订 ⇒ By email
网页确认 ⇒ On the web
自动查找 ⇒ Auto-detect
会直接向发件人服务器提出退订。 ⇒ Sends the unsubscribe request straight to the sender’s server.
会用你的邮箱向发件人发一封退订邮件。 ⇒ Sends an unsubscribe email to the sender from your mailbox.
会打开发件人的退订网页，需要你在网页上点一下确认。 ⇒ Opens the sender’s unsubscribe page; you confirm with one tap on the page.
会读取最近一封邮件，找到退订方式后处理。 ⇒ Reads the latest mail, finds the unsubscribe method and uses it.
近 30 天 {} 封 ⇒ {} in the last 30 days
{} 未读 ⇒ {} unread
身份验证未通过 ⇒ Failed authentication
等你网页确认 ⇒ Waiting for you on the web
标垃圾 ⇒ Junk
选择 ⇒ Select
已选 ⇒ Selected
未选 ⇒ Not selected
退订后又来了 {} 封 ⇒ {} more arrived after unsubscribing
正在退订… ⇒ Unsubscribing…
正在退订 {} / {} ⇒ Unsubscribing {} / {}
正在退订 0 / {} ⇒ Unsubscribing 0 / {}
正在处理… ⇒ Working…
已把 {} 的邮件移到垃圾邮件并屏蔽。 ⇒ Moved mail from {} to junk and blocked them.
需要在网页上确认 · {} ⇒ Needs confirmation on the web · {}
这些发件人没有提供自动退订，请逐个打开网页，按页面提示点一下确认。 ⇒ These senders offer no automatic unsubscribe. Open each page and confirm as prompted.
没成功 · {} ⇒ Failed · {}
有 {} 个发件人没通过身份验证，没有退订。 ⇒ {} senders failed authentication and were not unsubscribed.
退订结果 ⇒ Unsubscribe results
还没有分组 ⇒ No groups yet
建一个分组，写上发件人或关键词，来信就会自动放进去。也可以长按邮件，手动放进分组。 ⇒ Create a group with senders or keywords and matching mail goes in automatically. You can also press and hold a message to move it into a group.
新建分组 ⇒ New group
我的分组 ⇒ My groups
每封邮件只属于一个分组。优先级：你手动放的 › 发件人 › 主题里的关键词 › 正文里的关键词 › AI 按描述判断。规则判断都在本机完成。 ⇒ Each message belongs to one group. Priority: moved by you › sender › keywords in the subject › keywords in the body › AI by description. Rule matching happens entirely on this device.
快速添加 ⇒ Quick add
让 AI 按内容判断 ⇒ Let AI judge by content
规则没命中的邮件，按分组的描述判断。 ⇒ Mail that matches no rule is judged by each group’s description.
重新分类全部邮件 ⇒ Reclassify all mail
新邮件同步到时，会把没命中规则的邮件开头发给你设置的云端模型来分组。关掉后只用本机规则。 ⇒ When new mail syncs, the start of messages that match no rule is sent to your cloud model to pick a group. Turn it off to use on-device rules only.
后台只用本机规则分组。点「重新分类」时，会用本机模型按描述判断；设置里配置云端模型并允许处理邮件后，新邮件也会自动按内容分组。 ⇒ In the background only on-device rules are used. “Reclassify” uses the on-device model to judge by description; once a cloud model is set up and allowed to process mail, new mail is also grouped by content automatically.
自动内容分类 ⇒ Automatic categories
这些分类不用设置：每封邮件会按主题、发件人和内容自动归类，在收件箱顶部的筛选条里直接点。订阅与营销邮件不参与。 ⇒ No setup needed: every message is categorized by subject, sender and content, and you can tap a category in the filter bar at the top of the inbox. Newsletters and promotions are not included.
邮件分组 ⇒ Mail groups
删除分组「{}」？ ⇒ Delete group “{}”?
已删除分组「{}」，里面的邮件还在收件箱里。 ⇒ Deleted group “{}”. Its mail is still in your inbox.
只删除分组，邮件不会被删除。 ⇒ Only the group is deleted, not the mail.
{} 个发件人 ⇒ {} senders
{} 个关键词 ⇒ {} keywords
AI 描述 ⇒ AI description
还没有规则 ⇒ No rules yet
已添加「{}」，放进 {} 封邮件。 ⇒ Added “{}” — {} messages are now in groups.
已添加「{}」。 ⇒ Added “{}”.
分类完成：{} 封邮件里，{} 封在分组里。 ⇒ Done: {} messages, {} of them in groups.
分组名称，例如：工作 ⇒ Group name, e.g. Work
名称与图标 ⇒ Name & icon
例如：boss@company.com、@company.com ⇒ e.g. boss@company.com, @company.com
发件人 ⇒ Senders
完整地址只匹配这个人；写成 @域名 则匹配这个域名下的所有人。用逗号或换行分隔。 ⇒ A full address matches that person only; @domain matches everyone at that domain. Separate with commas or new lines.
例如：项目、合同、周报 ⇒ e.g. project, contract, weekly report
关键词 ⇒ Keywords
邮件主题、发件人名字或正文开头里出现任意一个，就放进这个分组。每个至少 2 个字。 ⇒ If any of them appears in the subject, sender name or the start of the body, the message goes into this group. Each must be at least 2 characters.
例如：和公司项目、客户有关的邮件 ⇒ e.g. mail about company projects and clients
一句话描述（可选） ⇒ One-line description (optional)
规则没命中的邮件，AI 会按这句话判断。留空就只用上面的规则。 ⇒ For mail that matches no rule, AI judges by this sentence. Leave it empty to use the rules above only.
编辑分组 ⇒ Edit group
已保存「{}」，重新整理了 {} 封邮件。 ⇒ Saved “{}” and re-sorted {} messages.
已保存「{}」。 ⇒ Saved “{}”.
移出分组 ⇒ Remove from group
你手动放的分组不会被规则改动。 ⇒ Groups you set by hand are never changed by rules.
以后同一发件人的邮件也放进来 ⇒ Also put future mail from this sender here
会把发件人加进分组的发件人规则。 ⇒ Adds the sender to the group’s sender rules.
移 {} 封到分组 ⇒ Move {} to a group
移到分组 ⇒ Move to group
移到分组… ⇒ Move to group…
退订这个发件人 ⇒ Unsubscribe from this sender
退订并归档他的其他邮件 ⇒ Unsubscribe and archive their other mail
会按邮件里的退订方式向发件人提出退订，并归档他们的旧邮件（星标的不动）。 ⇒ Unsubscribes using the method in the mail and archives their old mail (starred mail is left alone).
这个发件人没有通过身份验证，可能是冒充的，建议标为垃圾邮件而不是退订。 ⇒ This sender failed authentication and may be spoofed. Mark it as junk instead of unsubscribing.
这个发件人没有提供退订方式。 ⇒ This sender offers no unsubscribe method.
这封邮件没有通过发件人验证，可能是冒充的。不要点里面的链接，也不要回复。 ⇒ This message failed sender verification and may be spoofed. Don’t tap its links or reply.
没找到退订方式。 ⇒ Couldn’t find an unsubscribe method.
正在按规则分类… ⇒ Sorting by rules…
AI 正在按内容分类 {} / {} ⇒ AI is sorting by content {} / {}
物流 ⇒ Parcels
安全提醒 ⇒ Security alerts
安全 ⇒ Security
银行与金融 ⇒ Banking & Finance
金融 ⇒ Finance
社交与社区 ⇒ Social & Communities
社交 ⇒ Social
开发与协作 ⇒ Dev & Collaboration
开发 ⇒ Dev
学习 ⇒ Study
购物 ⇒ Shopping
家人朋友 ⇒ Family & Friends
健康 ⇒ Health
工作相关的沟通、项目和客户邮件 ⇒ Work conversations, projects and client mail
学校、课程、作业和考试相关的邮件 ⇒ Mail about school, courses, homework and exams
网购订单、售后和优惠相关的邮件 ⇒ Mail about online orders, after-sales and deals
家人和朋友写来的私人邮件 ⇒ Personal mail from family and friends
看病、体检、预约和健康相关的邮件 ⇒ Mail about doctor visits, checkups, appointments and health
{} 个发件人退订后还在发邮件 ⇒ {} senders still mail you after unsubscribing
可以直接屏蔽 ⇒ You can block them
等待回复 ⇒ Awaiting reply
没回复时提醒我 ⇒ Remind me if no reply
不提醒 ⇒ Don’t remind
2 天后 ⇒ In 2 days
3 天后 ⇒ In 3 days
1 周后 ⇒ In 1 week
到期还没收到回复，会用系统通知提醒你；收到回复就自动取消。 ⇒ If there is no reply by then you get a notification; it is cancelled automatically when a reply arrives.
发出去的邮件一直没人回，可以让 OSVIA 帮你盯着。 ⇒ If a sent message never gets an answer, let OSVIA keep an eye on it.
邮件跟进 ⇒ Mail follow-up
{} 还没有回复你的邮件「{}」 ⇒ {} hasn’t replied to your message “{}”
{} 等 {} 人 ⇒ {} and {} others
没有在等回复的邮件 ⇒ Nothing awaiting a reply
写邮件时打开「没回复时提醒我」，到期还没收到回复就会通知你。 ⇒ Turn on “Remind me if no reply” when writing a message and you’ll be notified if no reply arrives in time.
已超过期限 · {} ⇒ Overdue · {}
还在等 · {} ⇒ Waiting · {}
收到对方的回复后会自动从这里消失。 ⇒ A message disappears from here once a reply arrives.
什么时候再提醒你？ ⇒ When should I remind you again?
已处理 ⇒ Done
再提醒 ⇒ Remind again
再提醒… ⇒ Remind again…
{} 发出 ⇒ Sent {}
还没收到回复 ⇒ No reply yet
{} 提醒 ⇒ Reminder {}
{} 封邮件还没收到回复 ⇒ {} messages still have no reply
已超过你设的提醒时间 ⇒ Past the time you set
从没读过 ⇒ Never read
选中从没读过的（{}） ⇒ Select never-read ({})
邮件里有链接显示的网址和实际打开的网站不一样。点之前先确认是不是你要去的地方。 ⇒ Some links show one address but open a different website. Make sure it’s where you want to go before tapping.
来自 {} ⇒ From {}
有附件 ⇒ Has attachment
本周 ⇒ This week
上周 ⇒ Last week
本月 ⇒ This month
来自: ⇒ from:
已拦截 {} 个跟踪像素。发件人看不到你是否打开过这封邮件。 ⇒ Blocked {} tracking pixel(s). The sender can’t tell whether you opened this email.
不处理 ⇒ Do nothing
不发通知 ⇒ No notifications
自动标为已读 ⇒ Mark as read automatically
标为已读并归档 ⇒ Mark as read and archive
新邮件 ⇒ New mail
新邮件自动处理 ⇒ Handle new mail
自动已读 ⇒ Auto-read
只处理之后新来的邮件。星标邮件、重要联系人的来信永远不会被自动处理；「紧急」「待回复」的邮件也不会被标已读或归档，照常通知。归档的邮件在邮箱的归档文件夹里。需要先在邮箱账号里打开「自动处理」。 ⇒ Only applies to mail that arrives from now on. Starred mail and mail from important contacts is never handled automatically, and “Urgent” and “Needs reply” mail is never marked read or archived — you’ll still be notified. Archived mail is in your mailbox’s Archive folder. Turn on “Auto-process” in the mail account first.
撤销发送 ⇒ Undo send
撤销 ⇒ Undo
关闭 ⇒ Off
{} 秒 ⇒ {} s
{} 秒后发出 ⇒ Sending in {} s
点「发送」确认后，先倒数几秒再真正发出，期间可以撤销、回到编辑。倒数时切到后台会自动取消，不会丢内容。 ⇒ After you confirm Send, there’s a short countdown before the mail actually goes out — you can undo and keep editing. Switching to the background during the countdown cancels it, and nothing is lost.
切到后台时发送已取消，请回来再点一次发送。 ⇒ Sending was cancelled because the app went to the background. Come back and tap Send again.
"""#
}
