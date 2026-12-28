// Fills in the notes to Apple's reviewer (app/store/review-notes.txt) and marks sign-in as required.
// The test account's password and the contact details are typed by hand in App Store Connect. Without WRITE=1 it only looks.
// The log is public, so it says whether a field is filled in, not what it says.
import { readFileSync } from "node:fs";
import { api, draftVersion, link } from "./asc.mjs";

const version = await draftVersion();
const build = (await api(`appStoreVersions/${version.id}/build`)).data;
console.log(build ? `Build chosen: ${build.attributes.version} (${build.attributes.processingState})` : "No build chosen");

const read = async () => (await api(`appStoreVersions/${version.id}/appStoreReviewDetail`)).data;
const FIELDS = ["contactFirstName", "contactLastName", "contactPhone", "contactEmail", "demoAccountName", "demoAccountPassword", "notes"];
const show = (d) => console.log("Review information: " + (d ? `sign-in required ${d.attributes.demoAccountRequired}, ` + FIELDS.map((k) => `${k} ${d.attributes[k] ? "filled in" : "empty"}`).join(", ") : "not started"));
const detail = await read().catch((err) => { if (/: 404 /.test(err.message)) return null; throw err; });
show(detail);
if (process.env.WRITE !== "1") process.exit(0);

const notes = readFileSync("store/review-notes.txt", "utf8").trim();
if (process.env.REPLACE !== "1" && detail?.attributes.notes && detail.attributes.notes.trim() !== notes) throw new Error("There are other notes already. Nothing was changed.");
const save = (attributes) => detail
  ? api(`appStoreReviewDetails/${detail.id}`, "PATCH", { data: { type: "appStoreReviewDetails", id: detail.id, attributes } })
  : api("appStoreReviewDetails", "POST", { data: { type: "appStoreReviewDetails", attributes, relationships: { appStoreVersion: link("appStoreVersions", version.id) } } });
await save({ notes, demoAccountRequired: true });
show(await read());
