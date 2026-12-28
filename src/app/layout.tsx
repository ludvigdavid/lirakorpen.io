import type { Metadata, Viewport } from "next";
import Link from "next/link";
import { Geist } from "next/font/google";
import "./globals.css";
import { getDict } from "@/lib/lang";
import { isConfigured } from "@/lib/supabase/env";
import { getUser } from "@/lib/supabase/server";
import { LangProvider } from "@/components/LangProvider";
import { LangSwitch } from "@/components/LangSwitch";
import { Logo } from "@/components/Logo";

const geistSans = Geist({ variable: "--font-geist-sans", subsets: ["latin"] });

export const metadata: Metadata = {
  title: { default: "Kickoff", template: "%s · Kickoff" },
  description: "Boka fotboll med gänget. Book football with your crew.",
  metadataBase: new URL(process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3000"),
  appleWebApp: { capable: true, title: "Kickoff" },
};

export const viewport: Viewport = {
  themeColor: "#146442",
};

export default async function RootLayout({ children }: LayoutProps<"/">) {
  const { lang, t } = await getDict();
  const user = isConfigured ? (await getUser()).user : null;

  return (
    <html lang={lang} className={`${geistSans.variable} h-full antialiased`}>
      <body className="flex min-h-full flex-col font-sans">
        <LangProvider lang={lang}>
          <header className="bg-pitch-800 text-white">
            <div className="mx-auto flex max-w-3xl items-center gap-3 px-4 py-3">
              <Link href="/" className="flex items-center gap-2 text-lg font-bold tracking-tight">
                <Logo className="size-7" />
                Kickoff
              </Link>
              <nav className="ml-auto flex items-center gap-1 text-sm font-medium sm:gap-2">
                <Link href="/new" className="rounded-lg px-2.5 py-1.5 hover:bg-white/10">
                  {t.navNew}
                </Link>
                {user ? (
                  <Link href="/profile" className="rounded-lg px-2.5 py-1.5 hover:bg-white/10">
                    {t.navProfile}
                  </Link>
                ) : (
                  <Link href="/login" className="rounded-lg px-2.5 py-1.5 hover:bg-white/10">
                    {t.navLogin}
                  </Link>
                )}
                <LangSwitch />
              </nav>
            </div>
          </header>
          <main className="mx-auto w-full max-w-3xl flex-1 px-4 py-5 sm:py-8">
            {isConfigured ? (
              children
            ) : (
              <div className="card">
                <h1 className="text-lg font-semibold">{t.setupTitle}</h1>
                <p className="mt-2 text-sm text-neutral-600">{t.setupBody}</p>
              </div>
            )}
          </main>
        </LangProvider>
      </body>
    </html>
  );
}
