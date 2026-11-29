// Licensed under GPL-3.0. See LICENSE.
// swiftc Nook/Managers/ExtensionManager/ExtensionCompatBridge.swift Nook/Managers/ExtensionManager/ExtensionCompatDownloads.swift scripts/tests/ExtensionDownloadsCheck.swift -o /tmp/extdownloads && /tmp/extdownloads

import Foundation

@main
struct ExtensionDownloadsCheck {
    @MainActor static func main() throws {
        typealias D = ExtensionCompatDownloads
        func request(_ options: [String: Any]) -> D.Request? { try? D.request(options).get() }

        precondition(request(["url": "https://example.com/a.png"])?.path == [])
        precondition(request(["url": "data:text/plain,hi", "filename": "sets/one/a.txt", "saveAs": true])
            == D.Request(url: URL(string: "data:text/plain,hi")!, path: ["sets", "one", "a.txt"], saveAs: true))
        // Only web and data addresses, plain GET.
        for url in ["file:///etc/passwd", "javascript:alert(1)", "ftp://x/y", "blob:https://a.test/1", ""] {
            precondition(request(["url": url]) == nil, url)
        }
        precondition(request(["url": "https://a.test/", "method": "POST"]) == nil)
        precondition(request(["url": "https://a.test/", "body": "x"]) == nil)
        precondition(request(["url": "https://a.test/", "headers": [["name": "Cookie", "value": "x"]]]) == nil)
        // No way out of Downloads, no hidden files.
        for name in ["../x", "a/../../x", "/etc/x", "a//b", "a/", ".zshrc", "a/.hidden", "..\\x", "C:x", "a/b/c/d/e/f/g/h/i"] {
            precondition(request(["url": "https://a.test/", "filename": name]) == nil, name)
        }

        // A folder link inside Downloads that leads elsewhere is not followed.
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("ext-downloads-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        let root = tmp.appendingPathComponent("Downloads"), outside = tmp.appendingPathComponent("outside")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
        precondition(D.folder(for: ["a", "b", "f.txt"], in: root).path == root.appendingPathComponent("a/b").path)
        precondition(D.folder(for: ["link", "deep", "f.txt"], in: root) == root)
        precondition(!fm.fileExists(atPath: outside.appendingPathComponent("deep").path))
        precondition(D.folder(for: ["f.txt"], in: root) == root)

        let running = D.Status(state: .inProgress)
        precondition(D.change(1, from: running, to: D.Status(state: .inProgress, received: 10)) == nil)
        let done = D.change(1, from: running, to: D.Status(state: .complete, file: "/x"))!
        precondition((done["state"] as? [String: String])?["current"] == "complete" && done["id"] as? Int == 1)
        print("ExtensionDownloadsCheck passed")
    }
}
