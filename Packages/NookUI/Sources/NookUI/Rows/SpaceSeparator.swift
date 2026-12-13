// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceSeparator.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//
import SwiftUI
import NookDesign

/// The line over a space's tabs, and Tidy's line over each group: the group's name, if any, then the rule. Over the
/// tabs, pointing at it shows Tidy and Clear on its right; the rule ripples while Tidy works.
public struct SpaceSeparator: View {
    let name: String?
    let onTidy: (() -> Void)?
    let onClear: (() -> Void)?
    let isTidying: Bool
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.nookSidebarPalette) private var palette

    public init(name: String?, onTidy: (() -> Void)? = nil, onClear: (() -> Void)? = nil, isTidying: Bool = false) {
        self.name = name
        self.onTidy = onTidy
        self.onClear = onClear
        self.isTidying = isTidying
    }

    public var body: some View {
        HStack(spacing: 0) {
            if let name {
                Text(name)
                    .font(NookDesign.Font.captionStrong)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.trailing, NookDesign.Spacing.sm)
            }
            TimelineView(.animation(paused: !isWaving)) { timeline in
                WaveLine(
                    amplitude: isWaving ? NookDesign.Size.waveAmplitude : 0,
                    phase: timeline.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: NookDesign.Motion.wavePeriod)
                        / NookDesign.Motion.wavePeriod * 2 * .pi
                )
                .stroke(
                    // No line at rest (removed from the sidebar earlier): only the ripple while Tidy works.
                    isWaving ? NookDesign.Surface.accent : Color.clear,
                    style: StrokeStyle(lineWidth: NookDesign.Size.hairlineWidth, lineCap: .round)
                )
            }
            .padding(.trailing, NookDesign.Spacing.md)
            .animation(NookDesign.Motion.settle, value: isWaving)

            if isTidying && reduceMotion {
                // Reduce Motion keeps a spinner in place of the ripple.
                ProgressView().controlSize(.mini).padding(.horizontal, NookDesign.Spacing.xs)
            } else if isHovering {
                if let onTidy, !isTidying {
                    SeparatorButton(title: "Tidy", symbol: "wand.and.stars", help: "Sort these tabs into groups", action: onTidy)
                }
                if let onClear {
                    SeparatorButton(title: "Clear", symbol: "arrow.down", help: "Close every tab but the current one", action: onClear)
                }
            }
        }
        .padding(.leading, NookDesign.Tab.iconInset)
        .frame(height: NookDesign.Tab.groupHeader - NookDesign.Spacing.xs)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHoverTracking { hovering in withAnimation(NookDesign.Motion.quick) { isHovering = hovering } }
        .accessibilityElement(children: .contain)
    }

    private var isWaving: Bool { isTidying && !reduceMotion }
}

/// Caption words with an icon, quiet until pointed at.
private struct SeparatorButton: View {
    let title: String
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.xs) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(NookDesign.Font.caption)
            .foregroundStyle(isHovered ? .primary : .tertiary)
            .padding(.horizontal, NookDesign.Spacing.xs)
        }
        .buttonStyle(.plain)
        .vegaHelp(help)
        .transition(.blur.animation(NookDesign.Motion.quick))
        .onHoverTracking { isHovered = $0 }
    }
}

// MARK: - WaveLine

/// A horizontal rule that bends into a travelling sine wave. Both ends stay pinned to the
/// centre line, and at amplitude 0 it is a straight hairline. Nook's sign that a model is working.
public struct WaveLine: Shape {
    public var amplitude: CGFloat
    public var phase: CGFloat

    public init(amplitude: CGFloat, phase: CGFloat) {
        self.amplitude = amplitude
        self.phase = phase
    }

    public var animatableData: CGFloat {
        get { amplitude }
        set { amplitude = newValue }
    }

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        guard amplitude > 0, rect.width > 0 else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
        for x in stride(from: CGFloat(0), through: rect.width, by: 2) {
            let envelope = sin(.pi * x / rect.width)
            let wave = sin(2 * .pi * x / NookDesign.Size.waveLength - phase)
            path.addLine(to: CGPoint(x: rect.minX + x, y: rect.midY + amplitude * envelope * wave))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
 
