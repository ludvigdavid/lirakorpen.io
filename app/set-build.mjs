// Puts the newest processed build of the wanted version (VERSION, else the one in pages/version.json) on the App Store page, and gives the page that version number.
// Changes nothing once the app is sent for review. Never submits anything. Problems are written in the log and don't fail the run.
import { readFileSync } from "node:fs";
import { api, draftVersion, findApp, link } from "./asc.mjs";

const wanted = process.env.VERSION || JSON.parse(readFileSync("../pages/version.json", "utf8")).version;
try {
  const app = await findApp();
  const active = (await api(`reviewSubmissions?filter[app]=${app.id}`)).data.map((s) => s.attributes.state).filter((s) => s !== "COMPLETE");
  if (active.length) throw new Error(`there is a submission (${active.join(", ")}), nothing changed`);
  const version = await draftVersion();
  const builds = (await api(`builds?filter[app]=${app.id}&filter[preReleaseVersion.version]=${wanted}&limit=50`)).data;
  for (const b of builds) console.log(`Build ${b.attributes.version} of ${wanted}: ${b.attributes.processingState}`);
  const build = builds.filter((b) => b.attributes.processingState === "VALID" && !b.attributes.expired).sort((a, b) => b.attributes.version - a.attributes.version)[0];
  if (!build) throw new Error(`no processed build of ${wanted} yet, nothing changed`);
  // The number first: Apple refuses a build whose version differs from the page.
  if (version.attributes.versionString !== wanted) await api(`appStoreVersions/${version.id}`, "PATCH", { data: { type: "appStoreVersions", id: version.id, attributes: { versionString: wanted } } });
  await api(`appStoreVersions/${version.id}/relationships/build`, "PATCH", link("builds", build.id));
  console.log(`Set build: saved, version ${wanted} with build ${build.attributes.version}`);
} catch (err) { console.log(`Set build: FAILED ${err.message}`); }
