// WebStoreInjector.js
// Injects "Add to Vega" into Chrome Web Store, Edge Add-ons and Firefox Add-ons pages

(function () {
  "use strict";
  // Runs in Nook's isolated "NookWebStore" content world, never the page world.
  if (window.__nookWebStoreInjected) return;
  window.__nookWebStoreInjected = true;

  const CHROME_STORE_PATTERNS = [
    /^https?:\/\/chrome\.google\.com\/webstore\/.+?\/([a-z]{32})(?=[\/#?]|$)/,
    /^https?:\/\/chromewebstore\.google\.com\/detail\/.+?\/([a-z]{32})(?=[\/#?]|$)/,
  ];

  const EDGE_STORE_PATTERN =
    /^https?:\/\/microsoftedge\.microsoft\.com\/addons\/detail\/.+?\/([a-z]{32})(?=[\/#?]|$)/;

  // The slug; Nook resolves it through the AMO API.
  const FIREFOX_STORE_PATTERN =
    /^https:\/\/addons\.mozilla\.org\/[^\/]+\/firefox\/addon\/([^\/?#]+)/;

  function getExtensionId() {
    const url = window.location.href;

    // Try Chrome Web Store patterns
    for (const pattern of CHROME_STORE_PATTERNS) {
      const match = pattern.exec(url);
      if (match && match[1]) {
        return { id: match[1], store: "chrome" };
      }
    }

    // Try Edge Store pattern
    const edgeMatch = EDGE_STORE_PATTERN.exec(url);
    if (edgeMatch && edgeMatch[1]) {
      return { id: edgeMatch[1], store: "edge" };
    }

    const firefoxMatch = FIREFOX_STORE_PATTERN.exec(url);
    if (firefoxMatch && firefoxMatch[1]) {
      return { id: decodeURIComponent(firefoxMatch[1]), store: "firefox" };
    }

    return null;
  }

  function createNookButton(extensionId, store) {
    const button = document.createElement("button");
    button.className = "nook-install-button";
    button.textContent = "Add to Vega";
    button.style.cssText = `
            background-color: #0A57D0;
            color: white;
            border: none;
            padding: 12px 24px;
            font-size: 14px;
            font-weight: 600;
            border-radius: 9999px;
            cursor: pointer;
            box-shadow: 0 1px 3px rgba(0, 0, 0, 0.12), 0 1px 2px rgba(0, 0, 0, 0.08);
            transition: all 0.2s ease;
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            min-width: 140px;
        `;

    button.addEventListener("mouseenter", () => {
      if (button.disabled) return;
      button.style.transform = "translateY(-1px)";
      button.style.boxShadow =
        "0 4px 8px rgba(0, 0, 0, 0.15), 0 2px 4px rgba(0, 0, 0, 0.1)";
    });

    button.addEventListener("mouseleave", () => {
      button.style.transform = "translateY(0)";
      button.style.boxShadow =
        "0 1px 3px rgba(0, 0, 0, 0.12), 0 1px 2px rgba(0, 0, 0, 0.08)";
    });

    button.addEventListener("click", (event) => {
      // Ignore clicks synthesized by page scripts; Nook also confirms natively.
      if (!event.isTrusted) return;
      button.disabled = true;
      button.textContent = "Installing...";
      button.style.opacity = "0.7";

      // Send message to native app
      if (
        window.webkit &&
        window.webkit.messageHandlers &&
        window.webkit.messageHandlers.nookWebStore
      ) {
        window.webkit.messageHandlers.nookWebStore.postMessage({
          action: "installExtension",
          extensionId: extensionId,
          store: store,
          url: window.location.href,
        });
      } else {
        button.disabled = false;
        button.textContent = "Add to Vega";
        button.style.opacity = "1";
        alert("Unable to install extension. Please try again.");
      }
    });

    return button;
  }

  // Vega's chevron (assets/brand/vega-symbol.svg) and the icons for its answer, as Vega draws them.
  const SVG = 'xmlns="http://www.w3.org/2000/svg" aria-hidden="true"';
  const MARK = `<svg ${SVG} viewBox="0 0 6 5" width="14" height="12" fill="#1f1f1f" style="flex:none">` +
    [[0, 0], [1, 1], [2, 2], [1, 3], [0, 4], [3, 0], [4, 1], [5, 2], [4, 3], [3, 4]]
      .map(([x, y]) => `<rect x="${x}" y="${y}" width="1" height="1"/>`).join("") + "</svg>";
  const stroke = (color, paths) =>
    `<svg ${SVG} viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="${color}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="flex:none">${paths}</svg>`;
  const ICONS = {
    checking: `<svg ${SVG} viewBox="0 0 16 16" width="16" height="16" style="flex:none"><circle cx="8" cy="8" r="6" fill="none" stroke="#444746" stroke-width="2" stroke-dasharray="28 10" stroke-linecap="round"><animateTransform attributeName="transform" type="rotate" from="0 8 8" to="360 8 8" dur="0.9s" repeatCount="indefinite"/></circle></svg>`,
    works: stroke("#146c2e", '<circle cx="12" cy="12" r="10"/><path d="m8 12 3 3 5-6"/>'),
    mostly: stroke("#b06000", '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/><path d="M12 9v4M12 17h.01"/>'),
    wont: stroke("#b3261e", '<path d="M18 6 6 18M6 6l12 12"/>'),
  };

  // Beside Add to Vega: Vega's mark and the answer's icon. Pointing at it opens it leftwards to the words.
  function createFitButton() {
    const slot = document.createElement("span");
    slot.style.cssText = "position: relative; width: 64px; height: 40px; flex: none;";
    const fit = document.createElement("button");
    fit.className = "nook-fit";
    fit.type = "button";
    fit.style.cssText = `
            position: absolute; right: 0; top: 0; display: flex; align-items: center; gap: 8px;
            height: 40px; max-width: 64px; padding: 0 14px; box-sizing: border-box; overflow: hidden; white-space: nowrap;
            border: none; border-radius: 9999px; background: #f1f3f4; color: #444746; cursor: default;
            font: 500 13px -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            transition: max-width 0.25s cubic-bezier(0.2, 0, 0, 1), box-shadow 0.25s;
        `;
    const text = document.createElement("span");
    text.style.cssText = "opacity: 0; transition: opacity 0.15s;";
    const open = (on) => {
      fit.style.maxWidth = on ? "340px" : "64px";
      fit.style.zIndex = on ? "1" : "";
      fit.style.boxShadow = on ? "0 1px 3px rgba(0, 0, 0, 0.12)" : "none";
      text.style.opacity = on ? "1" : "0";
    };
    ["mouseenter", "focus"].forEach((e) => fit.addEventListener(e, () => open(true)));
    ["mouseleave", "blur"].forEach((e) => fit.addEventListener(e, () => open(false)));
    fit.nookShow = (state, words) => {
      fit.innerHTML = MARK + ICONS[state];
      text.textContent = words;
      fit.appendChild(text);
      fit.setAttribute("aria-label", words);
    };
    fit.nookShow("checking", "Checking it works in Vega…");
    slot.appendChild(fit);
    return slot;
  }

  // Add to Vega with Vega's answer beside it, and the question asked.
  function createNookControls(extensionId, store) {
    const controls = document.createElement("span");
    controls.className = "nook-controls";
    controls.style.cssText = "display: inline-flex; align-items: center; gap: 8px;";
    controls.append(createFitButton(), createNookButton(extensionId, store));
    window.webkit?.messageHandlers?.nookWebStore?.postMessage({ action: "checkCompatibility", extensionId: extensionId, store: store });
    return controls;
  }

  window.addEventListener("nookCompatibility", (event) => {
    const { extensionId, state, text } = event.detail || {};
    const fit = document.querySelector(".nook-fit");
    const button = document.querySelector(".nook-install-button");
    // An answer for a page the store has since moved away from is dropped.
    if (!fit || !button || extensionId !== getExtensionId()?.id) return;
    // No answer (the download failed): say nothing rather than guess.
    if (state === "unknown") return fit.parentElement.remove();
    if (!["works", "mostly", "wont"].includes(state)) return;
    fit.nookShow(state, String(text || ""));
    if (state === "wont") {
      button.disabled = true;
      button.style.backgroundColor = "#e3e3e3";
      button.style.color = "#757575";
      button.style.boxShadow = "none";
      button.style.cursor = "default";
    }
  });

  function replaceInstallButton() {
    const extensionInfo = getExtensionId();
    if (!extensionInfo) {
      return;
    }

    // Firefox Add-ons renders late: wait for its "Download Firefox" button rather than fall back.
    if (extensionInfo.store === "firefox") {
      const cta = document.querySelector(".GetFirefoxButton-button");
      if (cta && cta.parentElement) {
        cta.parentElement.insertBefore(
          createNookControls(extensionInfo.id, extensionInfo.store),
          cta
        );
        cta.style.display = "none";
      }
      return;
    }

    // Selectors for store buttons
    const selectors = [
      'div[role="button"]', // New Chrome Web Store
      "button", // Generic buttons
      ".webstore-test-button-label", // Old Chrome Web Store
      '[aria-label*="Add to Chrome"]', // Aria label
      '[aria-label*="Remove from Chrome"]', // Already installed
    ];

    // Try to find and replace the install button
    for (const selector of selectors) {
      const buttons = document.querySelectorAll(selector);
      for (const button of buttons) {
        const text = button.textContent?.trim().toLowerCase() || "";
        const ariaLabel =
          button.getAttribute("aria-label")?.toLowerCase() || "";

        if (
          text.includes("add to chrome") ||
          text.includes("remove from chrome") ||
          ariaLabel.includes("add to chrome") ||
          ariaLabel.includes("remove from chrome") ||
          text === "unavailable" ||
          button.hasAttribute("disabled")
        ) {
          // Found the Chrome button - replace it
          const nookButton = createNookControls(
            extensionInfo.id,
            extensionInfo.store
          );

          // Try to maintain the same parent structure
          if (button.parentElement) {
            button.parentElement.insertBefore(nookButton, button);
            button.style.display = "none";
            return;
          }
        }
      }
    }

    // If no button found, try to inject into common locations
    const headerSelectors = [
      ".e-f-oh", // Chrome Web Store header
      ".h-C-b-p", // Alternative header
      '[role="main"] > div:first-child', // Main content first child
    ];

    for (const selector of headerSelectors) {
      const container = document.querySelector(selector);
      if (container) {
        const nookButton = createNookControls(
          extensionInfo.id,
          extensionInfo.store
        );
        const wrapper = document.createElement("div");
        wrapper.style.cssText = "display: inline-block; margin: 12px;";
        wrapper.appendChild(nookButton);
        container.appendChild(wrapper);
        return;
      }
    }
  }

  // Handle installation completion from native app
  window.addEventListener("nookInstallComplete", (event) => {
    const button = document.querySelector(".nook-install-button");
    if (button) {
      if (event.detail?.success) {
        // Keep the blue look, just update text
        button.textContent = "Added to Vega";
        button.disabled = true;
        button.style.opacity = "1";
        button.style.cursor = "default";
      } else {
        // Show error briefly, then reset
        button.textContent = "Installation Failed";
        button.style.opacity = "0.7";
        setTimeout(() => {
          button.disabled = false;
          button.textContent = "Add to Vega";
          button.style.opacity = "1";
          button.style.cursor = "pointer";
        }, 2000);
      }
    }
  });

  // Run on page load
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", replaceInstallButton);
  } else {
    replaceInstallButton();
  }

  // Watch for dynamic changes (SPA navigation)
  const observer = new MutationObserver((mutations) => {
    for (const mutation of mutations) {
      if (mutation.addedNodes.length > 0) {
        // Check if we're on a new extension page
        const extensionInfo = getExtensionId();
        if (extensionInfo && !document.querySelector(".nook-install-button")) {
          replaceInstallButton();
          break;
        }
      }
    }
  });

  observer.observe(document.body, {
    childList: true,
    subtree: true,
  });
})();
