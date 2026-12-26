"use client";

import { useActionState, useState } from "react";
import { createGame } from "@/app/actions";
import { useLang } from "@/components/LangProvider";

function nextWeekdayDate() {
  const d = new Date(Date.now() + 2 * 86_400_000);
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Stockholm" }).format(d);
}

export function GameForm({ defaultSwish }: { defaultSwish: string }) {
  const { t } = useLang();
  const [state, action, pending] = useActionState(createGame, null);
  const [capacity, setCapacity] = useState(14);
  const [pitchCost, setPitchCost] = useState(1200);
  const [price, setPrice] = useState(Math.ceil(1200 / 14));
  const [priceTouched, setPriceTouched] = useState(false);

  const suggest = (cost: number, cap: number) => {
    if (!priceTouched && cap > 0) setPrice(Math.ceil(cost / cap));
  };

  return (
    <form action={action} className="mt-5 grid grid-cols-1 gap-4 sm:grid-cols-2">
      <label className="field sm:col-span-2">
        {t.fTitle}
        <input name="title" required maxLength={80} placeholder={t.fTitlePh} className="input" />
      </label>
      <label className="field">
        {t.fVenue}
        <input name="venue" required maxLength={120} placeholder={t.fVenuePh} className="input" />
      </label>
      <label className="field">
        {t.fAddress}
        <input name="address" maxLength={200} className="input" />
      </label>
      <label className="field">
        {t.fDate}
        <input name="date" type="date" required defaultValue={nextWeekdayDate()} className="input" />
      </label>
      <div className="grid grid-cols-2 gap-3">
        <label className="field">
          {t.fTime}
          <input name="time" type="time" required defaultValue="19:00" className="input" />
        </label>
        <label className="field">
          {t.fDuration}
          <input name="duration_min" type="number" min={15} max={300} step={15} defaultValue={60} className="input" />
        </label>
      </div>

      <div className="grid grid-cols-3 gap-3 sm:col-span-2">
        <label className="field">
          {t.fFormat}
          <select name="format" defaultValue="7v7" className="input">
            {Object.entries(t.formats).map(([v, l]) => (
              <option key={v} value={v}>
                {l}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          {t.fSurface}
          <select name="surface" defaultValue="turf" className="input">
            {Object.entries(t.surfaces).map(([v, l]) => (
              <option key={v} value={v}>
                {l}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          {t.fLevel}
          <select name="level" defaultValue="mixed" className="input">
            {Object.entries(t.levels).map(([v, l]) => (
              <option key={v} value={v}>
                {l}
              </option>
            ))}
          </select>
        </label>
      </div>

      <div className="grid grid-cols-3 gap-3 sm:col-span-2">
        <label className="field">
          {t.fCapacity}
          <input
            name="capacity"
            type="number"
            min={2}
            max={40}
            required
            value={capacity}
            onChange={(e) => {
              const v = Number(e.target.value);
              setCapacity(v);
              suggest(pitchCost, v);
            }}
            className="input"
          />
        </label>
        <label className="field">
          {t.fPitchCost}
          <input
            name="pitch_cost_sek"
            type="number"
            min={0}
            required
            value={pitchCost}
            onChange={(e) => {
              const v = Number(e.target.value);
              setPitchCost(v);
              suggest(v, capacity);
            }}
            className="input"
          />
        </label>
        <label className="field">
          {t.fPrice}
          <input
            name="price_sek"
            type="number"
            min={0}
            required
            value={price}
            onChange={(e) => {
              setPrice(Number(e.target.value));
              setPriceTouched(true);
            }}
            className="input"
          />
        </label>
        <p className="hint col-span-3 -mt-2">{t.fPriceHint}</p>
      </div>

      <label className="field">
        {t.fSwish}
        <input
          name="swish_number"
          inputMode="tel"
          defaultValue={defaultSwish}
          placeholder="070 123 45 67"
          className="input"
        />
        <span className="hint">{t.fSwishHint}</span>
      </label>
      <label className="field">
        {t.fFreeCancel}
        <input name="free_cancel_hours" type="number" min={0} max={168} defaultValue={24} className="input" />
      </label>

      <label className="field sm:col-span-2">
        {t.fNotes}
        <textarea name="notes" rows={3} maxLength={2000} placeholder={t.fNotesPh} className="input" />
      </label>

      <fieldset className="field sm:col-span-2">
        <legend className="mb-1.5">{t.fVisibility}</legend>
        <div className="flex flex-wrap gap-4 font-normal">
          <label className="flex items-center gap-2">
            <input type="radio" name="visibility" value="unlisted" defaultChecked className="accent-pitch-600" />
            {t.fUnlisted}
          </label>
          <label className="flex items-center gap-2">
            <input type="radio" name="visibility" value="public" className="accent-pitch-600" />
            {t.fPublic}
          </label>
        </div>
      </fieldset>

      <label className="flex items-center gap-2 text-sm sm:col-span-2">
        <input type="checkbox" name="join_self" defaultChecked className="size-4 accent-pitch-600" />
        {t.fJoinSelf}
      </label>

      {state && !state.ok && <p className="text-sm text-red-700 sm:col-span-2">{t.errors[state.error]}</p>}

      <button type="submit" disabled={pending} className="btn-primary py-3 text-base sm:col-span-2">
        {pending ? t.fSaving : t.fCreate}
      </button>
    </form>
  );
}
