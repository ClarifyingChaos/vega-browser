// Runs the frame-video page script against a stand-in frame.   node scripts/check-frame-video.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const source = readFileSync(new URL('../Packages/NookWeb/Sources/NookWeb/Resources/frame-video.js', import.meta.url), 'utf8');
assert.ok(source.startsWith('// Nook'), 'a script without this start never reaches a tab');

const run = (isTop) => {
  const listeners = {}, sent = [], videos = [], window = {};
  window.top = isTop ? window : {};
  new Function('window', 'document', 'addEventListener', 'webkit', source)(
    window,
    { querySelectorAll: () => videos },
    (type, handler) => { listeners[type] = handler; },
    { messageHandlers: { vegaFrameVideo: { postMessage: ({ playing, pip }) => sent.push(pip === undefined ? playing : [playing, pip]) } } });
  return { listeners, sent, videos };
};

assert.deepEqual(Object.keys(run(true).listeners), [], 'the page itself is left to its own detection');

const { listeners, sent, videos } = run(false);
const video = { paused: false, ended: false, readyState: 4, muted: true, volume: 1, loop: false, videoWidth: 640, videoHeight: 360 };
videos.push(video);
listeners.play(); video.muted = false; video.loop = true; listeners.volumechange();
video.loop = false; video.videoHeight = 1136; listeners.playing();
assert.deepEqual(sent, [], 'muted, looping and portrait video do not count');
video.videoHeight = 360; listeners.playing(); listeners.playing();
assert.deepEqual(sent, [true], 'a watched video is told once');
listeners.webkitpresentationmodechanged({ target: { webkitPresentationMode: 'picture-in-picture' } });
video.paused = true; listeners.pause();
listeners.pagehide();
assert.deepEqual(sent, [true, [true, true], false], 'picture-in-picture and pausing are told, leaving adds nothing');
console.log('frame video: all checks passed');
