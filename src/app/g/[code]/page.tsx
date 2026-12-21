import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { getDict } from "@/lib/lang";
import { getUser } from "@/lib/supabase/server";
import { displayName, getGameByCode, rosterOf } from "@/lib/data";
import { formatKickoff, formatShortDate, formatTime, freeCancelDeadline, nowMs } from "@/lib/format";
import { swishMessage } from "@/lib/swish";
import { JoinPanel } from "@/components/JoinPanel";
import { SwishPay } from "@/components/SwishPay";
import { Chat } from "@/components/Chat";
import { ShareBox } from "@/components/ShareBox";
import { OrganiserPanel, PlayerControls } from "@/components/OrganiserControls";
import { Avatar } from "@/components/Avatar";
import type { BookingWithProfile } from "@/lib/types";

export async function generateMetadata({ params }: PageProps<"/g/[code]">): Promise<Metadata> {
  const { code } = await params;
  const { supabase } = await getUser();
  const data = await getGameByCode(supabase, code);
  if (!data) return {};
  const { game, bookings } = data;
  const { lang, t } = await getDict();
  const left = Math.max(game.capacity - rosterOf(bookings).confirmed.length, 0);
  const description = `${formatKickoff(game.starts_at, lang)} · ${game.venue} · ${
    left > 0 ? t.spotsLeft(left) : t.full
  }`;
  return { title: game.title, description, openGraph: { title: game.title, description } };
}

export default async function GamePage({ params }: PageProps<"/g/[code]">) {
  const { code } = await params;
  const { supabase, user } = await getUser();
  const data = await getGameByCode(supabase, code);
  if (!data) notFound();
  const { game, organiser, bookings } = data;
  const { lang, t } = await getDict();

  const { confirmed, waitlist, lateCancels } = rosterOf(bookings);
  const isOrganiser = user?.id === game.organiser_id;
  const mine = user ? bookings.filter((b) => b.user_id === user.id) : [];
  const myBooking = mine.find((b) => !b.guest_name && (b.status === "confirmed" || b.status === "waitlisted"));
  const myGuests = mine.filter((b) => b.guest_name && (b.status === "confirmed" || b.status === "waitlisted"));
  const myLateFee = mine.find((b) => !b.guest_name && b.status === "cancelled" && b.owes_late_fee);
  const isMember = isOrganiser || Boolean(myBooking);
  const waitlistPos = myBooking?.status === "waitlisted" ? waitlist.findIndex((b) => b.id === myBooking.id) + 1 : 0;

  const cancelled = game.status === "cancelled";
  const started = new Date(game.starts_at).getTime() <= nowMs();
  const left = Math.max(game.capacity - confirmed.length, 0);
  const deadline = freeCancelDeadline(game.starts_at, game.free_cancel_hours);
  const isLate = nowMs() > deadline.getTime();
  const end = new Date(new Date(game.starts_at).getTime() + game.duration_min * 60_000).toISOString();

  // What I owe: my own spot plus my confirmed guests, or a late-cancel fee.
  // The organiser is the one being paid, so they never see a Swish button.
  const myPayable = (isOrganiser ? [] : [myBooking, ...myGuests]).filter(
    (b): b is BookingWithProfile => Boolean(b && b.status === "confirmed" && b.payment_status === "unpaid"),
  );
  if (!isOrganiser && myLateFee && myLateFee.payment_status === "unpaid") myPayable.push(myLateFee);
  const isOrganiserSelf = (b: BookingWithProfile) => b.user_id === game.organiser_id && !b.guest_name;
  const payers = [...confirmed, ...lateCancels].filter((b) => !isOrganiserSelf(b));
  const amountDue = myPayable.length * game.price_sek;
  const myName = myBooking?.profile?.display_name ?? myLateFee?.profile?.display_name ?? "";

  const mapsUrl = `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(
    [game.venue, game.address].filter(Boolean).join(", "),
  )}`;

  return (
    <div className="flex flex-col gap-4">
      <section className="card overflow-hidden p-0 sm:p-0">
        <div className="bg-gradient-to-br from-pitch-600 to-pitch-800 px-4 py-5 text-white sm:px-6">
          <div className="flex flex-wrap items-center gap-2 text-xs font-medium text-pitch-100">
            <span>{t.formats[game.format]}</span>·<span>{t.surfaces[game.surface]}</span>·
            <span>{t.levels[game.level]}</span>·<span>{game.duration_min} min</span>
          </div>
          <h1 className="mt-1 text-2xl font-bold tracking-tight">{game.title}</h1>
          <p className="mt-1 text-pitch-50">
            {formatKickoff(game.starts_at, lang)}–{formatTime(end, lang)}
          </p>
          <p className="text-pitch-100">
            {game.venue}
            {game.address ? `, ${game.address}` : ""} ·{" "}
            <a href={mapsUrl} target="_blank" rel="noreferrer" className="underline underline-offset-2">
              {t.directions}
            </a>
          </p>
          {cancelled && (
            <p className="mt-3 inline-block rounded-lg bg-red-600 px-3 py-1 text-sm font-semibold">{t.cancelled}</p>
          )}
        </div>

        <div className="grid grid-cols-2 divide-x divide-black/5 border-b border-black/5 text-center">
          <div className="px-3 py-3">
            <div className="text-2xl font-bold">{game.price_sek > 0 ? `${game.price_sek} kr` : t.free}</div>
            <div className="text-xs text-neutral-500">
              {game.price_sek > 0 ? t.perPlayer : ""}
              {game.pitch_cost_sek > 0 && (
                <span className="block">{t.pitchCost(game.pitch_cost_sek, game.capacity)}</span>
              )}
            </div>
          </div>
          <div className="px-3 py-3">
            <div className={`text-2xl font-bold ${left > 0 ? "text-pitch-700" : "text-amber-700"}`}>
              {confirmed.length}/{game.capacity}
            </div>
            <div className="text-xs text-neutral-500">
              {left > 0 ? t.spotsLeft(left) : t.full}
              {waitlist.length > 0 && <span className="block">{t.waitlistCount(waitlist.length)}</span>}
            </div>
          </div>
        </div>
        <div className="h-1.5 bg-pitch-50">
          <div
            className="h-full bg-pitch-500"
            style={{ width: `${Math.min(100, (confirmed.length / game.capacity) * 100)}%` }}
          />
        </div>

        <div className="flex flex-col gap-3 px-4 py-4 text-sm sm:px-6">
          {organiser && (
            <div className="flex items-center gap-2">
              <Avatar profile={organiser} size="sm" />
              <span className="text-neutral-500">{t.organiser}:</span>
              <span className="font-medium">{organiser.display_name}</span>
            </div>
          )}
          {game.notes && <p className="whitespace-pre-line text-neutral-700">{game.notes}</p>}
          <p className="text-neutral-500">
            {game.free_cancel_hours > 0 ? (
              <>
                {t.freeCancelUntil(`${formatShortDate(deadline.toISOString(), lang)} ${formatTime(deadline.toISOString(), lang)}`)}.{" "}
                {game.price_sek > 0 && t.lateCancelRule}
              </>
            ) : (
              t.noCancelRule
            )}
          </p>
        </div>
      </section>

      {!cancelled && !started && (
        <JoinPanel
          gameId={game.id}
          code={game.code}
          signedIn={Boolean(user)}
          full={left === 0}
          myBooking={myBooking ? { id: myBooking.id, status: myBooking.status } : null}
          waitlistPos={waitlistPos}
          guests={myGuests.map((g) => ({ id: g.id, name: g.guest_name ?? "", status: g.status }))}
          isLate={isLate && game.price_sek > 0}
        />
      )}

      {amountDue > 0 && !cancelled && (
        <SwishPay
          payee={game.swish_number}
          amount={amountDue}
          message={swishMessage(game.code, myName)}
        />
      )}

      <section className="card">
        <h2 className="font-semibold">
          {t.playersTitle} <span className="font-normal text-neutral-500">({confirmed.length})</span>
        </h2>
        {confirmed.length === 0 ? (
          <p className="mt-2 text-sm text-neutral-500">{t.noPlayers}</p>
        ) : (
          <ul className="mt-3 divide-y divide-black/5">
            {confirmed.map((b, i) => (
              <PlayerRow
                key={b.id}
                booking={b}
                index={i + 1}
                bookings={bookings}
                isOrganiser={isOrganiser}
                code={game.code}
                showPayment={!isOrganiserSelf(b) && (isOrganiser || b.user_id === user?.id)}
                priced={game.price_sek > 0}
                t={t}
              />
            ))}
          </ul>
        )}

        {waitlist.length > 0 && (
          <>
            <h3 className="mt-5 font-semibold">
              {t.waitlistTitle} <span className="font-normal text-neutral-500">({waitlist.length})</span>
            </h3>
            <ul className="mt-2 divide-y divide-black/5">
              {waitlist.map((b, i) => (
                <PlayerRow
                  key={b.id}
                  booking={b}
                  index={i + 1}
                  bookings={bookings}
                  isOrganiser={isOrganiser}
                  code={game.code}
                  showPayment={false}
                  priced={false}
                  t={t}
                />
              ))}
            </ul>
          </>
        )}
      </section>

      {isOrganiser && (
        <OrganiserPanel
          gameId={game.id}
          code={game.code}
          capacity={game.capacity}
          confirmedCount={confirmed.length}
          price={game.price_sek}
          paidCount={payers.filter((b) => b.payment_status === "paid").length}
          expectedCount={payers.filter((b) => b.payment_status !== "waived").length}
          cancelled={cancelled}
          refundsDue={bookings
            .filter((b) => b.payment_status === "paid" && (cancelled || ((b.status === "cancelled" || b.status === "removed") && !b.owes_late_fee)))
            .map((b) => ({ id: b.id, name: displayName(b) }))}
          lateFees={lateCancels.map((b) => ({ id: b.id, name: displayName(b), paid: b.payment_status === "paid" }))}
        />
      )}

      <ShareBox
        code={game.code}
        title={game.title}
        when={formatKickoff(game.starts_at, lang)}
        venue={game.venue}
        format={t.formats[game.format]}
        price={game.price_sek}
        spotsLeft={left}
      />

      {isMember ? (
        <Chat gameId={game.id} userId={user!.id} names={chatNames(bookings, organiser)} />
      ) : (
        <section className="card text-sm text-neutral-500">
          <h2 className="mb-1 font-semibold text-neutral-900">{t.chatTitle}</h2>
          {t.chatMembersOnly}
        </section>
      )}
    </div>
  );
}

function chatNames(bookings: BookingWithProfile[], organiser: { id: string; display_name: string } | null) {
  const names: Record<string, string> = {};
  for (const b of bookings) if (b.profile) names[b.user_id] = b.profile.display_name;
  if (organiser) names[organiser.id] = organiser.display_name;
  return names;
}

function PlayerRow({
  booking,
  index,
  bookings,
  isOrganiser,
  code,
  showPayment,
  priced,
  t,
}: {
  booking: BookingWithProfile;
  index: number;
  bookings: BookingWithProfile[];
  isOrganiser: boolean;
  code: string;
  showPayment: boolean;
  priced: boolean;
  t: Awaited<ReturnType<typeof getDict>>["t"];
}) {
  const host = booking.guest_name
    ? bookings.find((b) => b.user_id === booking.user_id && !b.guest_name)?.profile?.display_name
    : null;
  const position = booking.profile?.position;
  return (
    <li className="flex items-center gap-3 py-2.5">
      <span className="w-5 text-right text-xs tabular-nums text-neutral-400">{index}</span>
      <Avatar profile={booking.guest_name ? null : booking.profile} name={booking.guest_name ?? undefined} />
      <div className="min-w-0 flex-1">
        <div className="truncate text-sm font-medium">{displayName(booking)}</div>
        <div className="truncate text-xs text-neutral-500">
          {booking.guest_name
            ? t.guestOf(host ?? "?")
            : [
                position && position !== "any" ? t.positions[position as keyof typeof t.positions] : null,
                booking.profile?.level ? `${t.fLevel} ${booking.profile.level}/5` : null,
              ]
                .filter(Boolean)
                .join(" · ")}
        </div>
      </div>
      {showPayment && priced && !isOrganiser && (
        <span
          className={`chip ${booking.payment_status === "paid" ? "" : "bg-amber-50 text-amber-800 ring-amber-200"}`}
        >
          {t.payStatus[booking.payment_status]}
        </span>
      )}
      {isOrganiser && (
        <PlayerControls
          bookingId={booking.id}
          code={code}
          paymentStatus={booking.payment_status}
          showPayment={priced && showPayment}
        />
      )}
    </li>
  );
}
