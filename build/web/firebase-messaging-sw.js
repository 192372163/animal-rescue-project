self.addEventListener('push', (event) => {
  if (!event.data) return;

  let payload;
  try {
    payload = event.data.json();
  } catch {
    payload = { notification: { body: event.data.text() } };
  }

  const notification = payload.notification || payload.data || {};
  const title = notification.title || 'PawSOS notification';
  const options = {
    body: notification.body || '',
    icon: '/icons/Icon-192.png',
    data: { url: payload.fcmOptions?.link || '/' },
  };
  event.waitUntil(self.registration.showNotification(title, options));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const url = event.notification.data?.url || '/';
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clients) => {
      const existing = clients.find((client) => client.url === url);
      return existing ? existing.focus() : self.clients.openWindow(url);
    }),
  );
});
