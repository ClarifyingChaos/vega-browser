// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookWeb/Sources/NookWeb/SidebarWidth.swift Packages/NookWeb/Checks/SidebarWidthCheck.swift -o /tmp/sw && /tmp/sw

import Foundation

@main
struct SidebarWidthCheck {
    static func main() {
        precondition(SidebarWidth.resolve(proposed: 80) == 0, "below 82 hides")
        precondition(SidebarWidth.resolve(proposed: 82) == 220)
        precondition(SidebarWidth.resolve(proposed: 100) == 220)
        precondition(SidebarWidth.resolve(proposed: 600) == 500)
        precondition(SidebarWidth.resolve(proposed: 259) == 247, "snaps within 14 of the default")
        precondition(SidebarWidth.resolve(proposed: 261) == 247)
        precondition(SidebarWidth.resolve(proposed: 233) == 247)
        precondition(SidebarWidth.resolve(proposed: 262) == 262)
        precondition(SidebarWidth.resolve(proposed: 225) == 225)
        precondition(SidebarWidth.snapped(proposed: 259) && !SidebarWidth.snapped(proposed: 262))

        precondition(SpaceSwitcher.itemSize(available: 160, count: 20) == 8, "floor")
        precondition(SpaceSwitcher.itemSize(available: 160, count: 3) == 34, "ceiling")
        precondition(SpaceSwitcher.itemSize(available: 160, count: 5) == 28.8)
        precondition(SpaceSwitcher.itemSize(available: 160, count: 0) == 34, "no spaces")
        precondition(SpaceSwitcher.isCompact(itemSize: 21))
        precondition(!SpaceSwitcher.isCompact(itemSize: 22))

        // Dragging in from the left: snaps at 247 with a haptic, holds, frees at speed.
        var d = SidebarDrag(startingWidth: 300)
        precondition(d.update(raw: 269, velocity: -100, now: 0) == .init(width: 269, haptic: false))
        precondition(d.update(raw: 254, velocity: -100, now: 0.1) == .init(width: 247, haptic: true))
        precondition(d.update(raw: 244, velocity: -20, now: 0.2) == .init(width: 247, haptic: false), "slow stays")
        precondition(d.update(raw: 239, velocity: -60, now: 0.3) == .init(width: 239, haptic: false), "fast frees, inside the debounce")
        precondition(d.update(raw: 245, velocity: 10, now: 0.4).width == 245, "no re-snap until out of the zone")
        precondition(d.update(raw: 225, velocity: -10, now: 0.5).width == 225)
        precondition(d.update(raw: 80, velocity: -10, now: 0.6).width == 0, "hides")
        precondition(d.update(raw: 510, velocity: 10, now: 0.7).width == 503.5, "gives past the widest")
        precondition(d.update(raw: 700, velocity: 10, now: 0.8).width == 524, "but only 24 pt")
        precondition(d.update(raw: 200, velocity: -10, now: 0.9).width == 213, "and past the narrowest")
        var e = SidebarDrag(startingWidth: 247)
        precondition(e.update(raw: 251, velocity: 5, now: 0).width == 247, "starts snapped")
        precondition(e.update(raw: 252, velocity: 80, now: 1).width == 252)

        // Eight spaces in the default sidebar's switcher row (about 148 pt) fit without scrolling.
        let size = SpaceSwitcher.itemSize(available: 148, count: 8)
        let gap = SpaceSwitcher.gap(available: 148, count: 8, size: size)
        precondition(size * 8 + gap * 7 <= 148 && gap >= 0)
        precondition(SpaceSwitcher.gap(available: 400, count: 3, size: 24) == SpaceSwitcher.gap, "roomy rows keep the full gap")

        var v = DragVelocity(startTime: 0)
        _ = v.add(dx: 1, time: 0.01)
        _ = v.add(dx: 1, time: 0.02)
        _ = v.add(dx: 1, time: 0.03)
        precondition(abs(v.add(dx: 1, time: 0.04) - 100) < 0.001, "4 dx of 1 over 40 ms")
        precondition(abs(v.add(dx: 3, time: 0.05) - 150) < 0.001, "window drops the oldest sample")
        var w = DragVelocity(startTime: 0); precondition(w.add(dx: 1, time: 0) == 240, "dt floor")
        print("SidebarWidthCheck passed")
    }
}
