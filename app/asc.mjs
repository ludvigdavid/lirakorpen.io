// Talks to Apple's App Store Connect API. Env: KEY_FILE, KID, ISS.
import { createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";

const BUNDLE = "se.lirakorpen.app";
export const EDITABLE = ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"];
const enc = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const head = `${enc({ alg: "ES256", kid: process.env.KID, typ: "JWT" })}.${enc({ iss: process.env.ISS, iat: now, exp: now + 1100, aud: "appstoreconnect-v1" })}`;
const jwt = `${head}.${sign("sha256", Buffer.from(head), { key: createPrivateKey(readFileSync(process.env.KEY_FILE)), dsaEncoding: "ieee-p1363" }).toString("base64url")}`;

export async function api(path, method = "GET", body) {
  const r = await fetch("https://api.appstoreconnect.apple.com/" + (path.startsWith("v2/") ? "" : "v1/") + path, {
    method, headers: { Authorization: `Bearer ${jwt}`, "Content-Type": "application/json" }, body: body && JSON.stringify(body),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${method} ${path}: ${r.status} ${(j.errors || []).map((e) => `${e.code} ${e.detail || e.title}`).join("; ")}`);
  return j;
}

export const link = (type, id) => ({ data: { type, id } });

export async function findApp() {
  const app = (await api(`apps?filter[bundleId]=${BUNDLE}`)).data.find((x) => x.attributes.bundleId === BUNDLE);
  if (!app) throw new Error("The app does not exist in App Store Connect");
  return app;
}

// The version that is being prepared.
export async function draftVersion() {
  const app = await findApp();
  const versions = (await api(`apps/${app.id}/appStoreVersions?filter[platform]=IOS`)).data;
  for (const v of versions) console.log(`Version ${v.attributes.versionString}: ${v.attributes.appVersionState || v.attributes.appStoreState}`);
  const version = versions.find((v) => EDITABLE.includes(v.attributes.appVersionState || v.attributes.appStoreState));
  if (!version) { console.log("No version can be edited right now"); process.exit(0); } // not a failure: GitHub e-mails about those
  return version;
}
