// 支持与举报表单
(() => {
  const $ = (id) => document.getElementById(id);
  const share = (new URLSearchParams(location.search).get("share") || "").replace(/[^\w-]/g, "").slice(0, 24);
  if (share) $("reason").value = "harmful";
  $("f").addEventListener("submit", async (e) => {
    e.preventDefault();
    const msg = $("msg"), btn = $("send");
    const say = (text, cls) => { msg.textContent = text; msg.className = cls; };
    const reason = $("reason").value, note = $("note").value.trim();
    if (!note && !(share && reason)) return say("请先写下要说的内容 / Please add some details", "err");
    btn.disabled = true;
    say("", "");
    try {
      const r = await fetch("/api/report", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ kind: reason ? "report" : "feedback", reason, note, contact: $("contact").value, ref: share, source: share ? "share" : "support" }),
      });
      const j = await r.json().catch(() => ({}));
      if (!r.ok) throw new Error(j.message || "HTTP " + r.status);
      $("f").reset();
      say("已收到，谢谢 / Received, thank you", "ok");
    } catch (err) {
      say(err.message || "网络不通 / Network error", "err");
    }
    btn.disabled = false;
  });
})();
