import { ImageResponse } from "next/og";
import { createClient } from "@supabase/supabase-js";
import { SUPABASE_KEY, SUPABASE_URL } from "@/lib/supabase/env";
import { formatKickoff } from "@/lib/format";
import { DICTS } from "@/lib/i18n";
import type { Game } from "@/lib/types";

export const alt = "Kickoff";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";
// Spots left changes, so forum previews refresh every few minutes.
export const revalidate = 300;

// The share card that shows in forums, Messenger and WhatsApp.
export default async function Image({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const t = DICTS.sv;
  const supabase = createClient(SUPABASE_URL, SUPABASE_KEY, { auth: { persistSession: false } });
  const { data: game } = await supabase.from("games").select("*").eq("code", code).maybeSingle<Game>();
  const { count } = game
    ? await supabase
        .from("bookings")
        .select("id", { count: "exact", head: true })
        .eq("game_id", game.id)
        .eq("status", "confirmed")
    : { count: 0 };

  const left = game ? Math.max(game.capacity - (count ?? 0), 0) : 0;

  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          justifyContent: "space-between",
          padding: 72,
          background: "linear-gradient(135deg, #187d4f 0%, #10412e 100%)",
          color: "white",
          fontFamily: "sans-serif",
        }}
      >
        <div style={{ display: "flex", fontSize: 34, fontWeight: 700, color: "#b3e6c8" }}>Kickoff</div>
        {game ? (
          <div style={{ display: "flex", flexDirection: "column", gap: 16 }}>
            <div style={{ fontSize: 76, fontWeight: 800, lineHeight: 1.05 }}>{game.title}</div>
            <div style={{ fontSize: 40, color: "#d8f3e2" }}>
              {`${formatKickoff(game.starts_at, "sv")} · ${game.venue}`}
            </div>
          </div>
        ) : (
          <div style={{ fontSize: 76, fontWeight: 800 }}>{t.appTagline}</div>
        )}
        {game && (
          <div style={{ display: "flex", gap: 20, fontSize: 36, fontWeight: 700 }}>
            <div style={{ display: "flex", padding: "12px 28px", borderRadius: 999, background: "white", color: "#10412e" }}>
              {game.status === "cancelled" ? t.cancelled : left > 0 ? t.spotsLeft(left) : t.full}
            </div>
            <div style={{ display: "flex", padding: "12px 28px", borderRadius: 999, border: "3px solid #7fd2a6" }}>
              {t.formats[game.format]}
            </div>
            {game.price_sek > 0 && (
              <div style={{ display: "flex", padding: "12px 28px", borderRadius: 999, border: "3px solid #7fd2a6" }}>
                {`${game.price_sek} kr`}
              </div>
            )}
          </div>
        )}
      </div>
    ),
    size,
  );
}
