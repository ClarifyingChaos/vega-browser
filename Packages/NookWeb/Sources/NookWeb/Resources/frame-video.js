// Nook Frame Video (only scripts that begin "// Nook" reach every web view)
// FORK: tells Vega about a video playing in one of a page's frames, as embedded players do, so picture-in-picture
// can start there: the page's own scripts cannot see into a frame. Runs in its own world, only in frames, and sends
// nothing but yes or no. A video counts as the automatic rules count it: with sound, not looping, not portrait.
// shortcut: a video in a frame's shadow root raises no event here; walk the roots if a player needs it.
(() => {
  if (window === window.top) return;
  const frame = Math.random().toString(36).slice(2);
  let told = false;

  const watched = (v) => !v.paused && !v.ended && v.readyState >= 2 && !v.muted && v.volume > 0 && !v.loop
    && v.videoHeight <= v.videoWidth;

  const post = (playing, extra) => webkit.messageHandlers.vegaFrameVideo.postMessage({ frame, playing, ...extra });

  const report = () => {
    const playing = [...document.querySelectorAll('video')].some(watched);
    if (playing === told) return;
    told = playing;
    post(playing);
  };

  for (const type of ['play', 'playing', 'pause', 'ended', 'emptied', 'volumechange', 'loadeddata']) {
    addEventListener(type, report, true);
  }
  // Kept so the page is not unloaded under its floating video.
  addEventListener('webkitpresentationmodechanged', (event) => {
    post(told, { pip: event.target.webkitPresentationMode === 'picture-in-picture' });
  }, true);
  addEventListener('pagehide', () => { if (told) { told = false; post(false); } });
})();
