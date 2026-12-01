// Licensed under GPL-3.0. See LICENSE.
//
// swiftc -swift-version 5 Packages/NookDesign/Sources/NookDesign/*.swift scripts/tests/MenuPlacementCheck.swift -o /tmp/menu-placement-check && /tmp/menu-placement-check
//
// A menu stays on the screen and turns away from its edges.

import Foundation

@main
struct MenuPlacementCheck {
    static func main() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800), size = CGSize(width: 200, height: 300)
        func at(_ place: MenuPlacement, _ size: CGSize = size) -> CGRect { CGRect(origin: place.origin(of: size, on: screen), size: size) }
        // In open space: down and right of the pointer.
        precondition(at(.pointer(CGPoint(x: 100, y: 600))) == CGRect(x: 100, y: 300, width: 200, height: 300))
        // Near the right edge it opens leftwards; near the bottom, upwards.
        precondition(at(.pointer(CGPoint(x: 950, y: 600))).maxX == 950)
        precondition(at(.pointer(CGPoint(x: 100, y: 100))).minY == 100)
        // Under a button, or over it where there is no room.
        precondition(at(.below(CGRect(x: 100, y: 500, width: 80, height: 30))).maxY == 496)
        precondition(at(.below(CGRect(x: 100, y: 20, width: 80, height: 30))).minY == 54)
        let trailing = at(.belowTrailing(CGRect(x: 700, y: 500, width: 160, height: 30)))
        precondition(trailing.maxX == 860 && trailing.maxY == 496)
        // A submenu goes left of its row at the right edge.
        precondition(at(.beside(CGRect(x: 700, y: 400, width: 200, height: 30))).maxX == 696)
        // Wherever it is asked for, it is wholly on the screen.
        for x in stride(from: -50.0, through: 1050, by: 110) {
            for y in stride(from: -50.0, through: 850, by: 90) {
                let rect = CGRect(x: x, y: y, width: 120, height: 30)
                for place in [MenuPlacement.pointer(CGPoint(x: x, y: y)), .below(rect), .beside(rect)] {
                    for height in [40.0, 300, 784] {
                        let shown = at(place, CGSize(width: 200, height: height))
                        precondition(screen.contains(shown), "\(place) at \(shown)")
                    }
                }
            }
        }
        // A menu that fits the window stays inside it, even at the window's edge in open screen.
        let window = CGRect(x: 200, y: 200, width: 500, height: 400)
        let corner = MenuPlacement.pointer(CGPoint(x: 690, y: 220))
        precondition(window.contains(CGRect(origin: corner.origin(of: size, in: window, on: screen), size: size)))
        // Too tall for the window: it leaves the window, never the screen, and keeps within the window's sides.
        let tall = CGSize(width: 200, height: 600)
        let shown = CGRect(origin: corner.origin(of: tall, in: window, on: screen), size: tall)
        precondition(screen.contains(shown) && shown.minX >= window.minX && shown.maxX <= window.maxX)
        print("MenuPlacementCheck passed")
    }
}
