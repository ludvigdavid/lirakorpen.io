// The general app information: subtitle, privacy policy, categories, age rating and a free price. Without INFO=1 it only looks.
// App privacy, the EU trader question, content rights and countries are answered by hand in App Store Connect.
import { api, findApp, link, EDITABLE } from "./asc.mjs";

const SUBTITLE = "Hitta match och samla laget", PRIVACY = "https://ludvigdavid.github.io/lirakorpen.io/privacy.html";
const CATEGORIES = { primaryCategory: "SPORTS", secondaryCategory: "SOCIAL_NETWORKING" };
// Players write to each other and create public games. There is no feed with likes or shares, and only pitches have a location.
const YES = ["messagingAndChat", "userGeneratedContent"];
const NO = ["advertising", "datingAndRelationships", "gambling", "healthOrWellnessTopics", "lootBox", "parentalControls", "ageAssurance", "socialMedia", "sharedLocation", "unrestrictedWebAccess"];
const NONE = ["alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons", "medicalOrTreatmentInformation", "profanityOrCrudeHumor",
  "sexualContentGraphicAndNudity", "sexualContentOrNudity", "horrorOrFearThemes", "matureOrSuggestiveThemes", "violenceCartoonOrFantasy", "violenceRealisticProlongedGraphicOrSadistic", "violenceRealistic"];

const app = await findApp();
const try404 = (p) => p.catch((err) => { if (/: 404 /.test(err.message)) return { data: null }; throw err; });
const infos = (await api(`apps/${app.id}/appInfos`)).data;
const info = infos.find((i) => EDITABLE.includes(i.attributes.state || i.attributes.appStoreState)) || infos[0];
console.log(`App information: ${info.attributes.state || info.attributes.appStoreState}`);
async function look() {
  for (const l of (await api(`appInfos/${info.id}/appInfoLocalizations`)).data) console.log(`Info ${l.attributes.locale}: name ${l.attributes.name}, subtitle ${l.attributes.subtitle || "empty"}, privacy policy ${l.attributes.privacyPolicyUrl || "empty"}`);
  for (const k of ["primaryCategory", "secondaryCategory"]) console.log(`${k}: ${(await try404(api(`appInfos/${info.id}/${k}`))).data?.id || "empty"}`);
  const age = (await try404(api(`appInfos/${info.id}/ageRatingDeclaration`))).data;
  const now = (await api(`appInfos/${info.id}`)).data.attributes;
  console.log("Age rating: " + JSON.stringify(age?.attributes) + ` gives ${now.appStoreAgeRating}`);
  console.log("Content rights: " + app.attributes.contentRightsDeclaration);
  const price = (await try404(api(`apps/${app.id}/appPriceSchedule`))).data;
  const prices = price && (await try404(api(`appPriceSchedules/${price.id}/manualPrices?include=appPricePoint`)));
  console.log("Price: " + ((prices?.included || []).map((x) => x.attributes.customerPrice).join(", ") || "not set"));
  const av = await try404(api(`apps/${app.id}/appAvailabilityV2`));
  console.log("Countries: " + (av.data ? `chosen, new countries ${av.data.attributes.availableInNewTerritories}` : "not set"));
  return !!prices?.data;
}
const hasPrice = await look();
if (process.env.INFO !== "1") process.exit(0);

// One part failing must not stop the others.
const step = async (name, fn) => { try { await fn(); console.log(`${name}: saved`); } catch (err) { console.log(`${name}: FAILED ${err.message}`); process.exitCode = 1; } };
const sv = (await api(`appInfos/${info.id}/appInfoLocalizations`)).data.find((l) => l.attributes.locale === "sv");
await step("Subtitle and privacy policy", () => api(`appInfoLocalizations/${sv.id}`, "PATCH", { data: { type: "appInfoLocalizations", id: sv.id, attributes: { subtitle: sv.attributes.subtitle || SUBTITLE, privacyPolicyUrl: sv.attributes.privacyPolicyUrl || PRIVACY } } }));
await step("Categories", () => api(`appInfos/${info.id}`, "PATCH", { data: { type: "appInfos", id: info.id, relationships: Object.fromEntries(Object.entries(CATEGORIES).map(([k, id]) => [k, link("appCategories", id)])) } }));
await step("Age rating", async () => {
  const age = (await api(`appInfos/${info.id}/ageRatingDeclaration`)).data;
  const attributes = Object.fromEntries([...YES.map((k) => [k, true]), ...NO.map((k) => [k, false]), ...NONE.map((k) => [k, "NONE"])]);
  await api(`ageRatingDeclarations/${age.id}`, "PATCH", { data: { type: "ageRatingDeclarations", id: age.id, attributes } });
});
if (!hasPrice) await step("Free", async () => {
  const points = (await api(`apps/${app.id}/appPricePoints?filter[territory]=SWE&limit=5`)).data, free = points.find((x) => Number(x.attributes.customerPrice) === 0);
  if (!free) throw new Error("No free price point");
  await api("appPriceSchedules", "POST", { data: { type: "appPriceSchedules", relationships: { app: link("apps", app.id), baseTerritory: link("territories", "SWE"), manualPrices: { data: [{ type: "appPrices", id: "${price}" }] } } },
    included: [{ type: "appPrices", id: "${price}", attributes: { startDate: null }, relationships: { appPricePoint: link("appPricePoints", free.id) } }] });
});
await look();
