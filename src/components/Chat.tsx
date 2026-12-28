"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { formatShortDate, formatTime } from "@/lib/format";
import type { Message } from "@/lib/types";
import { useLang } from "./LangProvider";

export function Chat({ gameId, userId, names }: { gameId: string; userId: string; names: Record<string, string> }) {
  const { lang, t } = useLang();
  const supabase = useMemo(() => createClient(), []);
  const [messages, setMessages] = useState<Message[]>([]);
  const [body, setBody] = useState("");
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const listRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    let active = true;
    supabase
      .from("messages")
      .select("*")
      .eq("game_id", gameId)
      .order("created_at", { ascending: true })
      .limit(200)
      .then(({ data }) => {
        if (active && data) setMessages(data as Message[]);
      });

    const channel = supabase
      .channel(`game-chat-${gameId}`)
      .on(
        "postgres_changes",
        { event: "INSERT", schema: "public", table: "messages", filter: `game_id=eq.${gameId}` },
        (payload) => {
          const m = payload.new as Message;
          setMessages((prev) => (prev.some((p) => p.id === m.id) ? prev : [...prev, m]));
        },
      )
      .on(
        "postgres_changes",
        { event: "DELETE", schema: "public", table: "messages" },
        (payload) => {
          const id = (payload.old as { id?: number }).id;
          setMessages((prev) => prev.filter((p) => p.id !== id));
        },
      )
      .subscribe();

    return () => {
      active = false;
      supabase.removeChannel(channel);
    };
  }, [supabase, gameId]);

  useEffect(() => {
    listRef.current?.scrollTo({ top: listRef.current.scrollHeight });
  }, [messages.length]);

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const text = body.trim();
    if (!text) return;
    setSending(true);
    setError(null);
    const { data, error } = await supabase
      .from("messages")
      .insert({ game_id: gameId, user_id: userId, body: text })
      .select()
      .single();
    setSending(false);
    if (error) {
      setError(t.errors.generic);
      return;
    }
    setBody("");
    setMessages((prev) => (prev.some((p) => p.id === data.id) ? prev : [...prev, data as Message]));
  }

  return (
    <section className="card flex flex-col">
      <h2 className="font-semibold">{t.chatTitle}</h2>
      <div ref={listRef} className="mt-3 flex max-h-96 min-h-24 flex-col gap-2 overflow-y-auto">
        {messages.length === 0 && <p className="text-sm text-neutral-500">{t.chatEmpty}</p>}
        {messages.map((m) => {
          const own = m.user_id === userId;
          return (
            <div key={m.id} className={`flex flex-col ${own ? "items-end" : "items-start"}`}>
              <div
                className={`max-w-[85%] rounded-2xl px-3 py-2 text-sm ${
                  own ? "rounded-br-md bg-pitch-600 text-white" : "rounded-bl-md bg-neutral-100"
                }`}
              >
                {!own && <div className="text-xs font-semibold text-pitch-800">{names[m.user_id] ?? "?"}</div>}
                <div className="whitespace-pre-wrap break-words">{m.body}</div>
              </div>
              <span className="mt-0.5 text-[10px] text-neutral-400">
                {formatShortDate(m.created_at, lang)} {formatTime(m.created_at, lang)}
              </span>
            </div>
          );
        })}
      </div>
      <form onSubmit={send} className="mt-3 flex gap-2">
        <input
          className="input"
          value={body}
          maxLength={1000}
          placeholder={t.chatPlaceholder}
          onChange={(e) => setBody(e.target.value)}
        />
        <button type="submit" disabled={sending || !body.trim()} className="btn-primary">
          {t.chatSend}
        </button>
      </form>
      {error && <p className="mt-2 text-sm text-red-700">{error}</p>}
    </section>
  );
}
