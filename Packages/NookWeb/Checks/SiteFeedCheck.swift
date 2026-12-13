// Licensed under GPL-3.0. See LICENSE.
// swiftc Packages/NookWeb/Sources/NookWeb/SiteFeed.swift Packages/NookWeb/Checks/SiteFeedCheck.swift -o /tmp/sitefeed && /tmp/sitefeed

import Foundation

@main
struct SiteFeedCheck {
    static func main() {
        // Gmail's inbox feed: unread count, sender, subject, a line, the time.
        let gmail = """
        <?xml version="1.0" encoding="UTF-8"?><feed version="0.3" xmlns="http://purl.org/atom/ns#">
        <title>Gmail - Inbox</title><fullcount>12</fullcount>
        <entry><title>Design review moved</title><summary>Hi, the room was double-booked</summary>
        <link rel="alternate" href="https://mail.google.com/mail/u/0?message_id=1" type="text/html"/>
        <modified>2026-12-13T10:42:00Z</modified><author><name>Priya Raman</name><email>p@example.com</email></author></entry>
        </feed>
        """
        let mail = SiteFeed.parse(Data(gmail.utf8))
        precondition(mail?.unread == 12)
        precondition(mail?.entries.count == 1)
        let first = mail!.entries[0]
        precondition(first.title == "Design review moved" && first.author == "Priya Raman")
        precondition(first.summary == "Hi, the room was double-booked" && first.date != nil)
        precondition(first.url.absoluteString == "https://mail.google.com/mail/u/0?message_id=1")

        // RSS with HTML in the description and an RFC 822 date.
        let rss = """
        <rss version="2.0"><channel><title>Blog</title>
        <item><title>Why WebKit feels fast</title><link>https://blog.example.com/webkit</link>
        <description><![CDATA[<p>Short &amp; sweet</p>]]></description><pubDate>Mon, 08 Dec 2026 09:00:00 +0000</pubDate></item>
        <item><title>No link here</title></item></channel></rss>
        """
        let posts = SiteFeed.parse(Data(rss.utf8))
        precondition(posts?.entries.count == 1, "an item without a link is skipped")
        precondition(posts?.entries[0].summary == "Short & sweet" && posts?.entries[0].date != nil)

        // Not a feed.
        precondition(SiteFeed.parse(Data("<html><body>hi</body></html>".utf8)) == nil)

        // Finding the feed: same site only.
        let base = URL(string: "https://www.example.com/")!
        let page = """
        <link rel="stylesheet" href="/a.css"><link rel='alternate' type='application/rss+xml' href='https://feeds.other.net/x'>
        <link type="application/atom+xml" rel="alternate" href="/feed.xml?a=1&amp;b=2">
        """
        precondition(SiteFeed.feedURL(inPage: page, base: base)?.absoluteString == "https://www.example.com/feed.xml?a=1&b=2")
        precondition(SiteFeed.feedURL(inPage: "<link rel=\"alternate\" type=\"application/rss+xml\" href=\"https://feeds.other.net/x\">", base: base) == nil)
        precondition(SiteFeed.sameSite(URL(string: "https://blog.example.com/f")!, base))

        precondition(SiteFeed.isGmail(URL(string: "https://mail.google.com/mail/u/0/")!))
        precondition(!SiteFeed.isGmail(URL(string: "https://www.google.com/")!))
        precondition(SiteFeed.gmailFeed(for: URL(string: "https://mail.google.com/mail/u/1/#inbox")!).absoluteString == "https://mail.google.com/mail/u/1/feed/atom")
        precondition(SiteFeed.gmailFeed(for: URL(string: "https://gmail.com")!).absoluteString == "https://mail.google.com/mail/u/0/feed/atom")
        print("SiteFeedCheck passed")
    }
}
