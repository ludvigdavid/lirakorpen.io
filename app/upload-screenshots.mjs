// Puts the five iPhone screenshots in app/store/ on the App Store version that is being prepared (Swedish texts).
// Never touches texts, the header or anything already uploaded, and never submits for review. Without UPLOAD=1 it only looks.
// The log is public, so it says whether a field is filled in, not what it says. Env: KEY_FILE, KID, ISS, UPLOAD.
import { createHash, createPrivateKey, sign } from "node:crypto";
import { readFileSync, readdirSync } from "node:fs";

const BUNDLE = "se.lirakorpen.app", SIZE = "APP_IPHONE_67"; // Apple's name for the 6.9" size too (1320 x 2868)
const EDITABLE = ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"];
const enc = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const head = `${enc({ alg: "ES256", kid: process.env.KID, typ: "JWT" })}.${enc({ iss: process.env.ISS, iat: now, exp: now + 1100, aud: "appstoreconnect-v1" })}`;
const jwt = `${head}.${sign("sha256", Buffer.from(head), { key: createPrivateKey(readFileSync(process.env.KEY_FILE)), dsaEncoding: "ieee-p1363" }).toString("base64url")}`;

async function api(path, method = "GET", body) {
  const r = await fetch("https://api.appstoreconnect.apple.com/v1/" + path, {
    method, headers: { Authorization: `Bearer ${jwt}`, "Content-Type": "application/json" }, body: body && JSON.stringify(body),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${method} ${path}: ${r.status} ${(j.errors || []).map((e) => `${e.code} ${e.detail || e.title}`).join("; ")}`);
  return j;
}
const link = (type, id) => ({ data: { type, id } });

const app = (await api(`apps?filter[bundleId]=${BUNDLE}`)).data.find((x) => x.attributes.bundleId === BUNDLE);
if (!app) throw new Error("The app does not exist in App Store Connect");
const versions = (await api(`apps/${app.id}/appStoreVersions?filter[platform]=IOS`)).data;
for (const v of versions) console.log(`Version ${v.attributes.versionString}: ${v.attributes.appVersionState || v.attributes.appStoreState}`);
const version = versions.find((v) => EDITABLE.includes(v.attributes.appVersionState || v.attributes.appStoreState));
if (!version) throw new Error("No version can be edited right now");
const locs = (await api(`appStoreVersions/${version.id}/appStoreVersionLocalizations`)).data;
for (const l of locs) console.log(`Language ${l.attributes.locale}: ` + ["description", "keywords", "promotionalText", "supportUrl"].map((k) => `${k} ${l.attributes[k] ? "filled in" : "empty"}`).join(", "));
const loc = locs.find((l) => l.attributes.locale === "sv");
if (!loc) throw new Error("There is no Swedish localization");
const sets = (await api(`appStoreVersionLocalizations/${loc.id}/appScreenshotSets`)).data;
const shotsOf = async (set) => (await api(`appScreenshotSets/${set.id}/appScreenshots`)).data;
for (const s of sets) console.log(`${s.attributes.screenshotDisplayType}: ${(await shotsOf(s)).map((x) => `${x.attributes.fileName} (${x.attributes.assetDeliveryState?.state})`).join(", ") || "no screenshots"}`);
if (!sets.length) console.log("No screenshots yet");
if (process.env.UPLOAD !== "1") process.exit(0);

let set = sets.find((s) => s.attributes.screenshotDisplayType === SIZE);
const files = readdirSync("store").filter((f) => f.endsWith(".png")).sort();
const before = set ? await shotsOf(set) : [];
const foreign = before.filter((x) => !files.includes(x.attributes.fileName));
if (foreign.length) throw new Error(`There are other screenshots already: ${foreign.map((x) => x.attributes.fileName).join(", ")}. Nothing was changed.`);
set ||= (await api("appScreenshotSets", "POST", { data: { type: "appScreenshotSets", attributes: { screenshotDisplayType: SIZE }, relationships: { appStoreVersionLocalization: link("appStoreVersionLocalizations", loc.id) } } })).data;

const order = [];
for (const fileName of files) {
  const there = before.find((x) => x.attributes.fileName === fileName);
  if (there) { console.log(`${fileName}: already there`); order.push(there.id); continue; }
  const file = readFileSync("store/" + fileName);
  const shot = (await api("appScreenshots", "POST", { data: { type: "appScreenshots", attributes: { fileName, fileSize: file.length }, relationships: { appScreenshotSet: link("appScreenshotSets", set.id) } } })).data;
  for (const op of shot.attributes.uploadOperations) {
    const r = await fetch(op.url, { method: op.method, headers: Object.fromEntries(op.requestHeaders.map((h) => [h.name, h.value])), body: file.subarray(op.offset, op.offset + op.length) });
    if (!r.ok) throw new Error(`${fileName}: upload failed with ${r.status}`);
  }
  await api(`appScreenshots/${shot.id}`, "PATCH", { data: { type: "appScreenshots", id: shot.id, attributes: { uploaded: true, sourceFileChecksum: createHash("md5").update(file).digest("hex") } } });
  console.log(`${fileName}: uploaded`);
  order.push(shot.id);
}
await api(`appScreenshotSets/${set.id}/relationships/appScreenshots`, "PATCH", { data: order.map((id) => ({ type: "appScreenshots", id })) });

for (let i = 0; i < 30; i++) {
  const all = await shotsOf(set), state = (x) => x.attributes.assetDeliveryState?.state;
  if (all.every((x) => state(x) === "COMPLETE") || all.some((x) => state(x) === "FAILED") || i === 29) {
    all.forEach((x, n) => console.log(`${n + 1}. ${x.attributes.fileName}: ${state(x)} ${(x.attributes.assetDeliveryState?.errors || []).map((e) => e.description || e.code).join("; ")}`));
    if (!all.every((x) => state(x) === "COMPLETE")) process.exitCode = 1;
    break;
  }
  await new Promise((ok) => setTimeout(ok, 5000));
}
