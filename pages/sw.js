// Lirafotboll service worker: shows push notifications and opens the right page when one is tapped.
// It does no caching, so the site always loads fresh from GitHub Pages.
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (e) => e.waitUntil(self.clients.claim()));

self.addEventListener("push", (e) => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch { d = { body: e.data ? e.data.text() : "" }; }
  const base = self.registration.scope;
  e.waitUntil(self.registration.showNotification((d.title || "Lirafotboll").replace("Lirakorpen", "Lirafotboll"), {
    body: d.body || "",
    icon: base + "icon-192.png",
    badge: base + "badge-72.png",
    tag: d.tag || undefined,
    data: { url: base + (d.link || "") },
  }));
});

self.addEventListener("notificationclick", (e) => {
  e.notification.close();
  const url = e.notification.data?.url || self.registration.scope;
  e.waitUntil((async () => {
    const all = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    for (const c of all) if (c.url.startsWith(self.registration.scope)) { await c.focus(); return c.navigate(url); }
    return self.clients.openWindow(url);
  })());
});
