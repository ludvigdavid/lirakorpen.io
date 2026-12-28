import Link from "next/link";
import { getDict } from "@/lib/lang";
import { getUser } from "@/lib/supabase/server";
import { GameCard } from "@/components/GameCard";
import { nowMs } from "@/lib/format";
import type { Game } from "@/lib/types";

type Row = Game & { bookings: { status: string; user_id: string; guest_name: string | null }[] };

export default async function Home() {
  const { lang, t } = await getDict();
  const { supabase, user } = await getUser();
  const since = new Date(nowMs() - 2 * 3_600_000).toISOString();

  const { data: publicGames } = await supabase
    .from("games")
    .select("*, bookings(status, user_id, guest_name)")
    .eq("visibility", "public")
    .eq("status", "open")
    .gte("starts_at", since)
    .order("starts_at")
    .limit(30)
    .returns<Row[]>();

  let mine: Row[] = [];
  if (user) {
    const { data: myBookings } = await supabase
      .from("bookings")
      .select("game_id")
      .eq("user_id", user.id)
      .in("status", ["confirmed", "waitlisted"]);
    const ids = [...new Set((myBookings ?? []).map((b) => b.game_id as string))];
    const { data } = await supabase
      .from("games")
      .select("*, bookings(status, user_id, guest_name)")
      .gte("starts_at", since)
      .or(`organiser_id.eq.${user.id}${ids.length ? `,id.in.(${ids.join(",")})` : ""}`)
      .order("starts_at")
      .returns<Row[]>();
    mine = data ?? [];
  }

  const count = (g: Row, s: string) => g.bookings.filter((b) => b.status === s).length;
  const mineIds = new Set(mine.map((g) => g.id));
  const others = (publicGames ?? []).filter((g) => !mineIds.has(g.id));

  return (
    <div className="flex flex-col gap-8">
      {!user && (
        <section className="rounded-3xl bg-gradient-to-br from-pitch-700 to-pitch-900 p-6 text-white sm:p-8">
          <h1 className="text-2xl font-bold tracking-tight sm:text-3xl">{t.appTagline}</h1>
          <p className="mt-2 max-w-md text-pitch-100">{t.homeIntro}</p>
          <Link href="/new" className="btn mt-5 bg-white text-pitch-900 hover:bg-pitch-50">
            {t.homeCreateCta}
          </Link>
        </section>
      )}

      {mine.length > 0 && (
        <section>
          <h2 className="mb-3 text-lg font-semibold">{t.homeMine}</h2>
          <div className="flex flex-col gap-3">
            {mine.map((g) => {
              const status = g.bookings.find((b) => b.user_id === user?.id && !b.guest_name)?.status;
              const badge =
                g.organiser_id === user?.id
                  ? t.organiser
                  : status === "waitlisted"
                    ? t.waitlistTitle
                    : undefined;
              return (
                <GameCard
                  key={g.id}
                  game={g}
                  confirmed={count(g, "confirmed")}
                  waitlisted={count(g, "waitlisted")}
                  lang={lang}
                  t={t}
                  badge={badge}
                />
              );
            })}
          </div>
        </section>
      )}

      <section>
        <div className="mb-3 flex items-center justify-between">
          <h2 className="text-lg font-semibold">{t.homePublic}</h2>
          {user && (
            <Link href="/new" className="btn-primary py-2">
              {t.navNew}
            </Link>
          )}
        </div>
        {others.length === 0 ? (
          <p className="card text-sm text-neutral-600">{t.homeEmpty}</p>
        ) : (
          <div className="flex flex-col gap-3">
            {others.map((g) => (
              <GameCard
                key={g.id}
                game={g}
                confirmed={count(g, "confirmed")}
                waitlisted={count(g, "waitlisted")}
                lang={lang}
                t={t}
              />
            ))}
          </div>
        )}
      </section>
    </div>
  );
}
