// Keeps the app itself available offline. Only this site's own files are ever
// stored: Mapbox requests carry the user's token and are left alone.
const CACHE = "pace-notes-shell-v2";

self.addEventListener("install", (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE);
      await cache.addAll(["./", "./manifest.webmanifest", "./icons/pacenotes-icon.svg"]);
      const files = await (await fetch("./shell.json", { cache: "no-cache" })).json();
      await cache.addAll(files);
      await self.skipWaiting();
    })(),
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) {
        if (name.startsWith("pace-notes-") && name !== CACHE) await caches.delete(name);
      }
      await self.clients.claim();
    })(),
  );
});

const PATIENCE = 4_000; // ms; mountain roads have signal that is worse than none

// Network first, so an update never mixes old and new modules.
self.addEventListener("fetch", (event) => {
  const { request } = event;
  const url = new URL(request.url);
  if (request.method !== "GET" || url.origin !== self.location.origin) return;
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      const stored = await cache.match(request, { ignoreSearch: true });
      const patience = stored ? { signal: AbortSignal.timeout(PATIENCE) } : {};
      try {
        const response = await fetch(request, patience);
        if (response.ok) event.waitUntil(cache.put(request, response.clone()));
        return response;
      } catch {
        return stored ?? Response.error();
      }
    })(),
  );
});
