// Licensed under GPL-3.0. See LICENSE.
// Runs the pop-up guard exactly as BrowserConfig.swift ships it: node scripts/check-popup-guard.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const swift = readFileSync(new URL("../Packages/NookWeb/Sources/NookWeb/BrowserConfig.swift", import.meta.url), "utf8");
const start = swift.indexOf("// Nook popup guard");
const source = swift.slice(start, swift.indexOf('"""', start)).replaceAll("\\\\", "\\");

/** A page at `from` that was just clicked, on a link to `link` or on something that is not a link. */
function page(from, link, reports = [], clicked = true, isActive = false) {
    const clicks = [];
    const handler = { postMessage: (body) => { if (body) reports.push(body.blocked); return Promise.resolve(false); } };
    const window = { open: () => "opened", webkit: { messageHandlers: { vegaPopupPolicy: handler } } };
    const context = {
        window, location: new URL(from), URL, Date, innerWidth: 1000, innerHeight: 800, navigator: { userActivation: { isActive } },
        addEventListener: (_, listener) => clicks.push(listener), document: { addEventListener() {} },
        HTMLAnchorElement: Object.assign(function () {}, { prototype: { click() {}, dispatchEvent() {} } }),
    };
    vm.runInNewContext(source, context);
    // A page writing this for itself must change nothing: only the app's own answer allows a site.
    window.__vegaAllowPopups = true;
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
    // Drive is a work app, so your click there opens it; with none, only Drive's own file hosts do.
    assert(!page("https://drive.google.com/drive/my-drive", null, [], false)(url), `Drive may not open ${url} unclicked`);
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
// Mail and work apps: what you click opens, link or button. Without a click nothing does.
for (const work of ["https://mail.google.com/mail/u/0", "https://calendar.google.com/", "https://outlook.office.com/mail", "https://app.slack.com/client"]) {
    assert(page(work)("https://anything.example.net/"), `${work} opens what you clicked`);
    assert(!page(work, null, [], false)("https://anything.example.net/"), `${work} opens nothing unclicked`);
}
// A click inside another origin's frame (a calendar card) is not seen, but the browser says it happened.
assert(page("https://mail.google.com/", null, [], false, true)("https://anything.example.net/"), "a live activation counts at work");
assert(!page("https://example.com/", null, [], false, true)("https://anything.example.net/"), "elsewhere it does not");
assert(!page("https://mail.google.com.evil.test/")("https://anything.example.net/"), "a look-alike is not a mail app");
// Meetings open from any site after a click, and only then.
for (const url of ["https://meet.google.com/abc", "https://us02web.zoom.us/j/1", "https://acme.webex.com/meet/x", "https://teams.microsoft.com/l/meetup-join/1"]) {
    assert(page("https://example.com/")(url), `${url} opens`);
    // zoom.us is also on the older sign-in list, which does not ask for a click.
    if (!url.includes("zoom.us")) assert(!page("https://example.com/", null, [], false)(url), `${url} needs a click`);
}
assert(!page("https://example.com/")("https://zoom.us.evil.test/j/1"), "a look-alike is not a meeting");
// The page and the app name the same sites.
const swiftSites = readFileSync(new URL("../Packages/NookBlocker/Sources/NookBlocker/TrustedSites.swift", import.meta.url), "utf8");
for (const [, name] of swiftSites.match(/mailAndWork = \[[\s\S]*?\]/)[0].matchAll(/"([^"]+)"/g)) {
    assert(page(`https://${name}/`)("https://anything.example.net/"), `the guard knows ${name}`);
}
for (const [, name] of swiftSites.match(/meetings = \[[^\]]*\]/)[0].matchAll(/"([^"]+)"/g)) {
    assert(page("https://example.com/")(`https://${name.startsWith(".") ? "x" + name : name}/`), `the guard knows ${name}`);
}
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
