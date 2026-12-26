// Lirafotboll link cards (Supabase Edge Function "lk-card"): what a chat shows when somebody pastes an invite link.
//   ?c=CODE        the picture (PNG, 1200 x 630)
//   ?c=CODE&t=json title, text and the picture's version, for the page on lirafotboll.se (worker/index.js)
// It reads lk_public_item with the public key, so it can never say more than the link itself already shows. No names of players.
// Setup: name lk-card, "Verify JWT" off (chat apps don't sign in). No secrets needed.
import { initWasm, Resvg } from "npm:@resvg/resvg-wasm@2.6.2";

const FILES = "https://ludvigdavid.github.io/lirakorpen.io/card/";
const env = (k: string) => Deno.env.get(k) ?? "";
const TZ = "Europe/Stockholm";
const LEVELS: Record<string, string> = { beginner: "Nybörjare", casual: "Motion", mixed: "Blandad", competitive: "Seriös" };
const cap = (t: string) => t.charAt(0).toUpperCase() + t.slice(1);
const fmt = (d: Date, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("sv-SE", { timeZone: TZ, ...o }).format(d).replace(/\./g, "");

type Card = { kind: string; title: string; big: string; time: string; rows: [string, string][]; head: string; text: string };

// The same words as the app's own invitation (inviteInfo in index.html).
function gameCard(g: any, item: any): Card {
  const d = g.data || {}, start = new Date(g.starts), plan = d.stage === "planning";
  const timeKnown = d.timeSet ?? !d.dateTbd, clock = (x: Date) => fmt(x, { hour: "2-digit", minute: "2-digit" });
  const big = d.dateTbd ? "Dag ej bestämd" : cap(`${fmt(start, { weekday: "long" })} ${fmt(start, { day: "numeric" })} ${fmt(start, { month: "short" })}`);
  const time = timeKnown ? clock(start) + (g.duration && (!plan || d.durSet) ? "–" + clock(new Date(+start + g.duration * 6e4)) : "") : d.dateTbd ? "" : "Tid ej bestämd";
  // The share is split between those who play. After the deadline late leavers count too, which a link doesn't show, so then no price.
  const open = Date.now() < +start - (g.free_cancel ?? 24) * 36e5;
  const playing = (item.bookings || []).filter((b: any) => b.game_id === g.id && b.status === "confirmed").length;
  const share = d.split ? (d.pitchCost ? Math.ceil(d.pitchCost / Math.max(playing, g.min_players || 0, 1)) : 0) : g.price || 0;
  const cost = plan ? (d.pitchCost ? `Planhyra ca ${d.pitchCost} kr` : d.costSet ? "Gratis" : "") : !share ? "Gratis" : open ? `${share} kr` : "";
  const over = +start + (g.duration || 60) * 6e4 < Date.now() && !d.dateTbd;
  const kind = g.status === "cancelled" ? "Inställd" : over ? "Spelad match" : plan ? "Förslag" : "Matchinbjudan";
  const venue = d.venue || "Plan ej bestämd", level = plan ? "" : LEVELS[d.level] || "";
  const title = d.title || "Fotbollsmatch";
  const short = d.dateTbd ? big : cap(fmt(start, { weekday: "short", day: "numeric", month: "short" })) + (timeKnown ? " " + clock(start) : "");
  return { kind, title, big, time, rows: ([["pin", venue], ["coin", cost], ["bars", level]] as [string, string][]).filter((r) => r[1]),
    head: `${kind === "Matchinbjudan" ? "" : kind + ": "}${title} · ${short.charAt(0).toLowerCase() + short.slice(1)}`, text: [venue, cost, level].filter(Boolean).join(" · ") };
}
function groupCard(g: any): Card {
  const d = g.data || {}, n = g.members === 1 ? "1 medlem" : `${g.members || 0} medlemmar`, level = d.level && d.level !== "all" ? LEVELS[d.level] || "" : "Alla nivåer";
  const rows = ([["users", n], ["pin", d.area || ""], ["bars", level]] as [string, string][]).filter((r) => r[1]);
  return { kind: "Gruppinbjudan", title: d.name || "Fotbollsgrupp", big: "", time: "", rows, head: `Häng med i ${d.name || "gruppen"}`, text: rows.map((r) => r[1]).join(" · ") };
}
async function find(code: string): Promise<Card | null> {
  const res = await fetch(env("SUPABASE_URL") + "/rest/v1/rpc/lk_public_item", { method: "POST",
    headers: { apikey: env("SUPABASE_ANON_KEY"), "Content-Type": "application/json" }, body: JSON.stringify({ p_code: code }) });
  if (!res.ok) throw new Error("lk_public_item answered " + res.status);
  const item = await res.json(), game = (item.games || []).find((g: any) => g.code === code), group = (item.groups || []).find((g: any) => g.code === code);
  return game ? gameCard(game, item) : group ? groupCard(group) : null;
}

// ---------- the picture ----------
const esc = (t: string) => t.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
const ICON: Record<string, string> = {
  pin: '<path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="3"/>',
  coin: '<circle cx="12" cy="12" r="9"/><path d="M14.5 9.5c-.4-.9-1.4-1.5-2.5-1.5-1.5 0-2.5.8-2.5 2s1 1.6 2.5 2 2.5.8 2.5 2-1 2-2.5 2c-1.1 0-2.1-.6-2.5-1.5M12 6.5V8M12 16v1.5"/>',
  bars: '<path d="M5 20v-5M12 20V10M19 20V4"/>',
  users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>',
};
const BOOT = `<path d="M191 379L101 463L132 507L242 451ZM269 495L179 579L210 623L320 567ZM387 787L297 871L328 915L438 859ZM477 905L387 989L418 1033L528 977ZM583 997L493 1081L524 1125L634 1069Z" fill="#B8F05A" stroke="#B8F05A" stroke-width="18" stroke-linejoin="round"/>
<path d="M186 345C196 425 258 480 300 555C352 650 368 780 424 872C492 975 590 1068 700 1084" fill="none" stroke="#B8F05A" stroke-width="104" stroke-linecap="round"/>
<path d="M250 232C300 203 356 180 404 158C440 142 482 146 488 172C478 218 502 268 545 338C566 332 580 345 590 375C628 490 672 610 722 745C762 850 806 920 806 1000C806 1062 762 1092 700 1084C590 1068 492 975 424 872C368 780 352 650 300 555C258 480 196 425 186 345C186 300 214 256 250 232Z" fill="#FFFFFF" stroke="#1B8452" stroke-width="22" stroke-linejoin="round"/>
<path d="M414 182C432 172 450 170 458 178C452 226 476 280 512 340C486 358 436 356 394 324C368 290 372 212 414 182Z" fill="#B8F05A"/>`;
const boot = (cx: number, cy: number, s: number) => `<g transform="translate(${cx} ${cy}) rotate(-8) scale(${s}) translate(-462 -628)">${BOOT}</g>`;

let fonts: Uint8Array[] | null = null;
async function setup() {
  if (fonts) return;
  const get = async (f: string) => { const r = await fetch(FILES + f); if (!r.ok) throw new Error(f + " answered " + r.status); return new Uint8Array(await r.arrayBuffer()); };
  const [wasm, ...ttf] = await Promise.all(["resvg.wasm", "figtree-600.ttf", "figtree-700.ttf", "figtree-800.ttf"].map(get));
  await initWasm(wasm).catch((e: Error) => { if (!/already/i.test(e.message)) throw e; });
  fonts = ttf;
}
const options = () => ({ font: { fontBuffers: fonts!, defaultFontFamily: "Figtree" } });
const text = (t: string, x: number, y: number, size: number, weight: number, color: string, more = "") =>
  `<text x="${x}" y="${y}" font-family="Figtree" font-size="${size}" font-weight="${weight}" fill="${color}" ${more}>${esc(t)}</text>`;
function width(t: string, size: number, weight: number) {
  const r = new Resvg(`<svg xmlns="http://www.w3.org/2000/svg" width="4000" height="200">${text(t, 0, 120, size, weight, "#000")}</svg>`, options());
  const w = r.getBBox()?.width ?? 0; r.free(); return w;
}
// One or two lines, smaller when needed, and "…" when even that is too long. The fonts only have Latin letters: others are left out.
function fit(raw: string, max: number, sizes: number[], weight: number, lines: number): { size: number; lines: string[] } {
  const t = raw.replace(/[^\u0020-\u024f\u2013\u2014\u2018-\u201d\u2026]/g, "").replace(/\s+/g, " ").trim() || "Lirafotboll";
  let out: string[] = [];
  for (const size of sizes) {
    out = [];
    for (const word of t.split(" ")) {
      const last = out[out.length - 1];
      if (last !== undefined && width(last + " " + word, size, weight) <= max) out[out.length - 1] = last + " " + word; else out.push(word);
    }
    if (out.length <= lines && out.every((l) => width(l, size, weight) <= max)) return { size, lines: out };
  }
  const size = sizes[sizes.length - 1], keep = out.slice(0, lines);
  let last = out.slice(lines - 1).join(" "); while (last && width(last + "…", size, weight) > max) last = last.slice(0, -1).trimEnd();
  keep[lines - 1] = last + "…";
  return { size, lines: keep.map((l) => { let s = l; while (width(s, size, weight) > max) s = s.slice(0, -2) + "…"; return s; }) };
}
function picture(c: Card) {
  const W = 700, LIME = "#b8f05a", title = c.big ? fit(c.title, W, [46, 40], 700, 1) : fit(c.title, W, [92, 76, 62], 800, 2);
  let y = 250, body = "";
  if (c.big) {
    body += text(title.lines[0], 72, y, title.size, 700, "#e6f5ec"); y += 88;
    const day = fit(c.big, W, [84, 74, 64], 800, 1); body += text(day.lines[0], 72, y, day.size, 800, "#fff", 'letter-spacing="-1.5"');
    if (c.time) { y += 78; body += text(c.time, 72, y, 68, 800, LIME, 'letter-spacing="-1"'); }
  } else { y = title.lines.length > 1 ? 292 : 340; title.lines.forEach((l, i) => { if (i) y += title.size * 1.02; body += text(l, 72, y, title.size, 800, "#fff", 'letter-spacing="-1.5"'); }); }
  // The place gets its own line, the short facts share the next.
  y = Math.max(y + 68, 478);
  const icon = (n: string, x: number, at: number) => `<svg x="${x}" y="${at - 29}" width="34" height="34" viewBox="0 0 24 24" fill="none" stroke="${LIME}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">${ICON[n]}</svg>`;
  const [first, ...rest] = c.rows;
  if (first) { const f = fit(first[1], W - 50, [36, 32], 600, 1); body += icon(first[0], 72, y) + text(f.lines[0], 120, y, f.size, 600, "#fff"); y += 60; }
  let x = 72;
  for (const [n, t] of rest) { const f = fit(t, 420, [36, 32], 600, 1); body += icon(n, x, y) + text(f.lines[0], x + 48, y, f.size, 600, "#fff"); x += 48 + width(f.lines[0], f.size, 600) + 44; }
  const pill = width(c.kind, 28, 700) + 44;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630" viewBox="0 0 1200 630"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2=".55"><stop offset="0" stop-color="#1b8452"/><stop offset="1" stop-color="#0f3d29"/></linearGradient></defs>
<rect width="1200" height="630" fill="url(#g)"/><circle cx="943" cy="315" r="317" fill="none" stroke="#fff" stroke-opacity=".12" stroke-width="7"/><path d="M943 0V630" stroke="#fff" stroke-opacity=".12" stroke-width="7"/>
${boot(985, 330, 0.4)}<rect x="72" y="60" width="72" height="72" rx="18" fill="#1B8452"/>${boot(108, 95, 0.052)}${text("Lirafotboll", 164, 110, 40, 800, "#fff")}
<rect x="410" y="69" width="${pill}" height="54" rx="27" fill="${c.kind === "Inställd" ? "#ffd2c9" : LIME}"/>${text(c.kind, 432, 106, 28, 700, "#0f3d29")}${body}</svg>`;
  const r = new Resvg(svg, options()), img = r.render(), png = img.asPng(); img.free(); r.free();
  return png;
}

const version = async (c: Card) => [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify(c))))].slice(0, 6).map((b) => b.toString(16).padStart(2, "0")).join("");
Deno.serve(async (req) => {
  const q = new URL(req.url).searchParams, code = (q.get("c") || "").match(/^[A-Za-z0-9_-]{4,40}$/)?.[0];
  const say = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" } });
  if (!code) return say({ ready: true });
  try {
    const card = await find(code);
    if (!card) return say({ error: "not found" }, 404);
    if (q.get("t") === "json") return say({ title: card.head, text: card.text, kind: card.kind, v: await version(card) });
    await setup();
    return new Response(picture(card), { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=300" } });
  } catch (err) {
    console.error(err); return say({ error: "could not make the card" }, 500);
  }
});
