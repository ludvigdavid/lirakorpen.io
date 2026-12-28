"use client";

import { useTransition } from "react";
import { setLang } from "@/app/actions";
import { useLang } from "./LangProvider";

export function LangSwitch() {
  const { lang } = useLang();
  const [pending, start] = useTransition();
  const next = lang === "sv" ? "en" : "sv";
  return (
    <button
      type="button"
      disabled={pending}
      onClick={() => start(() => setLang(next))}
      className="rounded-full px-2.5 py-1 text-xs font-semibold text-pitch-100 ring-1 ring-white/25 hover:bg-white/10"
      aria-label={next === "en" ? "Switch to English" : "Byt till svenska"}
    >
      {next.toUpperCase()}
    </button>
  );
}
