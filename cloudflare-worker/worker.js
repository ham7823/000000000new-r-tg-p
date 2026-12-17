// Cloudflare Worker reverse proxy for Render.com Telegram WEB Proxy (tproxy-server)
// Proxies both HTTPS and WebSocket traffic to your Render service.
// The proxy secret stays safely inside Render's PROXY_SECRET environment variable.

// Optional fallback if you don't set RENDER_URL in Cloudflare Worker Variables:
const DEFAULT_RENDER_URL = "https://YOUR-APP.onrender.com";

export default {
  async fetch(request, env) {
    const rawTarget = (env.RENDER_URL || DEFAULT_RENDER_URL).trim().replace(/\/+$/, "");
    if (!rawTarget || rawTarget.includes("YOUR-APP.onrender.com")) {
      return new Response(
        "RENDER_URL is not configured. Set RENDER_URL in Cloudflare Worker Variables or edit DEFAULT_RENDER_URL.",
        { status: 500, headers: { "Content-Type": "text/plain; charset=utf-8" } }
      );
    }

    let upstreamOrigin;
    try {
      upstreamOrigin = new URL(rawTarget);
    } catch {
      return new Response("Invalid RENDER_URL configuration.", {
        status: 500,
        headers: { "Content-Type": "text/plain; charset=utf-8" },
      });
    }

    const incomingUrl = new URL(request.url);
    const upstreamUrl = new URL(
      incomingUrl.pathname + incomingUrl.search,
      upstreamOrigin.origin
    );

    const headers = new Headers(request.headers);
    // Required so Render's edge load balancer routes to your Render service
    headers.set("Host", upstreamOrigin.host);
    headers.set("X-Public-Host", incomingUrl.hostname.toLowerCase());
    headers.set("X-Forwarded-Host", incomingUrl.host);
    headers.set("X-Forwarded-Proto", "https");

    // Strip Cloudflare-internal headers before forwarding to Render
    for (const key of [
      "cf-connecting-ip",
      "cf-ipcountry",
      "cf-ray",
      "cf-visitor",
      "cf-ew-via",
    ]) {
      headers.delete(key);
    }

    const init = {
      method: request.method,
      headers,
      redirect: "manual",
    };

    if (request.method !== "GET" && request.method !== "HEAD") {
      init.body = request.body;
    }

    const upstreamRequest = new Request(upstreamUrl.toString(), init);

    try {
      const response = await fetch(upstreamRequest);

      // Preserve WebSocket 101 Switching Protocols responses directly
      if (response.status === 101 || response.webSocket) {
        return response;
      }

      const respHeaders = new Headers(response.headers);
      const location = respHeaders.get("Location");
      if (location && location.startsWith(upstreamOrigin.origin)) {
        respHeaders.set(
          "Location",
          incomingUrl.origin + location.slice(upstreamOrigin.origin.length)
        );
      }

      return new Response(response.body, {
        status: response.status,
        statusText: response.statusText,
        headers: respHeaders,
      });
    } catch (err) {
      return new Response("Upstream Render error: " + (err?.message || String(err)), {
        status: 502,
        headers: { "Content-Type": "text/plain; charset=utf-8" },
      });
    }
  },
};
