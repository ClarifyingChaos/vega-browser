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

console.log("web notifications: all checks passed");
