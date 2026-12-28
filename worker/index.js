// lirafotboll.se (Cloudflare Worker). Serves the app from GitHub Pages and gives every invite link its own preview in chats:
//   /m/CODE and /g/CODE.KEY    (also /m/?CODE and /g/?CODE.KEY, the older form) the small invite pages, with day, time and pitch filled in
//   /card.png?c=CODE           the picture, made by the Supabase Edge Function "lk-card"
// Everything else is passed on as it is. If the preview can't be made the general one is used, so a link always opens.
const PAGES = "https://ludvigdavid.github.io/lirakorpen.io";
const CARD = "https://ewpphazmmvgoazbuzzho.supabase.co/functions/v1/lk-card";
const esc = (t) => String(t).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

async function invite(url) {
  const folder = url.pathname.slice(0, 3); // "/m/" or "/g/"
  const page = await fetch(PAGES + folder);
  // The code only: a group's invite key never leaves the link.
  const inPath = url.pathname.slice(3), code = ((inPath || url.search.slice(1)).match(/^([A-Za-z0-9_-]{4,40})/) || [])[1];
  if (!page.ok || !code) return page;
  let html = await page.text(), status = "";
  // The page reads what follows the "?"; here it stands in the path.
  if (inPath) html = html.replace("location.search", "location.pathname.slice(3)");
  try {
    const res = await fetch(`${CARD}?c=${code}&t=json`, { signal: AbortSignal.timeout(5000) });
    status = res.status + (res.ok ? "" : " " + (await res.clone().text()).slice(0, 120));
    if (res.ok) {
      const card = await res.json(), image = `${url.origin}/card.png?c=${code}&v=${card.v}`;
      const set = (key, value) => { html = html.replace(new RegExp(`(<meta (?:property|name)="${key}" content=")[^"]*`), (_, start) => start + esc(value)); };
      set("og:title", card.title); set("og:image:alt", card.title);
      set("og:description", card.text); set("description", card.text);
      set("og:image", image);
      html = html.replace(/<title>[^<]*/, () => "<title>" + esc(card.title));
    }
  } catch (err) { status += " " + err.name + ": " + err.message; }
  if (status !== "200") { console.warn("no preview", status); html = html.replace("</head>", () => `<meta name="preview-status" content="${esc(status)}">\n</head>`); }
  return new Response(html, { headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" } });
}

async function picture(url) {
  const code = (url.searchParams.get("c") || "").match(/^[A-Za-z0-9_-]{4,40}$/)?.[0];
  const res = code && (await fetch(`${CARD}?c=${code}`, { signal: AbortSignal.timeout(12000) }).catch(() => null));
  if (res?.ok) return new Response(res.body, { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=300" } });
  return fetch(PAGES + "/share.jpg");
}

export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (url.hostname.startsWith("www.") || url.protocol === "http:") { url.hostname = url.hostname.replace(/^www\./, ""); url.protocol = "https:"; return Response.redirect(url.href, 301); }
    if (request.method !== "GET" && request.method !== "HEAD") return new Response("Method not allowed", { status: 405 });
    if (url.pathname === "/m" || url.pathname === "/g") { url.pathname += "/"; return Response.redirect(url.href, 301); }
    if (/^\/[mg]\/[A-Za-z0-9_.-]*$/.test(url.pathname) && !url.pathname.endsWith("index.html")) return invite(url);
    if (url.pathname === "/card.png") return picture(url);
    const headers = new Headers();
    for (const h of ["If-None-Match", "If-Modified-Since", "Range"]) if (request.headers.has(h)) headers.set(h, request.headers.get(h));
    return fetch(PAGES + url.pathname + url.search, { method: request.method, headers });
  },
};
