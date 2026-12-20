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
                    '::-webkit-scrollbar-thumb:hover{background:rgba(128,128,128,.8) !important}';
        let sheet = null, style = null;
        const apply = () => {
            if (sheet) { sheet.replaceSync(css()); return; }
            if (style) { style.textContent = css(); return; }
            try { sheet = new CSSStyleSheet(); sheet.replaceSync(css()); document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet]; }
            catch (e) { sheet = null; style = document.createElement('style'); style.textContent = css(); (document.head || document.documentElement).appendChild(style); }
        };
        apply();
        document.addEventListener('DOMContentLoaded', apply);
        window.addEventListener('load', () => { apply(); setTimeout(apply, 1000); });
        window.addEventListener('resize', apply);
    })();
    """

    /// Chromium drops these styles on a page that colours its scroll bars the standard way, so that colour goes.
    public static let chromiumSource = source.replacing("const css = () => '", with: "const css = () => '*{scrollbar-color:auto !important}")
}
