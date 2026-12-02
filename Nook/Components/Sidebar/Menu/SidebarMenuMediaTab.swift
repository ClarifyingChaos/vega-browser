// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarMenuMediaTab.swift
//  Nook
//
//  FORK: Arc's Media view in the Library: the images and videos you downloaded, every capture you took and the
//  Mac's screenshots, as large previews grouped by day, with a search field and filters on top. Captures are kept in
//  Vega's own folder, so all of them are listed whichever folder you also saved a copy to.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import NookDesign
import NookUI

struct SidebarMenuMediaTab: View {
    @EnvironmentObject var browserManager: BrowserManager
    @State private var text = ""

    private func isVideo(_ download: Download) -> Bool? {
        guard download.state == .completed, let file = download.completedFile,
              let type = UTType(filenameExtension: file.pathExtension) else { return nil }
        if type.conforms(to: .image) { return false }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return true }
        return nil
    }

    private enum Filter: String, CaseIterable {
        case all = "All", captures = "Captures", screenshots = "Screenshots", downloads = "Downloads"
    }
    @State private var filter = Filter.all

    private struct Item: Identifiable {
        let download: Download
        let source: MediaTile.Source
        var id: UUID { download.id }
    }

    private var items: [Item] {
        let captures = CaptureLibrary.shared.items.map { Item(download: $0, source: .capture) }
        let shots = CaptureLibrary.shared.systemShots.map { Item(download: $0, source: .screenshot) }
        // A file that is both a download and a screenshot (the Downloads folder as the screenshot folder) shows once.
        let known = Set((captures + shots).compactMap { $0.download.destinationURL?.path })
        let media = browserManager.downloadManager.allDownloads
            .filter { isVideo($0) != nil && !known.contains($0.destinationURL?.path ?? "") }
            .map { Item(download: $0, source: .download) }
        let shown: [Item]
        switch filter {
        case .all: shown = captures + shots + media
        case .captures: shown = captures
        case .screenshots: shown = shots
        case .downloads: shown = media
        }
        return shown.filter { item in
            text.isEmpty
                || item.download.displayName.localizedCaseInsensitiveContains(text)
                || item.download.originalURL.absoluteString.localizedCaseInsensitiveContains(text)
        }.sorted { $0.download.startDate > $1.download.startDate }
    }

    /// Newest first, under Today, Yesterday and Earlier; a day with nothing has no heading.
    private func days(_ items: [Item]) -> [(title: String, items: [Item])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: items) { item in
            calendar.isDateInToday(item.download.startDate) ? 0 : (calendar.isDateInYesterday(item.download.startDate) ? 1 : 2)
        }
        return zip(0..., ["Today", "Yesterday", "Earlier"]).compactMap { key, title in groups[key].map { (title, $0) } }
    }

    var body: some View {
        let items = items
        let _ = CaptureLibrary.shared.loadIfNeeded()
        ScrollView {
            if items.isEmpty {
                VStack(spacing: NookDesign.Spacing.md) {
                    Image(systemName: text.isEmpty ? "photo.on.rectangle" : "magnifyingglass")
                        .font(NookDesign.Font.titleLarge)
                        .foregroundStyle(.tertiary)
                    Text(text.isEmpty ? "No media yet" : "No media found")
                        .font(NookDesign.Font.body)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, NookDesign.Spacing.xxxl)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: NookDesign.Spacing.md)],
                          alignment: .leading, spacing: NookDesign.Spacing.md) {
                    ForEach(days(items), id: \.title) { day in
                        Section {
                            ForEach(day.items) { item in
                                MediaTile(download: item.download, isVideo: isVideo(item.download) == true, source: item.source)
                            }
                        } header: {
                            Text(day.title)
                                .font(NookDesign.Font.label)
                                .foregroundStyle(.secondary)
                                .padding(.top, NookDesign.Spacing.md)
                        }
                    }
                }
                .padding(.horizontal, NookDesign.Spacing.md)
                .padding(.bottom, NookDesign.Spacing.md)
            }
        }
        // The macOS screenshots are read when the tab opens and again every few seconds while it is up.
        .task {
            while !Task.isCancelled {
                CaptureLibrary.shared.refreshSystemShots()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        // Same header as History and Downloads: the field floats over the grid, padding included.
        .nookScrollHeader {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
                SidebarMenuSearchField(prompt: "Search Media...", text: $text)
                HStack(spacing: NookDesign.Spacing.sm) {
                    ForEach(Filter.allCases, id: \.self) { choice in
                        let chosen = filter == choice
                        Button(choice.rawValue) { filter = choice }
                            .buttonStyle(.plain)
                            .font(NookDesign.Font.secondary)
                            .lineLimit(1)
                            .foregroundStyle(chosen ? AnyShapeStyle(NookDesign.Surface.page) : AnyShapeStyle(.primary))
                            .padding(.horizontal, NookDesign.Spacing.md)
                            .padding(.vertical, NookDesign.Spacing.xs)
                            .background(chosen ? Color.primary : NookDesign.Surface.hover, in: NookDesign.Radius.shape(NookDesign.Tab.radius))
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            }
            .padding(NookDesign.Spacing.md)
        }
    }
}

/// A large preview filling its tile. Under the pointer it says what it is and offers Copy and Save.
private struct MediaTile: View {
    let download: Download
    let isVideo: Bool
    enum Source { case download, capture, screenshot }
    var source: Source = .download
    private var isCapture: Bool { source == .capture }
    @EnvironmentObject private var browserManager: BrowserManager
    @State private var isHovering = false

    private var shape: some InsettableShape { NookDesign.Radius.shape(NookDesign.Tab.radius) }

    var body: some View {
        NookDesign.Surface.fill
            .aspectRatio(16 / 10, contentMode: .fit)
            .overlay {
                if let picture = download.downloadThumbnail {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(nsImage: download.icon).resizable().aspectRatio(contentMode: .fit).padding(NookDesign.Spacing.xl)
                }
            }
            .clipShape(shape)
            .overlay(alignment: .bottomLeading) {
                if isHovering {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(download.displayName).lineLimit(1).truncationMode(.middle)
                        Text(download.startDate.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.white.opacity(0.75))
                    }
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.white)
                    .padding(NookDesign.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                    .clipShape(shape)
                    .allowsHitTesting(false)
                } else if isVideo {
                    Image(systemName: "play.fill")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.white)
                        .padding(NookDesign.Spacing.xs)
                        .background(Color.black.opacity(0.55), in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                        .padding(NookDesign.Spacing.sm)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isHovering, download.completedFile != nil {
                    HStack(spacing: NookDesign.Spacing.xs) {
                        quick("Copy", "doc.on.doc", copy)
                        quick("Save As…", "square.and.arrow.down") { browserManager.saveCaptureAs(download) }
                    }
                    .padding(NookDesign.Spacing.sm)
                }
            }
            .overlay(shape.strokeBorder(isHovering ? Color.primary.opacity(0.4) : NookDesign.Surface.hairline, lineWidth: 1))
            .contentShape(shape)
            .scaleEffect(isHovering ? 1.02 : 1)
            .animation(NookDesign.Motion.quick, value: isHovering)
            .onHoverTracking { isHovering = $0 }
            .vegaHelp(download.displayName)
            .accessibilityLabel(download.displayName)
            .task(id: download.destinationURL) {
                if download.downloadThumbnail == nil { await download.loadThumbnail(size: CGSize(width: 480, height: 300)) }
            }
            .onTapGesture(count: 2) { if let file = download.completedFile { NSWorkspace.shared.open(file) } }
            .onTapGesture { DownloadManager.shared.previewing = download }
            .onDrag { download.dragItemProvider() }
            .vegaContextMenu {
                if let file = download.completedFile {
                    Button("Open") { NSWorkspace.shared.open(file) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                    VegaMenuDivider()
                }
                if isCapture {
                    Button("Save As…") { browserManager.saveCaptureAs(download) }
                    VegaMenuDivider()
                    Button("Move to Trash") { CaptureLibrary.shared.delete(download) }
                } else if source == .screenshot {
                    VegaMenuDivider()
                    Button("Move to Trash") { CaptureLibrary.shared.trash(download) }
                } else {
                    Button("Hide from Vega") { DownloadManager.shared.removeDownload(download.id) }
                    if download.completedFile != nil {
                        Button("Move to Trash") { DownloadManager.shared.moveToTrash(download) }
                    }
                }
            }
    }

    private func quick(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NookSymbol(icon, size: NookDesign.Size.favicon)
                .foregroundStyle(.white)
                .frame(width: NookDesign.Size.rowButton, height: NookDesign.Size.rowButton)
                .background(Color.black.opacity(0.65), in: NookDesign.Radius.shape(NookDesign.Radius.sm))
        }
        .buttonStyle(.plain)
        .vegaHelp(title)
        .accessibilityLabel(title)
    }

    /// The picture itself for an image, the file for anything else.
    private func copy() {
        guard let file = download.completedFile else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !isVideo, let image = NSImage(contentsOf: file) { pasteboard.writeObjects([image]) }
        else { pasteboard.writeObjects([file as NSURL]) }
    }
}
