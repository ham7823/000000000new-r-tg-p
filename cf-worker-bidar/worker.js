export default {
  async scheduled(controller, env, ctx) {
    console.log("[Scheduled] شروع بررسی...");
    const results = await pingAll(env);
    console.log("[Scheduled] نتیجه:", JSON.stringify(results));
  },

  async fetch(request, env, ctx) {
    const results = await pingAll(env);
    return new Response(JSON.stringify(results, null, 2), {
      headers: { "Content-Type": "application/json; charset=utf-8" },
    });
  },
};

async function pingAll(env) {
  const servers = (env.SERVERS || "")
    .split(",")
    .map(s => s.trim())
    .filter(Boolean);

  if (servers.length === 0) {
    return { error: "Secret به نام SERVERS تنظیم نشده یا خالی است" };
  }

  return Promise.all(servers.map(s => pingOne(normalizeBase(s))));
}

// اگر https:// نبود اضافه می‌کند و اسلش آخر را حذف می‌کند
function normalizeBase(base) {
  let b = base.trim();
  if (!/^https?:\/\//i.test(b)) b = "https://" + b;
  return b.replace(/\/+$/, "");
}

async function pingOne(url) {
  try {
    const res = await fetch(url, {
      headers: { "User-Agent": "RenderKeepAlive/1.0" },
    });
    // no-server یعنی سرویسی با این آدرس در Render وجود ندارد
    const routing = res.headers.get("x-render-routing");
    console.log("[ping]", url, res.status, routing);
    return { url, status: res.status, ok: res.ok, routing };
  } catch (e) {
    console.error("[ping] خطا:", url, e.message);
    return { url, ok: false, error: e.message };
  }
}
