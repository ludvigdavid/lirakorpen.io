// Opens Planer with the real map service and prints small screenshots into the log (base64 JPEG), signed out, so only public data shows.
import { createServer } from "http"; import { readFile } from "fs/promises"; import { chromium, webkit, devices } from "playwright";
const types = { html: "text/html", js: "text/javascript", css: "text/css", json: "application/json", svg: "image/svg+xml", png: "image/png" };
createServer(async (q, r) => { const f = new URL(q.url, "http://x").pathname.replace(/\/$/, "/index.html").slice(1); try { const b = await readFile("pages/" + f); r.writeHead(200, { "content-type": types[f.split(".").pop()] || "application/octet-stream" }); r.end(b); } catch { r.writeHead(404); r.end(); } }).listen(8099);
const runs = [["dark-city", webkit, "dark", { lat: 57.7, lng: 11.96, zoom: 11 }], ["light-close", webkit, "light", { lat: 57.7, lng: 11.98, zoom: 14.2 }], ["chromium-dark", chromium, "dark", { lat: 57.69, lng: 11.97, zoom: 12.5 }]];
for (const [name, eng, theme, view] of runs) {
  const b = await eng.launch(); const c = await b.newContext({ ...devices["iPhone 13"], defaultBrowserType: undefined, deviceScaleFactor: 2 }); const p = await c.newPage(); const errs = [];
  p.on("console", (m) => m.type() === "error" && errs.push(m.text().slice(0, 200))); p.on("pageerror", (e) => errs.push("PAGE " + e.message.slice(0, 200)));
  let tiles = 0, fonts = 0; p.on("response", (x) => { if (/openfreemap.*\.pbf/.test(x.url()) && x.ok()) /fonts/.test(x.url()) ? fonts++ : tiles++; });
  await p.addInitScript(([t, v]) => { localStorage.setItem("lk.settings", JSON.stringify({ theme: t, lang: "sv" })); localStorage.setItem("lk.mapasked", "1"); localStorage.setItem("lk.mapview", JSON.stringify(v)); }, [theme, view]);
  await p.goto("http://localhost:8099/#venues"); await p.waitForTimeout(5000); await p.evaluate(() => { location.hash = "#venues"; }); await p.waitForTimeout(12000);
  console.log(name, "tiles", tiles, "fonts", fonts, "panel", (await p.locator("#vcount").textContent({ timeout: 2000 }).catch(() => "-")), "failed", await p.locator("#vmapNo").count(), JSON.stringify([...new Set(errs)].slice(0, 5)));
  console.log("SHOT " + name + " " + (await p.screenshot({ type: "jpeg", quality: 45 })).toString("base64")); await b.close();
}
process.exit(0);
