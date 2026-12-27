// Licensed under GPL-3.0. See LICENSE.
// Runs the page's Notification exactly as WebNotifications.swift ships it: node scripts/check-web-notifications.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const swift = readFileSync(new URL("../Packages/NookWeb/Sources/NookWeb/WebNotifications.swift", import.meta.url), "utf8");
const start = swift.indexOf("// Nook notifications");
const source = swift.slice(start, swift.indexOf('"""', start));

/** A page whose tab answers `state` for the site, and records what it was sent. */
function page(state, secure = true) {
    const sent = [];
    const port = { postMessage: (m) => { sent.push(m); return Promise.resolve(m.op === "show" ? state === "granted" : state); } };
    const window = { webkit: { messageHandlers: { vegaNotify: port } }, isSecureContext: secure, focus() {} };
    window.ServiceWorkerRegistration = function () {};
    const navigator = { permissions: { query: () => Promise.resolve({ state: "other" }) } };
    vm.runInNewContext(source, { window, navigator, EventTarget, Event, Promise, Map, String, TypeError, Object, ServiceWorkerRegistration: window.ServiceWorkerRegistration });
    return { window, sent, navigator };
}
const tick = () => new Promise((r) => setTimeout(r, 0));

// An insecure page gets nothing from Vega.
assert.equal(page("granted", false).window.Notification, undefined, "no Notification on an insecure page");

// The page learns the site's answer from the tab.
const allowed = page("granted");
await tick();
assert.equal(allowed.window.Notification.permission, "granted");
assert.equal((await allowed.navigator.permissions.query({ name: "notifications" })).state, "granted");

// What it sends is cut to size.
const n = new allowed.window.Notification("t".repeat(999), { body: "b".repeat(5000), tag: "g".repeat(500) });
const shown = allowed.sent.find((m) => m.op === "show");
assert.equal(shown.title.length, 256);
assert.equal(shown.body.length, 1024);
assert.equal(shown.tag.length, 128);

// A click reaches the notification it belongs to, and no other.
let clicks = 0;
n.onclick = () => clicks++;
allowed.window.__vegaNotifyEvent(shown.id, "click");
allowed.window.__vegaNotifyEvent(shown.id + 1, "click");
assert.equal(clicks, 1);

// Asking resolves with the person's answer and calls the old-style callback.
const asking = page("default");
await tick();
assert.equal(asking.window.Notification.permission, "default");
let called;
assert.equal(await asking.window.Notification.requestPermission((v) => (called = v)), "default");
await tick();
assert.equal(called, "default");
assert.equal((await asking.navigator.permissions.query({ name: "notifications" })).state, "prompt");

// A service worker's notification needs the answer first.
const blocked = page("denied");
await tick();
await assert.rejects(blocked.window.ServiceWorkerRegistration.prototype.showNotification("x"));

// A Chromium page: the same script, its port a queue the helper takes requests from (WebNotificationScript.chromiumSource).
const head = swift.slice(swift.indexOf('chromiumSource = """') + 'chromiumSource = """'.length);
// Vega's script for unsent writing is put in as the app does it.
const [, port, tells] = swift.match(/replacingOccurrences\(of: "(webkit[^"]+)", with: "([^"]+)"\)/);
const unsent = readFileSync(new URL("../Packages/NookWeb/Sources/NookWeb/Resources/unsent-text.js", import.meta.url), "utf8");
assert.ok(unsent.includes(port), "unsent-text.js no longer has the line WebNotifications.swift replaces");
const prefix = head.slice(0, head.indexOf('"""')).replace(/^\n/, "").replace("\\(unsentText)", () => unsent.replaceAll(port, tells));
const chromium = prefix + source.replaceAll("window.webkit.messageHandlers.vegaNotify", "vegaNotifyPort") + "\n})();\n";
{
    const keys = [], wheels = [], messages = [], inputs = [];
    const window = { isSecureContext: true, focus() {}, addEventListener: (type, f) => (type === "keydown" ? keys : type === "wheel" ? wheels : type === "message" ? messages : type === "input" ? inputs : []).push(f) };
    window.top = window;
    const navigator = { permissions: { query: () => Promise.resolve({ state: "other" }) } };
    // What plays: a page's media elements, told to Vega when it changes.
    const listeners = {};
    const document = { pictureInPictureElement: null, addEventListener: (type, f) => { listeners[type] = f; } };
    class HTMLMediaElement { play() {} }
    class HTMLVideoElement extends HTMLMediaElement {}
    class Element { constructor(style, scrollLeft = 0, scrollWidth = 300) { Object.assign(this, { style, scrollLeft, scrollWidth, clientWidth: 100 }); } }
    const context = { window, navigator, document, HTMLMediaElement, HTMLVideoElement, addEventListener: window.addEventListener, EventTarget, Event, Promise, Map, Set, String, TypeError, Object, JSON, setTimeout, Element, getComputedStyle: (n) => ({ overflowX: "visible", overscrollBehaviorX: "auto", direction: "ltr", ...n.style }) };
    context.globalThis = window;
    // A site's Install of a web app, whose event Chromium makes.
    const offers = [], heard = [];
    class BeforeInstallPromptEvent extends Event {
        constructor() { super("beforeinstallprompt"); }
        stopImmediatePropagation() { this.stopped = true; }
        initEvent() { this.stopped = false; }
    }
    const send = (e) => { for (const f of offers) if (!e.stopped) f(e); };
    window.addEventListener = ((add) => (type, f) => (type === "beforeinstallprompt" ? offers.push(f) : add(type, f)))(window.addEventListener);
    window.dispatchEvent = (e) => (e.type === "appinstalled" ? heard.push(e.type) : send(e));
    navigator.userActivation = { isActive: false };
    Object.assign(context, { BeforeInstallPromptEvent, WeakMap, DOMException });
    vm.runInNewContext(chromium, context);
    assert.equal(window.webkit, undefined, "no webkit object: sites must not take Chromium for Safari");
    // The helper's poll takes the first request (the state) and answers it.
    const first = JSON.parse(await window.__vegaNotifyNext());
    assert.deepEqual(first.msg, { op: "state" });
    window.__vegaNotifyReply(first.id, "granted");
    await tick();
    assert.equal(window.Notification.permission, "granted");
    // Install: offered only once Vega says the site is no app yet, asked only on a click, answered by Vega each time.
    window.addEventListener("beforeinstallprompt", (e) => heard.push(e));
    const answer = async (op, value) => { const ask = JSON.parse(await window.__vegaNotifyNext()); assert.deepEqual(ask.msg, { op }); window.__vegaNotifyReply(ask.id, value); await tick(); };
    send(new BeforeInstallPromptEvent()); await answer("installed", true);
    assert.equal(heard.length, 0, "an installed site is offered nothing");
    send(new BeforeInstallPromptEvent()); await answer("installed", false);
    const offer = heard.pop();
    await assert.rejects(offer.prompt(), { name: "NotAllowedError" });
    navigator.userActivation.isActive = true;
    offer.prompt(); offer.prompt();  // One question.
    await answer("install", false);
    assert.equal((await offer.userChoice).outcome, "dismissed");
    assert.deepEqual(heard, []);
    const asked = offer.prompt(); await answer("install", true);
    assert.equal((await asked).outcome, "accepted");
    assert.deepEqual(heard, ["appinstalled"]);
    // The page's own print goes to Vega, not to Chrome's hidden preview.
    window.print();
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "print" });
    const video = Object.assign(new HTMLVideoElement(), { isConnected: true, paused: false, ended: false, readyState: 4, muted: false, volume: 1 });
    listeners.play({ target: video });
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "media", playing: true, sound: true, video: true, picture: false });
    listeners.playing({ target: video });  // The same news is not sent again.
    video.muted = true;
    listeners.volumechange({ target: video });
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "media", playing: true, sound: false, video: true, picture: false });
    video.paused = true;
    listeners.pause({ target: video });
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "media", playing: false, sound: false, video: false, picture: false });
    // A zoom key: told once the page is done with it, and whether it used it. Other keys and made-up ones are not Vega's.
    const press = (key, more) => { const e = { key, isTrusted: true, metaKey: true, ctrlKey: false, altKey: false, ...more }; keys.forEach((f) => f(e)); return e; };
    press("a"); press("=", { isTrusted: false }); press("-", { metaKey: false });
    press("=").defaultPrevented = true;
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "zoom", used: true });
    press("-").defaultPrevented = false;
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "zoom", used: false });
    // Writing not yet sent, so the tab is not put to sleep; a search field does not count, nor a page's made-up typing.
    const type = (box, isTrusted = true) => inputs.forEach((f) => f({ isTrusted, composedPath: () => [box] }));
    type({ tagName: "INPUT", isConnected: true, value: "x" }); type({ tagName: "TEXTAREA", isConnected: true, value: "x" }, false);
    const box = { tagName: "TEXTAREA", isConnected: true, value: "a mail" };
    type(box);
    const wrote = JSON.parse(await window.__vegaNotifyNext()).msg;
    assert.deepEqual([wrote.op, wrote.dirty], ["unsent", true]);
    box.value = ""; type(box);
    assert.equal(JSON.parse(await window.__vegaNotifyNext()).msg.dirty, false);
    // A sideways swipe is left for Back and Forward unless the page scrolls that way with it, stops it or keeps such swipes.
    let time = 0;
    const swipe = async (deltaX, more, ...path) => {
        const e = { deltaX, deltaY: 0, isTrusted: true, timeStamp: time += 100, composedPath: () => path, ...more };
        wheels.forEach((f) => f(e));
        const { op, right, free } = JSON.parse(await window.__vegaNotifyNext()).msg;
        assert.equal(op, "swipe");
        assert.equal(right, deltaX > 0);
        return free;
    };
    const carousel = (at) => new Element({ overflowX: "auto" }, at);
    assert.equal(await swipe(-9, {}, new Element({})), true, "nothing scrolls sideways");
    assert.equal(await swipe(-9, {}, carousel(50)), false, "a carousel with room to the left");
    assert.equal(await swipe(-9, {}, carousel(0)), true, "a carousel at its start");
    assert.equal(await swipe(9, {}, carousel(0)), false, "the same one the other way");
    assert.equal(await swipe(9, {}, new Element({ overflowX: "auto", direction: "rtl" }, 0)), true, "right to left, at its start");
    assert.equal(await swipe(-9, { defaultPrevented: true }, new Element({})), false, "stopped by the page");
    assert.equal(await swipe(-9, {}, new Element({ overflowX: "auto", overscrollBehaviorX: "contain" })), false, "kept by the page's style");
    wheels.forEach((f) => f({ deltaX: 2, deltaY: 9, isTrusted: true, timeStamp: time += 100 }));  // Down the page: no news.
    // A frame's news comes by message, which the page never sees; the page's own messages pass.
    let hidden = 0;
    const message = (data) => messages.forEach((f) => f({ data, stopImmediatePropagation: () => hidden++ }));
    message({ hello: 1 }); message(null); message("text");
    assert.equal(hidden, 0);
    message({ vegaFrame: { op: "print" } });  // Not a frame's to ask for.
    message({ vegaFrame: { op: "zoom", used: true, more: 1 } });
    message({ vegaFrame: { op: "unsent", frame: "f", dirty: true, more: 1 } });
    assert.equal(hidden, 3);
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "zoom", used: true });
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "unsent", frame: "f", dirty: true });
    // An iframe gets no bridge, and prints through the page.
    const frame = { isSecureContext: true };
    let printed = 0;
    const up = [], frameKeys = [];
    frame.top = { print() { printed++; }, postMessage: (m) => up.push(m) };
    frame.addEventListener = (type, f) => type === "keydown" && frameKeys.push(f);
    vm.runInNewContext(chromium, { window: frame, globalThis: frame, addEventListener: frame.addEventListener, navigator, setTimeout, EventTarget, Event, Promise, Map, String, TypeError, Object, JSON });
    assert.equal(frame.__vegaNotifyNext, undefined, "no bridge in an iframe");
    frame.print();
    assert.equal(printed, 1);
    frameKeys.forEach((f) => f({ key: "=", isTrusted: true, metaKey: true, defaultPrevented: true }));
    await tick();
    assert.equal(JSON.stringify(up), JSON.stringify([{ vegaFrame: { op: "zoom", used: true } }]), "a frame passes its news up");
}

console.log("web notifications: all checks passed");
