// Prepares an update on the App Store: creates the new version when there is none, and fills in name, subtitle, texts and links from store/texts.json.
// The screenshots, the reviewer notes and the build have their own scripts. Changes nothing once the update is sent for review, and never submits anything.
// Env: KEY_FILE, KID, ISS, VERSION (else the one in pages/version.json), UPDATE=1 (without it, it only looks).
import { readFileSync } from "node:fs";
import { api, findApp, link, EDITABLE } from "./asc.mjs";

const wanted = process.env.VERSION || JSON.parse(readFileSync("../pages/version.json", "utf8")).version;
const texts = JSON.parse(readFileSync("store/texts.json", "utf8")), write = process.env.UPDATE === "1";
const stateOf = (x) => x.attributes.appVersionState || x.attributes.state || x.attributes.appStoreState;
const app = await findApp();
console.log(`On the App Store: https://apps.apple.com/se/app/id${app.id}`);
const versions = (await api(`apps/${app.id}/appStoreVersions?filter[platform]=IOS`)).data;
for (const v of versions) console.log(`Version ${v.attributes.versionString}: ${stateOf(v)}`);
if (!write) process.exit(0);

const active = (await api(`reviewSubmissions?filter[app]=${app.id}`)).data.map((s) => s.attributes.state).filter((s) => s !== "COMPLETE");
if (active.length) throw new Error(`There is a submission (${active.join(", ")}), nothing changed`);
let version = versions.find((v) => EDITABLE.includes(stateOf(v)));
if (!version) {
  version = (await api("appStoreVersions", "POST", { data: { type: "appStoreVersions", attributes: { platform: "IOS", versionString: wanted, releaseType: "AFTER_APPROVAL" }, relationships: { app: link("apps", app.id) } } })).data;
  console.log(`Version ${wanted}: created`);
}

// One part failing must not stop the others.
const step = async (name, fn) => { try { await fn(); console.log(`${name}: saved`); } catch (err) { console.log(`${name}: FAILED ${err.message}`); process.exitCode = 1; } };
const locs = (await api(`appStoreVersions/${version.id}/appStoreVersionLocalizations`)).data, sv = locs.find((l) => l.attributes.locale === "sv");
if (!sv) throw new Error("There is no Swedish localization");
await step("Texts", () => api(`appStoreVersionLocalizations/${sv.id}`, "PATCH", { data: { type: "appStoreVersionLocalizations", id: sv.id, attributes: texts.version } }));
const info = (await api(`apps/${app.id}/appInfos`)).data.find((i) => EDITABLE.includes(stateOf(i)));
if (!info) throw new Error("The name can't be edited yet");
const names = (await api(`appInfos/${info.id}/appInfoLocalizations`)).data.find((l) => l.attributes.locale === "sv");
const save = (attributes) => api(`appInfoLocalizations/${names.id}`, "PATCH", { data: { type: "appInfoLocalizations", id: names.id, attributes } });
await step(`Name ${texts.name}`, () => save({ name: texts.name }));
await step("Subtitle and privacy policy", () => save({ subtitle: texts.subtitle, privacyPolicyUrl: texts.privacyPolicyUrl }));
