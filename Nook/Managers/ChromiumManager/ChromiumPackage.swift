// Licensed under GPL-3.0. See LICENSE.
//
// A store extension's checked package, unpacked as Chromium's extensions page loads it.

import Foundation

enum ChromiumPackage {
    /// Removes every package in `folder` (one folder per extension, in it one per version) not among `versions`.
    static func tidy(_ folder: URL, keeping versions: [String: Set<String>]) {
        let files = FileManager.default
        for id in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let place = folder.appendingPathComponent(id)
            guard let kept = versions[id] else { try? files.removeItem(at: place); continue }
            for version in (try? files.contentsOfDirectory(atPath: place.path)) ?? [] where !kept.contains(version) {
                try? files.removeItem(at: place.appendingPathComponent(version))
            }
        }
    }

    /// `key` is the one the store signed it with, which keeps the extension's ID.
    static func unpack(_ zip: Data, key: Data, to place: URL) throws {
        let files = FileManager.default
        let work = place.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }
        let file = work.appendingPathComponent("package.zip"), content = work.appendingPathComponent("content")
        try zip.write(to: file)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", file.path, "-d", content.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        // A link could lead a page to files outside the package.
        for case let item as URL in files.enumerator(at: content, includingPropertiesForKeys: [.isSymbolicLinkKey]) ?? .init()
            where try item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true { throw CocoaError(.fileReadCorruptFile) }
        // The store's own record, which Chromium refuses in an unpacked package.
        try? files.removeItem(at: content.appendingPathComponent("_metadata"))
        let manifest = content.appendingPathComponent("manifest.json")
        guard var fields = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest), options: .json5Allowed) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        fields["key"] = key.base64EncodedString()
        try JSONSerialization.data(withJSONObject: fields).write(to: manifest)
        try? files.removeItem(at: place)
        try files.moveItem(at: content, to: place)
    }
}
