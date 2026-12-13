// Licensed under GPL-3.0. See LICENSE.
//
//  VegaUpdateDialog.swift
//  Nook
//
//  FORK: Vega's own update dialog, in place of Sparkle's. The design kit's "Update", option C: install, remind and skip are
//  rows, and the button follows the choice. What changed is a screen of its own, never in the first one.
//

import SwiftUI
import NookDesign
import NookUI

@MainActor
@Observable
final class VegaUpdateModel {
    enum Screen { case checking, found, notes, downloading, preparing, ready, installing, upToDate, error }
    enum Choice: Int { case install, remind, skip }

    var screen = Screen.checking
    var choice = Choice.install
    var version = ""
    var current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    var size: UInt64 = 0
    var alreadyDownloaded = false
    var received: UInt64 = 0
    var expected: UInt64 = 0
    var notes: [(heading: String, items: [String])] = []
    var message = ""
    var automatic = true { didSet { if automatic != oldValue { onAutomatic(automatic) } } }

    @ObservationIgnored var onAutomatic: (Bool) -> Void = { _ in }
    @ObservationIgnored var onChoose: (Choice) -> Void = { _ in }
    @ObservationIgnored var onCancel: () -> Void = {}
    @ObservationIgnored var onRestart: () -> Void = {}
    @ObservationIgnored var onLater: () -> Void = {}
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored var onRetry: () -> Void = {}

    /// What Escape does on the screen showing.
    func escape() {
        switch screen {
        case .found: onChoose(.remind)
        case .notes: screen = .found
        case .checking, .downloading: onCancel()
        case .ready: onLater()
        case .upToDate, .error: onClose()
        case .preparing, .installing: break
        }
    }
}

struct VegaUpdateDialog: View {
    let model: VegaUpdateModel
    @State private var appeared = false
    @State private var fade = 1.0
    @State private var grab: (CGPoint, CGPoint)?

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xl) {
            content
        }
        .opacity(fade)
        .padding(NookDesign.Spacing.xl)
        .frame(width: 400)
        .background(.vegaPanel, in: shape)
        // Drag it by any part that isn't a control: the panel follows the mouse by the screen's own coordinates.
        .simultaneousGesture(DragGesture(minimumDistance: 3)
            .onChanged { _ in
                guard let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible && $0.title == "Vega update" }) else { return }
                let mouse = NSEvent.mouseLocation
                let start = grab ?? (mouse, panel.frame.origin)
                grab = start
                panel.setFrameOrigin(CGPoint(x: start.1.x + mouse.x - start.0.x, y: start.1.y + mouse.y - start.0.y))
            }
            .onEnded { _ in grab = nil })
        .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
        .vegaText()
        // Opens with the spring from 0.96, as every dialog does.
        .scaleEffect(appeared ? 1 : 0.96)
        .opacity(appeared ? 1 : 0)
        .onAppear { withAnimation(NookDesign.Motion.spring) { appeared = true } }
        // The window takes each screen's size at once, so the size never animates, which left the rounded edges behind.
        // A screen fades in instead.
        .onChange(of: model.screen) {
            fade = 0
            withAnimation(NookDesign.Motion.fastEffects) { fade = 1 }
        }
    }

    private var shape: some InsettableShape { NookDesign.Radius.shape(NookDesign.Tab.panelRadius) }

    @ViewBuilder
    private var content: some View {
        switch model.screen {
        case .checking:
            head("Checking for updates", nil)
            ProgressView().progressViewStyle(.vega)
            foot { Button("Cancel", action: model.onCancel) }
        case .found:
            head("Vega \(model.version) is available", "You have \(model.current).", trailing: whatsNew)
            choices
            HStack(spacing: NookDesign.Spacing.md) {
                Toggle("Install updates automatically", isOn: Bindable(model).automatic)
                    .toggleStyle(.vegaCheckbox)
                    .font(NookDesign.Font.secondary)
                Spacer(minLength: 0)
                Button(Self.action(model.choice, downloaded: model.alreadyDownloaded)) { model.onChoose(model.choice) }
                    .buttonStyle(.vegaProminent)
                    .keyboardShortcut(.defaultAction)
            }
        case .notes:
            head("What’s new in \(model.version)", "You have \(model.current).")
            notes
            foot { Button("Back") { model.screen = .found }.buttonStyle(.vegaProminent).keyboardShortcut(.defaultAction) }
        case .downloading:
            head("Downloading Vega \(model.version)", "You can keep browsing.")
            progress
            foot { Button("Cancel", action: model.onCancel) }
        case .preparing:
            head("Preparing Vega \(model.version)", "Checking and unpacking the download.")
            ProgressView().progressViewStyle(.vega)
        case .ready:
            head("Vega \(model.version) is ready", "Vega restarts to finish. Your tabs come back as they were.")
            foot {
                Button("Later", action: model.onLater)
                Button("Restart and Update", action: model.onRestart).buttonStyle(.vegaProminent).keyboardShortcut(.defaultAction)
            }
        case .installing:
            head("Installing Vega \(model.version)", "Vega restarts in a moment.")
            ProgressView().progressViewStyle(.vega)
        case .upToDate:
            head("Vega is up to date", "You have \(model.current), the newest version.")
            foot { Button("OK", action: model.onClose).buttonStyle(.vegaProminent).keyboardShortcut(.defaultAction) }
        case .error:
            HStack(alignment: .top, spacing: NookDesign.Spacing.lg) {
                DialogTile(symbol: "exclamationmark.triangle", destructive: true)
                words("Couldn’t update Vega", model.message)
            }
            foot {
                Button("Close", action: model.onClose)
                Button("Try Again", action: model.onRetry).buttonStyle(.vegaProminent).keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: - Parts

    private static func action(_ choice: VegaUpdateModel.Choice, downloaded: Bool) -> String {
        switch choice {
        case .install: downloaded ? "Restart and Update" : "Install Update"
        case .remind: "Remind Me"
        case .skip: "Skip"
        }
    }

    private func words(_ title: String, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
            Text(title).font(NookDesign.Font.title).lineLimit(2)
            if let sub, !sub.isEmpty {
                Text(sub).font(NookDesign.Font.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The app's own icon, at the size of a dialog tile.
    private func head(_ title: String, _ sub: String?, trailing: (some View)? = nil as EmptyView?) -> some View {
        HStack(alignment: .top, spacing: NookDesign.Spacing.lg) {
            // A macOS icon's art fills 824 of its 1024 points: drawn at 50 it is the 40 of every other dialog's tile.
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 50, height: 50).frame(width: 40, height: 40).accessibilityHidden(true)
            words(title, sub)
            trailing
        }
    }

    private func foot<Buttons: View>(@ViewBuilder _ buttons: () -> Buttons) -> some View {
        HStack(spacing: NookDesign.Spacing.md) { Spacer(minLength: 0); buttons() }
    }

    @ViewBuilder
    private var whatsNew: some View {
        if !model.notes.isEmpty {
            Button("What’s New") { model.screen = .notes }
                .buttonStyle(.vega)
                .controlSize(.small)
        }
    }

    private var choices: some View {
        VStack(spacing: NookDesign.Spacing.xs) {
            ForEach([(VegaUpdateModel.Choice.install, "arrow.down.circle", "Install now", model.alreadyDownloaded ? "Restarts Vega" : "Downloads \(Self.megabytes(model.size)), then restarts"),
                     (.remind, "clock", "Remind me later", "Asks again within the hour"),
                     (.skip, "xmark.circle", "Skip \(model.version)", "Asks again for the next one")], id: \.0.rawValue) { choice, symbol, title, sub in
                ChoiceRow(symbol: symbol, title: title, sub: sub, selected: model.choice == choice) { model.choice = choice }
            }
        }
        .padding(NookDesign.Spacing.xs)
        .background(NookDesign.Radius.shape(NookDesign.Tab.folderRadius).fill(NookDesign.Surface.lift))
        .accessibilityElement(children: .contain)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { step(-1); return .handled }
        .onKeyPress(.downArrow) { step(1); return .handled }
    }

    private func step(_ by: Int) {
        model.choice = VegaUpdateModel.Choice(rawValue: min(2, max(0, model.choice.rawValue + by))) ?? model.choice
    }

    private var progress: some View {
        VStack(spacing: NookDesign.Spacing.sm) {
            if model.expected > 0 {
                ProgressView(value: Double(min(model.received, model.expected)), total: Double(model.expected)).progressViewStyle(.vega)
                HStack {
                    Text("\(Self.megabytes(model.received)) of \(Self.megabytes(model.expected))")
                    Spacer()
                    Text("\(Int(Double(model.received) / Double(model.expected) * 100))%")
                }
                .font(NookDesign.Font.caption).foregroundStyle(.secondary).monospacedDigit()
            } else {
                ProgressView().progressViewStyle(.vega)
            }
        }
    }

    private var notes: some View {
        SlimScroll {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
                ForEach(Array(model.notes.enumerated()), id: \.offset) { _, group in
                    Text(group.heading).font(NookDesign.Font.captionStrong).foregroundStyle(.secondary)
                    ForEach(group.items, id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: NookDesign.Spacing.sm) {
                            Text("•").foregroundStyle(.secondary)
                            Text(Self.markdown(item)).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(NookDesign.Font.body)
                    }
                }
            }
            .padding(.horizontal, NookDesign.Spacing.lg)
            .padding(.vertical, NookDesign.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 220)
        .background(NookDesign.Radius.shape(NookDesign.Tab.folderRadius).fill(NookDesign.Surface.well))
        .clipShape(NookDesign.Radius.shape(NookDesign.Tab.folderRadius))
    }

    static func megabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }

    private static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

/// A choice in the box: a tile, the words, and a radio. The chosen row takes the selection colour.
private struct ChoiceRow: View {
    let symbol: String
    let title: String
    let sub: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.lg) {
                NookSymbol(symbol, size: 14)
                    .frame(width: 28, height: 28)
                    .background(NookDesign.Radius.shape(NookDesign.Tab.radius).fill(NookDesign.Surface.fill))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(NookDesign.Font.body)
                    Text(sub).font(NookDesign.Font.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                radio
            }
            .padding(.horizontal, NookDesign.Spacing.md)
            .frame(minHeight: 44)
            .background(NookDesign.Radius.shape(NookDesign.Tab.radius)
                .fill(selected ? NookDesign.Surface.selection : (hovering ? NookDesign.Surface.fill : .clear)))
            .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(title). \(sub)")
    }

    private var radio: some View {
        ZStack {
            Circle().strokeBorder(Color.secondary, lineWidth: 1.5).opacity(selected ? 0 : 1)
            if selected {
                Circle().fill(NookDesign.Surface.accent)
                Circle().fill(.white).frame(width: 6, height: 6)
            }
        }
        .frame(width: 16, height: 16)
        .animation(NookDesign.Motion.fastEffects, value: selected)
    }
}

/// A scroll view with the sidebar's slim pill: 6 wide, 3 from the edge, there while the list moves and gone a moment after.
private struct SlimScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var metrics = SlimScrollMetrics()
    @State private var showing = false

    var body: some View {
        ScrollView(.vertical) { content }
            .scrollIndicators(.never)
            .onScrollGeometryChange(for: SlimScrollMetrics.self) { geometry in
                SlimScrollMetrics(offset: geometry.contentOffset.y + geometry.contentInsets.top, content: geometry.contentSize.height, viewport: geometry.containerSize.height)
            } action: { old, new in
                metrics = new
                if abs(new.offset - old.offset) > 0.5 { showing = true }
            }
            .task(id: metrics.offset) {
                guard showing else { return }
                try? await Task.sleep(for: .milliseconds(900))
                if !Task.isCancelled { showing = false }
            }
            .overlay(alignment: .topTrailing) {
                if metrics.needsIndicator {
                    // The pill stays inside the box's rounded ends, so its corners are never cut.
                    let inset: CGFloat = 8
                    let track = max(metrics.viewport - 2 * inset, 0)
                    let thumb = min(max(28, track * metrics.viewport / max(metrics.content, 1)), track)
                    let fraction = min(max(metrics.offset / max(metrics.content - metrics.viewport, 1), 0), 1)
                    Capsule()
                        .fill(Color.primary.opacity(0.5))
                        .frame(width: 6, height: thumb)
                        .offset(y: inset + fraction * (track - thumb))
                        .padding(.trailing, 3)
                        .opacity(showing ? 1 : 0)
                        .animation(NookDesign.Motion.defaultEffects, value: showing)
                        .allowsHitTesting(false)
                }
            }
    }
}
