// Licensed under GPL-3.0. See LICENSE.
// Generated from VEGA_CHANGELOG.md by scripts/gen-changelog.py. Do not edit.

let vegaChangelogMarkdown = #"""
# Vega changelog

What Vega changes on top of [Nook](https://github.com/nook-browser/Nook). Nook's own changes reach Vega when they are ported; they're in [CHANGELOG.md](CHANGELOG.md) and [Nook's releases](https://github.com/nook-browser/Nook/releases).

## Vega 1.9.25 (2026-12-27)

### New

- **Install web apps from Chromium pages.** When a site offers an install, such as Chrome Remote Desktop, Vega asks, then puts the app in your Applications folder. It opens in a window of its own, without tabs. To remove it, move it to the Trash.
- **Every dialog is redesigned.** A heading, one short line and the icon at the top right, with buttons of equal width you can see at a glance. Delete is red, and Return never deletes. A saved password, a cookie and a profile show their details as rows with small copy and show buttons, in place of a wall of buttons.

### Fixes

- **Chrome Remote Desktop's setup no longer stops** when it opens the extension store: the store opens in WebKit, and the site goes on once the extension is added.
- **A Chromium page that was covered by another window comes back** when you return to it, instead of staying blank.
- **A vega:// link that starts Vega is no longer lost.**
- **The name at the top of an extension's right-click menu** lines up with the rows under it.

### Privacy and security

- A web app is made only after you say so, and only for a secure site and its own pages. Its window shows the address whenever it is on another site, so no other page can pass for the app.
- Web apps can't be installed from an incognito window, and one that belongs to a locked profile does not open until you unlock it.
- Shorter dialogs still name the site that asks, and a sign-in still warns when the password would be sent unencrypted.

## Vega 1.9.24 (2026-12-24)

### Fixes

- **Chromium pages play H.264, HEVC and AAC**, so videos on Pinterest, X and the many other sites that use them play there too. The offer to open them in WebKit is gone.
- **Drag links, pictures and text out of Chromium pages**, or around in them, with the picture under the pointer as in WebKit.
- **Chromium pages can start a download from an extension**, so Chrome Remote Desktop can fetch its installer on a Mac that does not have it yet.
- **A site's settings count in Chromium too**: JavaScript, Mobile Site and Auto-Play now do there what they do in WebKit, also on sites that answer from the Mac itself.
- **Your tweaks work on Chromium pages**: YouTube, SponsorBlock, Hide Shorts, Reddit, Facebook, the picture and video download button, sites that open in a space of their own, Link Previews and link hints.
- **Chromium pages no longer flicker** after loading and when you switch tabs. Reading a page's colors for the bar around it redrew the page on screen.
- **Chrome Remote Desktop finds its app on your Mac**, in WebKit and in Chromium. Vega looked for apps installed for the whole Mac in the wrong folder, so the site kept asking to install it.
- **Shift, Caps Lock, Control, Option and Command work inside Remote Desktop** and other Chromium pages that pass on each key, so capital letters arrive on the other computer. The number pad and F13 to F20 are passed on too.
- **Dragging with the middle mouse button** works on Chromium pages, and a mouse's Back and Forward buttons no longer count as a middle click there.
- **Closing a Chromium tab no longer loses its download**: the file finishes, as in WebKit.
- **Vega recovers better when Chromium stops**: a new start is no longer shut down by the old one ending.
- **The ad blocker no longer hides innocent pages and pictures** whose address only begins like a blocked one, such as Google's holiday pictures. Ads and trackers are blocked as before.
- **YouTube's Sponsored tiles and other ad boxes are hidden again.** The filter lists had grown past Vega's limit, and the rules that hide things, Vega's own for YouTube among them, were the ones left out.
- **YouTube tweaks work again on more of the site.** Frame thumbnails also cover custom thumbnails, and hiding Shorts also hides it from the wide menu.
- **Games and 3D pages can capture the mouse** in WebKit, which Vega always refused before. Escape gives it back.
- **Switching away from a Chromium tab is smoother**, most of all on Retina displays.
- **The extension stores always open in WebKit**, where Vega can add extensions, also from a link on a Chromium page.
- **The Library's last buttons and Back can be reached in a short window**, View says Hide Library while it is open, and more buttons have names for VoiceOver.
- **Console, Network and Performance are gone from the developer bar**, along with Developer Panel in the View menu. They only opened Ask Vega; Web Inspector has all three, and the error count in the address bar now opens it.

### Privacy and security

- Chromium pages now follow Vega's privacy settings that only WebKit followed before: trackers are removed from links you open, known redirectors are skipped, Warn Before HTTP asks first, and calls can be kept to a relay.
- Looking for a site's icon never opens the page you are on a second time, so a one-time link is used once.
- A Chromium page can't open the extension stores without a click; Vega shows its pop-up notice instead.
- In Chromium an extension reaches only the apps on your Mac that name that extension, with the checks Vega makes in WebKit.

## Vega 1.9.23 (2026-12-23)

### Fixes

- **Signing in to Gmail no longer ends on Google's "400. That's an error" page** when Gmail opens in Chromium and the sign-in happened in WebKit. The sign-in's last step was opened again without what it carried. The same goes for any site whose sign-in or form leads to a site set to Chromium.

### Privacy and security

- What a form sends stays in the engine that sent it: Vega does not read it or pass it on.

## Vega 1.9.22 (2026-12-23)

### Fixes

- **Google's "problem with your cookie settings"** no longer comes back. The first version of Vega Chromium had saved some sites' cookies twice, and the two engines passed the second copies on to each other. Vega now removes them from WebKit and Chromium the first time it opens, and you stay signed in.
- If Google still shows that page, Vega repairs its cookies and opens the page you asked for again.
- **You stay signed in when you change engines.** A sign-in a site had renewed for longer was not passed on, and when the older copy ran out the good one went too. A sign-in renewed just before you quit could be replaced by an older one.
- Cookies that sites like YouTube and those behind Cloudflare keep apart are no longer sent twice.
- A sign-in that passes through other sites is now shared for those sites too.
- **An updated Vega always uses the newest Vega Chromium.** Before, an older one could stay in use for days. While the new one downloads, its sites open in WebKit.

### Chromium pages now work like WebKit pages

- They are in your history and in history search, and their tabs reopen at the page you left, not the one you first opened.
- Reader opens on them.
- Back and Forward stay when a Chromium tab sleeps, and when a tab moves from WebKit to Chromium.
- A sleeping Chromium tab really gives its memory back. A tab in a call, or with writing you have not sent, is not put to sleep.
- Locking a profile pauses their video and sound.
- The bar over the page takes the page's color, tabs take their icon from the page, and the Control-Tab switcher shows a picture.
- Back and Forward keys work in a preview, and it shows its loading bar.
- A page that could not load no longer offers Back to an empty page.
- Setting a site, or every site, back to WebKit moves its open tabs too.

### Privacy and security

- Vega never starts a Vega Chromium older than the one released with it, so its security fixes arrive with Vega's own update, also with automatic update checks off.
- The repair stays on your Mac: it compares cookies there and sends nothing anywhere.
- The pages kept for Back and Forward are in memory only, and gone when the tab closes or Vega quits.
- Private windows stay out of history, and pages that ask not to be stored, like many banks', stay out of history search, in Chromium as in WebKit.

## Vega 1.9.21 (2026-12-22)

### Chromium tabs

- **Camera and microphone** now work in Chromium tabs on a Mac that had never been asked, as in Teams: macOS asks for Vega once, as it does for WebKit tabs.
- **Switching a site between WebKit and Chromium** keeps you signed in, both ways and after a restart. Gmail and other Google pages renew their sign-in while open, and the other engine now gets the newest one: when you switch, when you move between tabs, and once a minute while Chromium is open.
- **Signing out in one engine** now signs out of the other for good. When a page loaded in the other engine at the same moment, half of the old sign-in could come back, which Google answered with "a problem with your cookie settings".
- The WebKit page behind a tab that moved to Chromium now closes, so it no longer runs unseen. Back and Forward keep their pages when you switch back.
- **Videos Chromium cannot play**, as on Pinterest, TED, Twitch or CNN, now offer to open the site in WebKit, where they play.
- **Forward**, its shortcut and the mouse's forward button now work in Chromium tabs, and holding Back or Forward lists Chromium's own pages.
- Capture (part, visible area, full page), Save Page As (as a PDF), Copy as Quote, the AI assistant's reading of the page, Boosts and Zap, the developer screenshot and Easel pictures now work on Chromium tabs. Before, they read an old WebKit copy of the page or nothing.
- Chromium tabs show the sound badge, can be muted, show in the media player and open a video in picture in picture.
- The address bar shows a Chromium page's loading progress.
- A Chromium tab takes the keyboard as soon as you open it, switch to it or change its engine. Before, typing did nothing until you clicked the page.
- **Swipe Back and Forward** in Chromium tabs: one finger on a Magic Mouse, two on a trackpad. A page that uses the swipe itself, as a carousel or Figma's canvas, keeps it.
- Scrolling works after you go Back or Forward in a Chromium tab. It could stop until the page was reloaded.
- **Pinch to zoom** and the two-finger double tap work in Chromium tabs.
- Sites that read which physical key was pressed (design apps, editors, games) now get it in Chromium tabs.
- Full screen, pointer lock (games), location, links that open apps, and the questions extensions ask now work in Chromium tabs.
- A page that sets no background no longer shows black on Chromium's dark window (Google Drive after a redirect).
- A cookie copied into Chromium now also reaches a site shown inside another one.

### Fixes

- A page with one wide area inside another, as Chrome Remote Desktop, shows one scroll bar along its bottom instead of two.
- **Zoom keys belong to the page first**, as in Safari and Chrome: ⌘+, ⌘− and ⌘0 zoom the canvas in Figma, Canva and similar apps, and Vega zooms the page when the site leaves them. Before, every second press went to Vega.
- A shortcut Vega leaves to a site (⌘D in Figma, ⌘K in Notion or Slack) reaches it once, not two or three times.
- Those shortcuts follow the tab in front, in Chromium tabs too. Before, they went by the last page that had loaded, in any tab.
- When an easel can't be saved, as on a full disk, Vega says so.
- A tab brought back with Undo Close Tab shows in the sidebar at once, not only after you drag a tab.

### Privacy and security

- Vega Chromium checks every day for a newer stable Chromium, which carries security fixes, and a release of Vega stops when one is out.
- What Vega keeps between launches to share sign-ins is the names of cookies, never their values.
- A site's "no" to the camera, microphone or location is not kept by Chromium for good: your choice in Vega decides each time, as for WebKit.
- Vega's tools work on a Chromium page in a world of their own, which the page's scripts cannot reach.

### Known limits

- Videos in H.264 or HEVC still play only in WebKit tabs; Vega offers to switch.

## Vega 1.9.20 (2026-12-21)

### Fixes

- **Google and Gmail sign-in:** opening a Google page in a Chromium tab could leave half a sign-in, or an old one, in the other engine, and Gmail then showed "a problem with your cookie settings". WebKit and Chromium now share only what changed, and all of it. If you already see that message, close your Google tabs, choose Privacy > Clear Cookies > All Cookies, and open Gmail in a new tab.
- **Camera and microphone in Chromium tabs:** sites you allow now see that they are allowed and list your devices by name, which Teams needs.
- **Files dropped on Chromium tabs** reach the page.
- **Preview in Chromium:** links from other apps show in the preview for sites set to Chromium, and Option-click opens it instead of downloading the link.
- Clear Cookies and Refresh waits until the cookies are gone before it reloads.

### Privacy and security

- Cookies go back from a Chromium tab to WebKit only for the site you are on.
- Signing out or clearing cookies in one engine now holds in the other: an open Chromium tab can no longer bring an old sign-in back.
- Allowing the camera or microphone still goes through Vega's own question and your choice for the site.

### Known limits

- Videos in H.264 or HEVC, as on Pinterest, do not play in Chromium tabs yet. They play in WebKit tabs.

## Vega 1.9.19 (2026-12-21)

### Fixes

- Small switches, as in Site Controls, have their usual shape again instead of a round pill.
- Back works again in Settings sub-pages (Sites set to Chromium, Site Permissions, Cookies and Cache). It sat in the title bar, where a click moved the window.
- Every Settings page starts below the title bar, so its first switch or button always responds to a click.

## Vega 1.9.18 (2026-12-20)

### New

- **Chromium for sites that need Chrome:** turn it on for one site in Site Controls, or for all sites in Settings > General > Web engine. Vega downloads it once (about 155 MB) the first time you choose it. These tabs say "Chromium" and look and work like the rest of Vega. WebKit stays the default.
- **Screen sharing in Chromium tabs:** Vega's own picker for a tab, a window or the entire screen, with previews and Share audio. The sidebar shows what is shared, with Share This Tab Instead and Stop Sharing.
- **Call window in Chromium tabs:** leave a call's tab and the meeting site's own small window opens, with its own buttons. Vega asks the first time.
- **Extensions in Chromium tabs:** extensions from the Chrome Web Store and Edge Add-ons run there too, pop-ups included. They keep separate settings from the ones in WebKit tabs.
- **Open Link in Incognito Window** in the right-click menu.

### Fixes

- Dragging the sidebar's edge no longer moves the window.
- Folders have even spacing, and corners keep their shape at every size.
- A paused download can be resumed or cancelled.

### Privacy and security

- Sites you allow to use the camera or microphone are remembered, and Vega's camera and microphone choices for a site now apply.
- Zoom in a private window is no longer saved with the site's name.
- Chromium runs in its own sandboxed processes, and its cookies are encrypted with a Keychain key of its own.
- Chromium's own background calls to Google are off, apart from its security lists.
- Clearing cookies or website data clears Chromium's copies too. Private windows keep nothing on disk.
- Chromium and its updates install only when their signature and contents pass Vega's checks.

### Known limits

- In Chromium tabs, printing one part of a page prints the whole page, and View Source and Translate are missing from the right-click menu.

## Vega 1.9.17 (2026-12-13)

### Changes

- **Favorite hover card:** roomier and easier to read. A header names the site (or Inbox and its unread count, with Compose), titles get two lines, each row shows a short summary, and mail shows each sender's initial in your space's color. Long lists scroll inside the card.
- **Address bar editing:** choose Pop-up or In place in Settings > Appearance > Address bar. In place, the bar itself becomes the search field and suggestions open below it.

### Fixes

- The lines over the tab list, under the new-tab box's field and under the address bar's field are gone again. The line over tabs shows only while Tidy is sorting.
- The favorite hover card no longer overlaps its text, closes when the pointer leaves, and opens on the first hover after adding a favorite.
- The new-tab box's field is the approved 48 pt tall.

## Vega 1.9.16 (2026-12-13)

### Changes

- **Lock a space with Touch ID:** right-click a space's name and choose Lock with Touch ID. A locked space hides its favorites, tabs, address and pages until you unlock it, and locks again when your Mac sleeps or locks, or after 15 minutes unused.
- **Favorites as a split:** right-click a split and choose Add Split to Favorites. The favorite shows both icons and opens both pages side by side. Open Without Split turns it back into a plain favorite.
- **Control-click a link** to open it in a split. ⌥-click still opens a preview.
- **Gmail on hover:** rest the pointer on your Gmail favorite to see your unread mail and a Compose button. Sites with a feed show their newest posts.
- **Unread counts** on favorites like Gmail, in your space's color. Turn them off for a site in Site Controls.
- **Tidy:** sort today's tabs under named separators, with or without Apple Intelligence. Undo puts them back.
- **Downloads** show speed and time left. Hover a finished file for Show in Finder and Copy.
- **Never for This Site** when a page tries to open another app.
- **Paste and Go** on the New Tab row's menu.
- **New tab:** a wider box with bigger text; the page behind dims and softens.
- **Motion:** the hidden sidebar slides in with its window buttons, the sidebar edge gives a little past its limits, closing tabs fade before the list closes up, and pop-ups and messages leave quicker than they arrive.
- **Extensions:** every extension in the Chrome Web Store shows whether it works in Vega. New Add and Added dialogs, and Settings > Extensions lists extensions tested in Vega.
- **Private windows** take the colors of the space they came from, darker.
- Calls stay in their tab instead of floating.

### Fixes

- ⌘W with Settings in front closes Settings, not the browser window behind it.
- The Library opens while a file downloads.
- Resizing the sidebar no longer moves the window, and the left-right cursor no longer sticks.
- Escape closes the icon sidebar's favorites and downloads.
- The expanded address bar matches the sidebar's color.
- The new tab box's icon lines up with its text.
- Deleting a password from its detail page asks first, as it should.
- Saved usernames are offered on sign-in pages that ask for an email or phone number first.
- Settings: tags share one style; "Privacy focused" sits beside the choice.

### Privacy and security

- A locked space shows nothing in Control-Tab, the icon sidebar or the favorite card, and its notifications show only the site's name, not the message.
- Gmail on hover reads Gmail's own feed with your space's sign-in, only when you rest the pointer, and sends nothing anywhere else. Other sites' posts come from the site's own feed, without your sign-in, and stop at 2 MB.
- The space lock is kept on this Mac only. Like the profile lock, it keeps people at your Mac out; it doesn't encrypt your data.

## Vega 1.9.15 (2026-12-05)

### Changes

- **Notifications:** sites like WhatsApp Web, Slack and Gmail can tell you about a message or a call. A site asks first; choose Allow (banner and sound), Quietly (straight to Notification Center) or Block. Change it any time in Site Controls or Settings > Privacy > Notifications. Click a notification to open its tab.
- **Sites that notify keep running** in the background, so a call still rings. Turn this off in Settings > Privacy.
- **Menu bar:** every command is in the menu bar, grouped into File, Edit, View, Tabs, History, Spaces, Privacy, Extensions, Window and Help, with submenus to keep each menu short. Tabs has New Tab, Close Other Tabs, Reopen Closed Tab, Move Tab to and more.
- **Spaces:** drag to reorder them in the Library and in Settings, as you drag tabs. A dashed outline shows where a space will land.
- **Icon sidebar:** the address bar sits above the page.

### Fixes

- **Switch Sidebar View (⌥⌘S):** gets its keys back on Macs where it had none.
- **Settings > AI:** the "…" menu no longer opens an empty pill.
- **Settings > Spaces:** the space rows line up with the rest of the page.

### Privacy and security

- Notifications are only for secure (https) sites, from the page itself, never from frames inside it. Private windows never ask.
- Each site is asked once; its answer stands until you change it. Turning off "Sites can ask to send notifications" blocks every site.
- What a site sends is cut to a short length, and nothing it sends leaves this Mac.

## Vega 1.9.14 (2026-12-03)

### Changes

- **Space colors:** pick one or two colors for each space, each on its own, and one of five gradients: Plain, Fade, Diagonal, Glow or Mesh.
- **Settings > Appearance:** space colors are rows on the page: number of colors, colors, gradient and intensity. Light or dark is set once, by Theme.
- **Edit Theme Color:** right-click the sidebar. The dialog has Vega's own look, and either color can be dragged anywhere.
- **Intensity** sets how much of the desktop shows through. With Reduce Transparency on, it sets how strong the color is.
- **Update dialog:** Vega's own. Install now, be reminded later or skip. What's New has its own page, and the dialog can be dragged.
- Liquid Glass, grain, Frost, Glass colour, Colour strength and Translucent space themes are gone.

### Fixes

- **Space colors:** every color and gray looks different, and the favorites, address bar, folders, icons and selected tab follow it.
- **Text and icons** can be read on every color, on any wallpaper. A site icon that blends in gets a light or dark square.
- **Appearance:** settings no longer turn each other off.
- **Theme:** going back to System from Light or Dark changes the main window too.

### Privacy and security

- Update checks send nothing about your Mac, and updates are still checked against Vega's own signature before they install.

## Vega 1.9.13 (2026-12-03)

### Changes

- **Space folder:** the arrow and the "…" beside the name are gone. Their options are in the right-click menu.
- **Profiles:** with more than one, a picture beside the sidebar button lists them. In the icon sidebar they are above the spaces. Another profile opens in its own window.
- **Videos** always open in a floating window when you switch tabs. You can still dock one.
- **Profile password:** set one in Settings > Spaces, in a profile's details. Its windows stay locked until it is entered, and lock again when Vega quits or the Mac locks, after 5 minutes away, or when the window closes.
- **Command bar:** it opens in the center of the page. Drag its search icon to move it; right-click the icon, or type "Move Command Bar to Center", to put it back.
- **Right-click menus:** the address bar, Favorites, AI chat and Library have their own.

### Fixes

- **Space folder:** the name holds still, the folder and its tabs open and close together, and tabs no longer show outside it.
- **Right-click:** tabs and pinned tabs show their own menu, not only New Folder, and the empty sidebar shows the sidebar's.
- **Space themes:** grain shows again, soft and even, and Intensity changes the sidebar clearly.
- **Settings > Appearance:** the preview shows the profile picture, AI chat and the real order of the buttons.
- **Settings > Appearance:** Material is first and its options change in place. Translucent space themes show the desktop through the sidebar, in every space.
- **Folders** open and close as smoothly as the space folder.
- **View Page Source** docked left or right fills the height of the page.
- **Copying a link** from a page's right-click menu shows the copied message.
- **Privacy Report:** rows no longer scroll through the title. **Profile dialog:** even spacing and a labelled name.
- **Icon sidebar:** the name beside the space folder no longer pulses as the folder opens and closes.
- **Icon sidebar:** Favorites and recent downloads close when the pointer moves elsewhere on the sidebar.

### Privacy and security

- A profile password is kept only as a salted hash in the Keychain. It keeps people out of the profile in Vega; it does not encrypt files. Touch ID or the Mac password can remove a forgotten one.
- Nothing new is sent.

## Vega 1.9.12 (2026-12-02)

### Fixes

- **Favorites in the icon sidebar:** the tiles have the same background as in the full sidebar, and the one you are on is highlighted again.
- **Settings > Spaces and Site Search:** the row highlight has even space on every side, and the rows line up with the rest of the box.

### Privacy and security

- Nothing new is read, stored or sent.

## Vega 1.9.11 (2026-12-02)

### New

- **Call controls in the floating and docked video.** In a video call, microphone, camera and leave sit under the picture. White means off. They look for the buttons of Google Meet, Zoom, Microsoft Teams, Webex, Discord, Slack and other meeting sites.
- A call's video floats when you switch tabs, with "Keep videos playing in the sidebar" on. Closing it leaves the call running.

### Fixes

- **Ask before filling, once per session:** unlocking Settings > Passwords counts, so the next fill does not ask again.
- **Peek** opened with no tab hides when you open a tab.
- **Ad hiding** works on sites that block added styles.

### Privacy and security

- Turning the microphone or camera off in the small video stops what the site receives, even if its own button does not change.
- Nothing about a call is stored or sent by Vega.
- Asked every time, unlocking Settings > Passwords still unlocks no fill, and a lock or sleep ends the session as before.

## Vega 1.9.10 (2026-12-02)

### New

- **Cache and cookies in Settings:** one clean list each, with search, filter and sort in a single line.
- **Library hover** lists your captures and screenshots with your downloads.
- **Ask before Clear Today** is a switch in Settings > General.

### Changes

- **Peek belongs to its tab.** It hides when you switch tabs, returns with its tab and closes with it.
- **Menus:** the highlight follows the pointer at once, and submenus fade and close when the pointer leaves.
- Site menu icons have more room.
- The link address at the bottom of the page, and its setting, are gone.
- Clear Stale Cache, Privacy Cleanup and Clear Third-Party Cookies are gone: they deleted the wrong things. Clear Personal Data Cache is now Clear Site Storage.

### Fixes

- **Password list:** on sites with strict style rules it showed as plain text under a giant key. Link hints, the reader, the floating video and Boosts are fixed the same way.
- With Peek open, Cmd-W, reload, back, forward, find, zoom and print acted on the tab behind it.
- The find bar follows you when you switch tabs.
- Space dots show their name over the dot, and hovering no longer takes the keyboard.
- Settings text no longer slides under the Back button.
- Cache sizes and "fresh" labels were not real. They are gone.

### Privacy and security

- **Clearing cache no longer deletes cookies or site storage,** so it does not sign you out.
- Clearing one site's cookies or cache now also covers what its parent domain keeps.
- Vega no longer tracks which link you point at.
- Nothing new is sent. Vega remembers on your Mac that you opened Media, so screenshots can show in the Library list.

## Vega 1.9.9 (2026-12-02)

### New

- **One design across Vega.** Dialogs, menus, Settings, the command bar, the tab switcher, bars, messages and cards share one set of colours, corners, spacing, shadows and motion.
- **Clear Today asks first:** close all, all but this tab, or those below. You can tell it not to ask.
- **New Folder** asks for a name.
- **Dragging tabs:** an outlined box shows where the tab will land.

### Changes

- Menus, pop-ups, the command bar and tooltips follow light and dark mode.
- **Dialogs:** Return presses the selected button, the arrow keys and Tab move between them, and Esc cancels. Delete Space opens on Cancel.
- **Drag to pin:** the spot sits under your pinned tabs and above New Tab, and opens only when you drag toward it.
- **Save password:** "Never for this site" is now a tick box, so it cannot be pressed by mistake.

### Fixes

- **Spaces, cookies and cache in Settings:** even padding on all sides.
- A menu closes when a dialog opens over it.
- Text that was white in light mode (the empty page, Peek, the split card) can be read.
- VoiceOver and the keyboard can open the cookie and cache lists.

### Privacy and security

- Nothing new is read or sent. The only new thing kept is your "don't ask" choice for Clear Today, on your Mac.

## Vega 1.9.8 (2026-12-01)

### Fixes

- **Split view:** dragging the divider is smooth. The pages hold still while you drag and take their new width when you let go.
- **Split view from the tab menu:** the tab you are on now offers it, pairing with the tab you used before, and two selected tabs can open side by side.
- **Floating and docked video:** a page that scrolled while its video played elsewhere left only a flat strip of it. The video now stays whole.

### Privacy and security

- Nothing new is read, stored or sent.

## Vega 1.9.7 (2026-12-01)

### New

- **Videos dock in the icon sidebar.** A docked video is a Video icon; click it for the picture, time bar, play and pause, skip, mute, pop out, return to tab and close. Drag a floating video onto the sidebar to dock it.
- **Embedded players use Vega's player.** A video inside an embedded frame now floats when you switch tabs, as other videos do.

### Changes

- Switching away from a playing video opens Vega's floating player in the icon sidebar too, and when the sidebar is hidden.
- **Icon sidebar:** the space keeps its own icon when you point at it, with no chevron, and the Favorites pop-up shows its tiles without a heading.
- Scrolling no longer closes a menu, and the page behind stays still while one is open, as with macOS menus.

### Fixes

- **Trackpad right-click:** menus could close as soon as your fingers lifted. They now stay open.
- Dragging a video out of its pop-up leaves nothing behind.
- A pop-up whose button disappears can no longer stay on screen.
- **Saved password dialog:** the buttons no longer sit against the last card, and Delete is kept apart from Done.

### Privacy and security

- To find videos in embedded frames, a Vega script runs in each frame, apart from the page's own scripts. It tells Vega only whether a video with sound is playing and whether it is floating. Nothing is stored or sent off your Mac.

## Vega 1.9.5 (2026-12-01)

### Fixes

- **Full screen:** the window buttons show again, in the icon-only sidebar too. Move the pointer to the top edge and Vega's own buttons appear under the menu bar; move away and the sidebar takes their space. The macOS title bar no longer drops over the sidebar.

### Privacy and security

- In full screen Vega watches the pointer's position to know when it reaches the top edge. It is not stored or sent anywhere, no new permission is asked for, and watching stops when you leave full screen.

## Vega 1.9.4 (2026-12-01)

### New

- **Vega's own look everywhere.** Its own switches, buttons, sliders, dropdowns, menus, dialogs, pop-ups, hover labels and colour picker, set in Manrope. The menu bar, file windows and system prompts stay macOS's.
- **One colour, your space's.** Settings, panels, menus, dialogs and the AI chat take the colour of the space you are in, and change with it.
- **Extension pop-ups** in Vega's shape. An extension that sets its own colours keeps them.
- **Shortcuts in menus,** the web page menu included, and beside the names of icon sidebar buttons.

### Changes

- **One preview for floating pages.** The separate mini window is gone: links from other apps and sign-in pop-ups open in the preview, with Share beside Open in Space and Split View. A newer one covers the earlier, which comes back when it closes.
- **Icon sidebar:** favorites keep their own icon and open when you point at them. Other pop-ups open on a click and close on the next, or on a click elsewhere.
- **New tabs open at the top** of the tab list.
- **Rounded corners match** across Vega.
- **Shortcuts that clashed:** ⇧⌘E opens Site Controls; Install Extension is ⌥⌘E, Expand All Folders ⌥⇧⌘E, and Command Palette ⌥⌘P (⇧⌘P stays Picture in Picture).
- Setup has its own deep blue.

### Fixes

- Background tabs holding text you have typed and not sent are no longer put to sleep.
- Starting up with "Last Tab, Favorites & Space" loads every tab it should.
- A second click on a pop-up's button no longer opens it again.
- Extension pop-ups open by the address bar, not at the bottom of the page, and their own close buttons work.
- "Ask Siri" and "Services" no longer open over the page's right-click menu.
- A dialog asked for in Settings opens over Settings.
- The new tab pop-up grows downward and keeps its top in place.
- The sidebar's right margin matches the left, top bar icons are evenly spaced and readable, and light mode text is stronger.
- Zoom, Find and the AI chat no longer overlap. The Appearance preview matches the sidebar.

### Privacy and security

- **A web page could switch Vega's pop-up blocking off.** It no longer can. The blocker still runs beside the page's own code, so a determined hostile page may find other ways round it.
- To spare unsent text, Vega now checks pages for typed, unsent writing. The check runs apart from the page's code and reports only yes or no; nothing you type is read out or sent.
- Vega restyles an extension pop-up that sets no background, with a script that runs apart from the extension's code.
- The page menu no longer offers macOS Services for selected text.

## Vega 1.9.3 (2026-11-30)

### New

- **Keep Loaded:** tick it in the right-click menu of a favorite, pinned tab or tab. The page loads when Vega starts, is never unloaded on its own, and keeps running when you press ⌘W on a favorite or pinned tab. It replaces Keep Awake.
- **Switch Sidebar View:** ⌘⌥S moves between icons only and icons with titles. Also in the View menu, and the keys can be changed in Settings.

### Changes

- **Sidebar pop-ups:** Site Controls, the recent downloads list, the blocked pop-up notice and the icon sidebar's lists share one shape, starting at the sidebar's edge with the arrow level with its button.
- **Moving the tab you are on to another space** takes you there. Moving any other tab leaves you where you are.

### Fixes

- A saved page zoom is applied to pages loaded in the background.
- Sidebar pop-ups no longer overlap the sidebar.

### Privacy and security

- **Keep Loaded pages run without being opened.** They contact their sites at every start, in every space, and go on running after ⌘W or closing a window, sound included. Untick to stop that; "Unload Tab" stops one until next time. The choice stays on this Mac, and private tabs cannot be ticked.
- The blocked pop-up notice no longer takes the keyboard, so what you are typing stays with the page.

## Vega 1.9.2 (2026-11-30)

### New

- **Sidebar colours:** a vivid light sidebar and a deep tinted dark one, with a colour strength for each. The White cards style is gone.
- **Appearance:** the preview now draws a Vega window with your space's own favorites, folders and tabs. Choose a space and change its colour, intensity, grain and theme here, and set up the assistant.
- **Blocked pop-ups:** a small notice appears the moment a click's window is blocked, with Open and Always allow. The icon-only sidebar has its own indicator.
- **Ask before filling passwords:** once per session, or every time, in Settings › Passwords.

### Changes

- **Settings:** roomier pages with lines the full width of each box, fewer descriptions, and shorter warnings.
- **Dialogs:** Vega's own, with centred words and buttons, sized to what they hold.
- **Site Controls:** a roomier popover in the space's colour.
- **Expanded sidebar:** no separator lines between its parts.

### Fixes

- Links, buttons and meeting invitations in mail and work apps open instead of being blocked as pop-ups.
- Clicks no longer pass through Site Controls to what is under it.
- The recent downloads list beside the icon sidebar no longer has a bent arrow.

### Privacy and security

- **Passwords now unlock once per session by default.** Touch ID or your Mac password is asked on the first fill, then not again until Vega quits, the Mac sleeps or locks, or another user takes over. Anyone at your unlocked Mac can fill during a session. Choose "Every time" for the earlier behaviour. Filling still needs your own click, private windows never fill, and seeing or copying a password in Settings still asks.
- **Pop-up blocking is looser in two places.** After a click, mail and work apps (such as Gmail, Google Calendar and Docs, Outlook, Teams, Slack, Zoho, Proton, Yahoo and iCloud Mail) may open any site, and meeting pages (Meet, Zoom, Teams, Webex) open from any site. Both need your click. As before, the blocker runs beside the page's own code, so it cannot stop every hostile page.
- **Dialogs:** Return presses the same choice as before, so Return still cancels where something would be deleted. Deleting a profile now defaults to Cancel too.
- Some explanations under settings are shorter. What the settings do is unchanged unless listed here.

## Vega 1.9.1 (2026-11-30)

### New
- **A pinned section of its own:** each space's name and pinned tabs now sit together as the space folder. Below it, drag tabs and folders onto the New Tab slot, choose Pin on a tab, or right-click New Tab for a New Pinned Folder, to keep them pinned apart; they stay visible when the space folder is folded. Tabs already pinned stay in the space folder.
- **Undo for moving and pinning:** Command-Z takes back the last move or pin, or reopens the last closed tab, whichever happened later.

### Changes
- **Icons-only sidebar, tidied:** Favorites sit in one cell, folders and the space's pinned tabs open in place under their cells, only the current space shows (click it for the list), and names appear on hover. Open lists and cards take the space's colour.
- **It does what the full sidebar does:** dragging tabs and folders in and out, pinning by dragging onto the space's cell, new pinned folders from its menu, reordering favorites, child tabs, selecting several tabs, tab, folder and space menus, close and sound buttons on tab icons, media controls, Cast, save password, updates, notes, the bottom bar's menu on a right click of the Library, and swiping between spaces.
- **Appearance settings** have a live preview above shorter rows.
- **Sidebar colours:** in light and dark themes the sidebar carries more of the space's colour, with deeper fields, folders and text. Appearance has a White cards style instead.
- Highlights no longer draw a box inside the folder's box.
- With the sidebar on the right, the title row mirrors the left one: reload, back, forward, the sidebar button, then the window buttons with close at the edge.
- The floating sidebar is easier to tell apart from the page.
- Recent downloads open when the pointer rests on the Library icon.
- The media, Cast and save password cards are translucent instead of black.

### Fixes
- The Library's first heading is no longer cut off, and the line under its search field is gone.

### Privacy and security
- Nothing new leaves your Mac. The one new saved detail, whether a pinned tab sits below the space folder, is kept with your pinned tabs and syncs only if you have sync on.
- The history behind Command-Z is kept in memory only and is gone when Vega quits. A private window's moves can only be undone in that window.

## Vega 1.9.0 (2026-11-29)

### New
- **Capture** (⌘⇧2, File > Capture…, or Capture Page in the sidebar): click part of a page or drag an area, then save it to the Library, copy, save, send, edit or add it to an easel.
- **Library Media** has filters, day headings, large previews, and Copy and Save on hover.
- **Appearance:** Liquid Glass sidebar and toolbar, Standard, Glass or On hover window buttons, and an icons-only sidebar.
- **Setup** now covers sync, importing from Chrome, Safari, Arc and Dia, extensions, your space, privacy, favorites and default browser. Settings > General > Run Setup repeats it.
- **Forget When Closed:** pick a site, and its cookies and stored data go shortly after its last tab closes, and when Vega quits.
- **Keep Awake** in the tab menu stops a tab being unloaded or archived.
- **Error pages** have new animated artwork.

### Changes
- The floating sidebar glides in and out, and space colours blend as you switch.
- The site menu is shorter, with the rest under **More**.
- Renaming a tab needs a double-click. Double-click opens a download or media file.
- Window buttons and sidebar buttons are lined up.

### Fixes
- Links clicked inside a mail message open.
- Invoices and previews that a page opens in its own window are no longer blocked.
- A tab where you chose or dropped a file is not unloaded or archived until you leave the page.
- **Extensions** whose background stopped starting are repaired. Vega installs them again from their store at launch and keeps their data.
- **Extension downloads** work, including image downloaders that saved nothing while saying they had.
- Extensions that watch web requests are told which site asked for images, scripts and data.
- The site menu closes when the Library opens.
- Leftover "Nook" wording now says Vega, including **Add to Vega** in the Chrome Web Store.

### Privacy and security
Reviewed before release.
- Vega's own requests (site icons, search suggestions, link previews, SponsorBlock, extension store) keep no cookies, and icon lookups drop the page's query.
- Global Privacy Control is on, and link click reports (`ping`) are removed.
- **Pop-ups:** a window a page opens blank is now let through and watched. It may show the page's own writing, the same site, a download, a PDF, sign-in, payment or a sent form; another web page closes it and shows "Pop-up Blocked". Text a page writes into that window itself is shown.
- **Extension downloads** go only into the Downloads folder, never from a private window. An extension sees only its own and cannot open or delete files.
- An extension repaired at launch is skipped if the new copy asks for more permissions.

## Vega 1.8.17 (2026-11-27)

### New
- **Blocked pop-ups say so.** When a pop-up you clicked for is blocked, an icon with an orange dot appears in the address field. Site Controls shows which address, with **Open** to let it through once, or click the row to allow the site.

### Fixes
- **Google Drive and Docs downloads** show the Save dialog again. The pop-up guard was silently refusing the window they come in.
- **Replace** in the Save dialog now saves the new file, for downloads and saved images. The old file goes to the Trash.
- **PDF viewer Save** follows "ask where to save".
- **Failed saves say so:** images, PDFs, and shared or exported spaces.
- **Saving a screenshot over itself** no longer deletes it.
- A tab opened only for a download closes itself.
- **Site Controls:** rows underneath no longer light up as the pointer crosses the panel, or take its clicks.
- **Ad blocker:** a filter list whose saved copy was lost is downloaded again.
- Damaged AI settings or download list files are kept aside instead of being overwritten.
- **First launch:** a failed import from Arc or Dia says so.

### Privacy and security
Reviewed before release.
- **Updater:** Sparkle is updated from 2.8.1 to 2.10.1, which fixes its published security advisories.
- **Pop-ups:** the only loosening is that Google Drive and Docs may open Google's own file download addresses over https. A blocked address is shown, never opened unless you choose to.

## Vega 1.8.16 (2026-11-27)

### Fixes
- **Import from Chrome** no longer stops at a greyed Import button when Vega cannot read a Chrome profile. It also looks for Chrome Beta, Dev, Canary and Chromium, and finds profiles when Chrome's own list is missing or damaged. If it still cannot, it says why and offers **Choose Chrome Folder…**.
- **Dialog buttons:** the main button is bright when it can be pressed and faded when it cannot. With a grey space colour, a working button looked switched off.

### Privacy and security
Reviewed before release.
- A folder you choose for Chrome import is read for the same things as before: bookmarks, history and extensions. Cookies, saved passwords and cards are never opened.

## Vega 1.8.15 (2026-11-27)

### Changes
- **Live Folders are removed** (GitHub pull requests, issues and notifications, Asana tasks and feed folders). A folder you made this way stays, as an ordinary folder with its tabs, and no longer updates. Hover previews are unchanged.

### Privacy and security
Reviewed before release.
- Vega no longer reads your GitHub or Asana sign-in to fill folders, or fetches feeds in the background. The pull request card on a github.com favorite still uses your GitHub sign-in when you rest the pointer on it; turn it off in Settings › Appearance.

## Vega 1.8.14 (2026-11-27)

**Update all your Macs.** Sync now believes only files sealed with your sync passphrase, so a Mac on a version that writes only readable files stops syncing, and removing a Mac erases it only once that Mac runs 1.8.14.

### Fixes
- **Site icons stay after a restart.** They were kept in the Mac's caches folder, which can be emptied, and Vega then stopped saving new ones until it was reopened. Icons are now kept with Vega's data. Any already lost come back once each page has loaded.
- **Fullscreen video:** Play works again after pausing, and right-click no longer offers only Save and Copy Image.
- **Large imports** from another browser no longer freeze Vega. An import is one Undo step.
- **Import from Another Browser** shows each browser's icon in colour, and Safari import from the menu has the same steps as at first launch.
- **Sync:** after a refused sign-in, Vega no longer retries every 2 seconds.

### Privacy and security
Reviewed before release.
- **Spaces, tabs, settings and removed-Mac markers** are read only from files sealed with your sync passphrase. A readable file, which anyone able to write to the sync place could add, is ignored.
- **Profile names** in the sync place are sealed. The readable file holds only a random ID.
- **Vega Sync server:** each account is limited to 50 MB, oversized uploads are refused early, and sign-in tokens are no longer accepted in web addresses.
- **Site icons** now stay on disk longer than before and are included in backups. Private pages still save none.

## Vega 1.8.13 (2026-11-26)

### New
- **Import from Chrome:** bookmarks (into their own "Chrome" space), the last 90 days of history and your extensions, from the profile you pick. Passwords come over through the file Chrome exports.
- **Import from Another Browser** now offers Chrome, Safari, Arc and Dia, in the menu and at first launch.
- **Search engines:** Settings › General lists them all to pick from. Adding one offers Startpage, Qwant, Mojeek, Swisscows, Wikipedia, YouTube and GitHub in one click.
- **Site Permissions** is redesigned: a searchable list, a page per site and Reset All.

### Fixes
- **Site Controls:** Auto-Play showed twice, and the second one and "Keep videos playing in the sidebar" did nothing. Choices made there now apply.
- **Searches** containing &, =, +, # or ; are sent whole.

### Privacy and security
Reviewed before release.
- **Extensions are signature-checked:** a Chrome Web Store or Edge Add-ons install or update must be signed by the key its ID comes from. A .crx file you pick from disk is not checked.
- **Search suggestions are off** until you turn them on in Settings › General. They were on whenever Google was the search engine.
- **New installs start private:** DuckDuckGo, HTTPS-Only Mode on, and enhanced fingerprinting protection in all windows. Existing settings are unchanged.
- **Custom search engines** must use https and keep the search words out of the site's name.
- **Downloaded file names** are no longer printed to the console.
- **Chrome import** reads only on this Mac and opens no cookies, saved passwords or cards. A passwords file moves to the Trash only after every login in it is saved.

## Vega 1.8.12 (2026-11-25)

### Fixes
- **Split view:** dragging a tab onto the page opens a split view again. The dragged tab pairs with the tab you used before it and lands on the side you drop it. A refused drop also no longer leaves the page ignoring clicks.

### Privacy and security
Reviewed before release; nothing changed. The fix touches only tab drag and drop inside the window: no new network destinations, files, Keychain items or settings.

## Vega 1.8.11 (2026-11-25)

### New
- **Boost Focus:** in a site's Boost, Focus picks one part of the page and dims everything else, and keeps it for that site. (Automatic dark mode was already there as Dark page.)
- **Video speed:** the sidebar media controls have a speed button, 0.5× to 2×. Picture in Picture keeps the speed.
- **Open Vega at login:** Settings › General › Startup, through macOS Login Items.
- **Pause downloads:** a running download can be paused, resumed and cancelled from the downloads list. It continues where it stopped when the site allows it; otherwise it starts over in the same file.
- **Keep sites signed in:** with "Clear cookies, site data and history when Vega quits" on, Settings › Privacy lists sites that keep their cookies and data, so you stay signed in to them.
- **Extensions icon:** an animated cube in Settings, and still icons now match the brightness of the others.

### Privacy and security
Reviewed before release; one problem fixed.
- **Kept sites are your choice:** only the sites you add keep their data at quit; history is still cleared. A site keeps its whole domain's data, since that is where a sign-in lives (keeping mail.google.com keeps google.com's cookies).
- **Downloads resume in their own profile**, with that profile's cookies. A download from a private window can resume only while the window is open; after that it now says so instead of doing nothing (the fix).
- **Boost Focus** accepts only a plain selector, the same check as Zap, so a Boost file can't inject styles.
- No new network destinations, Keychain items or files beyond your own downloads.

## Vega 1.8.10 (2026-11-25)

### Changes
- **Settings › Extensions** in Vega's design: "From a File…" and "Chrome Web Store" under the title, a Profiles menu when profiles keep their own extensions, and each extension's row with its icon, version, a short description, an update or Safari-version badge, its switch and a round "…" menu (Settings…, Allow in Private Browsing, Update or Switch to the Safari version, Remove…).
- **One extension icon everywhere:** Vega's cube in the Settings sidebar, page headers, the address bar and new-space screens, instead of a mix of icons.

### Privacy and security
Reviewed before release.
- **Test builds can't touch your Keychain:** a copy of Vega built under another app id now keeps its own Keychain items for passwords, the sync key, the Google sign-in, AI keys, website logins and Bitwarden. Before, some of these were shared with the real app.
- No new network destinations or files.

## Vega 1.8.9 (2026-11-25)

### Fixes
- **Settings and extension data kept as before 1.8.8:** 1.8.8 read some settings under new names, so it could start extensions with empty storage and lose a few choices. 1.8.9 goes back to the names every earlier version used, so everything set before 1.8.8 is back. Choices made only in 1.8.8 may need to be set again.
- **Settings › Extensions** has Vega's own design again (the larger icons, the row menu), now with Settings…, Update and Switch to the Safari version in each row's menu and a confirmation before removing.
- The app's menus build with the Xcode used for releases.

### Privacy and security
Reviewed before release; nothing needed fixing.
- No new network destinations, Keychain items or files. Extension storage and settings are read from the same places 1.8.7 used.

## Vega 1.8.8 (2026-11-25)

### New
- **Extensions per profile:** in Settings › Profiles a profile can share its extensions and their data with the others or keep its own. Settings › Extensions shows one list per group of profiles.
- **Import lists show what extensions ask for** before anything installs, and the consent sheet names the files and sites an extension wants to reach.

### Fixes
- **Extension updates** that are cut short by a quit keep the previous version, and removing an extension also unpins it.
- **Large spaces:** extensions asking for your tabs no longer freeze Vega when a space has hundreds of them.
- **Back** on a tab opened from a link returns to the tab the link came from.
- **Translate** reads a page's language from all of its text, not just the first words.
- **Error page:** a page under the error page can no longer dismiss it or take key presses, in split view too.
- Chat tools can reach fixed-position buttons and fields on a page.
- A test build under another app id starts with its own empty data, so it can't touch your installed Vega's extensions or settings.

### Privacy and security
Reviewed before release; nothing needed fixing.
- **No new network destinations** and no new Keychain or file access: this release only changes how extensions are grouped and listed.
- **Profiles that keep their own extensions** also keep their own extension storage and web data, so an extension in one profile can't see another profile's.
- **Removing a profile's extension set** deletes its folder and its saved extension data.

## Vega 1.8.7 (2026-11-24)

### New
- **Look It Up:** in the Cmd-T command bar, Shift-Return (or the new Look It Up row under what you typed) searches DuckDuckGo, reads the top pages and writes one page answering your question, with booking cards for flights and hotels. It uses your AI provider, or Apple's on-device model when you have none. Turn it off in Settings › AI. (From Nook.)
- **Link hints:** press Option-F on any page and every link, button and field gets a letter; type the letter to click it. (From the satyasaibhushan Nook fork.)
- **Command bar:** open tabs that match what you type come first, and Return switches to the tab instead of opening the page again. With nothing typed, your open tabs are listed most recent first.
- **Auto-Play per site:** Allow All, Stop Media with Sound, or Never, in Site Permissions and the address bar's site panel.
- **Error page:** a page that can't load shows a clear page with Go Back and Try Again instead of a blank tab, in split view too.
- **Local devices:** a NAS or router reached by name (tower.local, nas.lan, router.home.arpa) can now be opened after accepting its own certificate, as addresses already could.

### Fixes
- **Cmd-click** on a link now always opens it in a new tab (Shift-Cmd-click brings it forward), including on sites that stop the click and on target=_blank links.
- **Closing a tab keeps the tabs opened from it.** The close button on a tab row used to close its children too; they now move up as normal tabs, as Cmd-W already did.
- **Sync between Macs:** a Mac whose Google sign-in had expired fell back to iCloud Drive without saying so, and stopped seeing your other Macs. Vega now notices the expired sign-in and asks you to sign in again, Settings says why the Vega Sync server failed, and the server is retried every minute. Google sign-ins also no longer expire after 7 days. **Sign in with Google again once on each Mac** (Settings › Account).
- **Address bar:** the selected address now shows a clear highlight.
- **YouTube:** with Shorts hidden, a Shorts link opens as the regular video.
- Sites with a bad certificate on their upgraded https address fall back to http instead of leaving the tab stuck; ad-block fixes from Nook (a rule for some sites no longer hides buttons everywhere, lists with Windows line endings, rules scoped to sites); Translate reads the whole page to detect its language; several speed fixes for background tabs, media and the sidebar.

### Privacy and security
Reviewed before release; one problem found and fixed.
- **Ad-block removals list:** the new list that can switch off a bad ad-block rule without an app update was fetched from Nook's repository, which would have let a third party weaken Vega's blocker. It is now fetched from Vega's own repository. It can only remove rules, and a bundled copy is used until it downloads.
- **New network destination:** Look It Up contacts DuckDuckGo with your query, and your AI provider with what it read, only when you press Shift-Return. Never in private windows.
- **Link hints** run in their own isolated script world: a page can't see, fake or trigger them.
- **Local-device certificates:** only names that can't be on the public internet (.local, .lan, .home.arpa, .internal, single-word names) get the accept prompt, and you decide each time. Public sites never do.
- **Google sign-in:** an expired sign-in is deleted from the Keychain rather than retried. Sync failures are logged with their reason only, no addresses or content.
- **Website:** Vega now has a home page and privacy policy at clarifyingchaos.github.io/vega-browser.
- Checked and unchanged: the assistant's new fill tool asks before acting like its other actions; Cmd-click reacts only to real clicks; no new permissions or entitlements.

## Vega 1.8.6 (2026-11-24)

### Fixes
- **Site icons now work the way Arc and Dia do it:** each page keeps the icon it declares, read from the loaded page itself. Pages on one site can have different icons (Google Docs and Sheets), and a site's own icon stands in for pages you haven't visited yet. Google no longer shows Google Meet's icon: an icon fetched for a page you had already left is never shown, a tab that moves to another site shows the globe until the new icon arrives, and a pinned tab keeps a redirect's icon (gmail.com to mail.google.com) only for a real redirect. History and link previews use the same rules, and history no longer takes an icon from a site a page redirected to. The old icon cache is cleared once, so icons that were wrong before are fetched again.
- **Icons that change while a page is open** (Gmail's unread count) are followed. The changing icon is shown, not saved, so an old count never comes back on your next visit.
- **Pop-ups you allow for a site now also work inside frames embedded in its pages** (a video player, a widget). Blocking is unchanged: with it on, those frames still can't open pop-ups.

### Privacy and security
Reviewed before release; four problems found and fixed.
- **Saved passwords no longer cross sites on shared hosting.** Vega now decides which addresses are one site with the Public Suffix List (bundled, the same list Safari and Chrome use), not a short hand-made list. A login saved on one github.io, vercel.app, netlify.app, pages.dev or blogspot site was offered, with its user names, on every other site under the same host. The password still needed Touch ID. If the list can't be read, every address counts as its own site.
- **A sign-out could be undone.** Vega keeps a copy of your sign-in cookies to put back ones the system loses while tabs sleep. For a second after a sign-out, or after you cleared website data, that copy could put the old sign-in back. It is now left alone while cookie changes are still being saved, and its folder is readable by you only.
- **Browser Control** (off by default): its access token is created readable by you only from the start, and checked in constant time.
- **System log:** the site name of every page the content blocker handled, addresses of tabs opened by extensions, a tab title, routing rules, and SponsorBlock and image hosts were written to the macOS log as readable text. They are now redacted.
- Icons: a changing icon is read from the page by Vega, never taken from a message the page sends, and a picture embedded in an icon is size-limited.
- Checked and unchanged: AI assistant tools still ask before acting and always ask before running code; saved-password filling still needs Touch ID, a secure page and the site you are on; downloads keep the quarantine flag; shared space files import web addresses only; password sync is still encrypted before it leaves your Mac.
- No new network destinations, permissions or entitlements.

## Vega 1.8.5 (2026-11-24)

### Fixes
- **Picture in Picture:** shrinking the floating video by one of its edges no longer squeezes it into a thin horizontal pill. The panel now keeps the video's own shape and a sensible minimum size, including after you pop it out from the sidebar's media bar.

### Privacy and security
Reviewed before release.
- Only the size and shape of the floating video panel changed. No new network destinations, files, permissions or entitlements, and nothing is read from or sent about the video.

## Vega 1.8.4 (2026-11-24)

### New
- **Spaces:** each space dot is tinted with its space's colour, and hovering one names the space after a fraction of a second instead of the slow system tooltip.
- **Pop-ups, per site.** Settings › Privacy keeps pop-up blocking on by default; Site Controls and Site Permissions now let you allow or block pop-ups for one site. Pop-ups a page opens without a click are still blocked; a site you allow is left alone.
- **Easel redesign:** page cards show a picture of the page, to-do cards, and cards move and resize with the right hand cursors.
- **Captures:** Capture Visible Area and Capture Full Page are kept in the Library's Media view, next to the screenshots macOS took.
- **Solid confirmations:** delete and discard questions are clear system alerts instead of see-through glass; Vega's own dialogs have an opaque card and a darker backdrop.
- **Resize cursors** on the window edges and on Picture in Picture.

### Fixes
- **Scroll-bar corner:** the dark, white or orange square where a vertical and a horizontal scroll bar meet is gone. The corner, the track and the layer behind the page now take the colour the page really paints, not the site's theme colour.
- **Links that did not open:** a site's own "leaving this site" page (Behance, for one) now opens the address it carries.
- **Wrong site icon:** Behance no longer shows Adobe's icon; an icon is kept only while the page is still on the site it came from.
- A round of fixes to captures, Picture in Picture, hover previews, drag and select, the accent colour, refresh and recovering your session.

### Privacy and security
Reviewed before release.
- **Pop-ups:** the per-site choice is saved on your Mac with your other site settings. It changes only whether a page may open a window; nothing is sent anywhere.
- **Captures** are saved in Vega's own folder on your Mac with the site's name in the file name, and copied to the clipboard. They are not kept from private windows: a private window now says so instead of saving.
- **Screenshots from macOS** now appear in the Library. Vega lists the screenshot folder, the Desktop and what Spotlight marks as a screenshot, only on your Mac, and shows them in the grid; it does not read their contents beyond a preview, upload them or send them to the assistant. macOS may ask once to let Vega see the Desktop.
- **Easel page pictures:** a card for a public https page makes one request to that page for its share picture, with no cookies and no sign-in, and never to a local name or a raw IP address. The picture is stored on your Mac.
- **Scroll-bar colour:** Vega reads one pixel of the page it is showing to colour the scroll bar. The pixel stays in the app; the page is only given a colour value.
- **Site icons:** an icon is no longer taken from a site the request was redirected to.
- **Sign-ins:** a session cookie that the system lost while your tabs slept is put back from Vega's saved copy, never over a newer one, and never in private windows.
- No new permissions or entitlements.

## Vega 1.8.3 (2026-11-19)

### New
- **A clearer "Save Password?" prompt in the sidebar.** It names the site and the user name in its own box, "Save Password" is the full-width main button, "Not Now" is a lighter full-width button you can actually see on the dark card, and "Never for This Website" is a quiet link under them instead of a third button squeezed into one row. The text is brighter and the spacing is roomier. "Update Password?" looks the same.

### Privacy and security
Reviewed before release.
- Only how the prompt looks changed. What it saves, where, and when it asks is the same: nothing is saved until you press Save Password, private windows never ask, and Never for This Website still remembers your choice for that site.
- No new network destinations, permissions or entitlements.
- The password itself is never shown in the prompt.

### Known
- The macOS "Passwords" pop-up can still appear over a login field. macOS draws it, and Vega has no setting that hides it; System Settings › General › AutoFill & Passwords can.

## Vega 1.8.2 (2026-11-19)

### New
- **Spaces settings, redesigned:** each space is a calm row with its icon and color, its tab count at the right and a quiet … menu (rename, change icon or color, move). A soft highlight follows the pointer, the badge gives feedback when pressed, and spaces slide into place when you reorder them (a plain fade if you use Reduce Motion).
- **AI settings, redesigned:** the assistant, on-device features, providers, models and generation settings are grouped into clear sections. Providers and models have a switch and a … menu instead of rows of buttons, and Chat Position is a menu that opens below its control.
- **Slimmer scroll bars everywhere:** the wide always-visible bar no longer takes a strip of the window; the slim one shows while you scroll.
- **Privacy Report and Task Manager** have more room, a taller title bar, and clearer section titles. The Task Manager drops its blank rows, and "1 sites" now reads "1 site".
- **History in the Library** folds a run of look-alike pages (same title and site, such as a sign-in redirect loop) into one row, "accounts.google.com · 10 pages". Removing it removes all of them.

### Fixes
- Release notes in Settings › Updates showed raw `>` and `**`; they now read properly. The beta and crash-report rows have room.
- Settings › Tweaks: SponsorBlock has its own header.
- **Sync passphrase dialog:** on a first-time setup, or a new sync server, it said Vega couldn't reach your sync folder. It now offers "Create Sync Passphrase", as intended.
- Quieter internals: missing imports, actor-isolation notices and dead error branches cleaned up.

### Privacy and security
Reviewed before release.
- No new network destinations, permissions or entitlements.
- Scroll bars: Vega now asks each of its own scroll views to use the slim style; web pages are not touched.
- History folding changes only what the list shows; nothing is deleted or sent anywhere unless you remove a row.
- The passphrase fix changes which message is shown. It does not change how passphrases, keys or passwords are stored or sent.

## Vega 1.8.1 (2026-11-19)

### New
- **Vega Sync server.** Sync now has its own server (Cloudflare) for near-instant changes between your Macs. It is the first place Vega tries.
- **Automatic sync.** Vega syncs through the Vega Sync server, then iCloud Drive, then your Google account, and moves to the next one if a place can't be reached. It tries the first again every few minutes. You can still pick one place in Settings › General › Sync.
- Moving to a new place carries your sync passphrase with it, so your other Macs open the sealed passwords and settings with the same passphrase.

### Privacy and security
Reviewed before release.
- The server stores only files sealed on your Mac with your sync passphrase, so it can't read them. It checks your Google sign-in against Google's public keys, keeps files per account, and stores no passwords or emails.
- Mac-to-server traffic is HTTPS only. There are no new permissions or entitlements.
- A Mac that still runs an older Vega keeps syncing through Google or iCloud; it won't see this Mac until it updates.

## Vega 1.8.0 (2026-11-19)

### New
- **Easels in the Library**, plus New Easel in the + menu, the sidebar's right-click menu, Window › View Easels… and the command palette.
- **Command palette commands.** Type a command's name, or `>` to list them all: Capture, Cast, Reader View, Task Manager, Privacy Report, Restore and other Macs' tabs.
- **Task Manager** (Window menu, ⌥⌘Esc): memory per tab, with Sleep and Sleep Background Tabs.
- **Privacy Report** (Privacy menu): trackers blocked per site and pages upgraded to HTTPS. "Warn before HTTP" is now named HTTPS-Only Mode.
- **Site Permissions** (Settings › Privacy): every site's camera, microphone, JavaScript, mobile site, picture-in-picture and ad blocking, editable and resettable.
- **Restore from Backup** (Settings › Spaces › Backups): the last 7 days of spaces, favorites, pinned tabs and folders.
- **Security Check** for all your passwords (leaked, reused, weak) and **verification codes** (TOTP) beside a login.
- **Shortcuts actions:** open a page, search, switch space, new easel, Task Manager.
- **Feature Tour** (Help menu), shown once after this update.
- **Opt-in crash reports** and a **beta update channel** (Settings › Updates), both off by default.
- **Spaces settings redesigned:** one badge per space with its icon and color, tab counts, and a profile picker only when you have more than one profile. Change a space's icon or color from its … menu.

### Fixes
- **Sync from iCloud Drive arrives in about 4 seconds**, and Google Drive is checked every 30 seconds with one small request.
- **Spaces, favorites and settings are now sealed in sync** with your sync passphrase, like passwords. A readable copy stays while a Mac with an older Vega is in the chain.
- A "Not Synced" banner in Passwords lists logins from older Vega versions that can't sync without a prompt, with a CSV re-import to fix them.
- A download stuck at "Pending" now fails after a minute.
- Site icons for The Toolbox and Freepik load on their own.
- Clear-on-quit says plainly what it does and that Sync carries it to your other Macs.
- Extensions: the window's tab list is built once per turn instead of once per extension per tab change.
- Sync's local work runs off the main thread.

### Privacy and security
Reviewed before release.
- Spaces, favorites and settings are end-to-end sealed in sync with the same key as passwords (AES-GCM). Older Macs still get a readable copy until they update.
- Privacy Report counts are host names and numbers kept only on this Mac, never from private windows, capped at 400 sites.
- Verification-code secrets live in this Mac's Keychain beside the password. They're shown or copied only after Touch ID, aren't synced, and are deleted with the login.
- The Security Check reads passwords only after Touch ID, off the main thread. The leak check sends only the first 5 characters of each password's hash.
- Crash reports are off by default; nothing is sent on its own, and home-folder paths are shortened to `~`.
- Shortcuts actions skip the vega:// setting's gate (a shortcut is your own); vega:// links from other apps still need it.
- No new entitlements. The only new network destination is a sync server you must set up yourself; nothing talks to it by default.

## Vega 1.7.14 (2026-11-19)

### Fixes
- **Vega no longer freezes for a moment every 20 seconds.** Password sync read your Keychain on the same thread that draws the window, one login at a time, which held the window for up to a second and a half. It now runs in the background and finds each login directly.
- **Sync sends and takes only what changed.** While nothing changes, Vega checks less and less often (every 20 seconds at first, then up to every 5 minutes) instead of running a full round every 20 seconds. A change you make is sent a few seconds later, and Vega checks right away when you switch back to it or press Sync Now.
- **Google Drive sync makes far fewer requests.** A round where nothing changed used to make about 30; it now makes one. A file is downloaded again only when its content changed.
- Passwords are no longer sent again every round: logins saved by an older Vega that can't be read without a prompt used to make Vega think the job was unfinished.
- Another Mac that re-stamps a login with the same password no longer makes this Mac take it and send it back. Updating your other Macs to this version stops the re-stamping at its source.
- Settings › Sync shows its steps only when you ask for a sync, not for every quiet check.
- The "Vega is available" update card no longer sits on top of the downloads list.

### Privacy and security
Reviewed before release.
- Password sync still never shows a Keychain dialog and never reads an older item that would ask first. The only change to what is read: it looks up a single login instead of scanning all of them.
- Passwords are still sealed with your sync passphrase before they leave this Mac. Vega now keeps the sync files it downloaded in memory between rounds, exactly as they sit in Drive (passwords still sealed); they are dropped when Vega quits.
- Keychain access now runs on a background thread. macOS's switch that silences Keychain dialogs is shared by the whole app, so a dialog that you trigger yourself in the very moment a sync reads could be silenced for that one read; you can ask again.
- No new network destinations, permissions or entitlements: sync talks to the same Google Drive or iCloud Drive folder as before, only less often.

## Vega 1.7.13 (2026-11-18)

### New
- **A redesigned Settings › Passwords.** Each saved login shows its site's icon, with a search field, an Add button and a count above the list. Right-click a login to copy its username or password.
- **A page for each login.** Click one to copy its username or password, show or hide the password, change it in place, open the site in a Vega tab, check it against known leaks, or delete it.
- The switches and Import from CSV now sit together under Options, below your passwords.

### Privacy and security
Reviewed before release.
- A password is shown, copied, changed or checked only after Touch ID or your Mac password. One approval covers that login's page while it is open; the password is kept in memory only until the page closes.
- A copied password still leaves the clipboard after 60 seconds.
- Site icons on the page come only from Vega's own icon cache, so opening Passwords contacts no website. A site without a cached icon shows its first letter.
- The leak check works as before: only the first 5 characters of the password's hash leave your Mac.
- No new network connections, permissions or entitlements.

## Vega 1.7.12 (2026-11-18)

### New
- **Passwords… in a text field's right-click menu.** It shows that field's saved logins, or opens Settings › Passwords when it has none.

### Fixes
- Favorites you haven't opened get their icons again without a click. Vega asked sites for them under its own name, which some (Cosmos among them) refuse; it now asks as Safari. A few sites that block anything but a real browser (Behance, Crunchyroll) still show their icon once opened.
- Site icons are saved in Vega's own cache folder, and every icon is fetched again once, so a favorite that had saved another site's icon shows its own right away. The old shared folder, ~/Library/Caches/FaviconCache, is no longer used.
- A text field's right-click menu keeps Cut, Copy, Paste and spelling. It used to show the page's menu instead.

### Known issue
- macOS's own Passwords AutoFill can appear over Vega's password suggestions. It is drawn by macOS and apps can't turn it off; System Settings › General › AutoFill & Passwords can.

### Privacy and security
Reviewed before release.
- Icon requests now say they come from Safari, as Vega's pages already do, so sites can't tell icon fetches from Vega apart from Safari's. They still go only to each favorite's own site over https, carry no website cookies or sign-ins, and private tabs never make them.
- The page's HTML is read only to find its icon links and is not kept. SwiftSoup, the HTML parser already inside Vega, is now listed as a direct dependency.
- Passwords… from the right-click menu fills nothing by itself: as before, a login is filled only after you pick it and approve with Touch ID or your Mac password.
- No new network connections, permissions or entitlements.

## Vega 1.7.11 (2026-11-18)

### Fixes
- A favorite or pinned tab keeps its own site's icon after its page goes on to another site (a sign-in, a link). On a Mac that had no icon saved for it yet, it could take the other site's icon and keep it. A wrong icon already saved is replaced within a day, or as soon as the favorite shows its own site again.

### Privacy and security
Reviewed before release.
- Icons are fetched as before, from the favorite's own site and only for public https addresses. Private tabs still never fetch or save icons.
- No new network connections, permissions or entitlements.

## Vega 1.7.10 (2026-11-18)

> **Replaces 1.7.9, which was withdrawn.** 1.7.9 started sending space deletions to your other Macs, and a deletion one Mac had held back for days could remove spaces you were still using on another. 1.7.10 fixes that and brings everything 1.7.9 added (listed under 1.7.9 below).

### New
- **Sync progress.** Settings › General › Sync shows a progress bar for each sync round (your other Macs, spaces, passwords, settings, open tabs) and afterwards what is synced: spaces, favorites and pinned tabs, and passwords.
- **Move or copy favorites to another space.** Right-click a favorite: Move to Space, Copy to Space, or Copy All Favorites to Space (it skips addresses the space already has), so a new space can start with your favorites.
- **Reorder spaces in Settings › Spaces.** Drag a space by its row; the others slide out of the way. Move Up and Move Down are in the row's … menu too.
- **Choose where downloads go.** Settings › General › Downloads: Save Downloads To a folder you pick, or Ask where to save each download.

### Fixes
- Sync no longer applies a space deletion that another Mac made before this Mac last heard from it. A new deletion still reaches your other Macs.
- Password sync says how many logins it can't send yet: logins saved by an older Vega stay on their Mac, because macOS asks before Vega may read them. Importing them again (Settings › Passwords › Import from CSV) moves them so they sync.

### Privacy and security
Reviewed before release.
- Counting the logins that can't sync reads only each login's site and user name, never a password, and never shows a Keychain dialog.
- The download folder is a path saved on this Mac. Downloads keep the quarantine flag macOS uses for files from the web, wherever they are saved.
- Copying a favorite copies its address and name inside Vega; nothing leaves the Mac except through sync, as before.
- The 1.7.9 review below still applies. No new network connections, permissions or entitlements.

## Vega 1.7.9 (2026-11-18, withdrawn)

> Withdrawn the same day: it could delete spaces that another Mac had deleted days before. Everything below ships in 1.7.10, with that fixed.

### New
- **Remove a Mac from sync.** Settings › General › Sync lists your other Macs; Remove stops syncing with one at once. The next time Vega opens on it, it turns its sync off and deletes the spaces, favorites, pinned and open tabs, passwords, settings, history and website sign-ins it got through sync (a fresh empty space is left if that was all of them). It can join again by turning sync on. With password sync on, removing a Mac asks for a new passphrase, which locks it out of passwords right away.
- **Short tab names in the sidebar.** Any site's own name is dropped from the tab's title ("Best laptops | The Verge" shows as "Best laptops"), and a long title stops at about 28 characters, at a break or a word and ends in "…". Hover a tab for its full title. A name you gave a tab yourself is left as you wrote it.
- **Scroll through all your spaces in the library.** Under Spaces, a sideways swipe on the trackpad scrolls the columns, and a mouse or an up-and-down scroll moves them sideways instead of scrolling the list inside a space. The swipe closes the library only once the columns are at their edge.
- **Settings sync.** Your settings (search engine, tab behaviour, appearance, keyboard shortcuts, privacy and password switches) travel with your first profile's account. A new Mac takes them when it first signs in, after that the newest change wins, and they apply the next time Vega opens (Settings › General offers Restart Vega). Window sizes, extensions and sync's own state stay on each Mac.
- **Open tabs are kept the same on all your Macs.** A tab you open or close on one Mac opens or closes on the others (Settings › General › Sync › Keep open tabs the same on my Macs, on by default). Each Mac keeps its own selected tab and its own sidebar layout.
- Signing in on first launch also turns on the list under Spaces › Tabs from Other Macs.

### Privacy and security
Reviewed before release.
- Removing a Mac writes a small marker file (`removed/<Mac>.json`) to your own sync folder or Google Drive. Anyone who can write to that folder can already change your synced data, so this adds no new access. The marker only ever tells a Mac to delete what sync gave it.
- A removed Mac deletes only what it got through sync: the synced profile's spaces and tabs, its history, its sync passphrase and the profile's saved passwords in Vega's own Keychain items. Other profiles and other apps' Keychain items are left alone. A Mac that was offline keeps its data until it next opens Vega.
- Removing a Mac with password sync on asks for a new passphrase, so the removed Mac can no longer read passwords from the sync folder.
- The test-only `fork.keychain.testPrefix` setting does nothing unless it is set by hand with `defaults write`; normal installs use the usual Keychain items.
- No new network connections, permissions or entitlements.

### Fixes
- A new Mac that signs in on first launch takes your first profile even though a new install already opens a tab (it used to end up with two profiles). It still never replaces a profile that has favorites or pinned tabs.
- Sync keeps running while Vega is hidden or minimised, instead of waiting until you bring it forward.
- Settings sync no longer writes a file with a broken name. (One file named \(own.uuidString).plist may be left in your sync folder; it is harmless.)
- `defaults write com.vega.browser skipLegacyMigration -bool true` before the first launch starts Vega empty, without importing an older Vega or Nook install's data.
- Spaces deleted when profiles were merged are deleted on your other Macs too. They used to stay there for good, which is how a Mac could show spaces the first one no longer had.

## Vega 1.7.8 (2026-11-16)

> **Passwords and sync now belong to a profile.** Your current profile keeps everything it had: its saved passwords, Google account, sync passphrase and sync switches. A profile you add gets its own, and its spaces and open tabs go only to its own account. Nothing of one profile reaches another's account.

### New
- **Sign in on first launch.** Onboarding now starts with signing in with Google (or iCloud Drive), which turns sync on, with switches for open tabs and passwords. Skip it and Settings › General › Account has the same sign-in.
- **A window per person.** Each window belongs to one profile and shows only its spaces. The space menu lists other profiles with **Open …'s Window**, File › **New Window for Profile** opens one, New Window keeps the profile you're in, and a new profile opens in its own window.
- **Each profile has its own passwords and sync.** Passwords, the Google account, the sync passphrase and the sync switches are per profile, and a profile's spaces and shared open tabs go only to its own account. Settings › General › Account and Sync follow the profile you pick. Your current profile keeps everything it had.
- **Bring a profile to another Mac.** Add Profile › **Sign in with Google…** brings the profile that account holds from your other Mac, with its spaces, and turns its sync on. A fresh Mac that signs in on first launch takes the account's profile as its first one, so it doesn't end up with two.
- **Profile pictures.** Click a profile's picture in Settings › Spaces to pick one of 12 pixel icons in Vega's style or choose a photo.
- **Add and delete profiles.** Add Profile and Delete Profile in Settings › Spaces, so two people can share a Mac with their own spaces and sign-ins. Deleting a profile moves its spaces into the one you pick, which also merges two profiles into one.

### Fixes
- The sync switches (Sync my Macs, Sync with, Share open tabs) redraw as soon as they change.

## Vega 1.7.7 (2026-11-16)

> **Password sync: set up your passphrase again if a Mac asks for one.** Each sync place (iCloud Drive or Google) has its own passphrase. If you switched places, the new one has none yet: on your first Mac turn on **Sync Passwords**, press **Suggest**, copy it, and enter the same passphrase on your other Macs. Forgot it? **Change Passphrase…** sets a new one from any Mac that's already syncing.

### Fixes
- Password sync: turning it off and on again on the same Mac no longer asks for the passphrase. Vega keeps this Mac's key and only asks when the passphrase was changed on another Mac or the sync folder has none yet.
- The Sync Passwords switch shows Off right after you turn it off (it used to look still on, so the next click turned it back on).
- **Change Passphrase…** sets a new sync passphrase from any Mac, and your other Macs say so instead of failing quietly. **Suggest** fills a strong passphrase you can copy into your other Macs, and the sheet says whether you're creating one or entering the one from your other Mac.

## Vega 1.7.6 (2026-11-16)

### Privacy and security
- Filling a saved password asks for Touch ID or your Mac password first, as Apple's Passwords does. One approval covers the same site for a minute, so a sign-in that fills a username and then a password asks once.

- Updates no longer make the Keychain ask about your saved passwords again. Releases are signed with a certificate (an ad-hoc signature is a new identity every build, so every approval was lost). You approve each item once more after this update, then not again.
- Saved passwords live in new Keychain items owned by Vega's stable signature, so the Keychain no longer asks before using them. A password saved by an older build is moved over the first time it is used (one last Keychain dialog for it, plain Allow is enough). Importing the same passwords again moves them all with no dialog.
- Password sync never shows a dialog and no longer reads every saved password at launch. It reads them only when one changed, and a password the Keychain would ask about waits until you have used it.

### Changes
- Every floating page has one look: links from other apps and sign-in pop-ups open in the same card as Peek, over the window you're in. The small separate window is kept for when no Vega window is open.
- Peek's Close, Open as Tab and Split buttons show their icons again.
- Peek's Open as Tab button asks which space to open the page in: the window's own space first, then your other spaces.
- Filling a saved login now fills the username too on sites that keep it outside the password's form.
- Saved passwords are offered under a login field, including a username-only first step. The prompts use Apple's wording: Save Password, Update Password, Not Now, Never for This Website.

## Vega 1.7.5 (2026-11-16)

### Fixes
- The AI chat asks for permission once. **Allow for This Chat** now covers every browser action for the rest of the chat, new sites included, and the on-device model's prompt offers it too. Running a script on a page still asks every time, and so does opening an address with a long query that could carry page text out.
- The send button turns into **Stop** while the AI works, and stops the reply.
- Clearing data when Vega quits no longer answers a restart or log out with a refusal: the quit is held until the clearing is done, then goes through.

## Vega 1.7.4 (2026-11-16)

Easels, an AI chat that works with your own providers, and a floating chat.

### New
- **AI chat with your own provider and API key.** Add any OpenAI-compatible service (OmniRoute, LM Studio, Groq and more) in Settings › AI, with its address and API key. Use Gemini, OpenRouter or Ollama too, and several providers at once: the chat's model list shows the models you chose from each, and picking one switches the chat to that provider.
- **Choose your models.** Fetch Models lists what a provider offers; switch on the ones you want in the chat. A model is tested with a one-token request first, and Gemini has a Turn on working models button. Providers can be removed.
- **Floating or docked chat.** Settings › AI › Chat Position, or the button in the chat header. Floating keeps the page at full width, with the header as the drag handle. The chat is always on the right and never takes the tab sidebar's side.
- **Easels.** Spaces › Easels › New Easel opens a freeform canvas. Drag in images, links or text, add notes, or use Spaces › Easels › Add This Page. Cards move and resize; a page card opens in a new tab. Easels save on their own.
- **Summarize my open tabs.** Ask Vega reads your open tabs and groups and summarizes them. Spaces › Summarize Open Tabs, or the starter in the chat.
- **Browse the web for me.** Describe what you want to know; Ask Vega researches it and builds a page of what it found, opened as a tab. Spaces › Browse the Web for Me…. Needs a model that can use tools (not On-Device).
- **Share a space.** Spaces › Share Space… sends a space and its tabs to someone; they open the file and Vega adds it as a new space. Export Space… saves the file, Open Shared Space… opens one.
- **Tabs from other Macs.** Turn on Settings › General › Share open tabs, and Spaces › Tabs from Other Macs lists what's open on your other Macs. Off by default.

### Privacy and security
- **Your keys stay put.** An API key is only sent over https:// (or to this Mac), and keys stay on this Mac's Keychain, not in backups or other devices.
- **Pages Ask Vega builds can't phone home.** They show text and web links only: no scripts, no remote images, no media, no file or app links. They are deleted after 30 days.
- **Easel cards** only open web addresses, and their images can't point outside the Easels folder.
- **Model tools ask in plain words.** "Let Vega's AI open google.com in a new tab?" with Don't Allow, Allow Once and Allow for This Chat: no code shown. Allow for This Chat still asks again before the AI opens a site it hasn't opened yet, and before it shows you a page it wrote. Private windows never use tools.
- **You can see what leaves your Mac.** The chat header says whether the page stays on this Mac or is shared with your provider, and each provider has a switch to stop sending the page. Private windows never send a page.
- **Synced open tabs are sealed.** With password sync on, the list of open tabs is encrypted with your passphrase and keeps full addresses; without it, it's plain text with no query strings.
- **Clear on quit.** Settings › Privacy can erase cookies, site data and history each time you quit.
- **Hide your address from WebRTC.** An option in Settings › Privacy makes calls connect through a relay, so a site can't read your network address.
- **Leaked password check.** Passwords › ⋯ › Check if Leaked asks Have I Been Pwned using only the first 5 characters of the password's hash.
- **Easel pictures** are limited to 25 MB and scaled down.
- **Cleaner summaries.** Summarize my tabs sends addresses without query strings, and skips the text of sign-in pages.
- **Synced and shared tabs** drop query strings and logins from addresses. Opening a shared space adds it without opening any page.

### Ad blocking
- **Pop-up ads.** Ad scripts that open a window on any click, whether with `window.open` or by clicking a hidden link, are stopped. A window to another site opens only for the link you actually clicked, or a sign-in, payment or share window (Share buttons for X, Facebook, WhatsApp and the like still work); same-site windows still open. Turn it off in Settings › Privacy › Pop-ups (applies after a restart).
- **Brave's lists.** Brave Unbreak (the rules for streaming sites, including their daily-changing ad domains), Brave Specific, Brave Social, Brave First Party and Brave's cookie-notice list are now on by default, along with a current malware list. A test of Brave's generic ad-path rules blocks in Vega.
- **Quiet blocking, like Brave.** An ad a page tries to open or send you to is dropped without a word: no "Vega blocked this page" card and no empty tab. The card still shows for an address you asked for.
- **Ads laid over videos.** A transparent link to another site covering the page is ignored and removed, so the click reaches the player.
- When the lists are bigger than Vega's rule limit, hiding rules are cut before blocking rules, so more ads and trackers are stopped.

### Fixes
- API keys save with Save or Return; typing no longer drops the field's focus.
- A connection test marks only the provider you tested, and says why it failed.
- The chat's header and input sit on blurred glass, and the AI panel's resize line matches the sidebar's.

## Vega 1.7.3 (2026-11-14)

Icons that move, a calmer AI chat, and a reader view.

### New
- **Animated icons.** The sidebar, tabs, library, Settings and more use icons that move when you point at them. Menus show the same icons, still.
- **Reader view.** View › Show Reader (⌥⌘R), or the book button in the address bar, shows an article without the clutter: text size, a light, sepia or dark page, and Esc to leave. The page underneath is untouched.
- **Ask Vega, redone.** A clean header that names the page you're asking about, one-tap starters, a clearer input with the model picker lined up under it, and a copy button under each reply that never covers text.

### Faster
- **Lighter ad blocker.** Vega now hands the web engine at most 150,000 blocking rules, so pages open faster. The 108,000-rule malware list is optional.

### Fixes
- Extensions no longer open their welcome or what's-new tabs each time Vega updates.
- A page's own HTML no longer downloads when Vega reopens with a tab restored, or when you Option-click a link inside Peek.
- A download with no address no longer sits in the library keeping its ring on the library button.
- The Peek card's site name and buttons stay readable over any window; the buttons are now round glass buttons beside the card.
- The AI chat button is back in the bottom bar, with the space dots closer together.

## Vega 1.7.2 (2026-11-13)

Faster page loads, and a new home for updates.

### Fixes
- **Pages load faster.** Vega no longer stalls on every navigation while it re-checks the ad blocker's scripts.
- Updates now come from Vega's renamed GitHub repository. Copies installed before 1.7.2 may need a fresh download of this version.

## Vega 1.7.1 (2026-11-13)

Small fixes to updating.

### Updates
- **Check for Updates…** in the Vega menu works again.
- After an update, the "What's new" card opens the Updates page in Settings.
- The update window no longer shows a web page of release notes.

## Vega 1.7.0 (2026-11-13)

Your passwords, and your setup on every Mac.

### Passwords
- **Save and fill logins.** Vega offers to save a login after you sign in, and lists your saved logins under a login field. Nothing is filled until you click one. Private windows never save or fill.
- **Kept in your Mac's Keychain.** The new Passwords page in Settings opens only after Touch ID or your Mac's password, every time.
- **Manage them:** search, copy, edit, delete, add by hand, and import a file exported from Chrome or Safari.

### Sync between your Macs
- **Sync my Macs** keeps your spaces, favorites and pinned tabs the same everywhere. Open tabs stay on each Mac.
- **Choose where it syncs:** iCloud Drive, or a Google account (the files go in a hidden folder of your Google Drive that only Vega can open). Both work without any paid account.
- **Passwords sync too, encrypted** with a passphrase only you know, so neither iCloud nor Google can read them.

### Updates
- A new **Updates** page shows your version, an automatic-update switch, Check for Updates, and what changed in every version.
- The sidebar notice names the new version and links to What's New.

### Also
- File › New Little Window (renamed from its old name).

## Vega 1.6.0 (2026-11-13)

The first public Vega release, built on Nook 1.6.0.

### Sidebar and browsing
- **Sidebar** reworked: 247 pt wide, 32 pt buttons, tighter insets and title row, a cleaner address field, an 8 pt page frame.
- **Hover sidebar** (when the sidebar is collapsed) carries the window buttons inside the panel.
- **Command palette** redesigned: centred dark glass, your open tabs listed before you type (from every space, each labelled with its space), smaller text, an accent-filled selected row.
- **Page loading** shows as a tint in the space's colour sweeping across the address field.
- **Site Controls panel** redesigned, with per-site settings: JavaScript on or off, the mobile version of a site, automatic picture-in-picture.
- **Extensions:** pinned extensions show in the address field on hover; right-click one for Remove, Pin/Unpin, Manage and Permissions.
- **Notes** in the sidebar.
- **Menu bar commands:** Clear Today, Reset All Tabs in This Space, Reveal Tab in Sidebar, Stay on Top, Copy URL as Quote, Save Page As, a small floating window, Expand/Collapse Pinned Tabs, View Archive and Clear Archive, Add Split View, focus the next or previous split pane, Show Full URL, Merge All Windows and more.
- **Favorites** with 16 pt icons and a thinner page frame.

### New features
- **Picture-in-picture** opens in a floating window by default; drag it into the sidebar and Vega remembers, pull it out and it floats again.
- **Cast** (File › Cast…): AirPlay the page's video from a bar in the sidebar.
- **Capture** (File › Capture Visible Area / Capture Full Page) to PNG.
- **Media** in the Library: images and videos you downloaded, as a searchable grid.
- **Downloads:** a context menu (Copy Image, Messages, AirDrop, Preview, Show in Finder, Hide, Move to Trash), drag a file out of the list anywhere, a download ring in the footer.
- **Blank Window** (File menu) and **Change Profile** (Spaces menu).

### Settings
- Redesigned to match macOS 27 System Settings: glass sidebar with search, a header card per page, back and forward like System Settings, calmer grouped pages.
- Profiles get an info sheet (rename, which spaces use it, website data); Site Search uses a + / − list; clearing history asks first.
- Reopens on the page you last used.

### Look and accessibility
- Liquid Glass for the palette, address panel, Site Controls and floating chrome, solid under Reduce Transparency.
- Reduce Motion and Increase Contrast respected throughout; VoiceOver names for favorites; no text below the 10 pt minimum.
- Sharp, same-size favicons with no coloured glow; icons found for sites that hid them.

### Fixes
- Favicons that were missing or blurry on favorites and pinned tabs.
- The sidebar's back, forward and reload buttons no longer vanish when the sidebar is narrow, and resizing it no longer drags the whole window.
- The downloads list stays open while you use its menu, drag a file out, or trash one.
- A private-window favicon leak, notes not saved on quit, and an icon cache that grew without limit.

### Under the hood
- Its own app: bundle ID `com.vega.browser` and the `vega://` scheme. Data from an existing Nook install moves over on first launch.
- Updates itself (Sparkle) from this repository's releases.
- One-command releases (`scripts/release.sh`, see [docs/RELEASING.md](docs/RELEASING.md)) and a daily sync with upstream Nook.

### Not yet
- Notarization (no "Open Anyway" step) and web push notifications need the paid Apple Developer Program; the release script turns them on once it's set up.
"""#
