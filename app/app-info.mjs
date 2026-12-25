// Shows the general app information: name, subtitle, categories, age rating, price and countries.
import { api, findApp, EDITABLE } from "./asc.mjs";

const app = await findApp();
const try404 = (p) => p.catch((err) => { if (/: 404 /.test(err.message)) return { data: null }; throw err; });
const infos = (await api(`apps/${app.id}/appInfos`)).data;
const info = infos.find((i) => EDITABLE.includes(i.attributes.state || i.attributes.appStoreState)) || infos[0];
console.log(`App information: ${info.attributes.state || info.attributes.appStoreState}`);
for (const l of (await api(`appInfos/${info.id}/appInfoLocalizations`)).data) console.log(`Info ${l.attributes.locale}: name ${l.attributes.name}, subtitle ${l.attributes.subtitle || "empty"}, privacy policy ${l.attributes.privacyPolicyUrl || "empty"}`);
for (const k of ["primaryCategory", "secondaryCategory"]) console.log(`${k}: ${(await try404(api(`appInfos/${info.id}/${k}`))).data?.id || "empty"}`);
const age = (await try404(api(`appInfos/${info.id}/ageRatingDeclaration`))).data;
console.log("Age rating: " + JSON.stringify(age?.attributes));
console.log("Content rights: " + app.attributes.contentRightsDeclaration);
const price = (await try404(api(`apps/${app.id}/appPriceSchedule`))).data;
console.log("Price: " + (price ? "schedule exists" : "not set"));
if (price) for (const m of (await api(`appPriceSchedules/${price.id}/manualPrices?include=appPricePoint,territory`)).included || []) console.log(`Price detail: ${m.type} ${m.id.slice(0, 12)} ${m.attributes?.customerPrice ?? m.attributes?.currency ?? ""}`);
const av = await try404(api(`apps/${app.id}/appAvailabilityV2`));
console.log("Countries: " + (av.data ? `chosen, new countries ${av.data.attributes.availableInNewTerritories}` : "not set"));
