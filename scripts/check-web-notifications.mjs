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
const prefix = head.slice(0, head.indexOf('"""')).replace(/^\n/, "");
const chromium = prefix + source.replaceAll("window.webkit.messageHandlers.vegaNotify", "vegaNotifyPort") + "\n})();\n";
{
    const window = { isSecureContext: true, focus() {} };
    window.top = window;
    const navigator = { permissions: { query: () => Promise.resolve({ state: "other" }) } };
    const context = { window, navigator, EventTarget, Event, Promise, Map, String, TypeError, Object, JSON };
    context.globalThis = window;
    vm.runInNewContext(chromium, context);
    assert.equal(window.webkit, undefined, "no webkit object: sites must not take Chromium for Safari");
    // The helper's poll takes the first request (the state) and answers it.
    const first = JSON.parse(await window.__vegaNotifyNext());
    assert.deepEqual(first.msg, { op: "state" });
    window.__vegaNotifyReply(first.id, "granted");
    await tick();
    assert.equal(window.Notification.permission, "granted");
    // The page's own print goes to Vega, not to Chrome's hidden preview.
    window.print();
    assert.deepEqual(JSON.parse(await window.__vegaNotifyNext()).msg, { op: "print" });
    // An iframe gets no bridge, and prints through the page.
    const frame = { isSecureContext: true };
    let printed = 0;
    frame.top = { print() { printed++; } };
    vm.runInNewContext(chromium, { window: frame, globalThis: frame, navigator, EventTarget, Event, Promise, Map, String, TypeError, Object, JSON });
    assert.equal(frame.__vegaNotifyNext, undefined, "no bridge in an iframe");
    frame.print();
    assert.equal(printed, 1);
}

console.log("web notifications: all checks passed");
