// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarMenuHoverDownloads.swift
//  Nook
//
//  Created by Maciek Bagiński on 23/09/2025.
//

import SwiftUI
import UniformTypeIdentifiers
import AppKit
import NookDesign
import NookUI

struct SidebarMenuHoverDownloads: View {
    @EnvironmentObject var browserManager: BrowserManager
    @State private var itemsVisible: [Bool] = []
    let isVisible: Bool

    /// Shown only while there is something to list; the sidebar leaves it out otherwise.
    var body: some View {
        // Once per render: it sorts, and the rows used to ask per row.
        // Oldest first, so the newest sits at the bottom, next to the Library button the list rises from.
        let downloads = Array(browserManager.downloadManager.recentDownloads.reversed())
        VStack(spacing: NookDesign.Spacing.rowGap) {
            ForEach(Array(downloads.enumerated()), id: \.element.id) { index, download in
                let shown = index < itemsVisible.count && itemsVisible[index]
                SidebarMenuHoverDownloadItem(download: download)
                    .offset(y: shown ? 0 : 16)
                    .opacity(shown ? 1 : 0)
                    .blur(radius: shown ? 0 : 4)
                    .animation(
                        .interpolatingSpring(Spring(response: 0.32, dampingRatio: 0.86))
                            .delay(Double(downloads.count - index) * 0.04),
                        value: shown
                    )
            }
        }
        // Arc's recent downloads: rows straight on the sidebar, no card, rising in one by one.
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
        .onAppear {
            updateItemsVisible(count: downloads.count)
            if isVisible {
                show()
            } else {
                hide()
            }
        }
        .onChange(of: isVisible) { _, newValue in
            updateItemsVisible(count: downloads.count)
            if newValue {
                show()
            } else {
                hide()
            }
        }
        .onChange(of: downloads.count) { _, count in
            updateItemsVisible(count: count)
        }
    }

    private func updateItemsVisible(count: Int) {
        // FORK: rows added or removed while the list is up stay shown; resetting to false made the
        // whole list fade away after a Move to Trash, with nothing to bring it back.
        if itemsVisible.count != count {
            itemsVisible = Array(repeating: isVisible, count: count)
        }
    }

    func show() {
        for index in 0 ..< itemsVisible.count {
            DispatchQueue.main.asyncAfter(
                deadline: .now() + Double(itemsVisible.count - index) * 0.01
            ) {
                if index < itemsVisible.count {
                    itemsVisible[index] = true
                }
            }
        }
    }

    func hide() {
        for index in 0 ..< itemsVisible.count {
            DispatchQueue.main.asyncAfter(
                deadline: .now() + Double(index) * 0.01
            ) {
                if index < itemsVisible.count {
                    itemsVisible[index] = false
                }
            }
        }
    }
}

struct SidebarMenuHoverDownloadItem: View {
    @State private var isHovering: Bool = false
    let download: Download

    private let iconSize: CGFloat = 40

    /// "40 minutes ago", in full as Arc writes it.
    private var timeAgoText: String {
        guard Date().timeIntervalSince(download.startDate) >= 60 else { return "Just now" }
        return download.startDate.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }

    private var statusText: String {
        switch download.state {
        case .downloading:
            return download.formattedProgress
        case .completed:
            return timeAgoText
        case .failed:
            return "Failed"
        case .cancelled:
            return "Cancelled"
        case .pending:
            return "Pending"
        case .paused:
            return "Paused · \(download.formattedDownloadedSize) of \(download.formattedFileSize)"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: NookDesign.Spacing.md) {
            Group {
                if download.state == .downloading {
                    CircularProgressView(progress: download.progress, size: 28)
                } else {
                    // A page-like tile: the file's own preview filling a small rounded card.
                    Image(nsImage: download.downloadThumbnail ?? download.icon)
                        .resizable()
                        .aspectRatio(contentMode: download.downloadThumbnail == nil ? .fit : .fill)
                        .frame(width: iconSize, height: iconSize)
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                }
            }
            .frame(width: iconSize, height: iconSize)
            .task(id: download.destinationURL) {
                if download.downloadThumbnail == nil, download.state == .completed { await download.loadThumbnail() }
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(download.displayName)
                    .id(download.displayName)
                    .transition(.blurReplace)
                    .font(NookDesign.Font.title)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                // Bytes while they are moving; otherwise the state in a word.
                Group {
                    if download.state == .downloading {
                        // Speed and time left once there is enough to measure them.
                        Text(download.bytesPerSecond > 0
                             ? "\(download.formattedDownloadedSize)/\(download.formattedFileSize) • \(download.formattedSpeed) • \(download.formattedTimeRemaining)"
                             : "\(download.formattedDownloadedSize)/\(download.formattedFileSize)")
                    } else {
                        Text(statusText)
                    }
                }
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 0)

            // FORK: pause, resume and cancel a download while it runs (from Zen).
            if download.state == .downloading || download.state == .paused {
                HStack(spacing: NookDesign.Spacing.sm) {
                    let paused = download.state == .paused
                    Button(paused ? "Resume" : "Pause", nookIcon: paused ? "play" : "pause") {
                        if paused { DownloadManager.shared.resumeDownload(download.id) } else { DownloadManager.shared.pauseDownload(download.id) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(NookIconButtonStyle())
                    .vegaHelp(paused ? "Resume" : "Pause", atOnce: true)
                    Button("Cancel", nookIcon: "xmark") {
                        DownloadManager.shared.cancelDownload(download.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(NookIconButtonStyle())
                    .vegaHelp("Cancel", atOnce: true)
                }
            } else if isHovering, let file {
                // A finished file's two most used actions, without opening the menu.
                HStack(spacing: NookDesign.Spacing.sm) {
                    Button("Show in Finder", nookIcon: "folder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(NookIconButtonStyle())
                        .vegaHelp("Show in Finder", atOnce: true)
                    Button("Copy", nookIcon: "doc.on.doc") { copy(file) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(NookIconButtonStyle())
                        .vegaHelp(isImage ? "Copy Image" : "Copy", atOnce: true)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, NookDesign.Spacing.xs)
        .padding(.vertical, NookDesign.Spacing.xs)
        .background(isHovering ? NookDesign.Surface.hover : .clear, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
        .contentShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
        .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
        .onHoverTracking { state in
            isHovering = state
        }
        // Double click first: a single click's preview would otherwise take the second one.
        .onTapGesture(count: 2) { if let file { NSWorkspace.shared.open(file) } }
        // Opens in place, as Arc does, rather than in Finder.
        .onTapGesture {
            if download.completedFile != nil { DownloadManager.shared.previewing = download }
        }
        .onDrag {
            // FORK: tells the sidebar to keep this list up until the mouse button is released.
            NotificationCenter.default.post(name: .downloadDragBegan, object: nil)
            return download.dragItemProvider()
        }
        // FORK: Arc's menu for a downloaded file.
        .vegaContextMenu { contextMenu }
    }

    // MARK: - Context menu

    private var file: URL? { download.completedFile }

    private var isImage: Bool {
        file.flatMap { UTType(filenameExtension: $0.pathExtension) }?.conforms(to: .image) ?? false
    }

    private func copy(_ file: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if isImage, let image = NSImage(contentsOf: file) { pasteboard.writeObjects([image]) }
        else { pasteboard.writeObjects([file as NSURL]) }
    }

    @ViewBuilder
    private var contextMenu: some View {
        if let file {
            Button(isImage ? "Copy Image" : "Copy") { copy(file) }
            VegaMenuDivider()
            Button("Send via iMessage") { NSSharingService(named: .composeMessage)?.perform(withItems: [file]) }
            Button("AirDrop") { NSSharingService(named: .sendViaAirDrop)?.perform(withItems: [file]) }
            VegaMenuDivider()
            if let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
                Button("Open in Preview") {
                    NSWorkspace.shared.open([file], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
                }
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            VegaMenuDivider()
        }
        if CaptureLibrary.shared.items.contains(where: { $0.id == download.id }) {
            Button("Move to Trash") { CaptureLibrary.shared.delete(download) }
        } else if CaptureLibrary.shared.systemShots.contains(where: { $0.id == download.id }) {
            Button("Move to Trash") { CaptureLibrary.shared.trash(download) }
        } else {
            Button("Hide from Vega") { DownloadManager.shared.removeDownload(download.id) }
            if file != nil {
                Button("Move to Trash") { DownloadManager.shared.moveToTrash(download) }
            }
        }
    }
}

extension Notification.Name {
    /// A download row started a drag out of the hover list.
    static let downloadDragBegan = Notification.Name("VegaDownloadDragBegan")
}
