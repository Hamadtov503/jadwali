// يحفظ الصفحة ليعمل جدولي بلا إنترنت؛ يحدّثها من الشبكة كلما توفرت.
const CACHE = "jadwali-web";
const FILES = ["./", "index.html", "manifest.webmanifest", "logo.png", "icon-180.png", "icon-192.png", "icon-512.png", "ArefRuqaa-Bold.ttf"];
self.addEventListener("install", e => { self.skipWaiting(); e.waitUntil(caches.open(CACHE).then(c => c.addAll(FILES))); });
self.addEventListener("activate", e => e.waitUntil(self.clients.claim()));
self.addEventListener("fetch", e => {
  if (e.request.method !== "GET") return;
  e.respondWith(fetch(e.request).then(r => {
    const copy = r.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); return r;
  }).catch(() => caches.match(e.request)));
});
