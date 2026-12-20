// Licensed under GPL-3.0. See LICENSE.
//
// What Vega may download as Chromium: chromium.json beside the update feed, signed with the same key as Vega's updates.
// The file is {"manifest": <base64 JSON>, "signature": <base64 Ed25519 of those bytes>}.

import CryptoKit
import Foundation

struct ChromiumManifest: Decodable, Equatable {
    /// Vega Chromium's own number, one higher with each build (CFBundleVersion); `version` is Chromium's, to show.
    let build: Int
    let version: String
    let url: URL
    let size: Int64
    let sha256: String
    /// The oldest Vega build it works with.
    let vega: Int

    /// Nil unless the signature is the key's and every field is there.
    init?(signed file: Data, key: String) {
        struct Envelope: Decodable { let manifest: Data; let signature: Data }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: file),
              let key = Data(base64Encoded: key).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }),
              key.isValidSignature(envelope.signature, for: envelope.manifest),
              let manifest = try? JSONDecoder().decode(Self.self, from: envelope.manifest), manifest.size > 0 else { return nil }
        self = manifest
    }

    /// Whether the downloaded file is the one the manifest names.
    func matches(_ file: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256(), read: Int64 = 0
        while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty { hash.update(data: part); read += Int64(part.count) }
        return read == size && hash.finalize().map { String(format: "%02x", $0) }.joined() == sha256.lowercased()
    }
}
