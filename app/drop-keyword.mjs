// Takes one search word (DROP_KEYWORD) off the App Store page. Changes nothing once the app is sent for review.
import { api, draftVersion, findApp } from "./asc.mjs";

const word = process.env.DROP_KEYWORD.trim().toLowerCase();
try {
  const app = await findApp();
  const active = (await api(`reviewSubmissions?filter[app]=${app.id}`)).data.map((s) => s.attributes.state).filter((s) => s !== "COMPLETE");
  if (active.length) throw new Error(`there is a submission (${active.join(", ")}), nothing changed`);
  const version = await draftVersion();
  for (const l of (await api(`appStoreVersions/${version.id}/appStoreVersionLocalizations`)).data) {
    const old = (l.attributes.keywords || "").split(",").map((k) => k.trim()).filter(Boolean), kept = old.filter((k) => k.toLowerCase() !== word);
    if (kept.length < old.length) await api(`appStoreVersionLocalizations/${l.id}`, "PATCH", { data: { type: "appStoreVersionLocalizations", id: l.id, attributes: { keywords: kept.join(",") } } });
    const now = (await api(`appStoreVersionLocalizations/${l.id}`)).data.attributes.keywords;
    console.log(`Search words (${l.attributes.locale}): ${kept.length < old.length ? `took away ${word}` : `${word} was not there`}, now ${now}`);
  }
} catch (err) { console.log(`Search words: FAILED ${err.message}`); }
