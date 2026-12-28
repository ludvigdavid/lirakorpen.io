import { createClient } from "@/lib/supabase/server";
import type { Game } from "@/lib/types";

const stamp = (d: Date) => d.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
const esc = (s: string) => s.replace(/[\\;,]/g, (c) => `\\${c}`).replace(/\n/g, "\\n");

export async function GET(request: Request, ctx: RouteContext<"/g/[code]/calendar">) {
  const { code } = await ctx.params;
  const supabase = await createClient();
  const { data: game } = await supabase.from("games").select("*").eq("code", code).maybeSingle<Game>();
  if (!game) return new Response("Not found", { status: 404 });

  const start = new Date(game.starts_at);
  const end = new Date(start.getTime() + game.duration_min * 60_000);
  const url = new URL(`/g/${game.code}`, request.url).toString();

  const ics = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//Kickoff//Football booking//SV",
    "METHOD:PUBLISH",
    "BEGIN:VEVENT",
    `UID:${game.id}@kickoff`,
    `DTSTAMP:${stamp(new Date())}`,
    `DTSTART:${stamp(start)}`,
    `DTEND:${stamp(end)}`,
    `SUMMARY:${esc(game.title)}`,
    `LOCATION:${esc([game.venue, game.address].filter(Boolean).join(", "))}`,
    `DESCRIPTION:${esc(`${game.notes ? `${game.notes}\n\n` : ""}${url}`)}`,
    `URL:${url}`,
    game.status === "cancelled" ? "STATUS:CANCELLED" : "STATUS:CONFIRMED",
    "BEGIN:VALARM",
    "TRIGGER:-PT2H",
    "ACTION:DISPLAY",
    `DESCRIPTION:${esc(game.title)}`,
    "END:VALARM",
    "END:VEVENT",
    "END:VCALENDAR",
  ].join("\r\n");

  return new Response(ics, {
    headers: {
      "Content-Type": "text/calendar; charset=utf-8",
      "Content-Disposition": `attachment; filename="kickoff-${game.code}.ics"`,
    },
  });
}
