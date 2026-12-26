import Link from "next/link";
import { getDict } from "@/lib/lang";

export default async function NotFound() {
  const { t } = await getDict();
  return (
    <div className="card text-center">
      <p className="font-semibold">{t.errors.game_not_found}</p>
      <Link href="/" className="btn-secondary mt-4">
        {t.navGames}
      </Link>
    </div>
  );
}
