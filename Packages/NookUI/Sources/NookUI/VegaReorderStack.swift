// Licensed under GPL-3.0. See LICENSE.
//
//  VegaReorderStack.swift
//  NookUI
//
//  Things in a row or a column that the pointer drags into a new order, as tabs are: the one taken follows the pointer,
//  the others part, and a dashed slot of its size shows where it lands.
//

import SwiftUI
import NookDesign
import NookWeb

public struct VegaReorderStack<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    let axis: Axis
    /// Each one's length along the axis. shortcut: all are taken as one size; a stack of mixed sizes needs each measured.
    let length: CGFloat
    let spacing: CGFloat
    let radius: CGFloat
    /// The item and the place it was dropped at, counted in the order before the move.
    let onMove: (Item.ID, Int) -> Void
    @ViewBuilder let cell: (Item) -> Cell

    @State private var taken: (id: Item.ID, from: Int)?
    @State private var moved: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ items: [Item], axis: Axis, length: CGFloat, spacing: CGFloat, radius: CGFloat = NookDesign.Tab.folderRadius,
                onMove: @escaping (Item.ID, Int) -> Void, @ViewBuilder cell: @escaping (Item) -> Cell) {
        self.items = items
        self.axis = axis
        self.length = length
        self.spacing = spacing
        self.radius = radius
        self.onMove = onMove
        self.cell = cell
    }

    private var stride: CGFloat { length + spacing }

    /// Where the one taken would land now.
    private var target: Int? {
        guard let taken else { return nil }
        return min(max(taken.from + Int((moved / stride).rounded()), 0), items.count - 1)
    }

    public var body: some View {
        let layout = axis == .horizontal ? AnyLayout(HStackLayout(spacing: spacing)) : AnyLayout(VStackLayout(spacing: spacing))
        layout {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let isTaken = taken?.id == item.id
                cell(item)
                    .background {
                        // The slot it will land in, under it while it travels.
                        if isTaken, let target {
                            Self.slot(radius: radius).offset(along(CGFloat(target - index) * stride))
                        }
                    }
                    .offset(along(isTaken ? moved : shift(index)))
                    .zIndex(isTaken ? 1 : 0)
                    .scaleEffect(isTaken ? 1.02 : 1)
                    .nookElevation(isTaken ? .dragged : .flat)
                    .gesture(drag(item, at: index))
                    .accessibilityAction(named: "Move Earlier") { if index > 0 { onMove(item.id, index - 1) } }
                    .accessibilityAction(named: "Move Later") { if index < items.count - 1 { onMove(item.id, index + 1) } }
            }
        }
        .animation(reduceMotion ? nil : NookDesign.Motion.defaultSpatial, value: target)
    }

    /// How far the others step aside to make room.
    private func shift(_ index: Int) -> CGFloat {
        guard let taken, let target else { return 0 }
        if taken.from < index && index <= target { return -stride }
        if target <= index && index < taken.from { return stride }
        return 0
    }

    private func along(_ distance: CGFloat) -> CGSize {
        axis == .horizontal ? CGSize(width: distance, height: 0) : CGSize(width: 0, height: distance)
    }

    private func drag(_ item: Item, at index: Int) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if taken == nil { taken = (item.id, index) }
                moved = axis == .horizontal ? value.translation.width : value.translation.height
            }
            .onEnded { _ in
                let landing = target
                withAnimation(reduceMotion ? nil : NookDesign.Motion.defaultSpatial) {
                    if let taken, let landing, landing != taken.from { onMove(taken.id, landing) }
                    taken = nil
                    moved = 0
                }
            }
    }

    /// The tabs' own: a dashed edge and a light fill.
    static func slot(radius: CGFloat) -> some View {
        NookDesign.Radius.shape(radius)
            .strokeBorder(style: StrokeStyle(lineWidth: NookDesign.Size.hairlineWidth, dash: [NookDesign.Spacing.sm, NookDesign.Spacing.xs]))
            .foregroundStyle(NookDesign.Surface.dropBorderActive)
            .background(NookDesign.Radius.shape(radius).fill(NookDesign.Surface.fillPressed))
    }
}

extension TabsController {
    /// Moves a space to `index` among `order`, the spaces as one list shows them.
    public func moveSpace(_ id: UUID, to index: Int, among order: [UUID]) {
        var ids = order.filter { $0 != id }
        let at = min(max(index, 0), ids.count)
        ids.insert(id, at: at)
        moveSpace(id, after: at > 0 ? ids[at - 1] : nil)
    }
}
