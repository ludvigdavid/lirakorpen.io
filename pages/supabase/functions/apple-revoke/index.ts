// Lirafotboll: breaks the link to Apple when a player deletes their account (Supabase Edge Function "apple-revoke").
// The iPhone app posts {"code": <fresh authorization code from Apple>} with the player's own session, just before the deletion.
// Nothing is stored. Open the function's address in a browser to see whether the setup works.
// Secrets needed (Edge Functions > Secrets): APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_KEY_P8 (a key with Sign in with Apple turned on).
// SUPABASE_URL is provided by Supabase automatically.
// Deploy with "Verify JWT" turned off: the function asks Supabase Auth itself who is calling.
const APP_ID = "se.lirakorpen.app";
const APPLE = "https://appleid.apple.com";
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info" };
const env = (name: string) => (Deno.env.get(name) ?? "").trim();
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const b64url = (data: Uint8Array) => btoa(String.fromCharCode(...data)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const encode = (value: unknown) => b64url(new TextEncoder().encode(JSON.stringify(value)));

// Apple wants a short-lived token signed with our key instead of a password.
async function clientSecret() {
  const pem = env("APPLE_KEY_P8").replace(/-----[^-]+-----/g, "").replace(/\\n|\s/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const text = encode({ alg: "ES256", kid: env("APPLE_KEY_ID") }) + "." + encode({ iss: env("APPLE_TEAM_ID"), iat: now, exp: now + 300, aud: APPLE, sub: APP_ID });
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(text));
  return text + "." + b64url(new Uint8Array(signature));
}

const askApple = (path: string, fields: Record<string, string>) =>
  fetch(APPLE + path, { method: "POST", body: new URLSearchParams({ client_id: APP_ID, ...fields }) });

// A made-up code: Apple answers invalid_grant when the key is right and invalid_client when it is not.
async function check() {
  const missing = ["APPLE_TEAM_ID", "APPLE_KEY_ID", "APPLE_KEY_P8"].filter((name) => !env(name));
  if (missing.length) return { ready: false, problem: "Missing secrets: " + missing.join(", ") };
  let secret;
  try { secret = await clientSecret(); } catch { return { ready: false, problem: "APPLE_KEY_P8 is not a complete key" }; }
  const res = await askApple("/auth/token", { client_secret: secret, grant_type: "authorization_code", code: "check" });
  const { error } = await res.json().catch(() => ({ error: "HTTP " + res.status }));
  return error === "invalid_grant" ? { ready: true } : { ready: false, problem: "Apple says " + error };
}

async function revoke(req: Request) {
  const { code } = await req.json().catch(() => ({ code: null }));
  if (!code || typeof code !== "string") return reply({ error: "missing code" }, 400);
  const who = await fetch(env("SUPABASE_URL") + "/auth/v1/user", {
    headers: { apikey: req.headers.get("apikey") ?? "", Authorization: req.headers.get("Authorization") ?? "" },
  });
  if (!who.ok) return reply({ error: "not signed in" }, 401);
  const appleIds = ((await who.json()).identities ?? []).filter((i) => i.provider === "apple").map((i) => i.identity_data?.sub ?? i.id);

  const secret = await clientSecret();
  const res = await askApple("/auth/token", { client_secret: secret, grant_type: "authorization_code", code });
  const tokens = await res.json().catch(() => ({}));
  if (!res.ok || !tokens.id_token) return reply({ error: "apple: " + (tokens.error ?? res.status) }, 502);
  // The phone may be signed in to another Apple account than the one being deleted.
  const { sub } = JSON.parse(atob(tokens.id_token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));
  if (!appleIds.includes(sub)) return reply({ error: "another Apple account" }, 409);

  const token = tokens.refresh_token ?? tokens.access_token;
  const done = await askApple("/auth/revoke", { client_secret: secret, token, token_type_hint: tokens.refresh_token ? "refresh_token" : "access_token" });
  return done.ok ? reply({ revoked: true }) : reply({ error: "apple: revoke " + done.status }, 502);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    return req.method === "POST" ? await revoke(req) : reply(await check());
  } catch (err) {
    console.error(err);
    return reply({ error: "failed" }, 500);
  }
});
