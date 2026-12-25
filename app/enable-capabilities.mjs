// Turns on Sign in with Apple and push notifications for the app's ID through the App Store Connect API, so nobody has to do it by hand.
// Does nothing when it is already on. Env: KEY_FILE, KID, ISS.
import { createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";

const BUNDLE = "se.lirakorpen.app", WANTED = ["APPLE_ID_AUTH", "PUSH_NOTIFICATIONS"];
const enc = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const head = `${enc({ alg: "ES256", kid: process.env.KID, typ: "JWT" })}.${enc({ iss: process.env.ISS, iat: now, exp: now + 600, aud: "appstoreconnect-v1" })}`;
const jwt = `${head}.${sign("sha256", Buffer.from(head), { key: createPrivateKey(readFileSync(process.env.KEY_FILE)), dsaEncoding: "ieee-p1363" }).toString("base64url")}`;

async function api(path, body) {
  const r = await fetch("https://api.appstoreconnect.apple.com/v1/" + path, {
    method: body ? "POST" : "GET", headers: { Authorization: `Bearer ${jwt}`, "Content-Type": "application/json" }, body: body && JSON.stringify(body),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${path}: ${r.status} ${(j.errors || []).map((e) => e.detail || e.title).join("; ")}`);
  return j;
}

const ids = await api(`bundleIds?filter[identifier]=${BUNDLE}&limit=20`);
const app = ids.data.find((x) => x.attributes.identifier === BUNDLE);
if (!app) throw new Error(`The App ID ${BUNDLE} does not exist in this team`);
const on = (await api(`bundleIds/${app.id}/bundleIdCapabilities`)).data.map((c) => c.attributes.capabilityType);
for (const type of WANTED) {
  if (on.includes(type)) { console.log(`${type}: already on`); continue; }
  await api("bundleIdCapabilities", { data: { type: "bundleIdCapabilities",
    attributes: { capabilityType: type, settings: type === "APPLE_ID_AUTH" ? [{ key: "APPLE_ID_AUTH_APP_CONSENT", options: [{ key: "PRIMARY_APP_CONSENT" }] }] : [] },
    relationships: { bundleId: { data: { type: "bundleIds", id: app.id } } } } });
  console.log(`${type}: turned on`);
}
