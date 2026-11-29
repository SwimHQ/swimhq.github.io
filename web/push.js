// Turns phone/browser notifications on and off for SwimHQ. Used by
// lib/notifications/push_web.dart. The notifications worker is
// push_sw.js, kept in its own "push/" area so it never gets in the way of
// the app itself.
(function () {
  function workerUrl() { return new URL('push_sw.js', document.baseURI).href; }
  function scope() { return new URL('push/', document.baseURI).href; }

  function supported() {
    return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  }
  function isIos() {
    return /iPad|iPhone|iPod/.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }
  function onHomeScreen() {
    return window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  }

  // The push key comes as base64url text; the browser wants bytes.
  function keyBytes(text) {
    var padded = text + '='.repeat((4 - (text.length % 4)) % 4);
    var raw = atob(padded.replace(/-/g, '+').replace(/_/g, '/'));
    var bytes = new Uint8Array(raw.length);
    for (var i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
    return bytes;
  }
  function sameKey(sub, text) {
    var have = sub.options && sub.options.applicationServerKey;
    if (!have) return true;
    var a = new Uint8Array(have), b = keyBytes(text);
    if (a.length !== b.length) return false;
    for (var i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
    return true;
  }

  function whenActive(reg) {
    return new Promise(function (resolve) {
      if (reg.active) return resolve(reg);
      var worker = reg.installing || reg.waiting;
      if (!worker) return resolve(reg);
      worker.addEventListener('statechange', function () {
        if (worker.state === 'activated') resolve(reg);
      });
    });
  }
  async function registration(create) {
    var reg = await navigator.serviceWorker.getRegistration(scope());
    if (!reg && create) reg = await navigator.serviceWorker.register(workerUrl(), { scope: scope() });
    return reg ? whenActive(reg) : null;
  }
  function asText(sub) {
    if (!sub) return null;
    var json = sub.toJSON();
    return JSON.stringify({
      endpoint: json.endpoint,
      p256dh: json.keys && json.keys.p256dh,
      auth: json.keys && json.keys.auth,
      userAgent: navigator.userAgent,
    });
  }

  // Messages from the worker: a notification arrived, refresh the bell.
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('message', function (event) {
      var type = event.data && event.data.type;
      if (type && window.swimhqPushListener) window.swimhqPushListener(type);
    });
  }

  window.swimhqPush = {
    // 'granted', 'denied', 'default' (not asked yet), 'unsupported', or
    // 'ios-home-screen' (an iPhone/iPad where SwimHQ must first be added
    // to the Home Screen).
    status: function () {
      if (!supported()) return isIos() && !onHomeScreen() ? 'ios-home-screen' : 'unsupported';
      return Notification.permission;
    },
    // This device's saved subscription (as JSON text), or null.
    current: async function () {
      if (!supported()) return null;
      var reg = await registration(false);
      return reg ? asText(await reg.pushManager.getSubscription()) : null;
    },
    // Asks for permission and subscribes. Returns JSON text, or null if
    // the person said no.
    turnOn: async function (publicKey) {
      // Asked first, straight from the tap: iPhones insist on that.
      var answer = await Notification.requestPermission();
      if (answer !== 'granted') return null;
      var reg = await registration(true);
      var sub = await reg.pushManager.getSubscription();
      if (sub && !sameKey(sub, publicKey)) {
        await sub.unsubscribe();
        sub = null;
      }
      if (!sub) {
        sub = await reg.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: keyBytes(publicKey),
        });
      }
      return asText(sub);
    },
    // Unsubscribes this device. Returns the old address, or null.
    turnOff: async function () {
      if (!supported()) return null;
      var reg = await registration(false);
      var sub = reg && await reg.pushManager.getSubscription();
      if (!sub) return null;
      var endpoint = sub.endpoint;
      await sub.unsubscribe();
      return endpoint;
    },
  };
})();
