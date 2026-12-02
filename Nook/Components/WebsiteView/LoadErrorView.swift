// Licensed under GPL-3.0. See LICENSE.
//
//  LoadErrorView.swift
//  Nook
//
//  The page shown when a load fails before anything commits. Native buttons, so a page cannot
//  press them, and no way past a bad certificate.
//

import SwiftUI
import NookDesign
import NookWeb

struct LoadErrorView: View {
    let session: PageSession

    private static let textWidth: CGFloat = 420, margin: CGFloat = 32
    /// The artwork is drawn for a dark page only, so the page is dark in either appearance. Matches the art's own sky.
    private static var ground: Color { VegaTheme.shared.accent.mix(with: Color(white: 0.09), by: 0.66).mix(with: .black, by: 0.4) }
    /// The picture grows with a big page, up to about the artwork's own pixels.
    private static let maxArt: CGFloat = 1700, minArt: CGFloat = 220, share: CGFloat = 0.72
    /// Narrower than this, the picture shows its middle part, large enough to read.
    private static let fullPictureWidth: CGFloat = 760
    private static let textHeight: CGFloat = 190

    var body: some View {
        if let error = session.loadError {
            let host = error.url.host ?? error.url.absoluteString
            let copy = Self.copy(for: error, host: host)
            GeometryReader { proxy in
                page(copy, in: proxy.size)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .background(Self.ground)
            .environment(\.colorScheme, .dark)
        }
    }

    /// The picture with the words under it, both centred in the page.
    private func page(_ copy: (art: ErrorArt, title: String, body: String), in size: CGSize) -> some View {
        let room = CGSize(width: size.width - Self.margin * 2, height: size.height - Self.margin * 2)
        let cropped = room.width < Self.fullPictureWidth
        let aspect = cropped ? ErrorArt.croppedAspect : ErrorArt.aspect
        let largest = min(Self.maxArt, max(1000, room.width * Self.share))
        let width = min(largest, room.width, (room.height - Self.textHeight) * aspect)
        return VStack(spacing: NookDesign.Spacing.xxl) {
            // A very small page keeps the words and drops the picture.
            if width >= Self.minArt {
                ErrorArtView(art: copy.art, cropped: cropped, width: width)
                    .frame(width: width, height: width / aspect)
            }
            VStack(spacing: NookDesign.Spacing.xl) {
                VStack(spacing: NookDesign.Spacing.sm) {
                    Text(copy.title)
                        .font(NookDesign.Font.errorTitle)
                        .accessibilityAddTraits(.isHeader)
                    Text(copy.body)
                        .font(NookDesign.Font.bodyRegular)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                DialogFooter(rightButtons: buttons)
                    .fixedSize()
            }
            .frame(maxWidth: Self.textWidth)
        }
        .padding(Self.margin)
    }

    /// No Return shortcut: it would take Return from the address bar. A restored tab that has not
    /// loaded yet gets no Close, so a launch while offline cannot close it.
    private var buttons: [DialogButton] {
        let retry = DialogButton(text: "Try Again", variant: .primary) { session.retryFailedLoad() }
        if session.hasCommittedPage {
            return [DialogButton(text: "Go Back") { session.leaveFailedLoad() }, retry]
        }
        if session.isDetached {
            return [DialogButton(text: "Close") { session.leaveFailedLoad() }, retry]
        }
        return [retry]
    }

    private static func copy(for error: PageLoadError, host: String) -> (art: ErrorArt, title: String, body: String) {
        switch error.kind {
        case .offline:
            return (.offline, "The lamp's gone out", "You're not connected to the internet.")
        case .hostNotFound:
            return (.notFound, "This shelf is empty", "Vega couldn't find \(host). Check the address for typos.")
        case .noAnswer:
            return (.noAnswer, "Nobody's home", "\(host) isn't answering. The site may be down.")
        case .certificate:
            return (.certificate, "The seal on this one is broken",
                    "\(host)'s security certificate isn't valid, so Vega didn't open it. Someone could be pretending to be this site.")
        case .other:
            return (.other, "This page wandered off", error.message)
        }
    }
}
