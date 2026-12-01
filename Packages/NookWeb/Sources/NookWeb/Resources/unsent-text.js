// Nook Unsent Text (only scripts that begin "// Nook" reach every web view)
// FORK: tells Vega a page holds writing not yet sent, so a background tab with it is not unloaded. Only multi-line
// boxes and editors count (a mail, a comment, a document), not search or sign-in fields. Runs in its own world and
// sends nothing but yes or no.
(() => {
  const frame = Math.random().toString(36).slice(2);
  const written = new Set();
  let told = false;

  const text = (box) => ((box.tagName === 'TEXTAREA' ? box.value : box.textContent) || '').trim();

  const report = () => {
    for (const box of written) if (!box.isConnected || !text(box)) written.delete(box);
    const dirty = written.size > 0;
    if (dirty === told) return;
    told = dirty;
    webkit.messageHandlers.vegaUnsentText.postMessage({ frame, dirty });
  };

  addEventListener('input', (event) => {
    const box = event.composedPath()[0];
    if (!event.isTrusted || !box || !(box.isContentEditable || box.tagName === 'TEXTAREA')) return;
    written.add(box);
    report();
  }, true);

  // A page that empties or removes the box after sending says nothing, so look again after what usually sends.
  for (const type of ['submit', 'click', 'keyup']) {
    addEventListener(type, () => { if (written.size) setTimeout(report, 500); }, true);
  }
  addEventListener('pagehide', () => { written.clear(); report(); });
})();
