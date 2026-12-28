// lirafotboll.se (Cloudflare Worker). Serves the app from GitHub Pages and gives every invite link its own preview in chats:
//   /m/CODE and /g/CODE.KEY    (also /m/?CODE and /g/?CODE.KEY, the older form) the small invite pages, with day, time and pitch filled in
//   /card.png?c=CODE           the picture, made by the Supabase Edge Function "lk-card"
// Everything else is passed on as it is. If the preview can't be made the general one is used, so a link always opens.
import { DurableObject } from "cloudflare:workers";

const PAGES = "https://ludvigdavid.github.io/lirakorpen.io";
const CARD = "https://ewpphazmmvgoazbuzzho.supabase.co/functions/v1/lk-card";
const esc = (t) => String(t).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

// Chat apps give up after a few seconds, so everything here is asked for at the same time and kept for a while.
const kept = (seconds) => ({ cacheEverything: true, cacheTtlByStatus: { "200-299": seconds, "300-599": 0 } });

async function invite(url) {
  const folder = url.pathname.slice(0, 3); // "/m/" or "/g/"
  // The code only: a group's invite key never leaves the link.
  const inPath = url.pathname.slice(3), code = ((inPath || url.search.slice(1)).match(/^([A-Za-z0-9_-]{4,40})/) || [])[1];
  const asked = code && fetch(`${CARD}?c=${code}&t=json`, { signal: AbortSignal.timeout(2500), cf: kept(30) }).catch((err) => err);
  const page = await fetch(PAGES + folder, { cf: kept(300) });
  if (!page.ok || !code) return page;
  let html = await page.text(), status = "";
  // The page reads what follows the "?"; here it stands in the path.
  if (inPath) html = html.replace("location.search", "location.pathname.slice(3)");
  try {
    const res = await asked;
    if (res instanceof Error) throw res;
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
  // "v" changes with the text, so the picture can be kept long; the same picture is made once for all chats.
  const v = (url.searchParams.get("v") || "").match(/^[a-f0-9]{12}$/)?.[0];
  const res = code && (await fetch(`${CARD}?c=${code}${v ? "&v=" + v : ""}`, { signal: AbortSignal.timeout(8000), cf: v ? kept(86400) : undefined }).catch(() => null));
  if (res?.ok) return new Response(res.body, { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=300" } });
  return fetch(PAGES + "/share.jpg");
}

// For finding out why a chat app shows no preview: the latest visits by their fetchers. Time, app, kind of page, answer and speed; never the code.
export class Visits extends DurableObject {
  async add(row) { const rows = (await this.ctx.storage.get("rows")) || []; await this.ctx.storage.put("rows", [row, ...rows].slice(0, 60)); }
  async list() { return (await this.ctx.storage.get("rows")) || []; }
}
const visits = (env) => env.VISITS.get(env.VISITS.idFromName("all"));
const APPS = /facebookexternalhit|facebookcatalog|meta-external\w+|instagram|whatsapp|twitterbot|slackbot|discordbot|telegrambot|snapchat|applebot|linkedinbot/i;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url), app = (request.headers.get("User-Agent") || "").match(APPS)?.[0], from = Date.now();
    if (url.pathname === "/preview-visits") return Response.json(await visits(env).list(), { headers: { "Cache-Control": "no-store" } });
    const res = await answer(request, url);
    if (app && env.VISITS) ctx.waitUntil(visits(env).add([new Date().toISOString().slice(0, 19), app, url.pathname.replace(/^\/([mg])\/.+/, "/$1/…"), res.status, Date.now() - from + " ms", request.headers.get("Range") || ""]).catch(() => {}));
    return res;
  },
};

async function answer(request, url) {
  if (url.hostname.startsWith("www.") || url.protocol === "http:") { url.hostname = url.hostname.replace(/^www\./, ""); url.protocol = "https:"; return Response.redirect(url.href, 301); }
  if (request.method !== "GET" && request.method !== "HEAD") return new Response("Method not allowed", { status: 405 });
  if (url.pathname === "/m" || url.pathname === "/g") { url.pathname += "/"; return Response.redirect(url.href, 301); }
  if (/^\/[mg]\/[A-Za-z0-9_.-]*$/.test(url.pathname) && !url.pathname.endsWith("index.html")) return invite(url);
  if (url.pathname === "/card.png") return picture(url);
  const headers = new Headers();
  for (const h of ["If-None-Match", "If-Modified-Since", "Range"]) if (request.headers.has(h)) headers.set(h, request.headers.get(h));
  return fetch(PAGES + url.pathname + url.search, { method: request.method, headers });
}
