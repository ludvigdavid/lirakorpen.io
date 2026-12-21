// Lirakorpen push sender (Supabase Edge Function "lk-push").
// The database calls it with {"id": <notification id>} each time a notification is created.
// It sends the notification once to every browser where that player turned push on.
// Secrets needed (Edge Functions > Secrets): VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT.
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase automatically.
// Deploy with "Verify JWT" turned off: the database calls it without a user token.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
webpush.setVapidDetails(Deno.env.get("VAPID_SUBJECT") ?? "mailto:admin@example.com", Deno.env.get("VAPID_PUBLIC_KEY")!, Deno.env.get("VAPID_PRIVATE_KEY")!);

Deno.serve(async (req) => {
  const { id } = await req.json().catch(() => ({ id: null }));
  if (!id || typeof id !== "string") return new Response("missing id", { status: 400 });
  // Claim the notification so it is pushed at most once, however often this is called.
  const { data: n } = await sb.from("lk_notifs").update({ pushed: true }).eq("id", id).eq("pushed", false).select().maybeSingle();
  if (!n) return new Response("nothing to send");
  const { data: subs } = await sb.from("lk_push_subs").select("endpoint, p256dh, auth").eq("user_id", n.user_id);
  const payload = JSON.stringify({ title: "Lirakorpen", body: n.text, link: n.link || "", tag: n.id });
  let sent = 0;
  await Promise.all((subs ?? []).map(async (s) => {
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 86400 });
      sent++;
    } catch (e) {
      // The browser dropped the subscription: forget it.
      if (e?.statusCode === 404 || e?.statusCode === 410) await sb.from("lk_push_subs").delete().eq("endpoint", s.endpoint);
    }
  }));
  return new Response(JSON.stringify({ sent }), { headers: { "Content-Type": "application/json" } });
});
