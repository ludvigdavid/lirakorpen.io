import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getDict } from "@/lib/lang";
import { getUser } from "@/lib/supabase/server";
import { LoginForm } from "./LoginForm";

export const metadata: Metadata = { title: "Logga in" };

export default async function LoginPage({ searchParams }: PageProps<"/login">) {
  const { next } = await searchParams;
  const safeNext = typeof next === "string" && next.startsWith("/") && !next.startsWith("//") ? next : "/";
  const { user } = await getUser();
  if (user) redirect(safeNext);
  const { t } = await getDict();

  return (
    <div className="mx-auto max-w-sm">
      <div className="card">
        <h1 className="text-xl font-bold">{t.loginTitle}</h1>
        <p className="mt-1 text-sm text-neutral-600">{t.loginWhy}</p>
        <LoginForm next={safeNext} />
      </div>
    </div>
  );
}
