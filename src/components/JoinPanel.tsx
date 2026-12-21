"use client";

import Link from "next/link";
import { useState, useTransition } from "react";
import { joinGame, leaveGame, type ActionResult } from "@/app/actions";
import { useLang } from "./LangProvider";
import type { BookingStatus } from "@/lib/types";

type Props = {
  gameId: string;
  code: string;
  signedIn: boolean;
  full: boolean;
  myBooking: { id: string; status: BookingStatus } | null;
  waitlistPos: number;
  guests: { id: string; name: string; status: BookingStatus }[];
  isLate: boolean;
};

export function JoinPanel({ gameId, code, signedIn, full, myBooking, waitlistPos, guests, isLate }: Props) {
  const { t } = useLang();
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [confirmLeave, setConfirmLeave] = useState(false);
  const [guestName, setGuestName] = useState("");
  const [showGuest, setShowGuest] = useState(false);

  const run = (fn: () => Promise<ActionResult>, after?: () => void) =>
    start(async () => {
      setError(null);
      const res = await fn();
      if (!res.ok) setError(t.errors[res.error]);
      else after?.();
    });

  if (!signedIn) {
    return (
      <section className="card">
        <Link href={`/login?next=/g/${code}`} className="btn-primary w-full py-3 text-base">
          {t.signInToJoin}
        </Link>
      </section>
    );
  }

  if (!myBooking) {
    return (
      <section className="card">
        <button
          type="button"
          disabled={pending}
          onClick={() => run(() => joinGame(gameId, code))}
          className={`${full ? "btn-secondary" : "btn-primary"} w-full py-3 text-base`}
        >
          {full ? t.joinWaitlist : t.joinButton}
        </button>
        {full && <p className="mt-2 text-center text-xs text-neutral-500">{t.waitlistInfo}</p>}
        {error && <p className="mt-2 text-sm text-red-700">{error}</p>}
      </section>
    );
  }

  const inGame = myBooking.status === "confirmed";

  return (
    <section className="card flex flex-col gap-4">
      <div className="flex items-center gap-3">
        <span
          className={`flex size-10 items-center justify-center rounded-full text-lg ${
            inGame ? "bg-pitch-100 text-pitch-700" : "bg-amber-100 text-amber-700"
          }`}
          aria-hidden="true"
        >
          {inGame ? "✓" : "…"}
        </span>
        <div>
          <p className="font-semibold">{inGame ? t.youreIn : t.youreWaitlisted(waitlistPos)}</p>
          {!inGame && <p className="text-sm text-neutral-500">{t.waitlistInfo}</p>}
        </div>
      </div>

      {guests.length > 0 && (
        <ul className="flex flex-col gap-1 text-sm">
          {guests.map((g) => (
            <li key={g.id} className="flex items-center justify-between rounded-lg bg-neutral-50 px-3 py-2">
              <span>
                {g.name}
                {g.status === "waitlisted" && <span className="ml-2 text-xs text-amber-700">{t.waitlistTitle}</span>}
              </span>
              <button
                type="button"
                disabled={pending}
                onClick={() => run(() => leaveGame(g.id, code))}
                className="text-xs font-medium text-red-700 hover:underline"
              >
                {t.removeGuest}
              </button>
            </li>
          ))}
        </ul>
      )}

      {showGuest ? (
        <form
          className="flex gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            run(() => joinGame(gameId, code, guestName), () => {
              setGuestName("");
              setShowGuest(false);
            });
          }}
        >
          <input
            className="input"
            placeholder={t.guestName}
            value={guestName}
            maxLength={60}
            required
            autoFocus
            onChange={(e) => setGuestName(e.target.value)}
          />
          <button type="submit" disabled={pending} className="btn-primary">
            {t.addGuestButton}
          </button>
        </form>
      ) : (
        guests.length < 3 && (
          <button type="button" onClick={() => setShowGuest(true)} className="btn-secondary">
            + {t.addGuest}
          </button>
        )
      )}

      {confirmLeave ? (
        <div className="rounded-xl bg-red-50 p-3 text-sm text-red-900">
          <p>{inGame && isLate ? t.leaveLateWarning : t.leaveConfirm}</p>
          <div className="mt-3 flex gap-2">
            <button
              type="button"
              disabled={pending}
              onClick={() => run(() => leaveGame(myBooking.id, code), () => setConfirmLeave(false))}
              className="btn bg-red-600 text-white hover:bg-red-700"
            >
              {t.leaveButton}
            </button>
            <button type="button" onClick={() => setConfirmLeave(false)} className="btn-secondary">
              ✕
            </button>
          </div>
        </div>
      ) : (
        <button type="button" onClick={() => setConfirmLeave(true)} className="btn-danger">
          {t.leaveButton}
        </button>
      )}

      {error && <p className="text-sm text-red-700">{error}</p>}
    </section>
  );
}
