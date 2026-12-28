import { initials } from "@/lib/format";
import type { Profile } from "@/lib/types";

const COLORS = ["bg-pitch-100 text-pitch-800", "bg-sky-100 text-sky-800", "bg-amber-100 text-amber-800", "bg-rose-100 text-rose-800", "bg-violet-100 text-violet-800"];

export function Avatar({
  profile,
  name,
  size = "md",
}: {
  profile: Pick<Profile, "display_name" | "avatar_url" | "id"> | null;
  name?: string;
  size?: "sm" | "md";
}) {
  const label = profile?.display_name ?? name ?? "?";
  const dim = size === "sm" ? "size-6 text-[10px]" : "size-9 text-xs";
  if (profile?.avatar_url) {
    // eslint-disable-next-line @next/next/no-img-element
    return <img src={profile.avatar_url} alt="" className={`${dim} shrink-0 rounded-full object-cover`} referrerPolicy="no-referrer" />;
  }
  const hash = [...label].reduce((h, c) => h + c.charCodeAt(0), 0);
  return (
    <span className={`${dim} ${COLORS[hash % COLORS.length]} inline-flex shrink-0 items-center justify-center rounded-full font-semibold`}>
      {initials(label)}
    </span>
  );
}
