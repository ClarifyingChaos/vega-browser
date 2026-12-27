// Licensed under GPL-3.0. See LICENSE.
//
//  CookieDetailsView.swift
//  Nook
//
//  Created by Jonathan Caudill on 15/08/2025.
//

import SwiftUI
import NookUI
import NookDesign

struct CookieDetailsView: View {
    let cookie: CookieInfo
    let cookieManager: CookieManager
    @Environment(\.dismiss) private var dismiss
    
    @State private var copied = false
    private let details: [String: String]
    
    init(cookie: CookieInfo, cookieManager: CookieManager) {
        self.cookie = cookie
        self.cookieManager = cookieManager
        self.details = cookieManager.getCookieDetails(cookie)
    }
    
    var body: some View {
        VegaDialogLayout(cookie.name, cookie.displayDomain, symbol: "info.circle") {
            Form {
                Section {
                    LabeledContent("Value") {
                        HStack(spacing: NookDesign.Spacing.sm) {
                            Text(cookie.value).font(NookDesign.Font.mono).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                            Button { copy(cookie.value) } label: { NookSymbol("doc.on.doc", size: 16) }
                                .accessibilityLabel("Copy Value")
                                .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: NookDesign.Radius.sm))
                                .vegaHelp("Copy Value")
                        }
                        .vegaRowIcons()
                    }
                    row("Expires", cookie.expirationStatus)
                    row("Path", cookie.path)
                    row("Size", cookie.sizeDescription)
                    row("Secure", cookie.isSecure ? "Yes" : "No")
                    row("HTTP only", cookie.isHTTPOnly ? "Yes" : "No")
                    row("Same site", cookie.sameSitePolicy)
                }
                Section {
                    VegaDialogRow(copied ? "Copied" : "Copy all details", symbol: copied ? "checkmark" : "doc.on.doc") {
                        copy(formatDetailsForClipboard())
                        copied = true
                    }
                }
            }
            .formStyle(.vegaDialog)
        } buttons: {
            Button("Delete", role: .destructive) {
                Task {
                    await cookieManager.deleteCookie(cookie)
                    dismiss()
                }
            }
            Button("Done") { dismiss() }.buttonStyle(.vegaDialogMain).keyboardShortcut(.defaultAction).vegaEscape { dismiss() }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        LabeledContent(name) { Text(value).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Helper Methods
    
    private func formatDetailsForClipboard() -> String {
        var text = "Cookie Details for \(cookie.name)\n"
        text += String(repeating: "=", count: 40) + "\n\n"
        
        for (key, value) in details.sorted(by: { $0.key < $1.key }) {
            text += "\(key): \(value)\n"
        }
        
        text += "\nFull Value:\n\(cookie.value)"
        
        return text
    }
}

#Preview {
    let sampleCookie = CookieInfo(from: HTTPCookie(properties: [
        .name: "session_id",
        .value: "abc123def456ghi789",
        .domain: ".example.com",
        .path: "/",
        .secure: true,
        .expires: Date().addingTimeInterval(86400)
    ])!)
    
    return CookieDetailsView(cookie: sampleCookie, cookieManager: CookieManager())
}
