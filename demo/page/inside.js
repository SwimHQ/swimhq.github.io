// Loaded first inside the demo's copy of the app (see build.mjs). It sends
// the app's requests to the demo database in the page around it, and keeps
// the demo apart from a real SwimHQ login in the same browser.
(function () {
  const demo = window.parent !== window && window.parent.swimhqDemo;
  if (!demo) {
    // Opened by itself: go to the demo's start page.
    window.location.replace(new URL('../', document.baseURI).href);
    window.stop();
    return;
  }
  demo.setClock(window);

  // Settings and the pretend login live in the page, not in the browser's
  // storage, which the real app uses.
  const kept = demo.storage;
  const storage = {
    getItem: (k) => (kept.has(String(k)) ? kept.get(String(k)) : null),
    setItem: (k, v) => void kept.set(String(k), String(v)),
    removeItem: (k) => void kept.delete(String(k)),
    clear: () => kept.clear(),
    key: (i) => [...kept.keys()][i] ?? null,
    get length() { return kept.size; },
  };
  Object.defineProperty(window, 'localStorage', { value: storage });
  // Logging in or out in another tab has nothing to do with this one.
  window.BroadcastChannel = class {
    postMessage() {} close() {} addEventListener() {} removeEventListener() {}
  };

  const realFetch = window.fetch.bind(window);
  window.fetch = async function (input, init) {
    const url = typeof input === 'string' ? input : input.url ?? String(input);
    if (!url.startsWith(demo.address)) return realFetch(input, init);
    const r = new Request(input, init);
    const bytes = new Uint8Array(await r.arrayBuffer());
    const isText = /json|text/.test(r.headers.get('content-type') ?? 'json');
    const res = await demo.request({
      method: r.method, url, headers: Object.fromEntries(r.headers),
      body: isText ? new TextDecoder().decode(bytes) : '', bytes,
    });
    return new Response(res.body, { status: res.status, headers: res.headers });
  };

  // Files uploaded to a meet during the demo open from memory.
  const realOpen = window.open.bind(window);
  window.open = function (url, target, features) {
    const m = String(url).startsWith(demo.address) && String(url).match(/\/object\/sign\/([^?]+)/);
    if (!m) return realOpen(url, target, features);
    const tab = realOpen('', '_blank');
    demo.file(decodeURIComponent(m[1])).then((f) => {
      if (f && tab) tab.location = URL.createObjectURL(new Blob([f.bytes], { type: f.type }));
      else if (tab) tab.close();
    });
    return tab;
  };
})();
