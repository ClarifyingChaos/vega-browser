// Licensed under GPL-3.0. See LICENSE.
//
//  SlimScrollbars.swift
//  NookWeb
//
//  FORK: page scroll bars the same thickness as the sidebar's: a 6 pt pill with 3 pt of space around it, on a clear track
//  (the space is a transparent border, so the pill stays round). In WebKit and Chromium pages.
//

public enum SlimScrollbars {
    static let source = """
    // Nook slim scrollbars
    (function() {
        // !important, and an adopted sheet (which sorts after the page's own), so a site that styles its scrollbars
        // itself (Pinterest does) still gets the slim one.
        // WebKit paints a transparent corner opaque white, and the rounded window clips that square into a white
        // wedge at the bottom-right. So the corner takes the page's own colour, resampled as the page settles.
        const bg = () => {
            for (const el of [document.body, document.documentElement]) {
                if (!el) continue;
                const c = getComputedStyle(el).backgroundColor;
                if (c && c !== 'rgba(0, 0, 0, 0)' && c !== 'transparent') return c;
            }
            // The page's own canvas: dark for a page that sets color-scheme dark, whatever the Mac is in.
            return 'Canvas';
        };
        // The track is painted white the same way when the Mac shows scroll bars all the time, so it gets the colour too.
        // The page session samples what the page really paints and sets --vega-gutter; bg() is the guess until then.
        const col = () => 'var(--vega-gutter,' + bg() + ')';
        const css = () => '::-webkit-scrollbar{width:12px !important;height:12px !important;background:' + col() + ' !important}' +
                    '::-webkit-scrollbar-track,::-webkit-scrollbar-track-piece{background:' + col() + ' !important}' +
                    '::-webkit-scrollbar-button{display:none !important;width:0 !important;height:0 !important}' +
                    '::-webkit-scrollbar-corner{background:' + col() + ' !important}' +
                    '::-webkit-scrollbar-thumb{background:rgba(128,128,128,.55) !important;border-radius:6px !important;border:3px solid transparent !important;background-clip:padding-box !important;min-height:34px}' +
                    '::-webkit-scrollbar-thumb:hover{background:rgba(128,128,128,.8) !important}' +
                    '[data-vega-one-bar]::-webkit-scrollbar:horizontal{height:0 !important}';
        let sheet = null, style = null;
        const apply = () => {
            if (sheet) { sheet.replaceSync(css()); return; }
            if (style) { style.textContent = css(); return; }
            try { sheet = new CSSStyleSheet(); sheet.replaceSync(css()); document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet]; }
            catch (e) { sheet = null; style = document.createElement('style'); style.textContent = css(); (document.head || document.documentElement).appendChild(style); }
        };
        // A page as wide as another inside it (Chrome Remote Desktop) shows two bars, one on the other, along its bottom.
        // The outer one stays; a swipe still scrolls both.
        let hidden = [];
        const show = (e, on) => {
            e.toggleAttribute('data-vega-one-bar', !on);
            // WebKit makes a bar again only when the overflow changes.
            const was = e.style.overflowX;
            e.style.overflowX = 'hidden'; e.offsetHeight; e.style.overflowX = was;
        };
        const oneBar = () => {
            const wide = [], root = document.scrollingElement;
            for (let e = document.elementFromPoint(innerWidth / 2, innerHeight - 40); e; e = e.parentElement) {
                const flow = getComputedStyle(e).overflowX;
                if (e.scrollWidth > e.clientWidth + 1 && (e === root ? flow !== 'hidden' : flow === 'auto' || flow === 'scroll')) wide.push(e);
            }
            const outer = wide.pop(), edge = e => e === root ? innerHeight : e.getBoundingClientRect().bottom;
            const inner = wide.filter(e => Math.abs(edge(outer) - edge(e)) <= 24 && e.clientWidth >= outer.clientWidth * .9);
            hidden.filter(e => !inner.includes(e)).forEach(e => show(e, true));
            inner.filter(e => !hidden.includes(e)).forEach(e => show(e, false));
            hidden = inner;
        };
        const settle = () => { apply(); oneBar(); };
        apply();
        document.addEventListener('DOMContentLoaded', apply);
        window.addEventListener('load', () => { settle(); [1000, 4000].forEach(t => setTimeout(settle, t)); });
        window.addEventListener('resize', settle);
    })();
    """

    /// Chromium drops these styles on a page that colours its scroll bars the standard way, so that colour goes.
    public static let chromiumSource = source.replacing("const css = () => '", with: "const css = () => '*{scrollbar-color:auto !important}")
}
