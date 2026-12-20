// Licensed under GPL-3.0. See LICENSE.
//
//  ChromiumPackageCheck.swift
//  Nook
//
//  A store package unpacked for Chromium keeps the store's key, loses the store's own record, and may hold no links:
//
//    swiftc -parse-as-library Nook/Managers/ChromiumManager/ChromiumPackage.swift scripts/tests/ChromiumPackageCheck.swift -o /tmp/chromium-package-check && /tmp/chromium-package-check
//

import Foundation

@main
enum ChromiumPackageCheck {
    static func main() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        try files.createDirectory(at: source.appendingPathComponent("_metadata"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: source.appendingPathComponent("_metadata/verified_contents.json"))
        try Data("{ \"name\": \"Lab\", /* a comment, as Chrome allows */ \"manifest_version\": 3 }".utf8).write(to: source.appendingPathComponent("manifest.json"))
        func zipped(_ name: String) throws -> Data {
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zip.currentDirectoryURL = source
            zip.arguments = ["-q", "-r", "-y", root.appendingPathComponent(name).path, "."]
            try zip.run()
            zip.waitUntilExit()
            return try Data(contentsOf: root.appendingPathComponent(name))
        }
        let place = root.appendingPathComponent("packages/abc/1.0")
        try ChromiumPackage.unpack(try zipped("good.zip"), key: Data([1, 2, 3]), to: place)
        let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: place.appendingPathComponent("manifest.json"))) as? [String: Any]
        precondition(manifest?["key"] as? String == "AQID" && manifest?["name"] as? String == "Lab", "the key is in the manifest")
        precondition(!files.fileExists(atPath: place.appendingPathComponent("_metadata").path), "the store's record is gone")
        let left = try files.contentsOfDirectory(atPath: place.deletingLastPathComponent().path)
        precondition(left == ["1.0"], "no working folder stays")

        try files.createSymbolicLink(atPath: source.appendingPathComponent("link").path, withDestinationPath: "/etc/hosts")
        let linked = try zipped("linked.zip"), other = root.appendingPathComponent("packages/abc/2.0")
        precondition((try? ChromiumPackage.unpack(linked, key: Data(), to: other)) == nil && !files.fileExists(atPath: other.path), "a link is refused")

        let packages = root.appendingPathComponent("kept")
        for path in ["abc/1.0", "abc/2.0", "gone/1.0"] {
            try files.createDirectory(at: packages.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        ChromiumPackage.tidy(packages, keeping: ["abc": ["2.0"]])
        let extensions = try files.contentsOfDirectory(atPath: packages.path), versions = try files.contentsOfDirectory(atPath: packages.appendingPathComponent("abc").path)
        precondition(extensions == ["abc"] && versions == ["2.0"], "a removed extension and an old version go, nothing else")
        print("ChromiumPackageCheck passed")
    }
}
