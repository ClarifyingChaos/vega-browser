// Licensed under GPL-3.0. See LICENSE.
// Runs the pop-up guard exactly as BrowserConfig.swift ships it: node scripts/check-popup-guard.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const swift = readFileSync(new URL("../Packages/NookWeb/Sources/NookWeb/BrowserConfig.swift", import.meta.url), "utf8");
const start = swift.indexOf("// Nook popup guard");
const source = swift.slice(start, swift.indexOf('"""', start)).replaceAll("\\\\", "\\");

/** A page at `from` that was just clicked, on a link to `link` or on something that is not a link. */
function page(from, link, reports = [], clicked = true) {
    const clicks = [];
    const handler = { postMessage: (body) => { if (body) reports.push(body.blocked); return Promise.resolve(false); } };
    const window = { open: () => "opened", webkit: { messageHandlers: { vegaPopupPolicy: handler } } };
    const context = {
        window, location: new URL(from), URL, Date, innerWidth: 1000, innerHeight: 800,
        addEventListener: (_, listener) => clicks.push(listener), document: { addEventListener() {} },
        HTMLAnchorElement: Object.assign(function () {}, { prototype: { click() {}, dispatchEvent() {} } }),
    };
    vm.runInNewContext(source, context);
    const anchor = link ? { href: link, getBoundingClientRect: () => ({ width: 1, height: 1 }) } : null;
    if (clicked) clicks[0]({ isTrusted: true, target: { closest: () => anchor } });
    return (to) => window.open(to) === "opened";
}

const drive = page("https://drive.google.com/drive/my-drive");
for (const url of [
    "https://drive.usercontent.google.com/download?id=1",
    "https://docs.google.com/uc?export=download",
    "https://doc-0s-1s-docs.googleusercontent.com/docs/x",
]) {
    assert(drive(url), `Drive may open ${url}`);
    assert(page("https://docs.google.com/document/d/1")(url), `Docs may open ${url}`);
    assert(!page("https://example.com/")(url), `another site may not open ${url} from a plain click`);
}
for (const url of [
    "https://ads.example.net/x",
    "http://drive.usercontent.google.com/download",
    "https://googleusercontent.com.evil.test/",
    "https://evilgoogleusercontent.com/",
    "https://drive.google.com.evil.test/",
    "https://sites.google.com/view/x",
]) {
    assert(!drive(url), `Drive may not open ${url}`);
}
assert(!page("https://sites.google.com/view/x")("https://drive.usercontent.google.com/download"), "only Drive and Docs");
assert(page("https://example.com/", "https://other.test/")("https://other.test/"), "the clicked link still opens");
assert(!page("https://example.com/")("https://ads.example.net/"), "a plain click still opens no other site");
// A refusal after a click is reported with the full address; an allowed window and one nobody clicked for are not.
const told = [];
page("https://example.com/", null, told)("//files.example.net/a?b=1");
assert.deepEqual(told, ["https://files.example.net/a?b=1"]);
page("https://example.com/", null, told)("https://example.com/same");
page("https://example.com/", null, told, false)("https://ads.example.net/");
assert.equal(told.length, 1, "nothing else is reported");
// A page's own blob (a generated invoice or preview) opens; another origin's does not.
assert(page("https://shop.example.com/orders")("blob:https://shop.example.com/6f1c"), "own blob opens");
assert(!page("https://shop.example.com/orders")("blob:https://ads.example.net/6f1c"), "another origin's blob does not");
// A blank window opens here; the app judges where it goes.
assert(page("https://shop.example.com/orders")("about:blank"), "blank opens");
assert(!page("https://shop.example.com/orders")("about:srcdoc"), "only about:blank");
console.log("popup guard: all checks passed");

// A mail app: the click is in the message frame, the app's own frame opens the window. Frames of one site share
// the click; a frame of another site (an ad) shares nothing.
function site(...hrefs) {
    const frames = hrefs.map((href) => {
        const clicks = [], reports = [];
        const window = { open: () => "opened", webkit: { messageHandlers: { vegaPopupPolicy: { postMessage: (body) => { if (body) reports.push(body.blocked); return Promise.resolve(false); } } } } };
        window.length = 0;
        const context = {
            window, location: new URL(href), URL, Date, innerWidth: 1000, innerHeight: 800,
            addEventListener: (_, listener) => clicks.push(listener), document: { addEventListener() {} },
            HTMLAnchorElement: Object.assign(function () {}, { prototype: { click() {}, dispatchEvent() {} } }),
        };
        return { window, context, reports,
            click: (link) => clicks[0]({ isTrusted: true, target: { closest: () => link ? { href: link, getBoundingClientRect: () => ({ width: 1, height: 1 }) } : null } }),
            open: (url) => window.open(url) === "opened" };
    });
    const top = frames[0].window;
    frames.forEach((frame, index) => {
        frame.window.top = top;
        if (index) { top[top.length] = frame.window; top.length += 1; }
        // Another site's window cannot be read from here.
        if (new URL(hrefs[index]).host !== new URL(hrefs[0]).host) {
            Object.defineProperty(top, String(index - 1), { get: () => { throw new Error("cross-origin"); }, configurable: true });
        }
        vm.runInNewContext(source, frame.context);
    });
    return frames;
}
const order = "https://shop.other.test/order";
let [app, message] = site("https://mail.example.com/app", "https://mail.example.com/message");
message.click(order);
assert(app.open(order), "the app's frame may open the link clicked in its message frame");
assert(!app.open("https://ads.example.net/"), "only that link");
[app, message] = site("https://mail.example.com/app", "https://mail.example.com/message");
app.click(order);
assert(message.open(order), "and the other way round");
let [page_, advert] = site("https://news.example.com/", "https://ads.example.net/frame");
advert.click("https://ads.example.net/landing");
assert(!page_.open("https://ads.example.net/landing"), "a click in another site's frame lends nothing");
[app, message] = site("https://mail.example.com/app", "https://mail.example.com/message");
message.click(null);
assert(!app.open(order), "a plain click in a frame still opens no other site");
assert.equal(app.reports.length, 1, "and it is reported, though the click was in another frame");
console.log("popup guard: frames passed");
