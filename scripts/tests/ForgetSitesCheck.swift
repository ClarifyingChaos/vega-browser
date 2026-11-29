// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookSettings/Sources/NookSettings/ForgetSites.swift scripts/tests/ForgetSitesCheck.swift -o /tmp/forgetsites && /tmp/forgetsites

@main
struct ForgetSitesCheck {
    static func main() {
        func goes(_ record: String, marked: [String], open: [String] = []) -> Bool {
            ForgetSites.forgets(record: record, marked: marked, openHosts: open)
        }
        precondition(goes("example.com", marked: ["example.com"]))
        // A marked subdomain takes its whole domain, as WebKit keeps the data.
        precondition(goes("google.com", marked: ["mail.google.com"]))
        // Nothing marked, another site, and a name that only ends alike stay.
        precondition(!goes("example.com", marked: []))
        precondition(!goes("other.com", marked: ["example.com"]))
        precondition(!goes("ample.com", marked: ["example.com"]))
        precondition(!goes("sub.example.com", marked: ["example.com"]))
        // A tab anywhere on the domain keeps it, whatever the case or subdomain.
        precondition(!goes("example.com", marked: ["example.com"], open: ["WWW.Example.com"]))
        precondition(!goes("google.com", marked: ["mail.google.com"], open: ["docs.google.com"]))
        precondition(goes("example.com", marked: ["example.com"], open: ["notexample.com"]))
        print("ForgetSitesCheck passed")
    }
}
