// Licensed under GPL-3.0. See LICENSE.
//
//  ChromiumManifestCheck.swift
//  Nook
//
//  Vega takes only a Chromium manifest signed with its update key, unchanged, and only the file it names:
//
//    swiftc -parse-as-library Nook/Managers/ChromiumManager/ChromiumManifest.swift scripts/tests/ChromiumManifestCheck.swift -o /tmp/chromium-manifest-check && /tmp/chromium-manifest-check
//

import CryptoKit
import Foundation

@main
enum ChromiumManifestCheck {
    static func main() throws {
        let key = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
        let mine = key.publicKey.rawRepresentation.base64EncodedString()
        let content = Data("chromium".utf8)
        let hash = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        let json = Data(#"{"build":2,"version":"158.0.1.2","url":"https://example.com/c.zip","size":8,"sha256":"\#(hash)","vega":170}"#.utf8)
        func file(_ manifest: Data, by signer: Curve25519.Signing.PrivateKey, of signed: Data? = nil) throws -> Data {
            let signature = try signer.signature(for: signed ?? manifest)
            return Data(#"{"manifest":"\#(manifest.base64EncodedString())","signature":"\#(signature.base64EncodedString())"}"#.utf8)
        }
        let good = ChromiumManifest(signed: try file(json, by: key), key: mine)
        precondition(good?.build == 2 && good?.vega == 170, "a signed manifest is read")
        let foreign = try file(json, by: other)
        precondition(ChromiumManifest(signed: foreign, key: mine) == nil, "another key's is refused")
        let changed = Data(String(decoding: json, as: UTF8.self).replacingOccurrences(of: "example.com", with: "evil.test").utf8)
        let altered = try file(changed, by: key, of: json)
        precondition(ChromiumManifest(signed: altered, key: mine) == nil, "a changed one is refused")
        precondition(ChromiumManifest(signed: json, key: mine) == nil, "an unsigned one is refused")

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try content.write(to: url)
        let same = try good!.matches(url)
        precondition(same, "the named file passes")
        try Data("chromiun".utf8).write(to: url)
        let different = try !good!.matches(url)
        precondition(different, "another of the same size does not")
        print("ChromiumManifestCheck passed")
    }
}
