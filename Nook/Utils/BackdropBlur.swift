// Licensed under GPL-3.0. See LICENSE.
import AppKit
import SwiftUI

/// Blurs whatever lies behind it in the window, the page included. SwiftUI's `.blur` only blurs its own content, and
/// a layer's `backgroundFilters` do not reach the page, so this uses the backdrop layer the system's own frosted
/// views use, with a plain Gaussian blur and no tint. Without that class it draws nothing, leaving only the dim.
/// Left out when the system asks for less transparency.
struct BackdropBlur: NSViewRepresentable {
    var radius: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = PassThroughView()
        view.wantsLayer = true
        if let type = NSClassFromString("CABackdropLayer") as? CALayer.Type {
            let backdrop = type.init()
            backdrop.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            backdrop.frame = view.bounds
            view.layer?.addSublayer(backdrop)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let backdrop = view.layer?.sublayers?.first else { return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        backdrop.isHidden = reduce
        backdrop.filters = Self.blur(radius).map { [$0] }
    }

    private static func blur(_ radius: CGFloat) -> NSObject? {
        guard let type = NSClassFromString("CAFilter") as? NSObject.Type,
              let filter = type.perform(NSSelectorFromString("filterWithType:"), with: "gaussianBlur")?
                .takeUnretainedValue() as? NSObject else { return nil }
        filter.setValue(radius, forKey: "inputRadius")
        return filter
    }

    private final class PassThroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
