import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getDict } from "@/lib/lang";
import { getUser } from "@/lib/supabase/server";
import { signOut } from "@/app/actions";
import { PROFILE_COLUMNS, type Profile } from "@/lib/types";
import { ProfileForm } from "./ProfileForm";
import { nowMs } from "@/lib/format";

export const metadata: Metadata = { title: "Profil" };

export default async function ProfilePage() {
  const { supabase, user } = await getUser();
  if (!user) redirect("/login?next=/profile");
  const { t } = await getDict();

  const [{ data: profile }, { data: swish }, { data: history }] = await Promise.all([
    supabase.from("profiles").select(PROFILE_COLUMNS).eq("id", user.id).single<Profile>(),
    supabase.rpc("my_swish_number"),
    supabase
      .from("bookings")
      .select("status, owes_late_fee, games(starts_at)")
      .eq("user_id", user.id)
      .is("guest_name", null)
      .returns<{ status: string; owes_late_fee: boolean; games: { starts_at: string } | null }[]>(),
  ]);

  const now = nowMs();
  const played = (history ?? []).filter(
    (b) => b.status === "confirmed" && b.games && new Date(b.games.starts_at).getTime() < now,
  ).length;
  const upcoming = (history ?? []).filter(
    (b) => b.status === "confirmed" && b.games && new Date(b.games.starts_at).getTime() >= now,
  ).length;
  const late = (history ?? []).filter((b) => b.owes_late_fee).length;

  return (
    <div className="flex flex-col gap-4">
      <div className="grid grid-cols-3 gap-3 text-center">
        <Stat value={played} label={t.statPlayed} />
        <Stat value={upcoming} label={t.statUpcoming} />
        <Stat value={late} label={t.statLate} />
      </div>
      <div className="card">
        <h1 className="text-xl font-bold">{t.profileTitle}</h1>
        <p className="text-sm text-neutral-500">{user.email}</p>
        <ProfileForm
          name={profile?.display_name ?? ""}
          level={profile?.level ?? null}
          position={profile?.position ?? ""}
          swish={(swish as string | null) ?? ""}
        />
      </div>
      <form action={signOut}>
        <button type="submit" className="btn-secondary w-full">
          {t.navLogout}
        </button>
      </form>
    </div>
  );
}

function Stat({ value, label }: { value: number; label: string }) {
  return (
    <div className="card px-2 py-3 sm:px-3">
      <div className="text-2xl font-bold">{value}</div>
      <div className="text-xs text-neutral-500">{label}</div>
    </div>
  );
}
