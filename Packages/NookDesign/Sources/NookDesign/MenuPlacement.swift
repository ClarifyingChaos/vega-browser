// Licensed under GPL-3.0. See LICENSE.
//
//  MenuPlacement.swift
//  NookDesign
//
//  Where a menu opens, in screen points with y upwards: down and to the right as a macOS menu does, turned the other
//  way where its room ends, and always wholly inside it. The room is Vega's window where the menu fits in it, and the
//  screen where it does not.
//

import Foundation

public enum MenuPlacement: Sendable {
    /// At a right-click.
    case pointer(CGPoint)
    /// Under its button, or over it.
    case below(CGRect)
    /// Under a button at a window's right side, their right edges level.
    case belowTrailing(CGRect)
    /// A submenu, beside its row, the first rows level.
    case beside(CGRect)

    /// The menu's lower left corner. `size` is taken to fit the screen; a taller menu scrolls instead.
    public func origin(of size: CGSize, in window: CGRect, on screen: CGRect) -> CGPoint {
        let room = window.intersection(screen), spare = NookDesign.Spacing.xs * 2
        // Each way on its own: a menu too tall for the window still stays within its sides.
        var area = screen
        if size.width + spare <= room.width { area.origin.x = room.minX; area.size.width = room.width }
        if size.height + spare <= room.height { area.origin.y = room.minY; area.size.height = room.height }
        return origin(of: size, on: area)
    }

    public func origin(of size: CGSize, on screen: CGRect) -> CGPoint {
        let gap = NookDesign.Spacing.xs
        var origin: CGPoint
        switch self {
        case .pointer(let point):
            origin = CGPoint(x: point.x + size.width > screen.maxX ? point.x - size.width : point.x,
                             y: point.y - size.height < screen.minY ? point.y : point.y - size.height)
        case .below(let button):
            let under = button.minY - gap - size.height
            origin = CGPoint(x: button.minX + size.width > screen.maxX ? button.maxX - size.width : button.minX,
                             y: under < screen.minY ? button.maxY + gap : under)
        case .belowTrailing(let button):
            let under = button.minY - gap - size.height
            origin = CGPoint(x: button.maxX - size.width, y: under < screen.minY ? button.maxY + gap : under)
        case .beside(let row):
            let right = row.maxX + gap
            origin = CGPoint(x: right + size.width > screen.maxX ? row.minX - gap - size.width : right,
                             y: row.maxY + NookDesign.Spacing.md - size.height)
        }
        origin.x = max(screen.minX + gap, min(origin.x, screen.maxX - size.width - gap))
        origin.y = max(screen.minY + gap, min(origin.y, screen.maxY - size.height - gap))
        return origin
    }
}
