// Online-only application: never cache authentication, API responses or user records.
self.addEventListener("install",event=>event.waitUntil(self.skipWaiting()));
self.addEventListener("activate",event=>event.waitUntil(self.clients.claim()));
self.addEventListener("fetch",event=>{
  const req=event.request;
  if(req.method!=="GET"||req.mode!=="navigate"||new URL(req.url).origin!==self.location.origin)return;
  event.respondWith(fetch(req,{cache:"no-store"}).catch(()=>new Response('<!doctype html><html lang="id"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>BDG — Offline</title><body style="font-family:system-ui;padding:24px"><h1>Bali Driver &amp; Guide</h1><p>Koneksi internet diperlukan untuk mengakses aplikasi dengan aman.</p><button onclick="location.reload()">Coba lagi</button></body></html>',{headers:{"Content-Type":"text/html; charset=utf-8","Cache-Control":"no-store"}})));
});