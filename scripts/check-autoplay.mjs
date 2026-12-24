// Runs the script behind a site's Auto-Play choice in Chromium.   node scripts/check-autoplay.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Packages/NookWeb/Sources/NookWeb/PageSession+PageRules.swift', import.meta.url), 'utf8');
const source = swift.match(/static func autoplayScript[\s\S]*?return """\n([\s\S]*?)\n\s*"""/)[1];

const run = (never) => {
  const page = { touched: false, heard: {} };
  class HTMLMediaElement {
    paused = true; volume = 1;
    constructor(muted) { this.muted = muted; }
    play() { this.paused = false; return Promise.resolve(); }
    pause() { this.paused = true; }
  }
  new Function('HTMLMediaElement', 'navigator', 'document', 'DOMException', source.replace('\\(choice == .never)', never))(
    HTMLMediaElement, { userActivation: { get hasBeenActive() { return page.touched; } } },
    { addEventListener: (type, handler) => { page.heard[type] = handler; } }, class extends Error {});
  return Object.assign(page, { video: (muted) => new HTMLMediaElement(muted) });
};
const plays = async (video) => { await video.play().catch(() => {}); return !video.paused; };

const sound = run(false);
assert.equal(await plays(sound.video(true)), true, 'Stop Media with Sound lets muted video start');
assert.equal(await plays(sound.video(false)), false, 'and stops one with sound');
const video = sound.video(true);
await video.play(); video.muted = false; sound.heard.volumechange({ target: video });
assert.equal(video.paused, true, 'also one that turns its sound on later');
sound.touched = true;
assert.equal(await plays(sound.video(false)), true, 'until the person touches the page');

const never = run(true), started = never.video(true);
assert.equal(await plays(never.video(true)), false, 'Never stops muted video too');
started.paused = false; never.heard.play({ target: started });
assert.equal(started.paused, true, 'and one the page started by its autoplay attribute');
console.log('ok');
