// Licensed under GPL-3.0. See LICENSE.
//
//  WebApp.swift
//  NookWeb
//
//  FORK: a site installed as an app: a small app in ~/Applications that asks Vega to open the site in a window of its own.
//  The app itself is the only record of it, so moving it to the Trash is all it takes to remove it.
//

import Foundation

public struct WebApp: Equatable, Sendable {
    public let id: String
    public let name: String
    public let start: URL
    let scope: URL
    /// The profile it was installed from, whose sign-ins it uses.
    public let profile: UUID

    /// From the page's web app manifest. nil when the site may not name such an app: only its own addresses count.
    public init?(manifest: [String: Any], at file: URL, page: URL, profile: UUID) {
        guard let start = URL(string: manifest["start_url"] as? String ?? page.absoluteString, relativeTo: file)?.absoluteURL,
              Self.isSecure(start), Self.origin(start) == Self.origin(page) else { return nil }
        self.start = start
        let folder = URL(string: ".", relativeTo: start)?.absoluteURL ?? start
        let scope = (manifest["scope"] as? String).flatMap { URL(string: $0, relativeTo: file)?.absoluteURL }
        self.scope = scope.flatMap { Self.contains(start, in: $0) ? $0 : nil } ?? folder
        let names = [manifest["name"], manifest["short_name"], page.host].compactMap { ($0 as? String).map(Self.fileName) }
        name = names.first { !$0.isEmpty } ?? "Web App"
        id = UUID().uuidString
        self.profile = profile
    }

    /// The largest picture up to 1024 points the manifest offers for any use.
    public static func icon(in manifest: [String: Any], at file: URL) -> URL? {
        let icons = (manifest["icons"] as? [[String: Any]] ?? []).compactMap { icon -> (url: URL, size: Int)? in
            guard (icon["purpose"] as? String ?? "any").contains("any"), let src = icon["src"] as? String,
                  let url = URL(string: src, relativeTo: file)?.absoluteURL, isSecure(url) else { return nil }
            let size = (icon["sizes"] as? String ?? "").split(separator: " ").compactMap { Int($0.lowercased().split(separator: "x").first ?? "") }.max()
            return (url, size ?? 0)
        }
        return icons.filter { $0.size <= 1024 }.max { $0.size < $1.size }?.url
    }

    public func contains(_ url: URL) -> Bool { Self.contains(url, in: scope) }

    private static func contains(_ url: URL, in scope: URL) -> Bool {
        origin(url) == origin(scope) && (url.path(percentEncoded: true) + "/").hasPrefix(scope.path(percentEncoded: true))
    }
    private static func origin(_ url: URL) -> String {
        "\(url.scheme?.lowercased() ?? "")://\(url.host?.lowercased() ?? ""):\(url.port ?? (url.scheme?.lowercased() == "http" ? 80 : 443))"
    }
    private static func isSecure(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" || (url.scheme?.lowercased() == "http" && ["localhost", "127.0.0.1"].contains(url.host))
    }
    /// A site's word, made safe as a file's name.
    private static func fileName(_ text: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines).union(.illegalCharacters)
        let words = text.unicodeScalars.filter { !bad.contains($0) && $0.properties.generalCategory != .format }
        return String(String.UnicodeScalarView(words).prefix(60)).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
    }

    // MARK: The app

    public static var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true) }

    /// The app at `file`, if it is one `owner` (a bundle id) made.
    init?(at file: URL, owner: String) {
        guard let info = NSDictionary(contentsOf: file.appendingPathComponent("Contents/Info.plist")), info["VegaWebAppOwner"] as? String == owner,
              let id = info["VegaWebAppID"] as? String, let name = info["CFBundleName"] as? String,
              let start = (info["VegaWebAppStart"] as? String).flatMap(URL.init(string:)), Self.isSecure(start),
              let scope = (info["VegaWebAppScope"] as? String).flatMap(URL.init(string:)),
              let profile = (info["VegaWebAppProfile"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        (self.id, self.name, self.start, self.scope, self.profile) = (id, name, start, scope, profile)
    }

    /// Every app `owner` made that is still there.
    public static func installed(by owner: String, in folder: URL = folder) -> [WebApp] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "app" }.compactMap { WebApp(at: $0, owner: owner) }
    }

    /// Makes the app. A file of the same name is never replaced: the site's address tells the two apart.
    @discardableResult
    public func write(icon: Data, owner: String, vega: URL = Bundle.main.bundleURL, in folder: URL = folder) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = [name, "\(name) (\(start.host ?? "site"))", "\(name) (\(id))"]
        let file = names.map { folder.appendingPathComponent($0 + ".app", isDirectory: true) }.first { !files.fileExists(atPath: $0.path) }
        guard let file else { throw CocoaError(.fileWriteFileExists) }
        let made = files.temporaryDirectory.appendingPathComponent(id + ".app", isDirectory: true)
        defer { try? files.removeItem(at: made) }
        let contents = made.appendingPathComponent("Contents")
        for part in ["MacOS", "Resources"] { try files.createDirectory(at: contents.appendingPathComponent(part), withIntermediateDirectories: true) }
        let info: [String: Any] = [
            "CFBundleIdentifier": "\(owner).webapp.\(id)", "CFBundleName": name, "CFBundleDisplayName": name, "CFBundleExecutable": "open",
            "CFBundleIconFile": "icon", "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0",
            "LSUIElement": true,  // Vega shows the window; this one only asks for it.
            "LSArchitecturePriority": ["arm64"],  // Else macOS may offer Rosetta for an app that is a script.
            "VegaWebAppOwner": owner, "VegaWebAppID": id, "VegaWebAppStart": start.absoluteString, "VegaWebAppScope": scope.absoluteString,
            "VegaWebAppProfile": profile.uuidString]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        try icon.write(to: contents.appendingPathComponent("Resources/icon.icns"))
        // Nothing of the site's is in the script. The Vega that made it, or once that has moved, wherever it is now.
        let path = "'" + vega.path.replacingOccurrences(of: "'", with: "'\\''") + "'", link = "'vega://app?id=\(id)'"
        let script = contents.appendingPathComponent("MacOS/open")
        try Data("#!/bin/sh\n/usr/bin/open -a \(path) \(link) || exec /usr/bin/open -b \(owner) \(link)\n".utf8).write(to: script)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try files.moveItem(at: made, to: file)
        return file
    }

    /// The app a vega://app link names.
    public static func id(in link: URL) -> String? {
        guard link.scheme?.lowercased() == "vega", link.host?.lowercased() == "app" else { return nil }
        return URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value
    }

    /// In the app's own window, sites ask whether they run as an app; Chromium knows only its tabs.
    /// shortcut: scripts only, not a style sheet's @media, until Chromium can be told.
    static let displayMode = """
        const match = window.matchMedia;
        window.matchMedia = query => match.call(window, String(query).replace(/\\(\\s*display-mode\\s*:\\s*([a-z-]+)\\s*\\)/gi,
            (_, mode) => mode.toLowerCase() === 'standalone' ? '(min-width: 0px)' : '(max-width: 0px)'));
        """
}
