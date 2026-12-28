import Link from "next/link";
import { formatKickoff } from "@/lib/format";
import type { Dict, Lang } from "@/lib/i18n";
import type { Game } from "@/lib/types";

export function GameCard({
  game,
  confirmed,
  waitlisted,
  lang,
  t,
  badge,
}: {
  game: Game;
  confirmed: number;
  waitlisted: number;
  lang: Lang;
  t: Dict;
  badge?: string;
}) {
  const left = Math.max(game.capacity - confirmed, 0);
  const cancelled = game.status === "cancelled";
  return (
    <Link
      href={`/g/${game.code}`}
      className="card flex items-center gap-4 transition hover:ring-pitch-300"
    >
      <div className="flex w-14 shrink-0 flex-col items-center rounded-xl bg-pitch-50 py-2 text-pitch-800">
        <span className="text-xs font-semibold uppercase">
          {new Intl.DateTimeFormat(lang === "sv" ? "sv-SE" : "en-GB", { weekday: "short", timeZone: "Europe/Stockholm" }).format(new Date(game.starts_at))}
        </span>
        <span className="text-xl font-bold leading-tight">
          {new Intl.DateTimeFormat("sv-SE", { day: "numeric", timeZone: "Europe/Stockholm" }).format(new Date(game.starts_at))}
        </span>
      </div>
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-2">
          <h3 className="truncate font-semibold">{game.title}</h3>
          {badge && <span className="chip">{badge}</span>}
        </div>
        <p className="truncate text-sm text-neutral-600">
          {formatKickoff(game.starts_at, lang)} · {game.venue}
        </p>
        <p className="mt-1 text-xs text-neutral-500">
          {t.formats[game.format]} · {game.price_sek > 0 ? `${game.price_sek} kr` : t.free}
        </p>
      </div>
      <div className="shrink-0 text-right text-sm">
        {cancelled ? (
          <span className="font-semibold text-red-700">{t.cancelled}</span>
        ) : left > 0 ? (
          <span className="font-semibold text-pitch-700">{t.spotsLeft(left)}</span>
        ) : (
          <span className="font-semibold text-amber-700">
            {t.full}
            {waitlisted > 0 && <span className="block text-xs font-normal">{t.waitlistCount(waitlisted)}</span>}
          </span>
        )}
      </div>
    </Link>
  );
}
