// Countries (Sweden only) and content rights, each only when nothing is chosen yet, and a last look at what Apple still wants.
// Without FINISH=1 it only looks. Problems are written in the log and don't fail the run.
import { api, draftVersion, findApp, link } from "./asc.mjs";

const app = await findApp(), version = await draftVersion();
const try404 = (p) => p.catch((err) => { if (/: 404 /.test(err.message)) return { data: null }; throw err; });
const step = async (name, fn) => { try { console.log(`${name}: ${await fn()}`); } catch (err) { console.log(`${name}: FAILED ${err.message}`); } };
const write = process.env.FINISH === "1";

async function countries() {
  const { data } = await try404(api(`apps/${app.id}/appAvailabilityV2`));
  if (!data) return null;
  const all = (await api(`v2/appAvailabilities/${data.id}/territoryAvailabilities?limit=200&include=territory`)).data.filter((t) => t.attributes.available);
  return `${all.length} chosen (${all.slice(0, 5).map((t) => t.relationships.territory.data.id).join(", ")}), new countries ${data.attributes.availableInNewTerritories}`;
}
await step("Countries", async () => {
  const now = await countries();
  if (now || !write) return now || "not chosen";
  // Apple wants every country in the list, also those where the app isn't sold.
  const list = (await api("territories?limit=200")).data.map(({ id }) => ({ type: "territoryAvailabilities", id: "${" + id + "}", attributes: { available: id === "SWE", preOrderEnabled: false }, relationships: { territory: link("territories", id) } }));
  await api("v2/appAvailabilities", "POST", { data: { type: "appAvailabilities", attributes: { availableInNewTerritories: false }, relationships: { app: link("apps", app.id), territoryAvailabilities: { data: list.map(({ type, id }) => ({ type, id })) } } }, included: list });
  return "saved, " + (await countries());
});
// The app shows OpenStreetMap maps, which may be used with credit.
await step("Content rights", async () => {
  const now = app.attributes.contentRightsDeclaration;
  if (now || !write) return now || "not answered";
  return "saved, " + (await api(`apps/${app.id}`, "PATCH", { data: { type: "apps", id: app.id, attributes: { contentRightsDeclaration: "USES_THIRD_PARTY_CONTENT" } } })).data.attributes.contentRightsDeclaration;
});
await step("Version", async () => { const v = (await api(`appStoreVersions/${version.id}`)).data.attributes; return `copyright ${v.copyright ? "filled in" : "empty"}, release ${v.releaseType}, state ${v.appVersionState || v.appStoreState}`; });
await step("Build", async () => { const b = (await api(`appStoreVersions/${version.id}/build`)).data?.attributes; return b ? `${b.version}, ${b.processingState}, expired ${b.expired}, non-exempt encryption ${b.usesNonExemptEncryption}` : "not chosen"; });
