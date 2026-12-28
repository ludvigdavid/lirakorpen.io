import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getDict } from "@/lib/lang";
import { getUser } from "@/lib/supabase/server";
import { GameForm } from "./GameForm";

export const metadata: Metadata = { title: "Ny match" };

export default async function NewGamePage() {
  const { supabase, user } = await getUser();
  if (!user) redirect("/login?next=/new");
  const { t } = await getDict();
  const { data: swish } = await supabase.rpc("my_swish_number");

  return (
    <div className="card">
      <h1 className="text-xl font-bold">{t.newTitle}</h1>
      <GameForm defaultSwish={(swish as string | null) ?? ""} />
    </div>
  );
}
