"use client";

import { useState } from "react";
import { useLang } from "./LangProvider";

type Props = {
  code: string;
  title: string;
  when: string;
  venue: string;
  format: string;
  price: number;
  spotsLeft: number;
};

export function ShareBox({ code, title, when, venue, format, price, spotsLeft }: Props) {
  const { t } = useLang();
  const [copied, setCopied] = useState<"link" | "post" | null>(null);

  const url = () => `${window.location.origin}/g/${code}`;
  const post = () =>
    [
      `${title}`,
      `${when}, ${venue}`,
      `${format} · ${price > 0 ? `${price} kr` : t.free} · ${spotsLeft > 0 ? t.spotsLeft(spotsLeft) : t.full}`,
      url(),
    ].join("\n");

  async function copy(kind: "link" | "post") {
    const text = kind === "link" ? url() : post();
    if (kind === "link" && navigator.share && /Android|iPhone|iPad/i.test(navigator.userAgent)) {
      try {
        await navigator.share({ title, url: text });
        return;
      } catch {
        // fall back to copying
      }
    }
    await navigator.clipboard.writeText(text);
    setCopied(kind);
    setTimeout(() => setCopied(null), 1800);
  }

  return (
    <section className="card">
      <h2 className="font-semibold">{t.shareTitle}</h2>
      <div className="mt-3 flex flex-wrap gap-2">
        <button type="button" onClick={() => copy("link")} className="btn-secondary">
          {copied === "link" ? t.copied : t.shareCopyLink}
        </button>
        <button type="button" onClick={() => copy("post")} className="btn-secondary">
          {copied === "post" ? t.copied : t.shareCopyPost}
        </button>
        <a href={`/g/${code}/calendar`} className="btn-secondary">
          {t.addToCalendar}
        </a>
      </div>
    </section>
  );
}
