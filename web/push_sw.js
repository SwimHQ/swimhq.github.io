// SwimHQ notifications worker. Shows a notification when one arrives
// (even when SwimHQ is closed) and opens SwimHQ when it is tapped.
// It only handles notifications; it never caches the app.

self.addEventListener('install', function () {
  self.skipWaiting();
});

self.addEventListener('activate', function (event) {
  event.waitUntil(self.clients.claim());
});

var appUrl = new URL('./', self.location).href;

self.addEventListener('push', function (event) {
  var data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (e) {
    data = { body: event.data ? event.data.text() : '' };
  }
  event.waitUntil(Promise.all([
    self.registration.showNotification(data.title || 'SwimHQ', {
      body: data.body || '',
      tag: data.tag,
      icon: new URL('icons/Icon-192.png', appUrl).href,
      badge: new URL('icons/Icon-192.png', appUrl).href,
      data: { url: data.url || appUrl },
    }),
    // Tells an open SwimHQ tab to update its bell.
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (tabs) {
      tabs.forEach(function (tab) { tab.postMessage({ type: 'swimhq-notification' }); });
    }),
  ]));
});

self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  var url = (event.notification.data && event.notification.data.url) || appUrl;
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function (tabs) {
      for (var i = 0; i < tabs.length; i++) {
        if (tabs[i].url.indexOf(url) === 0 && 'focus' in tabs[i]) {
          return tabs[i].focus();
        }
      }
      return self.clients.openWindow(url);
    })
  );
});
