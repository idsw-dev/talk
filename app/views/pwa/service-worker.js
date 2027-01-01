// Cache only this fixed public shell. Never store inbox, authentication, or attachment responses.
const PUBLIC_CACHE = "idsw-talk-public-v1"
const PUBLIC_FILES = ["/offline.html", "/icons/icon-192.png", "/icons/icon-512.png", "/icons/maskable-512.png", "/icons/apple-touch-icon.png"]

self.addEventListener("install", event => {
  event.waitUntil(caches.open(PUBLIC_CACHE).then(cache => cache.addAll(PUBLIC_FILES)))
  self.skipWaiting()
})

self.addEventListener("activate", event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(key => key.startsWith("idsw-talk-public-") && key !== PUBLIC_CACHE).map(key => caches.delete(key)))).then(() => self.clients.claim()))
})

self.addEventListener("fetch", event => {
  const url = new URL(event.request.url)
  if (event.request.method !== "GET" || url.origin !== self.location.origin) return
  if (PUBLIC_FILES.includes(url.pathname) && !url.search) {
    event.respondWith(caches.open(PUBLIC_CACHE).then(async cache => await cache.match(url.pathname) || fetch(event.request)))
    return
  }
  if (event.request.mode !== "navigate") return
  event.respondWith(fetch(event.request).catch(async () => {
    const cache = await caches.open(PUBLIC_CACHE)
    return await cache.match("/offline.html") || new Response("Reconnect to open IDSW Talk.", { status: 503, headers: { "Content-Type": "text/plain" } })
  }))
})
self.addEventListener("push", event => {
  let message = {}
  try { message = event.data?.json() || {} } catch { /* Keep the alert generic. */ }
  const path = /^\/organizer\/incoming_emails\/\d+$/.test(message.path) ? message.path : "/organizer/incoming_emails"
  event.waitUntil(self.registration.showNotification("New organizer email", {
    body: "Open IDSW Talk to read it.", icon: "/icons/icon-192.png", badge: "/icons/icon-192.png",
    tag: message.tag || "organizer-inbox", data: { path }
  }))
})

self.addEventListener("notificationclick", event => {
  event.notification.close()
  const path = event.notification.data?.path || "/organizer/incoming_emails"
  const target = new URL(path, self.location.origin)
  if (target.origin !== self.location.origin || !target.pathname.startsWith("/organizer/incoming_emails")) return
  event.waitUntil(clients.matchAll({ type: "window", includeUncontrolled: true }).then(async windows => {
    for (const client of windows) {
      if (new URL(client.url).origin === self.location.origin && "focus" in client) {
        await client.navigate(target.href)
        return client.focus()
      }
    }
    return clients.openWindow(target.href)
  }))
})
