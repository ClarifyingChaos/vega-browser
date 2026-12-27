// Licensed under GPL-3.0. See LICENSE.
//
//  WebAppCheck.swift
//
//  A site's manifest to an app on disk and back: only its own addresses, a safe file name, nothing replaced.
//
//    swiftc Packages/NookWeb/Sources/NookWeb/WebApp.swift Packages/NookWeb/Checks/WebAppCheck.swift \
//           -o /tmp/web-app-check && /tmp/web-app-check
//

import Foundation

@main
struct WebAppCheck {
    static let file = URL(string: "https://a.test/x/manifest.json")!, page = URL(string: "https://a.test/x/home")!, profile = UUID()
    static func app(_ manifest: [String: Any]) -> WebApp? { WebApp(manifest: manifest, at: file, page: page, profile: profile) }

    static func main() throws {
        let plain = app(["name": "A", "start_url": "./go?s=1", "scope": "/x/"])!
        precondition(plain.start.absoluteString == "https://a.test/x/go?s=1")
        precondition(plain.contains(page) && !plain.contains(URL(string: "https://a.test/y")!) && !plain.contains(URL(string: "https://b.test/x/home")!))
        precondition(!plain.contains(URL(string: "http://a.test/x/home")!), "another scheme is another site")
        precondition(app(["start_url": "https://b.test/"]) == nil, "another site's address")
        precondition(app(["start_url": "javascript:alert(1)"]) == nil)
        precondition(app(["name": "A", "start_url": "/x/", "scope": "/elsewhere/"])!.contains(page), "a scope without its start is not used")
        precondition(app(["name": "A"])!.start == page)
        precondition(app(["name": "../../.Evil:\n/App\u{202E}"])!.name == "EvilApp")
        precondition(app(["name": "/.", "short_name": "Short"])!.name == "Short")
        precondition(app(["name": String(repeating: "n", count: 500)])!.name.count == 60)

        let icons: [String: Any] = ["icons": [["src": "s.png", "sizes": "48x48 192x192"], ["src": "/b.png", "sizes": "512x512"],
                                              ["src": "m.png", "sizes": "1024x1024", "purpose": "maskable"], ["src": "file:///etc/x", "sizes": "600x600"]]]
        precondition(WebApp.icon(in: icons, at: file)?.absoluteString == "https://a.test/b.png")
        precondition(WebApp.icon(in: [:], at: file) == nil)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("web-app-check-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try plain.write(icon: Data([1]), owner: "test.vega", vega: URL(fileURLWithPath: "/It's $(x)/Vega.app"), in: folder)
        let second = try app(["name": "A"])!.write(icon: Data([1]), owner: "test.vega", in: folder)
        precondition(first.lastPathComponent == "A.app" && second.lastPathComponent == "A (a.test).app", "nothing is replaced")
        precondition(FileManager.default.isExecutableFile(atPath: first.appendingPathComponent("Contents/MacOS/open").path))
        let script = try String(contentsOf: first.appendingPathComponent("Contents/MacOS/open"), encoding: .utf8)
        precondition(script.contains(#"open -a '/It'\''s $(x)/Vega.app' 'vega://app?id="#), "a path is only ever a path: \(script)")
        let found = WebApp.installed(by: "test.vega", in: folder)
        precondition(found.count == 2 && found.contains(plain), "read back as written")
        precondition(WebApp.installed(by: "other", in: folder).isEmpty, "another Vega's apps are not this one's")
        precondition(WebApp.id(in: URL(string: "vega://app?id=\(plain.id)")!) == plain.id && WebApp.id(in: URL(string: "vega://open?id=1")!) == nil)
        print("WebAppCheck passed")
    }
}
