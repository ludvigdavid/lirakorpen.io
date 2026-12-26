import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PROFILE_COLUMNS, type BookingWithProfile, type Game, type Profile } from "./types";

export async function getGameByCode(supabase: SupabaseClient, code: string) {
  const { data: game } = await supabase.from("games").select("*").eq("code", code).maybeSingle<Game>();
  if (!game) return null;

  const [{ data: organiser }, { data: bookings }] = await Promise.all([
    supabase.from("profiles").select(PROFILE_COLUMNS).eq("id", game.organiser_id).maybeSingle<Profile>(),
    supabase
      .from("bookings")
      .select(`*, profile:profiles(${PROFILE_COLUMNS})`)
      .eq("game_id", game.id)
      .order("created_at", { ascending: true })
      .order("id", { ascending: true })
      .returns<BookingWithProfile[]>(),
  ]);

  return { game, organiser, bookings: bookings ?? [] };
}

export function rosterOf(bookings: BookingWithProfile[]) {
  const confirmed = bookings.filter((b) => b.status === "confirmed");
  const waitlist = bookings.filter((b) => b.status === "waitlisted");
  const lateCancels = bookings.filter((b) => b.status === "cancelled" && b.owes_late_fee);
  return { confirmed, waitlist, lateCancels };
}

export function displayName(b: BookingWithProfile): string {
  return b.guest_name ?? b.profile?.display_name ?? "?";
}
