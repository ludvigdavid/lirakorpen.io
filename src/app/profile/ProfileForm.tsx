"use client";

import { useActionState } from "react";
import { updateProfile } from "@/app/actions";
import { useLang } from "@/components/LangProvider";

export function ProfileForm({
  name,
  level,
  position,
  swish,
}: {
  name: string;
  level: number | null;
  position: string;
  swish: string;
}) {
  const { t } = useLang();
  const [state, action, pending] = useActionState(updateProfile, null);

  return (
    <form action={action} className="mt-5 flex flex-col gap-4">
      <label className="field">
        {t.pName}
        <input name="display_name" required maxLength={60} defaultValue={name} className="input" />
      </label>
      <div className="grid grid-cols-2 gap-3">
        <label className="field">
          {t.pLevel}
          <select name="level" defaultValue={level ?? ""} className="input">
            <option value="">–</option>
            {[1, 2, 3, 4, 5].map((n) => (
              <option key={n} value={n}>
                {n}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          {t.pPosition}
          <select name="position" defaultValue={position} className="input">
            <option value="">–</option>
            {Object.entries(t.positions).map(([v, l]) => (
              <option key={v} value={v}>
                {l}
              </option>
            ))}
          </select>
        </label>
      </div>
      <p className="hint -mt-2">{t.pLevelHint}</p>
      <label className="field">
        {t.pSwish}
        <input name="swish_number" inputMode="tel" defaultValue={swish} placeholder="070 123 45 67" className="input" />
      </label>
      {state && (state.ok ? (
        <p className="text-sm text-pitch-700">{t.pSaved}</p>
      ) : (
        <p className="text-sm text-red-700">{t.errors[state.error]}</p>
      ))}
      <button type="submit" disabled={pending} className="btn-primary">
        {t.pSave}
      </button>
    </form>
  );
}
