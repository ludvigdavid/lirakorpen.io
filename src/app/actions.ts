"use server";

import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { errorCodeFrom, type ErrorCode, type Lang } from "@/lib/i18n";
import { stockholmLocalToIso } from "@/lib/format";
import { isValidSwishNumber, normaliseSwishNumber } from "@/lib/swish";
import type { PaymentStatus } from "@/lib/types";

export type ActionResult = { ok: true } | { ok: false; error: ErrorCode };

const fail = (error: ErrorCode): ActionResult => ({ ok: false, error });

export async function setLang(lang: Lang) {
  (await cookies()).set("lang", lang, { path: "/", maxAge: 60 * 60 * 24 * 365, sameSite: "lax" });
  revalidatePath("/", "layout");
}

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/");
}

// ---------------------------------------------------------------------------
// Games
// ---------------------------------------------------------------------------

const FORMATS = ["5v5", "7v7", "9v9", "11v11", "other"];
const SURFACES = ["turf", "grass", "indoor", "gravel", "other"];
const LEVELS = ["beginner", "casual", "mixed", "competitive"];

function int(v: FormDataEntryValue | null, min: number, max: number): number | null {
  const n = Number(v);
  return Number.isInteger(n) && n >= min && n <= max ? n : null;
}

function str(v: FormDataEntryValue | null, max: number): string {
  return String(v ?? "").trim().slice(0, max);
}

export async function createGame(_prev: ActionResult | null, form: FormData): Promise<ActionResult> {
  const supabase = await createClient();
  const { data: auth } = await supabase.auth.getUser();
  if (!auth.user) return fail("not_signed_in");

  const title = str(form.get("title"), 80);
  const venue = str(form.get("venue"), 120);
  const startsAt = stockholmLocalToIso(str(form.get("date"), 10), str(form.get("time"), 5));
  const capacity = int(form.get("capacity"), 2, 40);
  const duration = int(form.get("duration_min"), 15, 300);
  const pitchCost = int(form.get("pitch_cost_sek"), 0, 100000);
  const price = int(form.get("price_sek"), 0, 10000);
  const freeCancel = int(form.get("free_cancel_hours"), 0, 168);
  const format = str(form.get("format"), 10);
  const surface = str(form.get("surface"), 10);
  const level = str(form.get("level"), 12);
  const swishRaw = str(form.get("swish_number"), 20);

  if (!title || !venue || !startsAt || capacity === null || duration === null ||
      pitchCost === null || price === null || freeCancel === null ||
      !FORMATS.includes(format) || !SURFACES.includes(surface) || !LEVELS.includes(level)) {
    return fail("bad_input");
  }
  if (new Date(startsAt).getTime() < Date.now()) return fail("in_past");
  if (price > 0 && swishRaw && !isValidSwishNumber(swishRaw)) return fail("bad_swish");
  const swish = swishRaw ? normaliseSwishNumber(swishRaw) : null;

  const { data, error } = await supabase
    .from("games")
    .insert({
      organiser_id: auth.user.id,
      title,
      venue,
      address: str(form.get("address"), 200) || null,
      starts_at: startsAt,
      duration_min: duration,
      format,
      surface,
      level,
      capacity,
      pitch_cost_sek: pitchCost,
      price_sek: price,
      swish_number: swish,
      free_cancel_hours: freeCancel,
      notes: str(form.get("notes"), 2000) || null,
      visibility: form.get("visibility") === "public" ? "public" : "unlisted",
    })
    .select("code")
    .single();

  if (error || !data) return fail(errorCodeFrom(error?.message));

  // Remember the Swish number for next time.
  if (swish) await supabase.from("profiles").update({ swish_number: swish }).eq("id", auth.user.id);

  if (form.get("join_self") === "on") {
    const { data: game } = await supabase.from("games").select("id").eq("code", data.code).single();
    if (game) await supabase.rpc("join_game", { p_game_id: game.id });
  }

  revalidatePath("/");
  redirect(`/g/${data.code}`);
}

async function rpc(fn: string, args: Record<string, unknown>, code: string): Promise<ActionResult> {
  const supabase = await createClient();
  const { error } = await supabase.rpc(fn, args);
  revalidatePath(`/g/${code}`);
  revalidatePath("/");
  return error ? fail(errorCodeFrom(error.message)) : { ok: true };
}

export async function joinGame(gameId: string, code: string, guestName?: string) {
  return rpc("join_game", { p_game_id: gameId, p_guest_name: guestName ?? null }, code);
}

export async function leaveGame(bookingId: string, code: string) {
  return rpc("leave_game", { p_booking_id: bookingId }, code);
}

export async function setPaymentStatus(bookingId: string, status: PaymentStatus, code: string) {
  return rpc("set_payment_status", { p_booking_id: bookingId, p_status: status }, code);
}

export async function removePlayer(bookingId: string, code: string) {
  return rpc("remove_player", { p_booking_id: bookingId }, code);
}

export async function cancelGame(gameId: string, code: string) {
  return rpc("cancel_game", { p_game_id: gameId }, code);
}

export async function setCapacity(gameId: string, capacity: number, code: string) {
  if (!Number.isInteger(capacity) || capacity < 2 || capacity > 40) return fail("bad_input");
  return rpc("set_capacity", { p_game_id: gameId, p_capacity: capacity }, code);
}

// ---------------------------------------------------------------------------
// Profile
// ---------------------------------------------------------------------------

const POSITIONS = ["any", "goalkeeper", "defender", "midfielder", "forward"];

export async function updateProfile(_prev: ActionResult | null, form: FormData): Promise<ActionResult> {
  const supabase = await createClient();
  const { data: auth } = await supabase.auth.getUser();
  if (!auth.user) return fail("not_signed_in");

  const name = str(form.get("display_name"), 60);
  const level = form.get("level") ? int(form.get("level"), 1, 5) : null;
  const position = str(form.get("position"), 12);
  const swishRaw = str(form.get("swish_number"), 20);

  if (!name || (form.get("level") && level === null) || (position && !POSITIONS.includes(position))) {
    return fail("bad_input");
  }
  if (swishRaw && !isValidSwishNumber(swishRaw)) return fail("bad_swish");

  const { error } = await supabase
    .from("profiles")
    .update({
      display_name: name,
      level,
      position: position || null,
      swish_number: swishRaw ? normaliseSwishNumber(swishRaw) : null,
    })
    .eq("id", auth.user.id);

  revalidatePath("/", "layout");
  return error ? fail(errorCodeFrom(error.message)) : { ok: true };
}
