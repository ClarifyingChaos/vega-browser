// Licensed under GPL-3.0. See LICENSE.

import SwiftUI

/// The favorites folder's mark: four sparkles on an 11-cell pixel grid.
public struct FourSparkles: Shape {
    /// 1.5 pt a cell, so every edge lands on a whole pixel of a 2x screen.
    public static let side: CGFloat = 16.5
    private static let sparkle = ["..#..", ".###.", "#####", ".###.", "..#.."]

    public init() {}

    public func path(in rect: CGRect) -> Path {
        let cell = rect.width / 11
        var path = Path()
        for corner in [(0, 0), (6, 0), (0, 6), (6, 6)] {
            for (y, row) in Self.sparkle.enumerated() {
                for (x, mark) in row.enumerated() where mark == "#" {
                    path.addRect(CGRect(x: rect.minX + CGFloat(corner.0 + x) * cell, y: rect.minY + CGFloat(corner.1 + y) * cell,
                                        width: cell, height: cell))
                }
            }
        }
        return path
    }
}
