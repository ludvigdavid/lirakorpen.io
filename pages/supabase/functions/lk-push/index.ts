// Lirafotboll push sender (Supabase Edge Function "lk-push").
// The database calls it with {"id": <notification id>} each time a notification is created. It sends the notification once
// to every browser (web push) and iPhone app (Apple's push service, APNs) where that player turned push on.
// Open the function's address in a browser to see whether the setup works; the app asks the same before it offers push.
// Secrets needed (Edge Functions > Secrets):
//   web:    VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT
//   iPhone: APPLE_TEAM_ID (already there for apple-revoke), APNS_KEY_ID, APNS_KEY_P8 (a key with Apple Push Notifications service)
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase automatically.
// Deploy with "Verify JWT" turned off: the database calls it without a user token.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const APP_ID = "se.lirakorpen.app";
const APNS = "https://api.push.apple.com/3/device/";
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info" };
const env = (name: string) => (Deno.env.get(name) ?? "").trim();
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const missing = (names: string[]) => names.filter((name) => !env(name));

let webProblem = "";
try {
  const gone = missing(["VAPID_PUBLIC_KEY", "VAPID_PRIVATE_KEY", "VAPID_SUBJECT"]);
  if (gone.length) webProblem = "Missing secrets: " + gone.join(", ");
  else webpush.setVapidDetails(env("VAPID_SUBJECT"), env("VAPID_PUBLIC_KEY"), env("VAPID_PRIVATE_KEY"));
} catch (err) {
  webProblem = "The VAPID secrets are not right: " + (err as Error).message;
}

const b64url = (data: Uint8Array) => btoa(String.fromCharCode(...data)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const encode = (value: unknown) => b64url(new TextEncoder().encode(JSON.stringify(value)));

// Apple wants a token signed with our key. It may be reused for up to an hour, and must not be renewed more often than every 20 minutes.
let apnsToken = { text: "", at: 0 };
async function apnsJwt() {
  const now = Math.floor(Date.now() / 1000);
  if (now - apnsToken.at < 2400) return apnsToken.text;
  const pem = env("APNS_KEY_P8").replace(/-----[^-]+-----/g, "").replace(/\\n|\s/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const text = encode({ alg: "ES256", kid: env("APNS_KEY_ID") }) + "." + encode({ iss: env("APPLE_TEAM_ID"), iat: now });
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(text));
  apnsToken = { text: text + "." + b64url(new Uint8Array(signature)), at: now };
  return apnsToken.text;
}

// Answers "" when Apple took it, otherwise Apple's reason.
async function sendApple(device: string, text: string, link: string, id: string) {
  const res = await fetch(APNS + device, {
    method: "POST",
    headers: { authorization: "bearer " + (await apnsJwt()), "apns-topic": APP_ID, "apns-push-type": "alert", "apns-priority": "10",
      "apns-expiration": String(Math.floor(Date.now() / 1000) + 86400), "apns-collapse-id": id.slice(0, 64) },
    body: JSON.stringify({ aps: { alert: { title: "Lirafotboll", body: text }, sound: "default" }, link }),
  });
  if (res.ok) { await res.body?.cancel(); return ""; }
  return ((await res.json().catch(() => ({}))).reason as string) ?? "HTTP " + res.status;
}

// A made-up phone: Apple answers BadDeviceToken when the key is right and something about the token when it is not.
async function appleProblem() {
  const gone = missing(["APPLE_TEAM_ID", "APNS_KEY_ID", "APNS_KEY_P8"]);
  if (gone.length) return "Missing secrets: " + gone.join(", ");
  try { await apnsJwt(); } catch { return "APNS_KEY_P8 is not a complete key"; }
  const reason = await sendApple("0".repeat(64), "check", "", "check").catch((err) => "No contact with Apple: " + err.message);
  return reason === "BadDeviceToken" ? "" : "Apple says " + reason;
}
let checked = { at: 0, body: {} as Record<string, unknown> };
async function check() {
  if (Date.now() - checked.at > 60_000) {
    const iphoneProblem = await appleProblem();
    checked = { at: Date.now(), body: { web: !webProblem, iphone: !iphoneProblem, ...(webProblem && { webProblem }), ...(iphoneProblem && { iphoneProblem }) } };
  }
  return checked.body;
}

async function send(id: unknown) {
  if (!id || typeof id !== "string") return reply({ error: "missing id" }, 400);
  const sb = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
  // Claim the notification so it is pushed at most once, however often this is called.
  const { data: n } = await sb.from("lk_notifs").update({ pushed: true }).eq("id", id).eq("pushed", false).select().maybeSingle();
  if (!n) return reply({ sent: 0 });
  const { data: subs } = await sb.from("lk_push_subs").select("endpoint, p256dh, auth").eq("user_id", n.user_id);
  const link = n.link || "", payload = JSON.stringify({ title: "Lirafotboll", body: n.text, link, tag: n.id });
  let sent = 0;
  await Promise.all((subs ?? []).map(async (s) => {
    let gone = false;
    try {
      if (s.endpoint.startsWith("apns:")) {
        const reason = await sendApple(s.endpoint.slice(5), n.text, link, n.id);
        if (!reason) sent++; else console.warn("apple", reason);
        gone = ["BadDeviceToken", "Unregistered", "ExpiredToken", "DeviceTokenNotForTopic"].includes(reason);
      } else {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 86400 });
        sent++;
      }
    } catch (err) {
      const code = (err as { statusCode?: number }).statusCode;
      gone = code === 404 || code === 410; if (!gone) console.warn("push", code ?? (err as Error).message);
    }
    // The app was removed or the browser dropped the subscription: forget it.
    if (gone) await sb.from("lk_push_subs").delete().eq("endpoint", s.endpoint);
  }));
  return reply({ sent });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    return req.method === "POST" ? await send((await req.json().catch(() => ({}))).id) : reply(await check());
  } catch (err) {
    console.error(err);
    return reply({ error: "failed" }, 500);
  }
});
