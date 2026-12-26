"use client";

import { useState, useTransition } from "react";
import { cancelGame, removePlayer, setCapacity, setPaymentStatus, type ActionResult } from "@/app/actions";
import type { PaymentStatus } from "@/lib/types";
import { useLang } from "./LangProvider";

function useAction() {
  const { t } = useLang();
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const run = (fn: () => Promise<ActionResult>, after?: () => void) =>
    start(async () => {
      setError(null);
      const res = await fn();
      if (!res.ok) setError(t.errors[res.error]);
      else after?.();
    });
  return { pending, error, run };
}

export function PlayerControls({
  bookingId,
  code,
  paymentStatus,
  showPayment,
}: {
  bookingId: string;
  code: string;
  paymentStatus: PaymentStatus;
  showPayment: boolean;
}) {
  const { t } = useLang();
  const { pending, error, run } = useAction();
  const [confirmRemove, setConfirmRemove] = useState(false);
  const paid = paymentStatus === "paid";

  return (
    <div className="flex shrink-0 items-center gap-1.5">
      {showPayment && (
        <button
          type="button"
          disabled={pending}
          onClick={() => run(() => setPaymentStatus(bookingId, paid ? "unpaid" : "paid", code))}
          className={`rounded-full px-2.5 py-1 text-xs font-semibold ring-1 ${
            paid
              ? "bg-pitch-600 text-white ring-pitch-600"
              : paymentStatus === "waived"
                ? "bg-neutral-100 text-neutral-600 ring-neutral-200"
                : "bg-white text-amber-800 ring-amber-300 hover:bg-amber-50"
          }`}
          title={paid ? t.manageMarkUnpaid : t.manageMarkPaid}
        >
          {paid ? `✓ ${t.payStatus.paid}` : t.payStatus[paymentStatus]}
        </button>
      )}
      {confirmRemove ? (
        <button
          type="button"
          disabled={pending}
          onClick={() => run(() => removePlayer(bookingId, code))}
          className="rounded-full bg-red-600 px-2.5 py-1 text-xs font-semibold text-white"
          title={t.manageRemoveConfirm}
        >
          {t.manageRemove}?
        </button>
      ) : (
        <button
          type="button"
          onClick={() => setConfirmRemove(true)}
          className="rounded-full px-2 py-1 text-xs text-neutral-400 hover:bg-red-50 hover:text-red-700"
          aria-label={t.manageRemove}
          title={t.manageRemove}
        >
          ✕
        </button>
      )}
      {error && <span className="max-w-28 text-[10px] leading-tight text-red-700">{error}</span>}
    </div>
  );
}

type PanelProps = {
  gameId: string;
  code: string;
  capacity: number;
  confirmedCount: number;
  price: number;
  paidCount: number;
  expectedCount: number;
  cancelled: boolean;
  refundsDue: { id: string; name: string }[];
  lateFees: { id: string; name: string; paid: boolean }[];
};

export function OrganiserPanel(p: PanelProps) {
  const { t } = useLang();
  const { pending, error, run } = useAction();
  const [cap, setCap] = useState(p.capacity);
  const [confirmCancel, setConfirmCancel] = useState(false);

  return (
    <section className="card border-l-4 border-pitch-500">
      <h2 className="font-semibold">{t.manageTitle}</h2>

      {p.price > 0 && (
        <div className="mt-3">
          <div className="flex justify-between text-sm">
            <span>{t.manageCollected(p.paidCount * p.price, p.expectedCount * p.price)}</span>
            <span className="text-neutral-500">
              {p.paidCount}/{p.expectedCount}
            </span>
          </div>
          <div className="mt-1.5 h-2 overflow-hidden rounded-full bg-neutral-100">
            <div
              className="h-full bg-pitch-500"
              style={{ width: `${p.expectedCount ? (p.paidCount / p.expectedCount) * 100 : 0}%` }}
            />
          </div>
        </div>
      )}

      {p.lateFees.length > 0 && (
        <div className="mt-4 text-sm">
          <h3 className="font-medium">{t.manageLateFees}</h3>
          <ul className="mt-1 flex flex-col gap-1">
            {p.lateFees.map((b) => (
              <li key={b.id} className="flex items-center justify-between rounded-lg bg-amber-50 px-3 py-1.5">
                {b.name}
                <button
                  type="button"
                  disabled={pending}
                  onClick={() => run(() => setPaymentStatus(b.id, b.paid ? "unpaid" : "paid", p.code))}
                  className="text-xs font-semibold text-amber-900 underline"
                >
                  {b.paid ? `✓ ${t.payStatus.paid}` : t.manageMarkPaid}
                </button>
              </li>
            ))}
          </ul>
        </div>
      )}

      {p.refundsDue.length > 0 && (
        <div className="mt-4 text-sm">
          <h3 className="font-medium">{t.manageRefundsDue}</h3>
          <ul className="mt-1 flex flex-col gap-1">
            {p.refundsDue.map((b) => (
              <li key={b.id} className="flex items-center justify-between rounded-lg bg-sky-50 px-3 py-1.5">
                {b.name} · {p.price} kr
                <button
                  type="button"
                  disabled={pending}
                  onClick={() => run(() => setPaymentStatus(b.id, "refunded", p.code))}
                  className="text-xs font-semibold text-sky-900 underline"
                >
                  {t.manageRefunded}
                </button>
              </li>
            ))}
          </ul>
        </div>
      )}

      {!p.cancelled && (
        <div className="mt-4 flex flex-wrap items-end gap-3">
          <label className="field">
            {t.manageCapacity}
            <input
              type="number"
              min={Math.max(2, p.confirmedCount)}
              max={40}
              value={cap}
              onChange={(e) => setCap(Number(e.target.value))}
              className="input w-24"
            />
          </label>
          <button
            type="button"
            disabled={pending || cap === p.capacity}
            onClick={() => run(() => setCapacity(p.gameId, cap, p.code))}
            className="btn-secondary"
          >
            {t.manageSave}
          </button>
          <div className="ml-auto">
            {confirmCancel ? (
              <div className="flex items-center gap-2">
                <span className="max-w-48 text-xs text-red-800">{t.manageCancelConfirm}</span>
                <button
                  type="button"
                  disabled={pending}
                  onClick={() => run(() => cancelGame(p.gameId, p.code))}
                  className="btn bg-red-600 text-white hover:bg-red-700"
                >
                  {t.manageCancelGame}
                </button>
                <button type="button" onClick={() => setConfirmCancel(false)} className="btn-secondary">
                  ✕
                </button>
              </div>
            ) : (
              <button type="button" onClick={() => setConfirmCancel(true)} className="btn-danger">
                {t.manageCancelGame}
              </button>
            )}
          </div>
        </div>
      )}
      {error && <p className="mt-2 text-sm text-red-700">{error}</p>}
    </section>
  );
}
