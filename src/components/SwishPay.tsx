"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import QRCode from "qrcode";
import { swishAppLink, swishQrPayload } from "@/lib/swish";
import { useLang } from "./LangProvider";

export function SwishPay({ payee, amount, message }: { payee: string | null; amount: number; message: string }) {
  const { t } = useLang();
  const [qr, setQr] = useState<string | null>(null);
  const isPhone = useSyncExternalStore(
    noop,
    () => /Android|iPhone|iPad|iPod/i.test(navigator.userAgent),
    () => true,
  );

  useEffect(() => {
    if (payee) {
      QRCode.toDataURL(swishQrPayload(payee, amount, message), { margin: 1, width: 360 }).then(setQr, () => setQr(null));
    }
  }, [payee, amount, message]);

  if (!payee) {
    return (
      <section className="card text-sm text-neutral-600">
        <h2 className="mb-1 font-semibold text-neutral-900">{t.payTitle}</h2>
        {t.payNoSwish}
      </section>
    );
  }

  return (
    <section className="card">
      <div className="flex items-start justify-between gap-4">
        <div>
          <h2 className="font-semibold">{t.payTitle}</h2>
          <p className="mt-1 text-3xl font-bold">{amount} kr</p>
          <p className="mt-1 text-sm text-neutral-600">{t.payTo(formatNumber(payee))}</p>
          <p className="text-sm text-neutral-600">{t.payMessage(message)}</p>
        </div>
        {!isPhone && qr && (
          <figure className="shrink-0 text-center">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={qr} alt={t.payScan} className="size-32 rounded-lg ring-1 ring-black/10" />
            <figcaption className="mt-1 text-[11px] text-neutral-500">{t.payScan}</figcaption>
          </figure>
        )}
      </div>
      {isPhone && (
        <a href={swishAppLink(payee, amount, message)} className="btn-swish mt-4 w-full py-3 text-base">
          {t.payOpenApp}
        </a>
      )}
      <p className="mt-3 text-xs text-neutral-500">{t.payHint}</p>
    </section>
  );
}

const noop = () => () => {};

function formatNumber(n: string) {
  return n.length === 10 ? `${n.slice(0, 3)} ${n.slice(3, 6)} ${n.slice(6, 8)} ${n.slice(8)}` : n;
}
