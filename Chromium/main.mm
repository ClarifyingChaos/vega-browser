// Licensed under GPL-3.0. See LICENSE.
// Portions from Yab's YabCore (Apache-2.0, see NOTICE and YAB-LICENSE): the hidden page windows, the
// compositor-layer search and the owner-only socket. Changed for Vega.
//
// Vega's Chromium helper. One per Vega, started by Vega with --socket=PATH (in an owner-only folder) and
// --data-root=PATH. Each tab is a Chrome-style CEF page in a hidden window of its own; Vega shows the page by
// hosting the compositor's layer (`layer` event) and sends input back. Messages are JSON, one per line.
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <cmath>
#include <functional>
#include <map>
#include <mutex>
#include <utility>
#include <vector>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <set>
#include "include/cef_app.h"
#include "include/cef_preference.h"
#include "include/cef_application_mac.h"
#include "include/cef_client.h"
#include "include/cef_request_context.h"
#include "include/cef_command_ids.h"
#include "include/cef_version.h"
#include "include/views/cef_browser_view.h"
#include "include/views/cef_window.h"
#include "include/base/cef_callback.h"
#include "include/wrapper/cef_closure_task.h"
#include "include/wrapper/cef_library_loader.h"
#include "nook_adblock.h"

// Chromium activates its app to show a page's window. Active, this hidden app would hold Vega's keyboard and menu bar,
// so it activates only while a window of its own shows (a file or save panel, a dialog), as Yab's helper does.
// A picture-in-picture window floats over every app: a click in it may activate the helper, its opening may not.
static bool IsPicture(NSWindow* window) { return window.visible && window.alphaValue > 0 && window.level == NSFloatingWindowLevel; }
static bool ShowsOwnWindow(bool pictures) {
  for (NSWindow* window in NSApp.windows) {
    if (IsPicture(window)) { if (pictures) return true; continue; }
    if ([window isKindOfClass:NSSavePanel.class] || (window.isVisible && window.alphaValue > 0 && !window.ignoresMouseEvents)) return true;
  }
  return false;
}

@interface VegaChromiumApp : NSApplication <CefAppProtocol> { BOOL handling_; }
@end
@implementation VegaChromiumApp
- (BOOL)isHandlingSendEvent { return handling_; }
- (void)setHandlingSendEvent:(BOOL)value { handling_ = value; }
- (void)sendEvent:(NSEvent*)event { CefScopedSendingEvent scope; [super sendEvent:event]; }
- (void)terminate:(id)sender { CefQuitMessageLoop(); }
- (void)activateIgnoringOtherApps:(BOOL)flag { if (ShowsOwnWindow(false)) [super activateIgnoringOtherApps:flag]; }
- (void)activate { if (ShowsOwnWindow(false)) [super activate]; }
@end

// Activation that came anyway, or outlived its window, goes back to Vega, which started this process.
static void HandActivationBack() {
  if (!NSApp.isActive || ShowsOwnWindow(true)) return;
  NSRunningApplication* owner = [NSRunningApplication runningApplicationWithProcessIdentifier:getppid()];
  if (!owner || owner.terminated) { [NSApp deactivate]; return; }
  if (@available(macOS 14.0, *)) [NSApp yieldActivationToApplication:owner];
  [owner activateWithOptions:0];
}

// Chromium shows each page's window with makeKeyAndOrderFront:; a hidden one must never be key (Yab's #816).
static IMP canBecomeKeyOriginal = nullptr;
static BOOL CanBecomeKey(NSWindow* self, SEL command) {
  return self.alphaValue > 0 && ((BOOL (*)(NSWindow*, SEL))canBecomeKeyOriginal)(self, command);
}
// Chrome's own bubbles (the link under the pointer) are child windows of the page's: hidden with it, or they would show
// over Vega. Chrome fades them in after adding them, so their alpha stays zero too. Menus and lists open at a higher level.
static bool UnderHiddenPage(NSWindow* window) {
  NSWindow* page = window.parentWindow;
  return page && page.alphaValue <= 0 && page.ignoresMouseEvents && window.level == NSNormalWindowLevel;
}
static bool RelayAsk(NSWindow* sheet);
static IMP addChildOriginal = nullptr, setAlphaOriginal = nullptr;
static void AddChild(NSWindow* self, SEL command, NSWindow* child, NSWindowOrderingMode order) {
  ((void (*)(NSWindow*, SEL, NSWindow*, NSWindowOrderingMode))addChildOriginal)(self, command, child, order);
  if (!UnderHiddenPage(child)) return;
  child.alphaValue = 0; child.ignoresMouseEvents = YES;
  // A question of Chrome's own (saving to a file the page opened) would wait there for good.
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ RelayAsk(child); });
}
static void SetAlpha(NSWindow* self, SEL command, CGFloat alpha) {
  ((void (*)(NSWindow*, SEL, CGFloat))setAlphaOriginal)(self, command, UnderHiddenPage(self) ? 0 : alpha);
}

// "Back to tab" in a picture-in-picture window brings its page's window forward, which is hidden: Vega shows the tab.
static IMP frontOriginal;
static void Front(NSWindow* self, SEL command, id sender);
static IMP sheetOriginal;
static void Sheet(NSWindow* self, SEL command, NSWindow* sheet, void (^done)(NSModalResponse));

static void KeepHiddenWindowsFromKey() {
  frontOriginal = method_setImplementation(class_getInstanceMethod(NSWindow.class, @selector(makeKeyAndOrderFront:)), (IMP)Front);
  sheetOriginal = method_setImplementation(class_getInstanceMethod(NSWindow.class, @selector(beginSheet:completionHandler:)), (IMP)Sheet);
  addChildOriginal = method_setImplementation(class_getInstanceMethod(NSWindow.class, @selector(addChildWindow:ordered:)), (IMP)AddChild);
  setAlphaOriginal = method_setImplementation(class_getInstanceMethod(NSWindow.class, @selector(setAlphaValue:)), (IMP)SetAlpha);
  Class window = NSClassFromString(@"CefNSWindow");  // Loaded with the framework, before this runs.
  Method method = window ? class_getInstanceMethod(window, @selector(canBecomeKeyWindow)) : nullptr;
  if (!method) return;
  canBecomeKeyOriginal = method_getImplementation(method);
  class_replaceMethod(window, @selector(canBecomeKeyWindow), (IMP)CanBecomeKey, method_getTypeEncoding(method));
}

// MARK: - Socket to Vega

static int client = -1;
static NSString* Arg(int argc, char** argv, NSString* name) {
  NSString* prefix = [NSString stringWithFormat:@"--%@=", name];
  for (int i = 1; i < argc; ++i) {
    NSString* a = @(argv[i]);
    if ([a hasPrefix:prefix]) return [a substringFromIndex:prefix.length];
  }
  return nil;
}

static void Send(NSDictionary* message) {
  if (client < 0) return;
  NSMutableData* data = [[NSJSONSerialization dataWithJSONObject:message options:0 error:nil] mutableCopy];
  [data appendBytes:"\n" length:1];
  const char* bytes = (const char*)data.bytes;
  for (size_t sent = 0; sent < data.length;) {
    const ssize_t n = write(client, bytes + sent, data.length - sent);
    if (n < 0 && errno == EINTR) continue;  // Half a message would spoil the next.
    if (n <= 0) return;
    sent += (size_t)n;
  }
}

// Owner-only: the folder must be ours and closed to others, and the one client must be the same user.
static int Listen(NSString* path) {
  NSString* folder = path.stringByDeletingLastPathComponent;
  NSDictionary* attributes = [NSFileManager.defaultManager attributesOfItemAtPath:folder error:nil];
  if (!attributes || [attributes[NSFileOwnerAccountID] unsignedIntValue] != getuid() ||
      ([attributes[NSFilePosixPermissions] unsignedShortValue] & 077)) return -1;
  sockaddr_un address{};
  address.sun_family = AF_UNIX;
  if (path.length >= sizeof(address.sun_path)) return -1;
  strlcpy(address.sun_path, path.fileSystemRepresentation, sizeof(address.sun_path));
  const int server = socket(AF_UNIX, SOCK_STREAM, 0);
  if (server < 0 || bind(server, (sockaddr*)&address, sizeof(address)) || chmod(address.sun_path, 0600) || listen(server, 1)) return -1;
  const int accepted = accept(server, nullptr, nullptr);
  close(server);
  unlink(address.sun_path);
  uid_t uid; gid_t gid;
  if (accepted < 0 || getpeereid(accepted, &uid, &gid) || uid != getuid()) { if (accepted >= 0) close(accepted); return -1; }
  return accepted;
}

// MARK: - Tabs

struct Tab {
  CefRefPtr<CefBrowser> browser;
  CefRefPtr<CefWindow> window;
  NSWindow* native = nil;
  uint32_t context = 0;
  int width = 800, height = 600;
  int bars = 0;  // What Chromium's own bars take off the page's height: its window is that much taller.
  bool shown = true;  // Vega has the page on screen.
  std::string passwords;  // Vega's password script, run in its own world.
  std::string notifications;  // Vega's notification script, the page's own Notification in the main frame.
  std::string profile;  // Vega's profile id, the folder its data is in.
  bool blocking = false;  // Vega's blocker applies to the page (its setting, the site's exemptions).
  std::string blocker;  // Where Vega keeps its blocker engine.
  // Where the tab goes once its throwaway first page is in, then (second) where it is going until that page is in. A tab's very first
  // page draws no ground of its own, so one that sets no background showed the window's dark one under black text.
  std::string first;
  std::string second;
  std::string fresh;  // An address that becomes the only page of the tab's history once it is there.
  std::vector<std::string> clears;  // A hidden blank page that only clears these origins' storage, then closes.
  CefRefPtr<CefRegistration> devtools;
  int pressed = 0;  // DevTools' buttons held, for a drag's moves.
  std::set<int> capsKeys;  // Keys held that went in as Mac key presses (CapsKey).
  bool option = false;  // Held at the last click.
  bool pointerLocked = false;  // The page holds the pointer (a game, a remote desktop).
  NSPoint pointer = NSZeroPoint;  // Where it last was, in the page from its top left.
  std::map<std::string, std::string> passed;  // Sites its load was sent through, by an address of each.
  bool clicked = false;  // The person followed a link there.
  bool mobile = false;  // It says it is a phone's browser (the site's Mobile Site setting).
  NSDictionary* rules = nil;  // Vega's rules for the page it sent the tab to, and its site.
  std::string rulesFor;
  bool popups = false;  // The site's pop-ups without a click may open (its Pop-ups setting in Vega).
  std::set<uint32_t> downloads;  // Not finished: closing the page would cancel them.
  bool closing = false;  // Closed in Vega, and gone once they are done.
  bool store = false;  // The window a site opened for an extension store, which Vega shows in WebKit: kept empty, for the site to watch and close.
};
static std::map<std::string, Tab> tabs;
struct Profile { CefRefPtr<CefRequestContext> context; bool ready = false; std::vector<std::function<void()>> waiting;
  std::map<std::string, NSDictionary*> rules; };  // Vega's rules for sites that a service worker answers (PasswordRelay::Ask).
static std::map<std::string, Profile> profiles;
static std::string dataRoot;

// The origins each profile's pages opened, kept beside its data: Chromium cannot list the sites it stores data for, and
// clearing a site's storage needs each origin.
static std::map<std::string, std::set<std::string>> seen;
static NSString* SeenFile(const std::string& profile) {
  return [NSString stringWithFormat:@"%s/profile-%s/vega-origins", dataRoot.c_str(), profile.c_str()];
}
static std::set<std::string>& Seen(const std::string& profile) {
  auto found = seen.find(profile);
  if (found != seen.end()) return found->second;
  auto& origins = seen[profile];
  NSString* text = [NSString stringWithContentsOfFile:SeenFile(profile) encoding:NSUTF8StringEncoding error:nil];
  for (NSString* line in [text componentsSeparatedByString:@"\n"]) if (line.length) origins.insert(line.UTF8String);
  return origins;
}
static void SaveSeen(const std::string& profile) {
  NSMutableString* text = [NSMutableString string];
  for (auto& origin : Seen(profile)) [text appendFormat:@"%s\n", origin.c_str()];
  [text writeToFile:SeenFile(profile) atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static void Saw(const std::string& profile, NSString* address) {
  NSURL* url = [NSURL URLWithString:address];
  NSString* scheme = url.scheme.lowercaseString, *host = url.host.lowercaseString;
  if (profile.empty() || profile.rfind("incognito-", 0) == 0 || !host.length || !([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"])) return;
  NSString* origin = [NSString stringWithFormat:@"%@://%@%@", scheme, host, url.port ? [NSString stringWithFormat:@":%@", url.port] : @""];
  if (Seen(profile).insert(origin.UTF8String).second) SaveSeen(profile);
}
// MARK: - Blocking

// Vega's own blocker engine, loaded from the file Vega saves it in, checks each of a page's requests here, with no
// round trip to Vega. These maps are touched on Chromium's IO thread only, where requests are checked; the engine on the UI
// thread too, for a page's scripts, so under the lock: it takes one call at a time.
struct Blocking { bool on = false; std::string page; };
static void* blocker = nullptr;
static std::mutex blockerLock;
static std::string blockerFile, scriptletFile;  // The second: the scripts its rules name, in Vega's bundle.
static struct timespec blockerTime{};
static std::map<int, Blocking> blocking;

static void LoadBlocker(const std::string& file) {
  struct stat st{};
  if (file.empty() || stat(file.c_str(), &st)) return;
  if (blocker && file == blockerFile && st.st_mtimespec.tv_sec == blockerTime.tv_sec && st.st_mtimespec.tv_nsec == blockerTime.tv_nsec) return;
  @autoreleasepool {
    NSData* data = [NSData dataWithContentsOfFile:@(file.c_str()) options:NSDataReadingMappedIfSafe error:nil];
    const size_t key = 32;  // Vega's cache key (SHA-256) comes first, then the engine.
    if (data.length <= key) return;
    void* fresh = nook_adblock_engine_deserialize((const uint8_t*)data.bytes + key, data.length - key);
    if (!fresh) return;
    if (NSData* scripts = [NSData dataWithContentsOfFile:@(scriptletFile.c_str())]) nook_adblock_engine_use_resources(fresh, (const char*)scripts.bytes, scripts.length);
    if (blocker) nook_adblock_engine_free(blocker);
    blocker = fresh;
    blockerFile = file;
    blockerTime = st.st_mtimespec;
  }
}
static void SetBlockingIO(int browser, bool on, std::string page, std::string file) {
  if (on) { std::lock_guard<std::mutex> lock(blockerLock); LoadBlocker(file); }
  Blocking& entry = blocking[browser];
  entry.on = on;
  if (!page.empty()) entry.page = page;
}
static void PageMovedIO(int browser, std::string page) {
  auto found = blocking.find(browser);
  if (found != blocking.end()) found->second.page = page;
}
static std::mutex storeLock;
static std::map<int, bool> notToStore;  // Of the page each browser is loading.
static void ForgetBlockingIO(int browser) {
  blocking.erase(browser);
  std::lock_guard<std::mutex> lock(storeLock);
  notToStore.erase(browser);
}

// A page's own hide rules (`site.com##.ad`), as a style in the page; on the UI thread, where the page's DevTools is.
static void HideOnPage(int browser, std::string css) {
  for (auto& [id, tab] : tabs) {
    if (!tab.browser || tab.browser->GetIdentifier() != browser) continue;
    NSData* text = [NSJSONSerialization dataWithJSONObject:@[@(css.c_str())] options:0 error:nil];
    if (!text) return;
    // A page that just started may not have its root element yet.
    NSString* expression = [NSString stringWithFormat:@"(css => { const s = document.createElement('style'); s.textContent = css; "
                            "const add = () => { const at = document.head || document.documentElement; if (at) at.appendChild(s); return at; };"
                            "if (!add()) new MutationObserver((_, seen) => { if (add()) seen.disconnect(); }).observe(document, { childList: true }); })(%@[0])",
                            [[NSString alloc] initWithData:text encoding:NSUTF8StringEncoding]];
    auto e = CefDictionaryValue::Create();
    e->SetString("expression", expression.UTF8String);
    tab.browser->GetHost()->ExecuteDevToolsMethod(0, "Runtime.evaluate", e);
    return;
  }
}
// shortcut: site hide rules only; generic class/id hiding stays WebKit's. Add when a site shows the gap.
static void CosmeticIO(int browser, std::string url) {
  auto found = blocking.find(browser);
  if (found == blocking.end() || !found->second.on) return;
  std::lock_guard<std::mutex> lock(blockerLock);
  if (!blocker) return;
  char* raw = nook_adblock_cosmetic_for_url(blocker, url.c_str());
  if (!raw) return;
  std::string css;
  @autoreleasepool {
    NSDictionary* rules = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:raw length:strlen(raw)] options:0 error:nil];
    NSArray* selectors = [rules isKindOfClass:NSDictionary.class] ? rules[@"hide_selectors"] : nil;
    if ([selectors isKindOfClass:NSArray.class] && selectors.count)
      css = [[selectors componentsJoinedByString:@",\n"] stringByAppendingString:@" { display: none !important; }"].UTF8String;
  }
  nook_adblock_string_free(raw);
  if (!css.empty()) CefPostTask(TID_UI, base::BindOnce(&HideOnPage, browser, css));
}
// The scripts the rules run on a page before its own (ads inside a video's own data), as WebKit pages get. UI thread.
static NSString* Scriptlets(const std::string& url, const std::string& file) {
  std::lock_guard<std::mutex> lock(blockerLock);
  LoadBlocker(file);
  char* raw = blocker ? nook_adblock_cosmetic_for_url(blocker, url.c_str()) : nullptr;
  if (!raw) return nil;
  NSDictionary* rules = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:raw length:strlen(raw)] options:0 error:nil];
  nook_adblock_string_free(raw);
  NSString* script = [rules isKindOfClass:NSDictionary.class] ? rules[@"injected_script"] : nil;
  if (![script isKindOfClass:NSString.class] || !script.length) return nil;
  // uBlock's library reads a `scriptletGlobals` its injector defines (AdvancedRulesEngine). Main frame only.
  return [NSString stringWithFormat:@"if (window === top) try { (function () { const scriptletGlobals = {};\n%@\n})() } catch (e) {}", script];
}
static void SetBlocking(int browser, bool on, const std::string& page, const std::string& file) {
  CefPostTask(TID_IO, base::BindOnce(&SetBlockingIO, browser, on, page, file));
}
static const char* RequestType(cef_resource_type_t type) {
  switch (type) {
    case RT_SUB_FRAME: case RT_NAVIGATION_PRELOAD_SUB_FRAME: return "sub_frame";
    case RT_STYLESHEET: return "stylesheet";
    case RT_SCRIPT: case RT_WORKER: case RT_SHARED_WORKER: case RT_SERVICE_WORKER: return "script";
    case RT_IMAGE: case RT_FAVICON: return "image";
    case RT_FONT_RESOURCE: return "font";
    case RT_OBJECT: case RT_PLUGIN_RESOURCE: return "object";
    case RT_MEDIA: return "media";
    case RT_XHR: return "xmlhttprequest";
    case RT_PING: return "ping";
    case RT_CSP_REPORT: return "csp_report";
    default: return "other";
  }
}

static void ClearOrigins(CefRefPtr<CefBrowserHost> host, const std::vector<std::string>& origins) {
  for (auto& origin : origins) {
    auto e = CefDictionaryValue::Create();
    e->SetString("origin", origin);
    e->SetString("storageTypes", "all");
    host->ExecuteDevToolsMethod(0, "Storage.clearDataForOrigin", e);
  }
}

static std::string TabOf(CefRefPtr<CefBrowser> browser) {
  for (auto& [id, tab] : tabs) if (tab.browser && tab.browser->IsSame(browser)) return id;
  return {};
}

static void AskHistory(const std::string& id, CefRefPtr<CefBrowser> browser);  // Below, with the page's other DevTools calls.

static NSString* Str(const CefString& s) { return @(s.ToString().c_str()); }

// The page a tab was to start afresh with is there: those before it leave the history.
static void StartAfresh(Tab& tab, bool there) {
  if (!there || (tab.second.empty() && tab.fresh.empty())) return;
  tab.second.clear();
  tab.fresh.clear();
  tab.browser->GetHost()->ExecuteDevToolsMethod(0, "Page.resetNavigationHistory", nullptr);
}

static void State(CefRefPtr<CefBrowser> browser) {
  const std::string id = TabOf(browser);
  if (id.empty() || !tabs[id].first.empty()) return;
  Send(@{@"event": @"state", @"tab": @(id.c_str()), @"url": tabs[id].second.empty() ? Str(browser->GetMainFrame()->GetURL()) : @(tabs[id].second.c_str()),
         @"loading": @(browser->IsLoading())});
}

// A cookie's own address. Asked for by it, Chromium gives the ordinary cookies only: all of them at once would bring those
// it keeps apart for one site too (partitioned), with nothing to tell them by, and Vega would double them.
static std::string CookieAddress(NSString* domain, NSString* path) {
  NSString* host = [domain hasPrefix:@"."] ? [domain substringFromIndex:1] : domain;
  return [NSString stringWithFormat:@"https://%@%@", host, path.length ? path : @"/"].UTF8String;
}
static NSString* CookieName(const CefCookie& c) {
  return [@[Str(CefString(&c.name)), Str(CefString(&c.domain)).lowercaseString, Str(CefString(&c.path))] componentsJoinedByString:@"\n"];
}

// A page's cookies after it loads go back to Vega, for WebKit: a sign-in made in Chromium is then the one every new
// Chromium tab copies in, not WebKit's older cookie.
// The whole site's, as a sign-in leaves cookies on a host it only passed through (accounts.google.com). Matched here on
// the last two labels, which is loose (co.uk); Vega keeps only the page's own site.
// An empty list is news too (signed out). Vega tells what changed. First every address the site has a cookie for, then the
// ordinary cookies of each.
class CookieRead : public CefCookieVisitor {
 public:
  CookieRead(CefRefPtr<CefCookieManager> manager, NSDictionary* message, NSString* site)
      : manager_(manager), message_(message), site_([@"." stringByAppendingString:site]) {}
  ~CookieRead() override {
    if (!read) return;
    if (!manager_) {
      NSMutableDictionary* message = [message_ mutableCopy];
      message[@"cookies"] = found_.allValues;
      CefPostTask(TID_UI, base::BindOnce([](NSDictionary* m) { Send(m); }, message));
      return;
    }
    CefPostTask(TID_UI, base::BindOnce([](CefRefPtr<CefCookieManager> manager, NSDictionary* message, NSString* site, std::set<std::string> addresses) {
      CefRefPtr<CookieRead> ordinary = new CookieRead(nullptr, message, site);
      for (auto& address : addresses) if (!manager->VisitUrlCookies(address, true, ordinary)) ordinary->read = false;
    }, manager_, message_, [site_ substringFromIndex:1], addresses_));
  }
  bool Visit(const CefCookie& c, int, int, bool&) override {
    if (![[@"." stringByAppendingString:Str(CefString(&c.domain))] hasSuffix:site_]) return true;
    if (manager_) { addresses_.insert(CookieAddress(Str(CefString(&c.domain)), Str(CefString(&c.path)))); return true; }
    double expires = 0;
    if (c.has_expires) { CefTime time; if (cef_time_from_basetime(c.expires, &time)) expires = time.GetDoubleT(); }
    found_[CookieName(c)] = @{@"name": Str(CefString(&c.name)), @"value": Str(CefString(&c.value)), @"domain": Str(CefString(&c.domain)),
                        @"path": Str(CefString(&c.path)), @"secure": @(c.secure != 0), @"httpOnly": @(c.httponly != 0), @"expires": @(expires),
                        @"sameSite": c.same_site == CEF_COOKIE_SAME_SITE_STRICT_MODE ? @"strict" : c.same_site == CEF_COOKIE_SAME_SITE_LAX_MODE ? @"lax" : @""};
    return true;
  }
  bool read = true;  // Not when the cookies could not be read, which is not "none".
 private:
  CefRefPtr<CefCookieManager> manager_;  // Set while the addresses are collected.
  NSDictionary* message_;
  NSString* site_;
  std::set<std::string> addresses_;
  NSMutableDictionary* found_ = [NSMutableDictionary dictionary];
  IMPLEMENT_REFCOUNTING(CookieRead);
};
static NSString* SiteOf(NSString* host) {
  NSArray<NSString*>* labels = [host.lowercaseString componentsSeparatedByString:@"."];
  return [[labels subarrayWithRange:NSMakeRange(labels.count - MIN(labels.count, 2u), MIN(labels.count, 2u))] componentsJoinedByString:@"."];
}
// `when`: "first" (before the tab's first page, so Vega knows what Chromium took), "loaded" (a page did), "asked", or
// "passed" (a site the page was sent through).
static void ReadCookies(const std::string& id, CefRefPtr<CefRequestContext> context, const std::string& url, NSString* when) {
  NSString* host = [NSURL URLWithString:@(url.c_str())].host.lowercaseString;
  if (!host.length) return;
  auto manager = context->GetCookieManager(nullptr);
  CefRefPtr<CookieRead> visitor = new CookieRead(manager, @{@"event": @"cookies", @"tab": @(id.c_str()), @"host": host, @"whole": @YES, when: @YES}, SiteOf(host));
  visitor->read = manager && manager->VisitAllCookies(visitor);
}

// Hidden from the person, still painting: alpha zero, ignores the pointer, never key (Yab's Conceal).
static void Conceal(NSWindow* w) { w.alphaValue = 0; w.ignoresMouseEvents = YES; }

// The window compositor's CALayerHost: its context id is what Vega hosts (after Yab's Context()).
static void Layers(CALayer* layer, NSView* owner, NSMutableArray* rows, int depth) {
  if (!layer || depth > 60) return;
  if ([NSStringFromClass(layer.class) isEqualToString:@"CALayerHost"]) {
    NSNumber* context = [layer valueForKey:@"contextId"];
    if (context.unsignedIntValue) [rows addObject:@{@"contextId": context, @"view": NSStringFromClass(owner.class)}];
  }
  for (CALayer* sub in layer.sublayers) {
    if ([sub.delegate isKindOfClass:NSView.class] && (id)sub.delegate != (id)owner) continue;
    Layers(sub, owner, rows, depth + 1);
  }
}
static void ViewLayers(NSView* view, NSMutableArray* rows) {
  Layers(view.layer, view, rows, 0);
  for (NSView* child in view.subviews) ViewLayers(child, rows);
}
static uint32_t Context(NSWindow* window) {
  if (!window) return 0;
  NSMutableArray* rows = [NSMutableArray array];
  ViewLayers(window.contentView.superview ?: window.contentView, rows);
  for (NSString* kind in @[@"BridgedContentView", @"RenderWidgetHostViewCocoa"])
    for (NSDictionary* row in rows) if ([row[@"view"] isEqualToString:kind]) return [row[@"contextId"] unsignedIntValue];
  return 0;
}

// A page's file pick waiting on Vega's panel, by tab.
static std::map<std::string, CefRefPtr<CefFileDialogCallback>> picks;
static std::map<std::string, CefRefPtr<CefRunContextMenuCallback>> menus;
static std::map<std::string, std::string> menuLinks;  // The link a tab's open menu was for.
// A page's dialog waiting on Vega's sheet, by tab.
static std::map<std::string, CefRefPtr<CefJSDialogCallback>> dialogs;

// A waiting callback, out of its map: answering it can call back into the helper, which may touch the map.
template <typename K, typename T> static CefRefPtr<T> Take(std::map<K, CefRefPtr<T>>& waiting, const K& id) {
  auto found = waiting.find(id);
  if (found == waiting.end()) return nullptr;
  CefRefPtr<T> callback = found->second;
  waiting.erase(found);
  return callback;
}

// What else a page can ask for, by the name Vega asks the person under. Chromium keeps a yes; a no is never kept.
struct Grant { uint32_t bit; NSString* name; cef_content_setting_types_t type; };
static const Grant grants[] = {
  {CEF_PERMISSION_TYPE_GEOLOCATION, @"location", CEF_CONTENT_SETTING_TYPE_GEOLOCATION},
  {CEF_PERMISSION_TYPE_CLIPBOARD, @"clipboard", CEF_CONTENT_SETTING_TYPE_CLIPBOARD_READ_WRITE},
  {CEF_PERMISSION_TYPE_MULTIPLE_DOWNLOADS, @"downloads", CEF_CONTENT_SETTING_TYPE_AUTOMATIC_DOWNLOADS},
  {CEF_PERMISSION_TYPE_LOCAL_NETWORK, @"network", CEF_CONTENT_SETTING_TYPE_LOCAL_NETWORK},
  {CEF_PERMISSION_TYPE_LOOPBACK_NETWORK, @"network", CEF_CONTENT_SETTING_TYPE_LOOPBACK_NETWORK},
  {CEF_PERMISSION_TYPE_STORAGE_ACCESS, @"storage", CEF_CONTENT_SETTING_TYPE_STORAGE_ACCESS},
  {CEF_PERMISSION_TYPE_TOP_LEVEL_STORAGE_ACCESS, @"storage", CEF_CONTENT_SETTING_TYPE_TOP_LEVEL_STORAGE_ACCESS},
  {CEF_PERMISSION_TYPE_LOCAL_FONTS, @"fonts", CEF_CONTENT_SETTING_TYPE_LOCAL_FONTS},
  {CEF_PERMISSION_TYPE_WINDOW_MANAGEMENT, @"screens", CEF_CONTENT_SETTING_TYPE_WINDOW_MANAGEMENT},
  {CEF_PERMISSION_TYPE_IDLE_DETECTION, @"idle", CEF_CONTENT_SETTING_TYPE_IDLE_DETECTION},
  {CEF_PERMISSION_TYPE_MIDI_SYSEX, @"midi", CEF_CONTENT_SETTING_TYPE_MIDI_SYSEX},
  {CEF_PERMISSION_TYPE_POINTER_LOCK, @"pointer", CEF_CONTENT_SETTING_TYPE_POINTER_LOCK},
  {CEF_PERMISSION_TYPE_KEYBOARD_LOCK, @"keyboard", CEF_CONTENT_SETTING_TYPE_KEYBOARD_LOCK},
  {CEF_PERMISSION_TYPE_FILE_SYSTEM_ACCESS, @"files", CEF_CONTENT_SETTING_TYPE_FILE_SYSTEM_WRITE_GUARD},
};
// Earlier helpers refused all of these without asking, which Chromium kept as a block: a site that had asked stayed broken.
static void Unblock(CefRefPtr<CefRequestContext> context, const std::string& url) {
  for (auto& grant : grants)
    if (context->GetContentSetting(url, url, grant.type) == CEF_CONTENT_SETTING_VALUE_BLOCK)
      context->SetContentSetting(url, url, grant.type, CEF_CONTENT_SETTING_VALUE_DEFAULT);
}
// Back to asking, for a site Vega forgets.
static void ForgetGrants(CefRefPtr<CefRequestContext> context, const std::string& url) {
  for (auto& grant : grants) context->SetContentSetting(url, url, grant.type, CEF_CONTENT_SETTING_VALUE_DEFAULT);
  for (auto type : {CEF_CONTENT_SETTING_TYPE_MEDIASTREAM_MIC, CEF_CONTENT_SETTING_TYPE_MEDIASTREAM_CAMERA})
    context->SetContentSetting(url, url, type, CEF_CONTENT_SETTING_VALUE_DEFAULT);
}

// Camera and microphone requests waiting on Vega: Chromium's devices request by tab, its permission prompts by id.
struct Capture { CefRefPtr<CefMediaAccessCallback> callback; uint32_t wanted; std::string origin; };
static std::map<std::string, Capture> captures;
static std::map<uint64_t, std::pair<std::string, CefRefPtr<CefPermissionPromptCallback>>> prompts;

// A pop-up the page is opening, by its opener tab, until its view exists.
struct Opening { std::string url; bool background = false, sized = false; };
static std::map<std::string, Opening> popupsOpening;

// Downloads, by Chromium's id: the place Vega is choosing, then the controls once it runs. They outlive their tab.
static std::map<uint32_t, CefRefPtr<CefBeforeDownloadCallback>> saving;
static std::map<uint32_t, CefRefPtr<CefDownloadItemCallback>> downloading;

static void CancelMenu(const std::string& id) {
  menuLinks.erase(id);
  if (auto menu = Take(menus, id)) menu->Cancel();
}

// A printed page, as a PDF for Vega's print panel.
class Printed : public CefPdfPrintCallback {
 public:
  explicit Printed(std::string tab) : tab_(std::move(tab)) {}
  void OnPdfPrintFinished(const CefString& path, bool ok) override {
    Send(@{@"event": @"printed", @"tab": @(tab_.c_str()), @"path": ok ? Str(path) : @""});
  }
 private:
  std::string tab_;
  IMPLEMENT_REFCOUNTING(Printed);
};

// A new tab or window the page asks for opens in Vega, never as one of Chrome's.
static void OpenInVega(const std::string& tab, const CefString& url, bool window, bool background, bool incognito = false) {
  Send(@{@"event": @"popup", @"tab": @(tab.c_str()), @"url": Str(url), @"window": @(window), @"background": @(background),
         @"incognito": @(incognito)});
}

// The extension stores Vega adds from (WebStoreScriptHandler), which it can in its WebKit pages only.
static bool Store(NSString* url) {
  static NSSet* hosts = [NSSet setWithArray:@[@"chromewebstore.google.com", @"chrome.google.com", @"microsoftedge.microsoft.com", @"addons.mozilla.org"]];
  NSURL* address = [NSURL URLWithString:url];
  return [address.scheme isEqualToString:@"https"] && [hosts containsObject:address.host.lowercaseString ?: @""];
}

// A text field's right-click rows for Vega's menu, which shows them at the pointer: Chromium's own opened off it.
static NSArray* MenuRows(CefRefPtr<CefMenuModel> model) {
  NSMutableArray* rows = [NSMutableArray array];
  for (size_t i = 0; model && i < model->GetCount(); i++) {
    const auto type = model->GetTypeAt(i);
    if (type == MENUITEMTYPE_SEPARATOR) { [rows addObject:@{@"separator": @YES}]; continue; }
    // Only editing, spelling and writing direction: Chrome's other rows open its own UI (Look Up, its passwords,
    // settings, DevTools) in the hidden window, or search Google whatever Vega's search engine is.
    const int command = model->GetCommandIdAt(i);
    const bool kept = (command >= IDC_CONTENT_CONTEXT_COPY && command <= IDC_CONTENT_CONTEXT_PASTE_AND_MATCH_STYLE) ||
                      (command >= IDC_SPELLCHECK_SUGGESTION_0 && command < IDC_SPELLCHECK_SUGGESTION_0 + 5) ||
                      command == IDC_CHECK_SPELLING_WHILE_TYPING || command == IDC_SPELLCHECK_ADD_TO_DICTIONARY ||
                      command == IDC_SPELLCHECK_REMOVE_FROM_DICTIONARY || command == IDC_SPELLCHECK_MENU ||
                      command == IDC_WRITING_DIRECTION_MENU || command == IDC_WRITING_DIRECTION_DEFAULT ||
                      command == IDC_WRITING_DIRECTION_LTR || command == IDC_WRITING_DIRECTION_RTL;
    if (!kept) continue;
    NSString* label = [[Str(model->GetLabelAt(i)) stringByReplacingOccurrencesOfString:@"&&" withString:@"\1"]
                          stringByReplacingOccurrencesOfString:@"&" withString:@""];
    NSMutableDictionary* row = [@{@"label": [label stringByReplacingOccurrencesOfString:@"\1" withString:@"&"],
                                  @"id": @(model->GetCommandIdAt(i)), @"enabled": @(model->IsEnabledAt(i)),
                                  @"checked": @(model->IsCheckedAt(i))} mutableCopy];
    if (type == MENUITEMTYPE_SUBMENU) row[@"items"] = MenuRows(model->GetSubMenuAt(i));
    [rows addObject:row];
  }
  return rows;
}

static void ForgetRelay(const std::string& id);
static void PageScriptlets(const std::string& id, NSString* source);
static void AskAbout(const std::string& id, CefRefPtr<CefRequest> request);
static void WarnBeforeHTTP(CefRefPtr<CefRequestContext> context, NSDictionary* m);
static std::string Site(const std::string& url) { return url.substr(0, url.find('/', url.find("://") + 3)); }
static std::string Bare(const std::string& url) { return url.substr(0, url.find('#')); }  // DevTools names a request without its fragment.
static void AskShare(std::string id, NSString* origin, bool audio, int tries);
static void PickExtension(const std::string& id, CefRefPtr<CefFileDialogCallback> callback);
static void ExtensionsReady(const std::string& id, CefRefPtr<CefBrowser> browser);
static NSString* const ShareMark = @"vega-share-";

class Client : public CefClient, public CefDisplayHandler, public CefLoadHandler, public CefLifeSpanHandler, public CefDialogHandler,
               public CefContextMenuHandler, public CefRequestHandler, public CefCommandHandler, public CefJSDialogHandler,
               public CefFindHandler, public CefPermissionHandler, public CefDownloadHandler, public CefResourceRequestHandler {
 public:
  // Each request a page makes, on the IO thread: Vega's blocker cancels ads and trackers, as WebKit's content rules do.
  CefRefPtr<CefResourceRequestHandler> GetResourceRequestHandler(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefRequest>,
                                                                 bool, bool, const CefString&, bool&) override { return this; }
  cef_return_value_t OnBeforeResourceLoad(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame>, CefRefPtr<CefRequest> request,
                                          CefRefPtr<CefCallback>) override {
    const auto type = request->GetResourceType();
    if (!browser || type == RT_MAIN_FRAME || type == RT_NAVIGATION_PRELOAD_MAIN_FRAME) return RV_CONTINUE;
    auto found = blocking.find(browser->GetIdentifier());
    if (found == blocking.end() || !found->second.on) return RV_CONTINUE;
    std::lock_guard<std::mutex> lock(blockerLock);
    return blocker && nook_adblock_engine_matches(blocker, request->GetURL().ToString().c_str(), found->second.page.c_str(), RequestType(type))
               ? RV_CANCEL : RV_CONTINUE;
  }
  // Whether a page asked browsers to keep nothing of it: its text then stays out of history search, as for WebKit.
  bool OnResourceResponse(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame>, CefRefPtr<CefRequest> request, CefRefPtr<CefResponse> response) override {
    if (browser && request->GetResourceType() == RT_MAIN_FRAME) {
      std::lock_guard<std::mutex> lock(storeLock);
      notToStore[browser->GetIdentifier()] = [Str(response->GetHeaderByName("Cache-Control")).lowercaseString containsString:@"no-store"];
    }
    return false;
  }
  static bool NotToStore(int browser) {
    std::lock_guard<std::mutex> lock(storeLock);
    // Taken once: a page from memory (Back) has no answer of its own, and what is not known is kept out.
    auto answer = notToStore.extract(browser);
    return answer.empty() || answer.mapped();
  }
  // Vega lists a download and picks its file, as for WebKit's (its folder, name rules, Ask each time, quarantine).
  CefRefPtr<CefDownloadHandler> GetDownloadHandler() override { return this; }
  // Option-click is Vega's preview; Chrome would save the link.
  bool CanDownload(CefRefPtr<CefBrowser> browser, const CefString& url, const CefString&) override {
    auto found = tabs.find(TabOf(browser));
    if (found == tabs.end() || !found->second.option) return true;
    Send(@{@"event": @"popup", @"tab": @(found->first.c_str()), @"url": Str(url), @"preview": @YES});
    return false;
  }
  bool OnBeforeDownload(CefRefPtr<CefBrowser> browser, CefRefPtr<CefDownloadItem> item, const CefString& name,
                        CefRefPtr<CefBeforeDownloadCallback> callback) override {
    saving[item->GetId()] = callback;
    Send(@{@"event": @"download", @"tab": @(TabOf(browser).c_str()), @"download": @(item->GetId()), @"url": Str(item->GetURL()),
           @"name": Str(name), @"mime": Str(item->GetMimeType()), @"total": @(item->GetTotalBytes())});
    return true;
  }
  void OnDownloadUpdated(CefRefPtr<CefBrowser> browser, CefRefPtr<CefDownloadItem> item, CefRefPtr<CefDownloadItemCallback> callback) override {
    const uint32_t download = item->GetId();
    const bool over = item->IsComplete() || item->IsCanceled() || item->IsInterrupted();
    if (over) downloading.erase(download); else downloading[download] = callback;
    if (auto t = tabs.find(TabOf(browser)); t != tabs.end()) {
      if (over) t->second.downloads.erase(download); else t->second.downloads.insert(download);
      if (t->second.downloads.empty() && std::exchange(t->second.closing, false)) CefPostTask(TID_UI, base::BindOnce(&CefWindow::Close, t->second.window));
    }
    if (saving.count(download)) return;  // Not Vega's yet.
    Send(@{@"event": @"downloadUpdated", @"tab": @"", @"download": @(download), @"received": @(item->GetReceivedBytes()),
           @"total": @(item->GetTotalBytes()),
           @"state": item->IsComplete() ? @"complete" : item->IsCanceled() ? @"canceled" : item->IsInterrupted() ? @"failed"
                   : item->IsPaused() ? @"paused" : @"progress"});
  }

  CefRefPtr<CefPermissionHandler> GetPermissionHandler() override { return this; }
  // Camera and microphone ask Vega, which answers from the site's settings or its own dialog. Screen sharing asks Vega
  // too, while Chrome's own dialog waits unseen for Share() to work it.
  bool OnRequestMediaAccessPermission(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame>, const CefString& origin,
                                      uint32_t wanted, CefRefPtr<CefMediaAccessCallback> callback) override {
    const std::string id = TabOf(browser);
    const uint32_t audio = CEF_MEDIA_PERMISSION_DEVICE_AUDIO_CAPTURE, video = CEF_MEDIA_PERMISSION_DEVICE_VIDEO_CAPTURE;
    const uint32_t desktop = CEF_MEDIA_PERMISSION_DESKTOP_AUDIO_CAPTURE | CEF_MEDIA_PERMISSION_DESKTOP_VIDEO_CAPTURE;
    if (!id.empty() && wanted && !(wanted & ~desktop)) {
      AskShare(id, Str(origin), (wanted & CEF_MEDIA_PERMISSION_DESKTOP_AUDIO_CAPTURE) != 0, 30);
      return false;
    }
    if (id.empty() || !wanted || (wanted & ~(audio | video))) { callback->Cancel(); return true; }
    if (captures.count(id)) { auto old = captures[id].callback; captures.erase(id); old->Cancel(); }
    captures[id] = {callback, wanted, origin.ToString()};
    Send(@{@"event": @"capture", @"tab": @(id.c_str()), @"origin": Str(origin), @"camera": @((wanted & video) != 0),
           @"microphone": @((wanted & audio) != 0)});
    return true;
  }
  // Chrome's own permission prompts: camera and microphone go to Vega; everything else Vega's WebKit pages
  // never get either (location, clipboard, MIDI, …) is refused. So are an iframe's notifications: the main frame's
  // Notification is Vega's script, as in WebKit.
  bool OnShowPermissionPrompt(CefRefPtr<CefBrowser> browser, uint64_t prompt, const CefString& origin, uint32_t wanted,
                              CefRefPtr<CefPermissionPromptCallback> callback) override {
    const std::string id = TabOf(browser);
    // Moving the camera (pan, tilt, zoom) comes with it in one prompt: Teams asks for both.
    const uint32_t camera = CEF_PERMISSION_TYPE_CAMERA_STREAM | CEF_PERMISSION_TYPE_CAMERA_PAN_TILT_ZOOM,
                   microphone = CEF_PERMISSION_TYPE_MIC_STREAM;
    if (id.empty() || !wanted) { callback->Continue(CEF_PERMISSION_RESULT_DISMISS); return true; }
    if (wanted & ~(camera | microphone)) {
      NSMutableOrderedSet* kinds = [NSMutableOrderedSet orderedSet];
      uint32_t known = 0;
      for (auto& grant : grants) if (wanted & grant.bit) { known |= grant.bit; [kinds addObject:grant.name]; }
      if (wanted & ~known) { callback->Continue(CEF_PERMISSION_RESULT_DISMISS); return true; }  // Nothing Vega can show on a Mac.
      prompts[prompt] = {id, callback};
      Send(@{@"event": @"grant", @"tab": @(id.c_str()), @"origin": Str(origin), @"kinds": kinds.array, @"prompt": @(prompt)});
      return true;
    }
    prompts[prompt] = {id, callback};
    Send(@{@"event": @"capture", @"tab": @(id.c_str()), @"origin": Str(origin), @"camera": @((wanted & camera) != 0),
           @"microphone": @((wanted & microphone) != 0), @"prompt": @(prompt)});
    return true;
  }
  void OnDismissPermissionPrompt(CefRefPtr<CefBrowser>, uint64_t prompt, cef_permission_request_result_t) override {
    prompts.erase(prompt);
  }
  CefRefPtr<CefJSDialogHandler> GetJSDialogHandler() override { return this; }
  CefRefPtr<CefFindHandler> GetFindHandler() override { return this; }
  // alert, confirm and prompt show as Vega's sheet: Chromium's would sit in the hidden window and hold the page.
  bool OnJSDialog(CefRefPtr<CefBrowser> browser, const CefString& origin, JSDialogType type, const CefString& message,
                  const CefString& prompt, CefRefPtr<CefJSDialogCallback> callback, bool& suppress) override {
    const std::string id = TabOf(browser);
    if (id.empty() || dialogs.count(id)) { suppress = true; return false; }
    dialogs[id] = callback;
    Send(@{@"event": @"dialog", @"tab": @(id.c_str()), @"message": Str(message), @"default": Str(prompt),
           @"kind": type == JSDIALOGTYPE_ALERT ? @"alert" : type == JSDIALOGTYPE_CONFIRM ? @"confirm" : @"prompt",
           @"host": [NSURL URLWithString:Str(origin)].host ?: @""});
    return true;
  }
  // Leaving a page asks nothing, as in Vega's WebKit.
  bool OnBeforeUnloadDialog(CefRefPtr<CefBrowser>, const CefString&, bool, CefRefPtr<CefJSDialogCallback> callback) override {
    callback->Continue(true, CefString());
    return true;
  }
  void OnResetDialogState(CefRefPtr<CefBrowser> browser) override { dialogs.erase(TabOf(browser)); }
  void OnFindResult(CefRefPtr<CefBrowser> browser, int, int count, const CefRect&, int active, bool final) override {
    const std::string id = TabOf(browser);
    // The count comes in the final update, the current match in its own, before or after.
    if (!id.empty() && (final || active > 0))
      Send(@{@"event": @"find", @"tab": @(id.c_str()), @"count": final ? @(count) : @(-1), @"index": @(active)});
  }
  // A main-frame load that failed: Vega shows its own error page over Chromium's.
  void OnLoadError(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame, ErrorCode code, const CefString& text,
                   const CefString& url) override {
    const std::string id = TabOf(browser);
    if (!id.empty() && frame->IsMain() && code != ERR_ABORTED)
      Send(@{@"event": @"error", @"tab": @(id.c_str()), @"code": @(code), @"text": Str(text), @"url": Str(url)});
  }
  void OnLoadStart(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame, TransitionType) override {
    const std::string id = TabOf(browser);
    if (id.empty() || !frame->IsMain() || !tabs[id].first.empty()) return;
    StartAfresh(tabs[id], true);
    Send(@{@"event": @"commit", @"tab": @(id.c_str()), @"url": Str(frame->GetURL()), @"noStore": @(NotToStore(browser->GetIdentifier()))});
    CefPostTask(TID_IO, base::BindOnce(&PageMovedIO, browser->GetIdentifier(), frame->GetURL().ToString()));
    CefPostTask(TID_IO, base::BindOnce(&CosmeticIO, browser->GetIdentifier(), frame->GetURL().ToString()));
    Saw(tabs[id].profile, Str(frame->GetURL()));
  }
  // Each page as it starts to load, redirects too: its blocker scripts must be there before its own.
  bool OnBeforeBrowse(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame, CefRefPtr<CefRequest> request, bool gesture, bool redirect) override {
    const std::string id = TabOf(browser);
    if (External(id, browser, frame, request, gesture)) return true;
    if (!id.empty() && frame->IsMain()) {
      if (tabs[id].store) return true;
      if (Store(Str(request->GetURL()))) {  // Only a click opens it: a page could open tab after tab.
        if (gesture || tabs[id].popups) OpenInVega(id, request->GetURL(), false, false);
        else Send(@{@"event": @"popupRefused", @"tab": @(id.c_str()), @"url": Str(request->GetURL())});
        return true;
      }
      if ([Str(request->GetURL()) hasPrefix:@"http"]) tabs[id].passed[SiteOf([NSURL URLWithString:Str(request->GetURL())].host ?: @"").UTF8String] = request->GetURL().ToString();
      if (!redirect) tabs[id].clicked = gesture && (request->GetTransitionType() & TT_SOURCE_MASK) == TT_LINK;
      Unblock(browser->GetHost()->GetRequestContext(), request->GetURL().ToString());
      PageScriptlets(id, tabs[id].blocking ? Scriptlets(request->GetURL().ToString(), tabs[id].blocker) : nil);
      AskAbout(id, request);
    }
    return false;
  }
  // A link for another app (Zoom, Teams, mail). Chrome's own question would open in a window nobody sees; Vega asks as it
  // does for WebKit (after Yab's external_scheme.inc).
  static bool External(const std::string& id, CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, CefRefPtr<CefRequest> request, bool gesture) {
    NSString* url = Str(request->GetURL());
    const NSRange colon = [url rangeOfString:@":"];
    if (id.empty() || colon.location == NSNotFound) return false;
    static NSSet* pages = [NSSet setWithArray:@[@"http", @"https", @"file", @"about", @"data", @"blob", @"filesystem", @"ws", @"wss", @"chrome",
      @"chrome-extension", @"chrome-untrusted", @"chrome-search", @"chrome-error", @"devtools", @"view-source", @"javascript"]];
    if ([pages containsObject:[url substringToIndex:colon.location].lowercaseString]) return false;
    // A frame made to carry the link has no page of its own yet: the one that made it asks.
    auto asker = !frame->IsMain() && frame->GetURL().empty() && frame->GetParent() ? frame->GetParent() : frame;
    Send(@{@"event": @"external", @"tab": @(id.c_str()), @"url": url, @"main": @(frame->IsMain()), @"gesture": @(gesture),
           @"host": [NSURL URLWithString:Str(asker->GetURL())].host ?: @""});
    return true;
  }
  CefRefPtr<CefDialogHandler> GetDialogHandler() override { return this; }
  CefRefPtr<CefContextMenuHandler> GetContextMenuHandler() override { return this; }
  CefRefPtr<CefRequestHandler> GetRequestHandler() override { return this; }
  CefRefPtr<CefCommandHandler> GetCommandHandler() override { return this; }
  // A link to a new tab or window (Cmd-click, middle click, a menu's row) goes to Vega.
  bool OnOpenURLFromTab(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame>, const CefString& url,
                        WindowOpenDisposition disposition, bool) override {
    if (disposition == CEF_WOD_CURRENT_TAB) return false;
    const std::string id = TabOf(browser);
    if (!id.empty()) OpenInVega(id, url, disposition == CEF_WOD_NEW_WINDOW || disposition == CEF_WOD_OFF_THE_RECORD,
                                disposition == CEF_WOD_NEW_BACKGROUND_TAB, disposition == CEF_WOD_OFF_THE_RECORD);
    return true;
  }
  // Chrome's own windows and tabs never open from the helper.
  bool OnChromeCommand(CefRefPtr<CefBrowser>, int command, cef_window_open_disposition_t) override {
    return command == IDC_NEW_WINDOW || command == IDC_NEW_INCOGNITO_WINDOW || command == IDC_NEW_TAB;
  }
  bool RunContextMenu(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame>, CefRefPtr<CefContextMenuParams> params,
                      CefRefPtr<CefMenuModel> model, CefRefPtr<CefRunContextMenuCallback> callback) override {
    const std::string id = TabOf(browser);
    if (id.empty()) { callback->Cancel(); return true; }
    CancelMenu(id);
    menus[id] = callback;
    menuLinks[id] = params->GetLinkUrl().ToString();
    // Vega builds its own menu from what was clicked; a text field's keeps Chromium's editing rows.
    const bool image = params->GetMediaType() == CM_MEDIATYPE_IMAGE;
    Send(@{@"event": @"menu", @"tab": @(id.c_str()), @"x": @(params->GetXCoord()), @"y": @(params->GetYCoord()),
           @"items": params->IsEditable() ? MenuRows(model) : @[], @"editable": @(params->IsEditable()),
           @"link": Str(params->GetLinkUrl()), @"image": image ? Str(params->GetSourceUrl()) : @"",
           @"selection": Str(params->GetSelectionText()), @"page": Str(params->GetPageUrl())});
    return true;
  }
  // Vega shows the panel, as a sheet on its own window: Chromium's would hang off the hidden page window.
  bool OnFileDialog(CefRefPtr<CefBrowser> browser, FileDialogMode mode, const CefString&, const CefString& path,
                    const std::vector<CefString>&, const std::vector<CefString>&, const std::vector<CefString>&,
                    CefRefPtr<CefFileDialogCallback> callback) override {
    const std::string id = TabOf(browser);
    if (id.empty()) { callback->Cancel(); return true; }
    if (id.rfind("extensions-", 0) == 0) { PickExtension(id, callback); return true; }
    if (auto old = Take(picks, id)) old->Cancel();
    picks[id] = callback;
    NSString* name = Str(path).lastPathComponent;
    Send(@{@"event": @"file", @"tab": @(id.c_str()), @"multiple": @(mode == FILE_DIALOG_OPEN_MULTIPLE),
           @"folder": @(mode == FILE_DIALOG_OPEN_FOLDER), @"save": @(mode == FILE_DIALOG_SAVE), @"name": name.length ? name : @"Untitled"});
    return true;
  }
  CefRefPtr<CefDisplayHandler> GetDisplayHandler() override { return this; }
  CefRefPtr<CefLoadHandler> GetLoadHandler() override { return this; }
  CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
  void OnFullscreenModeChange(CefRefPtr<CefBrowser> browser, bool fullscreen) override {
    const std::string id = TabOf(browser);
    if (!id.empty()) Send(@{@"event": @"fullscreen", @"tab": @(id.c_str()), @"on": @(fullscreen)});
  }
  void OnTitleChange(CefRefPtr<CefBrowser> browser, const CefString& title) override {
    const std::string id = TabOf(browser);
    // Chromium's own error page names itself; under Vega's, the tab keeps its title, as in WebKit.
    if (!id.empty() && tabs[id].first.empty() && tabs[id].second.empty() && ![Str(title) hasPrefix:ShareMark] && browser->GetMainFrame()->GetURL().ToString().rfind("chrome-error:", 0) != 0) Send(@{@"event": @"title", @"tab": @(id.c_str()), @"title": Str(title)});
  }
  void OnAddressChange(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame, const CefString&) override {
    if (!frame->IsMain()) return;
    State(browser);
    const std::string id = TabOf(browser);
    if (!id.empty()) StartAfresh(tabs[id], !tabs[id].fresh.empty() && frame->GetURL() == tabs[id].fresh);  // An address in the same page starts no load.
    AskHistory(id, browser);
  }
  void OnMediaAccessChange(CefRefPtr<CefBrowser> browser, bool video, bool audio) override {
    if (const std::string id = TabOf(browser); !id.empty()) Send(@{@"event": @"capturing", @"tab": @(id.c_str()), @"on": @(video || audio)});
  }
  void OnLoadingProgressChange(CefRefPtr<CefBrowser> browser, double progress) override {
    if (const std::string id = TabOf(browser); !id.empty()) Send(@{@"event": @"progress", @"tab": @(id.c_str()), @"value": @(progress)});
  }
  void OnLoadingStateChange(CefRefPtr<CefBrowser> browser, bool loading, bool, bool) override {
    State(browser);
    const std::string id = TabOf(browser);
    if (loading || id.empty()) return;
    if (std::string first = std::exchange(tabs[id].first, ""); !first.empty()) {
      tabs[id].second = first;
      return browser->GetMainFrame()->LoadURL(first);
    }
    // Still set: the page failed, which starts no load. Back would lead to the throwaway one.
    const std::string at = browser->GetMainFrame()->GetURL();
    StartAfresh(tabs[id], !tabs[id].second.empty() || at == tabs[id].fresh || at.rfind("chrome-error:", 0) == 0);
    AskHistory(id, browser);
    if (id.rfind("extensions-", 0) == 0) return ExtensionsReady(id, browser);
    const std::string here = browser->GetMainFrame()->GetURL().ToString();
    auto passed = std::exchange(tabs[id].passed, {});
    passed.erase(SiteOf([NSURL URLWithString:@(here.c_str())].host ?: @"").UTF8String);
    for (auto& [site, address] : passed) ReadCookies(id, browser->GetHost()->GetRequestContext(), address, @"passed");
    ReadCookies(id, browser->GetHost()->GetRequestContext(), here, @"loaded");
  }
  // A pop-up a click opens is Chromium's, so it keeps its opener (sign-in windows); PageView puts it in a tab of Vega's.
  // One the page opens on its own is refused, as Vega's WebKit blocks it.
  bool OnBeforePopup(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame>, int, const CefString& url, const CefString&,
                     WindowOpenDisposition disposition, bool user_gesture, const CefPopupFeatures& features, CefWindowInfo&, CefRefPtr<CefClient>&,
                     CefBrowserSettings&, CefRefPtr<CefDictionaryValue>&, bool*) override {
    const std::string id = TabOf(browser);
    if (id.empty()) return true;
    if (!user_gesture && !tabs[id].popups) { Send(@{@"event": @"popupRefused", @"tab": @(id.c_str()), @"url": Str(url)}); return true; }
    // A size asked for is what tells a sign-in window from a tab, as in Vega's WebKit.
    popupsOpening[id] = {url.ToString(), disposition == CEF_WOD_NEW_BACKGROUND_TAB,
                         features.widthSet && features.heightSet && features.width > 0 && features.height > 0};
    return false;
  }
  void OnBeforeClose(CefRefPtr<CefBrowser> browser) override {
    const std::string id = TabOf(browser);
    if (id.empty()) return;
    CefPostTask(TID_IO, base::BindOnce(&ForgetBlockingIO, browser->GetIdentifier()));
    tabs.erase(id);
    ForgetRelay(id);
    CancelMenu(id);
    if (auto pick = Take(picks, id)) pick->Cancel();
    if (auto dialog = Take(dialogs, id)) dialog->Continue(false, CefString());
    if (captures.count(id)) { auto old = captures[id].callback; captures.erase(id); old->Cancel(); }
    Send(@{@"event": @"closed", @"tab": @(id.c_str())});
  }
  IMPLEMENT_REFCOUNTING(Client);
};

// Vega's password manager in a Chromium page, as in WebKit: its script runs in its own world, which the page's scripts
// cannot reach. The helper keeps a call waiting in that world (Runtime.evaluate of a promise) that the script answers
// with each request; DevTools' bindings would need the Runtime domain on, which pages can detect.
static NSString* const PasswordWorld = @"VegaPasswords";
static NSString* const PasswordShim = @"(() => {"
  "if (window.webkit) return;"
  "let next = 0, wake = null; const waiting = new Map(), queue = [];"
  "globalThis.__vegaPasswordsNext = () => queue.length ? Promise.resolve(queue.shift()) : new Promise((done) => { wake = done; });"
  "globalThis.__vegaPasswordsReply = (id, value) => { const done = waiting.get(id); waiting.delete(id); if (done) done(value); };"
  "const to = (handler) => ({ postMessage: (msg) => new Promise((done) => {"
  "  const id = ++next; waiting.set(id, done);"
  "  const item = JSON.stringify({ id, scheme: location.protocol.slice(0, -1), host: location.hostname, msg, to: handler });"
  "  if (wake) { const w = wake; wake = null; w(item); } else queue.push(item);"
  "}) });"
  // Vega's site tweaks and link previews share the world, and the way back to Vega.
  "window.webkit = { messageHandlers: Object.fromEntries(['vegaPasswords', 'nookSponsorBlock', 'nookSocialImageDownload',"
  "  'contextMenuPayload', 'nookLinkPreviewGate'].map(name => [name, to(name)])) };"
  "})();\n";

static NSString* const Phone = [NSString stringWithFormat:@"Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/%d.0.0.0 Mobile Safari/537.36", CHROME_VERSION_MAJOR];
class PasswordRelay : public CefDevToolsMessageObserver {
 public:
  explicit PasswordRelay(std::string id) : id_(std::move(id)) {}
  void Start(CefRefPtr<CefBrowserHost> host) { calls_[host->ExecuteDevToolsMethod(0, "Page.getFrameTree", nullptr)] = {Kind::tree, 0}; }
  void OnDevToolsEvent(CefRefPtr<CefBrowser> browser, const CefString& method, const void* params, size_t size) override {
    NSDictionary* p = Parse(params, size);
    if (method == "Page.frameNavigated") {
      bool unsure = false;  // Whether the page came before its scripts were in place.
      NSDictionary* frame = [p[@"frame"] isKindOfClass:NSDictionary.class] ? p[@"frame"] : nil;
      if (frame && !frame[@"parentId"] && !page_.empty() && [frame[@"url"] isKindOfClass:NSString.class] && page_ == [frame[@"url"] UTF8String]) {
        there_ = true;
        unsure = ![p[@"type"] isEqual:@"BackForwardCacheRestore"];  // That one had its scripts then.
        Remember();
      }
      if (notifies_ && frame && !frame[@"parentId"]) { notifyTries_ = 0; PollNotify(browser->GetHost()); }
      return World(browser->GetHost(), frame, unsure);
    }
    if (method == "Target.attachedToTarget" && [p[@"sessionId"] isKindOfClass:NSString.class]) return FrameAttached(browser->GetHost(), p[@"sessionId"]);
    if (![p[@"requestId"] isKindOfClass:NSString.class]) return;
    // Only page documents are paused, for their sign-ins: each goes on at once.
    auto e = CefDictionaryValue::Create();
    e->SetString("requestId", [p[@"requestId"] UTF8String]);
    if (method == "Fetch.requestPaused") {
      // The page itself waits for Vega's rules for it (Ask); its frames do not.
      NSDictionary* request = [p[@"request"] isKindOfClass:NSDictionary.class] ? p[@"request"] : @{};
      auto t = tabs.find(id_);
      if (t != tabs.end() && !going_.empty() && [request[@"url"] isKindOfClass:NSString.class] && going_ == [request[@"url"] UTF8String]) {
        going_.clear();
        held_ = With(request, @{@"requestId": p[@"requestId"]});
        if (answer_) GoOn(t->second);
        return;
      }
      browser->GetHost()->ExecuteDevToolsMethod(0, "Fetch.continueRequest", e);
      return;
    }
    if (method != "Fetch.authRequired") return;
    // A site's sign-in (HTTP auth): Chromium never asks CEF's handler for Chrome-style pages, so Vega's sheet answers here.
    NSDictionary* challenge = [p[@"authChallenge"] isKindOfClass:NSDictionary.class] ? p[@"authChallenge"] : @{};
    Send(@{@"event": @"auth", @"tab": @(id_.c_str()), @"requestId": p[@"requestId"],
           @"proxy": @([challenge[@"source"] isEqual:@"Proxy"]), @"origin": challenge[@"origin"] ?: @"",
           @"scheme": challenge[@"scheme"] ?: @"", @"realm": challenge[@"realm"] ?: @""});
  }
  void OnDevToolsMethodResult(CefRefPtr<CefBrowser> browser, int message, bool success, const void* result, size_t size) override {
    auto call = calls_.find(message);
    if (call == calls_.end()) { if (std::exchange(askingHistory_, false)) History(success, Parse(result, size)); return; }
    const Call c = call->second;
    calls_.erase(call);
    auto host = browser->GetHost();
    NSDictionary* r = Parse(result, size);
    if (c.kind == Kind::scriptlets || c.kind == Kind::tweaks) {
      if (!success || ![r[@"identifier"] isKindOfClass:NSString.class]) return;
      if (c.context != rounds_[c.kind]) Remove(host, [r[@"identifier"] UTF8String]);  // Replaced before it had its name.
      else (c.kind == Kind::tweaks ? tweaks_ : scriptlets_).push_back([r[@"identifier"] UTF8String]);
      return;
    }
    // Beyond the window Chromium sizes the page for the picture and, in a hidden window, leaves it drawn at twice its size.
    if (c.kind == Kind::picture && c.context) host->ExecuteDevToolsMethod(0, "Emulation.clearDeviceMetricsOverride", nullptr);
    if (c.kind == Kind::picture) return Send(@{@"event": @"scriptResult", @"tab": @(id_.c_str()), @"id": @(c.script), @"value": success && [r[@"data"] isKindOfClass:NSString.class] ? r[@"data"] : NSNull.null});
    if (c.kind == Kind::manifest) {
      const bool found = success && [r[@"data"] isKindOfClass:NSString.class] && [r[@"url"] isKindOfClass:NSString.class];
      return Send(@{@"event": @"scriptResult", @"tab": @(id_.c_str()), @"id": @(c.script), @"value": found ? @{@"url": r[@"url"], @"data": r[@"data"]} : NSNull.null});
    }
    if (c.script) return Script(host, c.kind, c.script, success, r);
    if (c.kind == Kind::notify) return Notified(browser, success, r);
    if (c.kind == Kind::tree) {
      if (success) World(host, [r[@"frameTree"] isKindOfClass:NSDictionary.class] ? r[@"frameTree"][@"frame"] : nil);
    } else if (c.kind == Kind::world) {
      const int context = [r[@"executionContextId"] intValue];
      if (success && context && c.context) {  // The number its rules left in Vega's own world.
        auto e = CefDictionaryValue::Create();
        e->SetString("expression", "window.__vegaRules || 0");
        e->SetInt("contextId", context);
        calls_[host->ExecuteDevToolsMethod(0, "Runtime.evaluate", e)] = {Kind::ran, rounds_[Kind::tweaks]};
      }
      if (success && context && polled_.insert(context).second) Poll(host, context);
    } else if (c.kind == Kind::ran) {
      if (success && [r[@"result"][@"value"] intValue] != c.context && c.context == rounds_[Kind::tweaks] && there_ && ready_) Prepare(tabs[id_], ready_);
    } else {
      // A poll's answer: one request, then wait for the next. A failure means the page's world went.
      NSDictionary* value = [r[@"result"] isKindOfClass:NSDictionary.class] ? r[@"result"] : nil;
      if (!success || r[@"exceptionDetails"] || ![value[@"value"] isKindOfClass:NSString.class]) { polled_.erase(c.context); return; }
      NSDictionary* request = [NSJSONSerialization JSONObjectWithData:[value[@"value"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
      if ([request isKindOfClass:NSDictionary.class])
        Send(@{@"event": @"password", @"tab": @(id_.c_str()), @"context": @(c.context), @"request": request});
      Poll(host, c.context);
    }
  }
  // The next page's blocker scripts, in place of the last one's.
  void Scriptlets(CefRefPtr<CefBrowserHost> host, NSString* source) {
    Drop(host, Kind::scriptlets);
    if (source) Add(host, Kind::scriptlets, source, nil);
  }
  // Vega's rules for a page, asked for as it sets out: one that a service worker answers has no request to hold.
  void Ask(CefRefPtr<CefRequest> request, bool clicked) {
    going_ = page_ = Bare(request->GetURL().ToString());
    held_ = answer_ = ready_ = nil;
    there_ = false;
    if (going_.rfind("http", 0) != 0) { going_.clear(); return page_.clear(); }
    asked_ = [NSString stringWithFormat:@"%d", told_++];
    Send(@{@"event": @"loading", @"tab": @(id_.c_str()), @"requestId": asked_, @"url": @(going_.c_str()),
           @"httpMethod": Str(request->GetMethod()), @"clicked": @(clicked)});
    // Vega's answer can come after a service worker's page: what it sent along, or said last time, is in place until then.
    Tab& tab = tabs[id_];
    auto& rules = profiles[tab.profile].rules;
    if (NSDictionary* sent = std::exchange(tab.rules, nil); sent && tab.rulesFor == Site(page_)) Prepare(tab, sent);
    else if (auto last = rules.find(Site(page_)); last != rules.end()) Prepare(tab, last->second);
  }
  void Remember() { if (answer_ && !Elsewhere(answer_)) profiles[tabs[id_].profile].rules[Site(page_)] = answer_; }
  static bool Elsewhere(NSDictionary* m) { return [m[@"stop"] boolValue] || [m[@"address"] isKindOfClass:NSString.class]; }
  // Another address, nothing, or the page with its scripts and settings.
  void Answer(Tab& tab, NSDictionary* m) {
    if (![m[@"requestId"] isEqual:asked_]) return;
    asked_ = nil;
    NSMutableDictionary* rules = [m mutableCopy];
    [rules removeObjectsForKeys:@[@"requestId", @"tab", @"method"]];  // To compare with those already in place.
    answer_ = rules;
    if (!Elsewhere(rules) && ![rules isEqual:ready_]) Prepare(tab, rules);
    if (held_) return GoOn(tab);
    if (there_) Remember();
    if (!Elsewhere(rules)) return;
    // Its request may be a moment behind the answer; a service worker's page never has one.
    CefRefPtr<PasswordRelay> self_(this);
    CefRefPtr<CefBrowser> page(tab.browser);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
      if (self_->answer_ != rules) return;
      self_->answer_ = nil;
      self_->going_.clear();
      page->StopLoad();
      if ([m[@"address"] isKindOfClass:NSString.class]) page->GetMainFrame()->LoadURL([m[@"address"] UTF8String]);
    });
  }
  // The held request, now that the answer is here.
  void GoOn(Tab& tab) {
    NSDictionary* m = std::exchange(answer_, nil);
    NSDictionary* had = std::exchange(held_, nil);
    auto host = tab.browser->GetHost();
    NSDictionary* request = @{@"requestId": had[@"requestId"]};
    if ([m[@"stop"] boolValue]) return Tell(host, nil, @"Fetch.failRequest", With(request, @{@"errorReason": @"Aborted"}));
    if ([m[@"address"] isKindOfClass:NSString.class])
      return Tell(host, nil, @"Fetch.fulfillRequest", With(request, @{@"responseCode": @302, @"responseHeaders": @[@{@"name": @"Location", @"value": m[@"address"]}]}));
    if (tab.mobile) {
      NSMutableArray* headers = [NSMutableArray array];
      NSDictionary* old = [had[@"headers"] isKindOfClass:NSDictionary.class] ? had[@"headers"] : @{};
      for (NSString* name in old) if (![name.lowercaseString hasPrefix:@"sec-ch-ua"] && ![name.lowercaseString isEqualToString:@"user-agent"])
        [headers addObject:@{@"name": name, @"value": old[name]}];
      [headers addObjectsFromArray:@[@{@"name": @"User-Agent", @"value": Phone}, @{@"name": @"sec-ch-ua-mobile", @"value": @"?1"}, @{@"name": @"sec-ch-ua-platform", @"value": @"\"Android\""}]];
      request = With(request, @{@"headers": headers});
    }
    Tell(host, nil, @"Fetch.continueRequest", request);
  }
  void Prepare(Tab& tab, NSDictionary* m) {
    ready_ = m;
    auto host = tab.browser->GetHost();
    Drop(host, Kind::tweaks);
    NSString* every = [m[@"everyFrame"] isKindOfClass:NSString.class] ? m[@"everyFrame"] : @"";
    for (NSString* source in Strings(m[@"own"])) Add(host, Kind::tweaks, source, PasswordWorld);
    for (NSString* source in Strings(m[@"page"])) Add(host, Kind::tweaks, source, nil);
    if (every.length) Add(host, Kind::tweaks, every, nil);
    Add(host, Kind::tweaks, [NSString stringWithFormat:@"window.__vegaRules = %d", rounds_[Kind::tweaks]], PasswordWorld);
    frameScript_ = tab.notifications + "\n" + every.UTF8String;
    // No JavaScript is Chromium's own setting for the site, so its frames follow it and Vega's scripts still run.
    const std::string& url = page_;
    auto context = host->GetRequestContext();
    const bool off = m[@"javaScript"] && ![m[@"javaScript"] boolValue];
    if (off || context->GetContentSetting(url, url, CEF_CONTENT_SETTING_TYPE_JAVASCRIPT) == CEF_CONTENT_SETTING_VALUE_BLOCK)
      context->SetContentSetting(url, url, CEF_CONTENT_SETTING_TYPE_JAVASCRIPT, off ? CEF_CONTENT_SETTING_VALUE_BLOCK : CEF_CONTENT_SETTING_VALUE_DEFAULT);
    WarnBeforeHTTP(context, m);
    // The phone's name goes to scripts and later requests by DevTools' setting, and in this request's own headers.
    const bool phone = [m[@"mobile"] boolValue];
    if (phone || tab.mobile)
      Tell(host, nil, @"Emulation.setUserAgentOverride", !phone ? @{@"userAgent": @""} : @{@"userAgent": Phone, @"platform": @"Linux armv81",
        @"userAgentMetadata": @{@"platform": @"Android", @"platformVersion": @"10", @"architecture": @"", @"model": @"", @"mobile": @YES}});
    tab.mobile = phone;
  }
  // Frames of another site run in processes of their own, which the page's scripts do not reach: each gets the same
  // script, whose part for frames passes its news up (zoom keys, swipes). `session` is the frame's; none: the page's.
  void WatchFrames(CefRefPtr<CefBrowserHost> host, const std::string& script) { frameScript_ = script; AttachFrames(host, nil); }
  void AttachFrames(CefRefPtr<CefBrowserHost> host, NSString* session) {
    Tell(host, session, @"Target.setAutoAttach", @{@"autoAttach": @YES, @"waitForDebuggerOnStart": @NO, @"flatten": @YES, @"filter": @[@{@"type": @"iframe"}]});
  }
  void FrameAttached(CefRefPtr<CefBrowserHost> host, NSString* session) {
    Tell(host, session, @"Page.enable", @{});
    Tell(host, session, @"Page.addScriptToEvaluateOnNewDocument", @{@"source": @(frameScript_.c_str()), @"runImmediately": @YES});
    AttachFrames(host, session);  // The frames in it.
  }
  // ExecuteDevToolsMethod has no way to name a session. The ids stay clear of its own; the answers are not needed.
  void Tell(CefRefPtr<CefBrowserHost> host, NSString* session, NSString* method, NSDictionary* params) {
    NSMutableDictionary* message = [@{@"id": @(told_++), @"method": method, @"params": params} mutableCopy];
    message[@"sessionId"] = session;
    if (NSData* json = [NSJSONSerialization dataWithJSONObject:message options:0 error:nil]) host->SendDevToolsMessage(json.bytes, json.length);
  }
  // The main frame's notification script: a request at a time, sent with the page's real address (not its word).
  void PollNotify(CefRefPtr<CefBrowserHost> host) {
    notifies_ = true;
    auto e = CefDictionaryValue::Create();
    e->SetString("expression", "globalThis.__vegaNotifyNext ? __vegaNotifyNext() : 'none'");
    e->SetBool("awaitPromise", true);
    e->SetBool("returnByValue", true);
    calls_[host->ExecuteDevToolsMethod(0, "Runtime.evaluate", e)] = {Kind::notify, 0};
  }
  // The pages behind and ahead, for the menus of Vega's Back and Forward.
  // Chromium answers this one before ExecuteDevToolsMethod returns, so before its number is known.
  void AskHistory(CefRefPtr<CefBrowserHost> host) {
    askingHistory_ = true;
    host->ExecuteDevToolsMethod(0, "Page.getNavigationHistory", nullptr);
    askingHistory_ = false;
  }
  void History(bool success, NSDictionary* r) {
    if (!success || ![r[@"entries"] isKindOfClass:NSArray.class]) return;
    NSMutableArray* pages = [NSMutableArray array];
    for (NSDictionary* e in r[@"entries"]) [pages addObject:@{@"id": e[@"id"] ?: @0, @"url": e[@"url"] ?: @"", @"title": e[@"title"] ?: @""}];
    Send(@{@"event": @"history", @"tab": @(id_.c_str()), @"pages": pages, @"current": r[@"currentIndex"] ?: @0});
  }
  void Notified(CefRefPtr<CefBrowser> browser, bool success, NSDictionary* r) {
    NSDictionary* value = [r[@"result"] isKindOfClass:NSDictionary.class] ? r[@"result"] : nil;
    if (!success || r[@"exceptionDetails"] || ![value[@"value"] isKindOfClass:NSString.class]) return;  // The page went.
    if ([value[@"value"] isEqual:@"none"]) {
      // Not in yet, or a page without it (an error page): asked again a few times, then at the next navigation.
      if (++notifyTries_ > 8) return;
      CefRefPtr<PasswordRelay> self_(this);
      CefRefPtr<CefBrowser> page(browser);
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ self_->PollNotify(page->GetHost()); });
      return;
    }
    NSDictionary* request = [NSJSONSerialization JSONObjectWithData:[value[@"value"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if ([request isKindOfClass:NSDictionary.class])
      Send(@{@"event": @"notify", @"tab": @(id_.c_str()), @"request": request, @"url": Str(browser->GetMainFrame()->GetURL())});
    PollNotify(browser->GetHost());
  }
  // A picture of the page: all of it as it shows, or with a scale an area. For an area Chromium redraws the page on screen
  // zoomed to it, which is seen as a flicker, so only what the person asks for takes one.
  void Picture(CefRefPtr<CefBrowserHost> host, NSDictionary* m) {
    auto e = CefDictionaryValue::Create();
    if (m[@"scale"]) {
      auto clip = CefDictionaryValue::Create();
      for (NSString* key in @[@"x", @"y", @"width", @"height", @"scale"]) clip->SetDouble(key.UTF8String, [m[key] doubleValue]);
      e->SetDictionary("clip", clip);
    }
    e->SetBool("optimizeForSpeed", !m[@"scale"]);
    e->SetString("format", "png");
    e->SetBool("captureBeyondViewport", [m[@"whole"] boolValue]);
    calls_[host->ExecuteDevToolsMethod(0, "Page.captureScreenshot", e)] = {Kind::picture, [m[@"whole"] boolValue], [m[@"id"] intValue]};
  }
  void Manifest(CefRefPtr<CefBrowserHost> host, int script) {
    calls_[host->ExecuteDevToolsMethod(0, "Page.getAppManifest", nullptr)] = {Kind::manifest, 0, script};
  }
  // Vega's script in a world of its own in the main frame (its translation), the result back by id.
  void RunScript(CefRefPtr<CefBrowserHost> host, int script, NSString* world, NSString* expression) {
    scripts_[script] = {world, expression};
    calls_[host->ExecuteDevToolsMethod(0, "Page.getFrameTree", nullptr)] = {Kind::tree, 0, script};
  }
 private:
  enum class Kind { tree, world, poll, notify, picture, manifest, scriptlets, tweaks, ran };
  struct Call { Kind kind; int context; int script = 0; };
  struct Pending { NSString* world; NSString* expression; };
  // Frame tree, then the world by name (the same one each time), then the script; any failure answers null.
  void Script(CefRefPtr<CefBrowserHost> host, Kind kind, int script, bool success, NSDictionary* r) {
    auto pending = scripts_.find(script);
    if (pending == scripts_.end()) return;
    NSDictionary* tree = [r[@"frameTree"] isKindOfClass:NSDictionary.class] ? r[@"frameTree"] : nil;
    NSString* frame = [tree[@"frame"] isKindOfClass:NSDictionary.class] ? tree[@"frame"][@"id"] : nil;
    if (success && kind == Kind::tree && [frame isKindOfClass:NSString.class]) {
      auto e = CefDictionaryValue::Create();
      e->SetString("frameId", frame.UTF8String);
      e->SetString("worldName", pending->second.world.UTF8String);
      calls_[host->ExecuteDevToolsMethod(0, "Page.createIsolatedWorld", e)] = {Kind::world, 0, script};
      return;
    }
    if (success && kind == Kind::world && [r[@"executionContextId"] intValue]) {
      auto e = CefDictionaryValue::Create();
      e->SetString("expression", pending->second.expression.UTF8String);
      e->SetInt("contextId", [r[@"executionContextId"] intValue]);
      e->SetBool("awaitPromise", true);
      e->SetBool("returnByValue", true);
      calls_[host->ExecuteDevToolsMethod(0, "Runtime.evaluate", e)] = {Kind::poll, 0, script};
      return;
    }
    NSDictionary* value = success && !r[@"exceptionDetails"] && [r[@"result"] isKindOfClass:NSDictionary.class] ? r[@"result"] : nil;
    scripts_.erase(pending);
    Send(@{@"event": @"scriptResult", @"tab": @(id_.c_str()), @"id": @(script), @"value": value[@"value"] ?: NSNull.null});
  }
  std::map<int, Pending> scripts_;
  std::vector<std::string> scriptlets_, tweaks_;  // Scripts for new pages, by DevTools' ids.
  std::string page_;  // The page it is on or on its way to.
  std::string going_;  // The same, until its request is held.
  NSString* asked_ = nil;  // The question to Vega about it, Vega's answer, and its request while that waits.
  NSDictionary* answer_ = nil;
  NSDictionary* held_ = nil;
  std::map<Kind, int> rounds_;  // How often each kind of script was replaced.
  NSDictionary* ready_ = nil;  // The rules in place.
  bool there_ = false;  // The page came.
  static NSArray* Strings(id list) {
    return [list isKindOfClass:NSArray.class] ? [list filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id s, NSDictionary*) { return [s isKindOfClass:NSString.class]; }]] : @[];
  }
  static NSDictionary* With(NSDictionary* a, NSDictionary* b) { NSMutableDictionary* all = [a mutableCopy]; [all addEntriesFromDictionary:b]; return all; }
  void Drop(CefRefPtr<CefBrowserHost> host, Kind kind) {
    rounds_[kind]++;
    for (auto& old : std::exchange(kind == Kind::tweaks ? tweaks_ : scriptlets_, {})) Remove(host, old);
  }
  void Remove(CefRefPtr<CefBrowserHost> host, const std::string& old) {
    Tell(host, nil, @"Page.removeScriptToEvaluateOnNewDocument", @{@"identifier": @(old.c_str())});
  }
  void Add(CefRefPtr<CefBrowserHost> host, Kind kind, NSString* source, NSString* world) {
    auto e = CefDictionaryValue::Create();
    e->SetString("source", source.UTF8String);
    if (world) e->SetString("worldName", world.UTF8String);
    if (kind == Kind::tweaks && there_) e->SetBool("runImmediately", true);
    calls_[host->ExecuteDevToolsMethod(0, "Page.addScriptToEvaluateOnNewDocument", e)] = {kind, rounds_[kind]};
  }
  static NSDictionary* Parse(const void* data, size_t size) {
    id value = data ? [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:data length:size] options:0 error:nil] : nil;
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
  }
  // The script's world in a frame: the same one it runs in, found by name.
  void World(CefRefPtr<CefBrowserHost> host, NSDictionary* frame, bool unsure = false) {
    if (![frame isKindOfClass:NSDictionary.class] || ![frame[@"id"] isKindOfClass:NSString.class]) return;
    auto e = CefDictionaryValue::Create();
    e->SetString("frameId", [frame[@"id"] UTF8String]);
    e->SetString("worldName", PasswordWorld.UTF8String);
    calls_[host->ExecuteDevToolsMethod(0, "Page.createIsolatedWorld", e)] = {Kind::world, unsure};
  }
  void Poll(CefRefPtr<CefBrowserHost> host, int context) {
    auto e = CefDictionaryValue::Create();
    e->SetString("expression", "globalThis.__vegaPasswordsNext ? __vegaPasswordsNext() : new Promise(() => {})");
    e->SetInt("contextId", context);
    e->SetBool("awaitPromise", true);
    e->SetBool("returnByValue", true);
    calls_[host->ExecuteDevToolsMethod(0, "Runtime.evaluate", e)] = {Kind::poll, context};
  }
  std::string id_;
  std::map<int, Call> calls_;
  std::set<int> polled_;
  bool notifies_ = false;
  bool askingHistory_ = false;
  std::string frameScript_;
  int told_ = 1 << 30;
  int notifyTries_ = 0;
  IMPLEMENT_REFCOUNTING(PasswordRelay);
};

// Each tab's DevTools listener, for Vega's scripts.
static std::map<std::string, CefRefPtr<PasswordRelay>> relays;

static void AskHistory(const std::string& id, CefRefPtr<CefBrowser> browser) {
  if (auto relay = relays.find(id); relay != relays.end()) relay->second->AskHistory(browser->GetHost());
}
static void ForgetRelay(const std::string& id) { relays.erase(id); }
static void AskAbout(const std::string& id, CefRefPtr<CefRequest> request) {
  if (auto relay = relays.find(id); relay != relays.end() && !tabs[id].passwords.empty()) relay->second->Ask(request, tabs[id].clicked);
}
static void PageScriptlets(const std::string& id, NSString* source) {
  if (relays.count(id) && tabs.count(id)) relays[id]->Scriptlets(tabs[id].browser->GetHost(), source);
}

static void Passwords(const std::string& id, Tab& tab) {
  if (!tab.browser) return;
  auto host = tab.browser->GetHost();
  CefRefPtr<PasswordRelay> relay = new PasswordRelay(id);
  tab.devtools = host->AddDevToolsMessageObserver(relay);
  relays[id] = relay;
  // Sign-ins: page documents only, so other requests never wait on the helper.
  auto fetch = CefDictionaryValue::Create(), pattern = CefDictionaryValue::Create();
  auto patterns = CefListValue::Create();
  pattern->SetString("urlPattern", "*");
  pattern->SetString("resourceType", "Document");
  patterns->SetDictionary(0, pattern);
  fetch->SetList("patterns", patterns);
  fetch->SetBool("handleAuthRequests", true);
  host->ExecuteDevToolsMethod(0, "Fetch.enable", fetch);
  if (tab.passwords.empty() && tab.notifications.empty()) return;
  host->ExecuteDevToolsMethod(0, "Page.enable", nullptr);  // For scripts in new documents and their navigations.
  if (!tab.notifications.empty()) {
    auto notify = CefDictionaryValue::Create();
    notify->SetString("source", tab.notifications);
    notify->SetBool("runImmediately", true);
    host->ExecuteDevToolsMethod(0, "Page.addScriptToEvaluateOnNewDocument", notify);
    relay->PollNotify(host);
    relay->WatchFrames(host, tab.notifications);
  }
  if (tab.passwords.empty()) return;
  auto script = CefDictionaryValue::Create();
  script->SetString("source", (PasswordShim.UTF8String + tab.passwords));
  script->SetString("worldName", PasswordWorld.UTF8String);
  script->SetBool("runImmediately", true);
  host->ExecuteDevToolsMethod(0, "Page.addScriptToEvaluateOnNewDocument", script);
  relay->Start(host);
}

class PageWindow;

class PageView : public CefBrowserViewDelegate {
 public:
  cef_runtime_style_t GetBrowserRuntimeStyle() override { return CEF_RUNTIME_STYLE_CHROME; }
  // A page's pop-up becomes a hidden page of its own that Vega shows as a new tab. DevTools gets a window of its own.
  bool OnPopupBrowserViewCreated(CefRefPtr<CefBrowserView> view, CefRefPtr<CefBrowserView> popup, bool devtools) override;
  IMPLEMENT_REFCOUNTING(PageView);
};

// A page's full screen (after Yab's media.inc). Chromium takes its own window there, which here is hidden and would carry the
// page to a Space nobody sees. The change it waits for is reported without one, and Vega shows the page in a window of its own.
static char fullScreenKey;
static void ToggleFullScreen(NSWindow* self, SEL, id) {
  const bool entering = ![objc_getAssociatedObject(self, &fullScreenKey) boolValue];
  objc_setAssociatedObject(self, &fullScreenKey, @(entering), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  auto tell = [](NSWindow* window, SEL what, NSNotificationName name) {
    id delegate = window.delegate;
    if ([delegate respondsToSelector:what]) ((void (*)(id, SEL, id))objc_msgSend)(delegate, what, [NSNotification notificationWithName:name object:window]);
  };
  tell(self, entering ? @selector(windowWillEnterFullScreen:) : @selector(windowWillExitFullScreen:),
       entering ? NSWindowWillEnterFullScreenNotification : NSWindowWillExitFullScreenNotification);
  __weak NSWindow* weak = self;
  dispatch_async(dispatch_get_main_queue(), ^{  // AppKit too says so later.
    if (NSWindow* window = weak) tell(window, entering ? @selector(windowDidEnterFullScreen:) : @selector(windowDidExitFullScreen:),
                                      entering ? NSWindowDidEnterFullScreenNotification : NSWindowDidExitFullScreenNotification);
  });
}
// AppKit keeps a window clear of the menu bar and the Dock; a page in full screen is as tall as the screen.
static NSRect AnyFrame(NSWindow*, SEL, NSRect frame, NSScreen*) { return frame; }
static void ShareFullScreen(NSWindow* window) {
  // It goes along to the Space of Vega's full-screen window, else Chromium calls the page hidden and pauses its video.
  window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                              NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorCanJoinAllApplications;
  static std::set<Class> replaced;
  if (!replaced.insert(window.class).second) return;
  class_replaceMethod(window.class, @selector(toggleFullScreen:), (IMP)ToggleFullScreen, "v@:@");
  const SEL constrain = @selector(constrainFrameRect:toScreen:);
  class_replaceMethod(window.class, constrain, (IMP)AnyFrame, method_getTypeEncoding(class_getInstanceMethod(NSWindow.class, constrain)));
}

// A page that holds the pointer (after Yab's pointer_lock.inc). DevTools' input carries places, and a held pointer has none:
// the moves came out as nothing. While a page holds it, Vega's own mouse events go to Chrome's view whole, which reads the
// hand's motion from them; Vega, the app in front, hides and stops the pointer.
static IMP lockOriginal, ignoreOriginal;
static bool handingOver = false;
static void HandOver(NSView* view, NSEvent* event) {
  SEL action = nullptr;
  switch (event.type) {
    case NSEventTypeMouseMoved: action = @selector(mouseMoved:); break;
    case NSEventTypeLeftMouseDragged: action = @selector(mouseDragged:); break;
    case NSEventTypeRightMouseDragged: action = @selector(rightMouseDragged:); break;
    case NSEventTypeOtherMouseDragged: action = @selector(otherMouseDragged:); break;
    case NSEventTypeLeftMouseDown: action = @selector(mouseDown:); break;
    case NSEventTypeLeftMouseUp: action = @selector(mouseUp:); break;
    case NSEventTypeRightMouseDown: action = @selector(rightMouseDown:); break;
    case NSEventTypeRightMouseUp: action = @selector(rightMouseUp:); break;
    case NSEventTypeOtherMouseDown: action = @selector(otherMouseDown:); break;
    case NSEventTypeOtherMouseUp: action = @selector(otherMouseUp:); break;
    default: return;
  }
  handingOver = true;
  if ([view respondsToSelector:action]) ((void (*)(id, SEL, NSEvent*))objc_msgSend)(view, action, event);
  handingOver = false;
}
static BOOL IgnoreMouse(id self, SEL command, NSEvent* event) {
  return handingOver ? NO : ((BOOL (*)(id, SEL, NSEvent*))ignoreOriginal)(self, command, event);
}
static NSPoint InWindow(NSView* view, NSPoint fromTopLeft) {
  return [view convertPoint:NSMakePoint(fromTopLeft.x, view.isFlipped ? fromTopLeft.y : view.bounds.size.height - fromTopLeft.y) toView:nil];
}
static void LockPointer(NSView* self, SEL command, BOOL on) {
  std::string held;
  for (auto& [key, tab] : tabs) if (tab.native && tab.native == self.window) held = key;
  // Its first motion counts from the last place it saw, and it saw none: one move there first.
  if (on && !held.empty() && !tabs[held].pointerLocked)
    HandOver(self, [NSEvent mouseEventWithType:NSEventTypeMouseMoved location:InWindow(self, tabs[held].pointer) modifierFlags:0
      timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:self.window.windowNumber context:nil eventNumber:0 clickCount:0 pressure:0]);
  ((void (*)(id, SEL, BOOL))lockOriginal)(self, command, on);
  if (held.empty() || !tabs.count(held) || tabs[held].pointerLocked == (bool)on) return;
  tabs[held].pointerLocked = on;
  Send(@{@"event": @"pointerLock", @"tab": @(held.c_str()), @"on": @((bool)on)});
}
static void WatchPointerLock() {
  static bool done = false;
  Class view = done ? nil : NSClassFromString(@"RenderWidgetHostViewCocoa");
  Method lock = view ? class_getInstanceMethod(view, NSSelectorFromString(@"setCursorLocked:")) : nullptr;
  Method ignore = view ? class_getInstanceMethod(view, NSSelectorFromString(@"shouldIgnoreMouseEvent:")) : nullptr;
  if (!lock || !ignore) return;  // Neither or both: without the first, clicks and moves stay as they are.
  done = true;
  ignoreOriginal = method_setImplementation(ignore, (IMP)IgnoreMouse);
  lockOriginal = method_setImplementation(lock, (IMP)LockPointer);
}
// Vega's own event, moved to where the hidden page's is.
static NSEvent* PlacedEvent(NSData* data, NSWindow* window, NSPoint point) {
  CGEventRef cg = data.length && data.length < 16384 ? CGEventCreateFromData(kCFAllocatorDefault, (__bridge CFDataRef)data) : nullptr;
  if (!cg) return nil;
  const CGFloat top = NSScreen.screens.firstObject.frame.size.height;
  const NSPoint screen = [window convertPointToScreen:point];
  CGEventSetLocation(cg, CGPointMake(screen.x, top - screen.y));
  CGEventSetIntegerValueField(cg, kCGMouseEventWindowUnderMousePointer, window.windowNumber);
  CGEventSetIntegerValueField(cg, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, window.windowNumber);
  NSEvent* event = [NSEvent eventWithCGEvent:cg];
  if (!event.window) {  // One without a window gives a screen point as its place in it.
    CGEventSetLocation(cg, CGPointMake(point.x, top - point.y));
    event = [NSEvent eventWithCGEvent:cg];
  }
  CFRelease(cg);
  return event;
}

class PageWindow : public CefWindowDelegate {
 public:
  PageWindow(std::string id, CefRefPtr<CefBrowserView> view) : id_(std::move(id)), view_(view) {}
  cef_runtime_style_t GetWindowRuntimeStyle() override { return CEF_RUNTIME_STYLE_CHROME; }
  bool IsFrameless(CefRefPtr<CefWindow>) override { return true; }
  CefRect GetInitialBounds(CefRefPtr<CefWindow>) override {
    auto t = tabs.find(id_);
    return CefRect(80, 120, t == tabs.end() ? 800 : t->second.width, t == tabs.end() ? 600 : t->second.height);
  }
  bool CanClose(CefRefPtr<CefWindow>) override { auto b = view_->GetBrowser(); return !b || b->GetHost()->TryCloseBrowser(); }
  void OnWindowCreated(CefRefPtr<CefWindow> window) override {
    window->AddChildView(view_);
    auto t = tabs.find(id_);
    if (t == tabs.end()) return;
    t->second.window = window;
    t->second.browser = view_->GetBrowser();
    t->second.native = ((__bridge NSView*)window->GetWindowHandle()).window;
    Conceal(t->second.native);
    ShareFullScreen(t->second.native);
    if (id_.rfind("extensions-", 0) == 0) {  // Works unseen, and goes when done.
      window->Show();
      Conceal(t->second.native);
      return;
    }
    if (!t->second.clears.empty()) {
      // A clearing page: its DevTools clears the origins, then it goes.
      ClearOrigins(t->second.browser->GetHost(), t->second.clears);
      Conceal(t->second.native);
      CefRefPtr<CefWindow> done(window);
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ done->Close(); });
      return;
    }
    SetBlocking(t->second.browser->GetIdentifier(), t->second.blocking, t->second.browser->GetMainFrame()->GetURL(), t->second.blocker);
    Passwords(t->first, t->second);
    Conceal(t->second.native);
    window->Show();
    Conceal(t->second.native);
  }
 private:
  std::string id_;
  CefRefPtr<CefBrowserView> view_;
  IMPLEMENT_REFCOUNTING(PageWindow);
};

bool PageView::OnPopupBrowserViewCreated(CefRefPtr<CefBrowserView> view, CefRefPtr<CefBrowserView> popup, bool devtools) {
  if (devtools) return false;
  const std::string opener = TabOf(view->GetBrowser());
  const Opening opening = popupsOpening.count(opener) ? popupsOpening[opener] : Opening{"about:blank"};
  popupsOpening.erase(opener);
  const std::string child = NSUUID.UUID.UUIDString.UTF8String;
  Tab fresh;
  // The opener's size and Vega's password script, so a sign-in pop-up gets saved logins too.
  if (tabs.count(opener)) { fresh.width = tabs[opener].width; fresh.height = tabs[opener].height; fresh.passwords = tabs[opener].passwords;
    fresh.notifications = tabs[opener].notifications; fresh.profile = tabs[opener].profile;
    fresh.blocking = tabs[opener].blocking; fresh.blocker = tabs[opener].blocker; }
  fresh.store = Store(@(opening.url.c_str()));
  tabs[child] = fresh;
  CefWindow::CreateTopLevelWindow(new PageWindow(child, popup));
  Send(@{@"event": @"popupTab", @"tab": @(opener.c_str()), @"child": @(child.c_str()), @"url": @(opening.url.c_str()),
         @"background": @(opening.background), @"sized": @(opening.sized)});
  return true;
}

// MARK: - Commands from Vega

static bool Safe(NSString* s, NSString* allowed) {
  return s.length && s.length <= 64 && [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:allowed].invertedSet].location == NSNotFound;
}
static NSString* const IdChars = @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-";

// Only web pages: Vega never asks for files, chrome:// or other schemes.
static bool Web(NSString* url) {
  NSString* scheme = [NSURL URLWithString:url].scheme.lowercaseString;
  return [scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"] || [url isEqualToString:@"about:blank"];
}

// Vega's Warn Before HTTP is Chromium's own rule, which else follows a mind of its own.
static void WarnBeforeHTTP(CefRefPtr<CefRequestContext> context, NSDictionary* m) {
  if (!m[@"warnBeforeHTTP"]) return;
  auto on = CefValue::Create(), off = CefValue::Create();
  on->SetBool([m[@"warnBeforeHTTP"] boolValue]);
  off->SetBool(false);
  CefString error;
  context->SetPreference("https_only_mode_enabled", on, error);
  context->SetPreference("https_first_mode_incognito_enabled", on, error);
  context->SetPreference("https_first_balanced_mode_enabled", off, error);
}

// A saved profile loads in the background; a page opened in it before then crashes Chromium.
class ProfileReady : public CefRequestContextHandler {
 public:
  explicit ProfileReady(std::string key) : key_(std::move(key)) {}
  void OnRequestContextInitialized(CefRefPtr<CefRequestContext>) override {
    Profile& profile = profiles[key_];
    profile.ready = true;
    auto waiting = std::move(profile.waiting);
    for (auto& run : waiting) run();
  }
 private:
  std::string key_;
  IMPLEMENT_REFCOUNTING(ProfileReady);
};

// Runs `then` with the profile's context once it is ready.
static void WithProfile(NSString* name, std::function<void(CefRefPtr<CefRequestContext>)> then) {
  const std::string key = name.UTF8String;
  Profile& profile = profiles[key];
  if (!profile.context) {
    CefRequestContextSettings settings;
    // Under the root cache path, so kept on disk; a private window's has none, so Chromium keeps it in memory only.
    if (![name hasPrefix:@"incognito-"]) CefString(&settings.cache_path) = dataRoot + "/profile-" + key;
    profile.context = CefRequestContext::CreateContext(settings, new ProfileReady(key));
  }
  if (profile.ready) then(profile.context);
  else profile.waiting.push_back([key, then] { then(profiles[key].context); });
}

// MARK: - Extensions

// A window Chromium makes by itself, for a tab an extension opens: never seen. Vega opens its address as a tab of its own.
class Stray : public CefClient, public CefLifeSpanHandler, public CefRequestHandler {
 public:
  CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
  CefRefPtr<CefRequestHandler> GetRequestHandler() override { return this; }
  bool OnBeforeBrowse(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame, CefRefPtr<CefRequest> request, bool, bool) override {
    if (!frame->IsMain()) return false;
    NSString* url = Str(request->GetURL()), *folder = Str(browser->GetHost()->GetRequestContext()->GetCachePath()).lastPathComponent;
    if ((Web(url) || [url hasPrefix:@"chrome-extension://"]) && [folder hasPrefix:@"profile-"]) Send(@{@"event": @"openTab", @"tab": @"", @"url": url, @"profile": [folder substringFromIndex:8]});
    CefRefPtr<CefBrowserHost> host = browser->GetHost();
    dispatch_async(dispatch_get_main_queue(), ^{ host->CloseBrowser(true); });
    return true;
  }
  IMPLEMENT_REFCOUNTING(Stray);
};

// Vega's Chrome and Edge store extensions, in Chromium's normal profiles too: the store's own packages, checked and unpacked
// by Vega, loaded through Chrome's extensions page in a hidden window (after Yab's extension.load). They keep their own
// settings there. Vega sends the whole list for a profile; what is not in it is turned off.
static std::map<std::string, NSArray*> wantedExtensions;  // By profile, until it is made so.
struct ExtensionWork { std::string profile; NSArray* wanted; NSMutableArray* folders; CefRefPtr<CefRegistration> listener; bool started = false; };
static std::map<std::string, ExtensionWork> extensionWork;  // By hidden page; one for a profile at a time.
static void SyncExtensions(const std::string& profile);
static void TakeRules(Tab& tab, NSDictionary* m) {
  tab.rules = [m[@"rules"] isKindOfClass:NSDictionary.class] && [m[@"rules"] count] ? m[@"rules"] : nil;
  tab.rulesFor = Site([m[@"url"] UTF8String]);
}
static void Command(NSDictionary* m);

class ExtensionCalls : public CefDevToolsMessageObserver {
 public:
  void Run(CefRefPtr<CefBrowserHost> host, NSString* expression, void (^then)(NSDictionary* value)) {
    auto e = CefDictionaryValue::Create();
    e->SetString("expression", expression.UTF8String);
    e->SetBool("awaitPromise", true);
    e->SetBool("returnByValue", true);
    e->SetBool("userGesture", true);
    Call(host, "Runtime.evaluate", e, ^(NSDictionary* r) { then(r[@"exceptionDetails"] ? nil : r[@"result"]); });
  }
  // Any DevTools method; `then` gets its result, or nil.
  void Call(CefRefPtr<CefBrowserHost> host, const char* method, CefRefPtr<CefDictionaryValue> params, void (^then)(NSDictionary* result)) {
    asked_ = [then copy];
    const int message = host->ExecuteDevToolsMethod(0, method, params);
    if (asked_) calls_[message] = asked_;
    asked_ = nil;
  }
  void OnDevToolsMethodResult(CefRefPtr<CefBrowser>, int message, bool success, const void* result, size_t size) override {
    // Some methods (Browser's) answer before the call itself returns their number.
    void (^then)(NSDictionary*) = asked_;
    asked_ = nil;
    auto call = calls_.find(message);
    if (call != calls_.end()) { then = call->second; calls_.erase(call); }
    if (!then) return;
    NSDictionary* r = size ? [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:result length:size] options:0 error:nil] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{ then(success && [r isKindOfClass:NSDictionary.class] ? r : nil); });
  }
 private:
  std::map<int, void (^)(NSDictionary*)> calls_;
  void (^asked_)(NSDictionary*) = nil;
  IMPLEMENT_REFCOUNTING(ExtensionCalls);
};

static void EndExtensions(const std::string& id) {
  auto work = extensionWork.find(id);
  if (work == extensionWork.end()) return;
  const std::string profile = work->second.profile;
  extensionWork.erase(work);
  auto tab = tabs.find(id);
  if (tab != tabs.end() && tab->second.window) tab->second.window->Close();
  SyncExtensions(profile);  // The list may have changed meanwhile.
}

static void PickExtension(const std::string& id, CefRefPtr<CefFileDialogCallback> callback) {
  auto work = extensionWork.find(id);
  if (work == extensionWork.end() || !work->second.folders.count) return callback->Cancel();
  NSString* folder = work->second.folders.firstObject;
  [work->second.folders removeObjectAtIndex:0];
  callback->Continue({folder.UTF8String});
}

static void ExtensionsReady(const std::string& page, CefRefPtr<CefBrowser> browser) {
  const std::string id = page;  // The blocks below outlive the caller's.
  auto found = extensionWork.find(id);
  if (found == extensionWork.end() || found->second.started) return;
  found->second.started = true;
  CefRefPtr<ExtensionCalls> calls = new ExtensionCalls;
  auto host = browser->GetHost();
  found->second.listener = host->AddDevToolsMessageObserver(calls);
  NSArray* wanted = found->second.wanted;
  static NSString* const list = @"(async () => { await chrome.developerPrivate.updateProfileConfiguration({ inDeveloperMode: true });"
      "return (await chrome.developerPrivate.getExtensionsInfo({ includeDisabled: true, includeTerminated: true }))"
      ".map(x => ({ id: x.id, name: x.name, version: x.version, path: x.path || '', on: x.state === 'ENABLED' })); })()";
  calls->Run(host, list, ^(NSDictionary* value) {
    auto work = extensionWork.find(id);
    if (work == extensionWork.end()) return;
    NSArray* have = [value[@"value"] isKindOfClass:NSArray.class] ? value[@"value"] : nil;
    if (!have) { Send(@{@"event": @"extensions", @"tab": @"", @"profile": @(work->second.profile.c_str()), @"failed": @YES}); return EndExtensions(id); }
    NSMutableArray* folders = [NSMutableArray array], *on = [NSMutableArray array];
    for (NSDictionary* package in wanted) {
      NSDictionary* row = nil;
      for (NSDictionary* x in have) if ([x[@"id"] isEqual:package[@"id"]]) row = x;
      if (![row[@"path"] isEqual:package[@"path"]]) [folders addObject:package[@"path"]];
      [on addObject:package[@"id"]];
    }
    const NSUInteger loads = folders.count;
    work->second.folders = folders;
    NSData* ids = [NSJSONSerialization dataWithJSONObject:on options:0 error:nil];
    NSString* apply = [NSString stringWithFormat:@"(async () => { const on = %@;"
        "for (let i = 0; i < %lu; i++) await chrome.developerPrivate.loadUnpacked({ failQuietly: true, populateError: true });"
        "for (const x of await chrome.developerPrivate.getExtensionsInfo({ includeDisabled: true, includeTerminated: true }))"
        "  if ((x.state === 'ENABLED') !== on.includes(x.id)) await chrome.management.setEnabled(x.id, on.includes(x.id)).catch(() => {}); })()",
        [[NSString alloc] initWithData:ids encoding:NSUTF8StringEncoding], (unsigned long)loads];
    calls->Run(host, apply, ^(NSDictionary*) {
      if (!extensionWork.count(id)) return;
      calls->Run(host, list, ^(NSDictionary* after) {
        auto work = extensionWork.find(id);
        if (work == extensionWork.end()) return;
        Send(@{@"event": @"extensions", @"tab": @"", @"profile": @(work->second.profile.c_str()),
               @"installed": [after[@"value"] isKindOfClass:NSArray.class] ? after[@"value"] : @[]});
        EndExtensions(id);
      });
    });
  });
}

// Chrome asks something on a hidden page: an extension wants more than it has, a site wants to change a file. The sheet stays
// unseen while Vega asks in its place, in Chrome's words, then its No or Yes is pressed. Any other sheet shows as it is.
static NSArray* Elements(id root, NSString* role);
static void Press(id element);
static std::map<std::string, NSWindow*> asks;  // By the page in front, which Chrome hangs it on.
static NSArray* AskButtons(NSWindow* sheet) {
  NSArray* buttons = Elements(sheet, NSAccessibilityButtonRole);
  return buttons.count == 2 && Elements(sheet, @"AXHeading").count == 1 && Elements(sheet, NSAccessibilityScrollAreaRole).count == 1 ? buttons : nil;
}
static bool RelayAsk(NSWindow* sheet) {
  std::string page;
  for (auto& [id, tab] : tabs) if (tab.native && tab.native == sheet.parentWindow) page = id;
  NSArray* buttons = page.empty() || !sheet.visible ? nil : AskButtons(sheet);
  if (!buttons) return false;
  if (asks.count(page) && asks[page] == sheet) return true;
  asks[page] = sheet;
  NSMutableArray<NSString*>* lines = [NSMutableArray array];
  for (id text in Elements(sheet, NSAccessibilityStaticTextRole)) {
    NSString* line = [text accessibilityValue];  // A line with a link or bold in it is followed by its parts.
    if ([line isKindOfClass:NSString.class] && ![lines.lastObject containsString:line]) [lines addObject:line];
  }
  Send(@{@"event": @"permissions", @"tab": @(page.c_str()), @"title": [Elements(sheet, @"AXHeading")[0] accessibilityLabel] ?: @"", @"lines": lines,
         @"no": [buttons[0] accessibilityLabel] ?: @"", @"yes": [buttons[1] accessibilityLabel] ?: @""});
  return true;
}
static void Sheet(NSWindow* self, SEL command, NSWindow* sheet, void (^done)(NSModalResponse)) {
  std::string page;
  for (auto& [id, tab] : tabs) if (tab.native == self) page = id;
  if (page.empty()) return ((void (*)(NSWindow*, SEL, NSWindow*, void (^)(NSModalResponse)))sheetOriginal)(self, command, sheet, done);
  // As a child window, which stays unseen with its page: AppKit's own sheet fades in past any value it is given.
  [self addChildWindow:sheet ordered:NSWindowAbove];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
    if (sheet.visible && !RelayAsk(sheet)) { [self removeChildWindow:sheet]; sheet.alphaValue = 1; sheet.ignoresMouseEvents = NO; [sheet makeKeyAndOrderFront:nil]; }
  });
}

// An extension's pop-up, opened over a page: an ordinary hidden page of the extension that Vega shows in its popover, since
// Chrome opens its own only from its toolbar, which a page here has not. Vega's script points the pop-up's "current window"
// at the page it is for, whose Chrome window goes in for OWNER; that window also counts as the one in use, for the
// extension's background.
static void ExtensionPopup(NSDictionary* m) {
  NSString* owner = m[@"owner"];
  if (![owner isKindOfClass:NSString.class] || !tabs.count(owner.UTF8String) || !tabs[owner.UTF8String].browser) return;
  Tab& page = tabs[owner.UTF8String];
  static __weak NSWindow* active = nil;
  NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
  if (active && active != page.native) [center postNotificationName:NSWindowDidResignKeyNotification object:active];
  active = page.native;
  [center postNotificationName:NSWindowDidBecomeKeyNotification object:active];
  auto host = page.browser->GetHost();
  CefRefPtr<ExtensionCalls> calls = new ExtensionCalls;
  __block CefRefPtr<CefRegistration> listener = host->AddDevToolsMessageObserver(calls);
  calls->Call(host, "Browser.getWindowForTarget", nullptr, ^(NSDictionary* found) {
    listener = nullptr;
    if (![found[@"windowId"] isKindOfClass:NSNumber.class]) return Send(@{@"event": @"closed", @"tab": m[@"tab"]});
    NSMutableDictionary* create = [m mutableCopy];
    create[@"method"] = @"create";
    create[@"notifications"] = [m[@"notifications"] stringByReplacingOccurrencesOfString:@"OWNER" withString:[found[@"windowId"] stringValue]];
    Command(create);
  });
}

static void SyncExtensions(const std::string& profile) {
  for (auto& [id, work] : extensionWork) if (work.profile == profile) return;
  auto wanted = wantedExtensions.find(profile);
  if (wanted == wantedExtensions.end()) return;
  NSArray* packages = wanted->second;
  wantedExtensions.erase(wanted);
  const std::string id = std::string("extensions-") + NSUUID.UUID.UUIDString.UTF8String;
  extensionWork[id] = {profile, packages};
  WithProfile(@(profile.c_str()), [id, profile](CefRefPtr<CefRequestContext> context) {
    Tab fresh;
    fresh.profile = profile;
    tabs[id] = fresh;
    auto view = CefBrowserView::CreateBrowserView(new Client, "chrome://extensions/", CefBrowserSettings(), nullptr, context, new PageView);
    CefWindow::CreateTopLevelWindow(new PageWindow(id, view));
  });
  // A page that never answers does not hold the profile's later changes.
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ EndExtensions(id); });
}

static void Extensions(NSDictionary* m) {
  NSString* profile = m[@"profile"];
  if (![profile isKindOfClass:NSString.class] || !Safe(profile, IdChars) || [profile hasPrefix:@"incognito-"] || ![m[@"packages"] isKindOfClass:NSArray.class]) return;
  NSMutableArray* packages = [NSMutableArray array];
  for (NSDictionary* package in m[@"packages"])
    if ([package isKindOfClass:NSDictionary.class] && [package[@"id"] isKindOfClass:NSString.class] && Safe(package[@"id"], @"abcdefghijklmnop") &&
        [package[@"path"] isKindOfClass:NSString.class] && [package[@"path"] isAbsolutePath]) [packages addObject:package];
  wantedExtensions[profile.UTF8String] = packages;
  SyncExtensions(profile.UTF8String);
}

// MARK: - Forgetting

// A site's cookies match it and its subdomains; with no sites, every cookie goes. The last visitor to go says it's done.
class CookieForget : public CefCookieVisitor {
 public:
  CookieForget(NSArray<NSString*>* sites, std::shared_ptr<void> done) : sites_(sites), done_(std::move(done)) {}
  bool Visit(const CefCookie& cookie, int, int, bool& remove) override {
    NSString* domain = [Str(CefString(&cookie.domain)).lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"."]];
    remove = !sites_.count;
    for (NSString* site in sites_) remove = remove || [domain isEqualToString:site] || [domain hasSuffix:[@"." stringByAppendingString:site]];
    return true;
  }
 private:
  NSArray<NSString*>* sites_;
  std::shared_ptr<void> done_;  // Answers Vega as the last copy goes, once every profile was visited.
  IMPLEMENT_REFCOUNTING(CookieForget);
};

// Some of CEF's clearing calls its callback unchecked: a null one crashed the helper.
class Cleared : public CefCompletionCallback {
 public:
  void OnComplete() override {}
  IMPLEMENT_REFCOUNTING(Cleared);
};

// Profiles to delete as the helper ends, when nothing has them open: a full forget, or a deleted space.
static std::set<std::string> deleteAtExit;

// A site's storage in a profile: through an open page of it, else a hidden blank page made for that.
static void ClearStorage(const std::string& profile, CefRefPtr<CefRequestContext> context, std::vector<std::string> origins) {
  if (origins.empty()) return;
  for (auto& [id, tab] : tabs) if (tab.profile == profile && tab.browser && tab.clears.empty()) return ClearOrigins(tab.browser->GetHost(), origins);
  const std::string id = std::string("clear-") + NSUUID.UUID.UUIDString.UTF8String;
  Tab fresh;
  fresh.profile = profile;
  fresh.clears = std::move(origins);
  tabs[id] = fresh;
  auto view = CefBrowserView::CreateBrowserView(new Client, "about:blank", CefBrowserSettings(), nullptr, context, new PageView);
  CefWindow::CreateTopLevelWindow(new PageWindow(id, view));
}

// Vega forgot these sites (none: every site) in WebKit, and Chromium's copies go too, in every profile (or the one named,
// a deleted space's): cookies, and unless cookiesOnly, storage at every origin its pages opened, and on a full forget the
// cache and saved logins, the folder going at exit. Its cookies come back from WebKit as each page opens, so a site Vega
// still keeps somewhere loses nothing. Answers once cookies are gone.
static void Forget(NSDictionary* m) {
  NSMutableArray<NSString*>* sites = [NSMutableArray array];
  if ([m[@"sites"] isKindOfClass:NSArray.class])
    for (NSString* site in m[@"sites"]) if ([site isKindOfClass:NSString.class] && site.length && site.length < 256) [sites addObject:site.lowercaseString];
  NSString* only = [m[@"profile"] isKindOfClass:NSString.class] && Safe(m[@"profile"], IdChars) ? m[@"profile"] : nil;
  const bool all = [m[@"all"] boolValue] || only, cookiesOnly = [m[@"cookiesOnly"] boolValue];
  if (!all && !sites.count) return;
  if (all) [sites removeAllObjects];
  id request = m[@"id"] ?: @0;
  std::shared_ptr<void> done(nullptr, [request](void*) { Send(@{@"event": @"forgotten", @"tab": @"", @"id": request}); });
  if ([only hasPrefix:@"incognito-"]) {
    // A private window closed: its in-memory profile is let go, its cookies cleared first in case a page still holds it.
    auto found = profiles.find(only.UTF8String);
    if (found == profiles.end()) return;
    auto context = found->second.context;
    profiles.erase(found);
    if (context) context->GetCookieManager(nullptr)->VisitAllCookies(new CookieForget(@[], done));
    return;
  }
  for (NSString* entry in [NSFileManager.defaultManager contentsOfDirectoryAtPath:@(dataRoot.c_str()) error:nil]) {
    NSString* name = [entry hasPrefix:@"profile-"] ? [entry substringFromIndex:8] : nil;
    if (!name || !Safe(name, IdChars) || (only && ![name isEqualToString:only])) continue;
    const std::string key = name.UTF8String;
    std::vector<std::string> origins;
    if (!cookiesOnly) {
      if (all) deleteAtExit.insert(key);
      auto& known = Seen(key);
      for (auto it = known.begin(); it != known.end();) {
        NSString* host = [NSURL URLWithString:@(it->c_str())].host.lowercaseString;
        bool match = all;
        for (NSString* site in sites) match = match || [host isEqualToString:site] || [host hasSuffix:[@"." stringByAppendingString:site]];
        if (match) { origins.push_back(*it); it = known.erase(it); } else ++it;
      }
      SaveSeen(key);
    }
    WithProfile(name, [key, sites, all, cookiesOnly, origins, done](CefRefPtr<CefRequestContext> context) {
      context->GetCookieManager(nullptr)->VisitAllCookies(new CookieForget(sites, done));
      if (cookiesOnly) return;
      for (auto& origin : origins) ForgetGrants(context, origin);
      if (all) { context->ClearHttpCache(new Cleared); context->ClearHttpAuthCredentials(new Cleared); }
      ClearStorage(key, context, origins);
    });
  }
}

// Keys go in through DevTools input, which focuses the page itself: SendKeyEvent needs the page's window to be key,
// and a hidden one never is. Mac key code to DOM key, for the keys that edit, move or modify.
static const std::map<int, const char*> namedKeys = {
  {51, "Backspace"}, {48, "Tab"}, {36, "Enter"}, {76, "Enter"}, {53, "Escape"}, {56, "Shift"}, {60, "Shift"},
  {59, "Control"}, {62, "Control"}, {58, "Alt"}, {61, "Alt"}, {55, "Meta"}, {54, "Meta"}, {57, "CapsLock"}, {117, "Delete"}, {123, "ArrowLeft"}, {124, "ArrowRight"},
  {125, "ArrowDown"}, {126, "ArrowUp"}, {115, "Home"}, {119, "End"}, {116, "PageUp"}, {121, "PageDown"}};
// Mac key code to the DOM's `code` and, for a key that is no letter, its Windows key code: editors and games read these.
static const std::map<int, std::pair<const char*, int>> physicalKeys = {
  {0, {"KeyA", 0}}, {1, {"KeyS", 0}}, {2, {"KeyD", 0}}, {3, {"KeyF", 0}}, {4, {"KeyH", 0}}, {5, {"KeyG", 0}}, {6, {"KeyZ", 0}},
  {7, {"KeyX", 0}}, {8, {"KeyC", 0}}, {9, {"KeyV", 0}}, {11, {"KeyB", 0}}, {12, {"KeyQ", 0}}, {13, {"KeyW", 0}}, {14, {"KeyE", 0}},
  {15, {"KeyR", 0}}, {16, {"KeyY", 0}}, {17, {"KeyT", 0}}, {31, {"KeyO", 0}}, {32, {"KeyU", 0}}, {34, {"KeyI", 0}}, {35, {"KeyP", 0}},
  {37, {"KeyL", 0}}, {38, {"KeyJ", 0}}, {40, {"KeyK", 0}}, {45, {"KeyN", 0}}, {46, {"KeyM", 0}},
  {18, {"Digit1", '1'}}, {19, {"Digit2", '2'}}, {20, {"Digit3", '3'}}, {21, {"Digit4", '4'}}, {23, {"Digit5", '5'}}, {22, {"Digit6", '6'}},
  {26, {"Digit7", '7'}}, {28, {"Digit8", '8'}}, {25, {"Digit9", '9'}}, {29, {"Digit0", '0'}},
  {27, {"Minus", 189}}, {24, {"Equal", 187}}, {33, {"BracketLeft", 219}}, {30, {"BracketRight", 221}}, {42, {"Backslash", 220}},
  {41, {"Semicolon", 186}}, {39, {"Quote", 222}}, {43, {"Comma", 188}}, {47, {"Period", 190}}, {44, {"Slash", 191}},
  {50, {"Backquote", 192}}, {10, {"IntlBackslash", 226}}, {49, {"Space", 32}},
  {51, {"Backspace", 8}}, {48, {"Tab", 9}}, {36, {"Enter", 13}}, {76, {"NumpadEnter", 13}}, {53, {"Escape", 27}}, {117, {"Delete", 46}},
  {123, {"ArrowLeft", 37}}, {124, {"ArrowRight", 39}}, {125, {"ArrowDown", 40}}, {126, {"ArrowUp", 38}}, {115, {"Home", 36}},
  {119, {"End", 35}}, {116, {"PageUp", 33}}, {121, {"PageDown", 34}},
  {82, {"Numpad0", 96}}, {83, {"Numpad1", 97}}, {84, {"Numpad2", 98}}, {85, {"Numpad3", 99}}, {86, {"Numpad4", 100}}, {87, {"Numpad5", 101}},
  {88, {"Numpad6", 102}}, {89, {"Numpad7", 103}}, {91, {"Numpad8", 104}}, {92, {"Numpad9", 105}}, {67, {"NumpadMultiply", 106}},
  {69, {"NumpadAdd", 107}}, {78, {"NumpadSubtract", 109}}, {65, {"NumpadDecimal", 110}}, {75, {"NumpadDivide", 111}},
  {122, {"F1", 112}}, {120, {"F2", 113}}, {99, {"F3", 114}}, {118, {"F4", 115}}, {96, {"F5", 116}}, {97, {"F6", 117}}, {98, {"F7", 118}},
  {100, {"F8", 119}}, {101, {"F9", 120}}, {109, {"F10", 121}}, {103, {"F11", 122}}, {111, {"F12", 123}},
  {56, {"ShiftLeft", 16}}, {60, {"ShiftRight", 16}}, {59, {"ControlLeft", 17}}, {62, {"ControlRight", 17}}, {58, {"AltLeft", 18}},
  {61, {"AltRight", 18}}, {55, {"MetaLeft", 91}}, {54, {"MetaRight", 93}}, {57, {"CapsLock", 20}},
  {105, {"F13", 124}}, {107, {"F14", 125}}, {113, {"F15", 126}}, {106, {"F16", 127}}, {64, {"F17", 128}}, {79, {"F18", 129}},
  {80, {"F19", 130}}, {90, {"F20", 131}}, {81, {"NumpadEqual", 187}}, {71, {"NumLock", 144}}, {110, {"ContextMenu", 93}}};
// CEF's flags (Vega's) to DevTools': Alt 1, Ctrl 2, Meta 4, Shift 8.
static int Modifiers(int flags) {
  return (flags & EVENTFLAG_ALT_DOWN ? 1 : 0) | (flags & EVENTFLAG_CONTROL_DOWN ? 2 : 0) |
         (flags & EVENTFLAG_COMMAND_DOWN ? 4 : 0) | (flags & EVENTFLAG_SHIFT_DOWN ? 8 : 0);
}

static void Key(CefRefPtr<CefBrowserHost> host, NSDictionary* m) {
  NSString* kind = m[@"kind"], *text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
  const int code = [m[@"code"] intValue], flags = [m[@"modifiers"] intValue];
  const bool character = [kind isEqualToString:@"char"];
  const unichar first = text.length ? [text characterAtIndex:0] : 0;
  if (character && (first == 0x7F || (first < 0x20 && first != '\r'))) return;  // Backspace, Tab, Escape act as keys.
  auto e = CefDictionaryValue::Create();
  e->SetString("type", character ? "char" : [kind isEqualToString:@"up"] ? "keyUp" : "rawKeyDown");
  e->SetInt("modifiers", Modifiers(flags));
  e->SetInt("nativeVirtualKeyCode", code);
  const auto physical = physicalKeys.find(code);
  if (physical != physicalKeys.end()) e->SetString("code", physical->second.first);
  // A letter's code goes by what it types, so another layout's shortcuts work; any other key's by where it is.
  e->SetInt("windowsVirtualKeyCode", first < 128 && isalpha(first) ? toupper(first) : physical != physicalKeys.end() ? physical->second.second : 0);
  if (code >= 54 && code <= 62 && code != 57) e->SetInt("location", code == 54 || code >= 60 ? 2 : 1);  // Which of the pair.
  e->SetBool("autoRepeat", [m[@"repeats"] boolValue]);
  e->SetBool("isKeypad", (code >= 65 && code <= 92) && strncmp(physical != physicalKeys.end() ? physical->second.first : "", "Num", 3) == 0);
  const auto named = namedKeys.find(code);
  if (named != namedKeys.end()) e->SetString("key", named->second);
  else if (text.length && first < 0xF700) e->SetString("key", [[m[@"key"] description] ?: text UTF8String]);
  else if (physical != physicalKeys.end() && physical->second.second >= 112 && physical->second.second <= 131) e->SetString("key", physical->second.first);  // F1 to F20.
  if (character) { e->SetString("text", text.UTF8String); e->SetString("unmodifiedText", text.UTF8String); }
  host->ExecuteDevToolsMethod(0, "Input.dispatchKeyEvent", e);
}

// Runs `then` once every cookie Vega sent is set (or refused) in the profile.
class CookieSet : public CefSetCookieCallback {
 public:
  explicit CookieSet(std::function<void()> then) : then_(std::move(then)) {}
  ~CookieSet() override { CefPostTask(TID_UI, base::BindOnce([](std::function<void()> run) { run(); }, std::move(then_))); }  // The last callback let go.
  void OnComplete(bool) override {}
 private:
  std::function<void()> then_;
  IMPLEMENT_REFCOUNTING(CookieSet);
};
// Cookies WebKit no longer has, as Vega last shared them; one Chromium changed since stays. Then `then`.
class CookieDrop : public CefCookieVisitor {
 public:
  CookieDrop(NSArray* gone, std::function<void()> then) : gone_([NSSet setWithArray:gone]), then_(std::move(then)) {}
  ~CookieDrop() override { CefPostTask(TID_UI, base::BindOnce([](std::function<void()> run) { run(); }, std::move(then_))); }
  bool Visit(const CefCookie& c, int, int, bool& remove) override {
    NSMutableDictionary* key = [@{@"name": Str(CefString(&c.name)), @"domain": Str(CefString(&c.domain)).lowercaseString,
                                  @"path": Str(CefString(&c.path)), @"value": Str(CefString(&c.value))} mutableCopy];
    remove = [gone_ containsObject:key];
    key[@"value"] = @"";  // From before Vega last started: only the name was kept.
    remove = remove || [gone_ containsObject:key];
    return true;
  }
 private:
  NSSet* gone_;
  std::function<void()> then_;
  IMPLEMENT_REFCOUNTING(CookieDrop);
};
static void CopyCookies(CefRefPtr<CefRequestContext> context, NSArray* cookies, std::function<void()> then) {
  CefRefPtr<CookieSet> done = new CookieSet(std::move(then));
  auto manager = context->GetCookieManager(nullptr);
  if (!manager) return;
  for (NSDictionary* c in cookies) {
    if (![c isKindOfClass:NSDictionary.class]) continue;
    NSString* name = c[@"name"], *value = c[@"value"], *domain = c[@"domain"], *path = c[@"path"];
    if (![name isKindOfClass:NSString.class] || ![value isKindOfClass:NSString.class] || ![domain isKindOfClass:NSString.class] ||
        ![path isKindOfClass:NSString.class] || !domain.length) continue;
    CefCookie cookie;
    CefString(&cookie.name) = name.UTF8String;
    CefString(&cookie.value) = value.UTF8String;
    // A cookie for this host alone (no dot) takes no domain. Given one, Chromium keeps it as a second cookie beside the
    // site's own, sends both, and Google answers with its cookie error.
    if ([domain hasPrefix:@"."]) CefString(&cookie.domain) = domain.UTF8String;
    CefString(&cookie.path) = path.length ? path.UTF8String : "/";
    cookie.secure = [c[@"secure"] boolValue];
    cookie.httponly = [c[@"httpOnly"] boolValue];
    NSString* sameSite = c[@"sameSite"];
    cookie.same_site = [sameSite isEqual:@"strict"] ? CEF_COOKIE_SAME_SITE_STRICT_MODE
                     : [sameSite isEqual:@"lax"] ? CEF_COOKIE_SAME_SITE_LAX_MODE
                     : [sameSite isEqual:@"none"] ? CEF_COOKIE_SAME_SITE_NO_RESTRICTION : CEF_COOKIE_SAME_SITE_UNSPECIFIED;
    const double expires = [c[@"expires"] doubleValue];
    if (expires > 0 && std::isfinite(expires)) {
      CefTime time(expires);
      cookie.has_expires = cef_time_to_basetime(&time, &cookie.expires);
    }
    NSString* host = [domain hasPrefix:@"."] ? [domain substringFromIndex:1] : domain;
    NSString* url = [NSString stringWithFormat:@"%@://%@%@", cookie.secure ? @"https" : @"http", host, path.length ? path : @"/"];
    manager->SetCookie(url.UTF8String, cookie, done);
  }
}

// What changed in WebKit since the two last shared: `gone` first, then `cookies`, then `then`.
static void TakeCookies(CefRefPtr<CefRequestContext> context, NSDictionary* m, std::function<void()> then) {
  NSArray* cookies = [m[@"cookies"] isKindOfClass:NSArray.class] ? m[@"cookies"] : @[];
  NSArray* gone = [m[@"gone"] isKindOfClass:NSArray.class] ? m[@"gone"] : @[];
  auto copy = [context, cookies, then] { CopyCookies(context, cookies, then); };
  auto manager = context->GetCookieManager(nullptr);
  std::set<std::string> addresses;
  for (NSDictionary* c in gone)
    if ([c isKindOfClass:NSDictionary.class] && [c[@"domain"] isKindOfClass:NSString.class] && [c[@"path"] isKindOfClass:NSString.class])
      addresses.insert(CookieAddress(c[@"domain"], c[@"path"]));
  if (addresses.empty() || !manager) return copy();
  CefRefPtr<CookieDrop> drop = new CookieDrop(gone, copy);  // Goes, and then copies, with the last address.
  for (auto& address : addresses) manager->VisitUrlCookies(address, true, drop);
}

// A scroll goes to the page's own view as the Mac's event, whole (after Yab's wheel_event.h): Chromium then reads its
// phases, momentum and precise deltas as in Chrome. Neither CEF's wheel nor DevTools' scrolls a window that is not key.
// Not a hidden one: a page kept in memory for Back has its own view beside the page shown.
static NSView* FindView(NSView* view, NSString* name, bool hidden = false) {
  if (view.hidden && !hidden) return nil;
  if ([NSStringFromClass(view.class) isEqualToString:name]) return view;
  for (NSView* child in view.subviews) if (NSView* found = FindView(child, name, hidden)) return found;
  return nil;
}
// Chrome gives full screen and the pointer only to a page in focus in the key window. Its hidden window never is key, so the
// page's view alone is told so, while Vega's has the focus.
static NSWindow* __weak keyForPage = nil;
static BOOL PageWindowIsKey(NSView* self, SEL) { return self.window && self.window == keyForPage; }
static void FocusPage(Tab& tab, bool on = true) {
  NSView* page = tab.native ? FindView(tab.native.contentView.superview ?: tab.native.contentView, @"RenderWidgetHostViewCocoa") : nil;
  const SEL isKey = NSSelectorFromString(@"isKeyTrackingWindowKey");
  if (!page || ![page respondsToSelector:isKey]) return;
  static bool replaced = false;
  if (!std::exchange(replaced, true)) class_replaceMethod(page.class, isKey, (IMP)PageWindowIsKey, "B@:");
  if (on && tab.native.firstResponder != page) [tab.native makeFirstResponder:page];
  if (on == (keyForPage == tab.native)) return;
  keyForPage = on ? tab.native : nil;
  NSNotificationName name = on ? NSWindowDidBecomeKeyNotification : NSWindowDidResignKeyNotification;
  const SEL told = on ? @selector(windowDidBecomeKey:) : @selector(windowDidResignKey:);
  if ([page respondsToSelector:told]) ((void (*)(id, SEL, id))objc_msgSend)(page, told, [NSNotification notificationWithName:name object:tab.native]);
}
// DevTools input cannot say Caps Lock is on, and Remote Desktop's other computer then types small letters: with it on, a
// typed key goes to the page's own view as a Mac key press. That types its text too, so its "char" is done.
static bool CapsKey(Tab& tab, NSDictionary* m) {
  const int code = [m[@"code"] intValue], flags = [m[@"modifiers"] intValue];
  const bool up = [m[@"kind"] isEqualToString:@"up"];
  if (up && !tab.capsKeys.erase(code)) return false;  // Pressed before Caps Lock was: the page's view would drop its release.
  if ((!up && !(flags & EVENTFLAG_CAPS_LOCK_ON)) || (code >= 54 && code <= 62) ||
      flags & (EVENTFLAG_COMMAND_DOWN | EVENTFLAG_CONTROL_DOWN | EVENTFLAG_ALT_DOWN)) return false;
  NSView* page = tab.native ? FindView(tab.native.contentView.superview ?: tab.native.contentView, @"RenderWidgetHostViewCocoa") : nil;
  if (!page) return false;
  if ([m[@"kind"] isEqualToString:@"char"]) return true;
  if (!up) tab.capsKeys.insert(code);
  NSString* text = [m[@"key"] isKindOfClass:NSString.class] ? m[@"key"] : @"";
  NSEvent* event = [NSEvent keyEventWithType:up ? NSEventTypeKeyUp : NSEventTypeKeyDown location:NSZeroPoint
                               modifierFlags:(flags & EVENTFLAG_CAPS_LOCK_ON ? NSEventModifierFlagCapsLock : 0) | (flags & EVENTFLAG_SHIFT_DOWN ? NSEventModifierFlagShift : 0)
                                   timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:tab.native.windowNumber context:nil
                                  characters:text charactersIgnoringModifiers:text isARepeat:[m[@"repeats"] boolValue] keyCode:code];
  if (event) up ? [page keyUp:event] : [page keyDown:event];
  return true;
}
static void Wheel(Tab& tab, NSDictionary* m) {
  NSData* data = [m[@"event"] isKindOfClass:NSString.class] ? [[NSData alloc] initWithBase64EncodedString:m[@"event"] options:0] : nil;
  NSView* view = tab.native ? FindView(tab.native.contentView.superview ?: tab.native.contentView, @"RenderWidgetHostViewCocoa") : nil;
  if (!view) return;
  NSEvent* event = PlacedEvent(data, tab.native, NSMakePoint([m[@"x"] doubleValue], tab.native.contentView.bounds.size.height - tab.bars - [m[@"y"] doubleValue]));
  if (!event) return;
  if (event.type == NSEventTypeScrollWheel) [view scrollWheel:event];
  else if (event.type == NSEventTypeMagnify) [view magnifyWithEvent:event];  // A pinch, and a two-finger double tap.
  else if (event.type == NSEventTypeSmartMagnify) [view smartMagnifyWithEvent:event];
}

// Vega's answer on a download: the file to write (an absolute path it chose), or cancel, pause or resume.
static void Download(NSDictionary* m) {
  if (![m[@"download"] isKindOfClass:NSNumber.class]) return;
  const uint32_t download = [m[@"download"] unsignedIntValue];
  NSString* action = m[@"action"], *path = m[@"path"];
  if ([action isEqualToString:@"save"]) {
    auto save = Take(saving, download);
    const bool usable = [path isKindOfClass:NSString.class] && path.isAbsolutePath && ![path.pathComponents containsObject:@".."];
    if (save && usable) return save->Continue(path.UTF8String, false);
    action = @"cancel";  // A callback dropped unanswered cancels too, but only once Chromium lets it go.
  }
  saving.erase(download);
  auto control = downloading.find(download);
  if (control == downloading.end()) return;
  if ([action isEqualToString:@"cancel"]) control->second->Cancel();
  else if ([action isEqualToString:@"pause"]) control->second->Pause();
  else if ([action isEqualToString:@"resume"]) control->second->Resume();
}

static void Front(NSWindow* self, SEL command, id sender) {
  ((void (*)(NSWindow*, SEL, id))frontOriginal)(self, command, sender);
  if (![NSApp.windows indexesOfObjectsPassingTest:^BOOL(NSWindow* w, NSUInteger, BOOL*) { return IsPicture(w); }].count) return;
  for (auto& [id, tab] : tabs) if (tab.native == self && !tab.shown) Send(@{@"event": @"front", @"tab": @(id.c_str())});
}

// MARK: - Screen sharing

// Chrome's share dialog is attached to its hidden page, so never seen (UnderHiddenPage). Vega asks what to share, then the
// dialog is worked through its accessibility elements, found by role and order, as their words follow the Mac's language:
// its Tab page lists tabs, its Window and Entire Screen pages have one button, which opens macOS's picker.
// shortcut: tied to the dialog's layout in CEF 158; anything else found cancels the share. Check on each CEF update.
static __weak NSWindow* shareDialog = nil;

static void Elements(id root, NSString* role, NSMutableArray* found, int depth = 0) {
  if (!root || depth > 60) return;
  if ([root respondsToSelector:@selector(accessibilityRole)] && [[root accessibilityRole] isEqual:role]) [found addObject:root];
  if ([root respondsToSelector:@selector(accessibilityChildren)] && ![[root accessibilityRole] isEqual:@"AXWebArea"])  // Never the page's own.
    for (id child in [root accessibilityChildren]) Elements(child, role, found, depth + 1);
}
static NSArray* Elements(id root, NSString* role) {
  NSMutableArray* found = [NSMutableArray array];
  Elements(root, role, found);
  return found;
}
static void Press(id element) { if ([element respondsToSelector:@selector(accessibilityPerformPress)]) [element accessibilityPerformPress]; }

// The button in the dialog's page ("Choose a window"), and the two under it: Cancel, then Share.
static id ShareChooser(NSWindow* dialog) { return Elements(Elements(dialog, NSAccessibilityScrollAreaRole).firstObject, NSAccessibilityButtonRole).firstObject; }
static NSArray* ShareAnswers(NSWindow* dialog) {
  NSMutableArray* buttons = [Elements(dialog, NSAccessibilityButtonRole) mutableCopy];
  if (id chooser = ShareChooser(dialog)) [buttons removeObject:chooser];
  return buttons.count == 2 ? buttons : nil;
}
// Again until it is gone: a dialog just opened takes no press yet.
static void EndShare(NSWindow* dialog, int tries = 10) {
  if (dialog == shareDialog) shareDialog = nil;
  if (!dialog.visible) return;
  if (NSArray* answers = ShareAnswers(dialog)) Press(answers[0]); else [dialog close];
  if (tries) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ EndShare(dialog, tries - 1); });
}
// Runs `step` every 0.1 s until it is done; after `tries` the share is cancelled.
static void ShareStep(NSWindow* dialog, int tries, BOOL (^step)()) {
  if (!dialog.visible || step()) return;
  if (!tries) return EndShare(dialog);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ ShareStep(dialog, tries - 1, step); });
}

// The one share going on: the page it goes to, and the tab it shows ("" for a window or screen).
static struct { std::string tab, source; bool on = false, canSwitch = false, checked = false, stopping = false; int quiet = 0, wrong = 0; } sharing;

// A tab shared to a page gets Chromium's own bar in each of its profile's tabs. In it, beside its words: Share this tab
// instead, when that tab may be, then Stop.
static NSArray* TabBar(const Tab& tab) {
  for (id group in [Elements(tab.native, NSAccessibilityGroupRole) reverseObjectEnumerator]) {
    NSArray* parts = [group accessibilityChildren];
    if (parts.count < 2 || ![[parts[0] accessibilityRole] isEqual:NSAccessibilityGroupRole]) continue;
    NSArray* buttons = [parts subarrayWithRange:NSMakeRange(1, parts.count - 1)];
    if ([buttons indexOfObjectPassingTest:^BOOL(id b, NSUInteger, BOOL*) { return ![[b accessibilityRole] isEqual:NSAccessibilityButtonRole]; }] == NSNotFound) return buttons;
  }
  return nil;
}
// A window or screen gets a floating bar, with Stop and a Hide link. Vega's sidebar shows the share, so it stays unseen.
static NSArray* FloatingStops() {
  NSMutableArray* stops = [NSMutableArray array];
  for (NSWindow* window in NSApp.windows) {
    if (!window.visible || window.parentWindow || ![NSStringFromClass(window.class) isEqualToString:@"NativeWidgetMacNSWindow"]) continue;
    NSArray* buttons = Elements(window, NSAccessibilityButtonRole);
    if (buttons.count != 1 || Elements(window, NSAccessibilityLinkRole).count != 1) continue;
    window.alphaValue = 0;
    window.ignoresMouseEvents = YES;
    [stops addObject:buttons[0]];
  }
  return stops;
}
static void StopShare() {
  sharing.stopping = true;  // Until none is left: a page can hold more than one.
  for (id stop in FloatingStops()) Press(stop);
  auto found = tabs.find(sharing.tab);
  if (!sharing.source.empty() && found != tabs.end()) Press(TabBar(found->second).lastObject);
}

// MARK: - Drag and drop. Chrome's own Mac code does both ends; Vega's view, the one under the pointer, runs the drag.

// Also while it rests, else Rest could never show it again.
static NSView* ContentsView(Tab& tab) {
  return tab.native ? FindView(tab.native.contentView.superview ?: tab.native.contentView, @"WebContentsViewCocoa", true) : nil;
}
static NSPasteboard* DragBoard() { return [NSPasteboard pasteboardWithName:[NSString stringWithFormat:@"vega-chromium-drag-%d", getpid()]]; }

// What WebContentsViewCocoa asks of a drag over it.
@interface VegaDrag : NSObject
@property NSPoint draggingLocation;
@property NSPasteboard* draggingPasteboard;
@property NSDragOperation draggingSourceOperationMask;
@end
@implementation VegaDrag
@end

// A page starts a drag: from its hidden window it would show nothing, so its data and picture go to Vega, which starts it.
static NSDraggingSession* BeginDrag(NSView* self, SEL command, NSArray<NSDraggingItem*>* items, NSEvent* event, id<NSDraggingSource> source) {
  for (auto& [id, tab] : tabs) {
    if (!tab.native || tab.native != self.window) continue;
    NSMutableArray* writers = [NSMutableArray array];
    for (NSDraggingItem* item in items) [writers addObject:item.item];
    [DragBoard() clearContents];
    [DragBoard() writeObjects:writers];
    const NSRect frame = items.firstObject.draggingFrame;
    const NSPoint pointer = [self convertPoint:event.locationInWindow fromView:nil];
    NSImage* image = items.firstObject.imageComponents.firstObject.contents;
    NSData* picture = [image isKindOfClass:NSImage.class] ? image.TIFFRepresentation : nil;
    tab.pressed = 0;  // The drag takes the button's release.
    Send(@{@"event": @"drag", @"tab": @(id.c_str()), @"board": DragBoard().name, @"picture": [picture base64EncodedStringWithOptions:0] ?: @"",
           @"x": @(frame.origin.x - pointer.x), @"y": @(frame.origin.y - pointer.y), @"width": @(frame.size.width), @"height": @(frame.size.height),
           @"operations": @([source draggingSession:(NSDraggingSession* _Nonnull)nil sourceOperationMaskForDraggingContext:NSDraggingContextOutsideApplication])});
    return nil;
  }
  struct objc_super above = {self, NSView.class};
  return ((NSDraggingSession* (*)(struct objc_super*, SEL, NSArray*, NSEvent*, id))objc_msgSendSuper)(&above, command, items, event, source);
}
static void SendDragsToVega() {
  Class page = NSClassFromString(@"WebContentsViewCocoa");
  const SEL begin = @selector(beginDraggingSessionWithItems:event:source:);
  if (page) class_addMethod(page, begin, (IMP)BeginDrag, method_getTypeEncoding(class_getInstanceMethod(NSView.class, begin)));
}
// A drag over Vega's view, or its own ended.
static void Drag(const std::string& tabID, Tab& tab, NSDictionary* m) {
  NSView* page = ContentsView(tab);
  NSString* phase = m[@"phase"];
  const NSPoint point = NSMakePoint([m[@"x"] doubleValue], [m[@"y"] doubleValue]);
  if (!page || ![phase isKindOfClass:NSString.class] || !std::isfinite(point.x) || !std::isfinite(point.y)) return;
  if ([phase isEqualToString:@"end"]) {
    // Chromium stops itself at an end without its begin; said together, a tab closed during a drag leaves none open.
    [(id<NSDraggingSource>)page draggingSession:(NSDraggingSession* _Nonnull)nil willBeginAtPoint:point];
    [(id<NSDraggingSource>)page draggingSession:(NSDraggingSession* _Nonnull)nil endedAtPoint:point operation:[m[@"operations"] unsignedIntegerValue]];
    [DragBoard() clearContents];
    return;
  }
  VegaDrag* drag = [VegaDrag new];
  drag.draggingLocation = [page convertPoint:NSMakePoint(point.x, page.isFlipped ? point.y : page.bounds.size.height - point.y) toView:nil];
  drag.draggingPasteboard = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];
  drag.draggingSourceOperationMask = [m[@"operations"] unsignedIntegerValue];
  id<NSDraggingInfo> info = (id<NSDraggingInfo>)drag;
  if ([phase isEqualToString:@"leave"]) [page draggingExited:info];
  else if ([phase isEqualToString:@"drop"]) [page performDragOperation:info];
  else Send(@{@"event": @"dragAnswer", @"tab": @(tabID.c_str()),
              @"operation": @([phase isEqualToString:@"enter"] ? [page draggingEntered:info] : [page draggingUpdated:info])});
}

// A page out of sight rests as a background tab does in Chrome, whose own view is hidden for it; not while it is shared.
static void Rest(const std::string& id, Tab& tab) {
  NSView* page = ContentsView(tab);
  page.hidden = !tab.shown && id != sharing.source;
}
// The page keeps Vega's size under Chromium's bars, and Vega shows only what is under them.
static void Fit(const std::string& id, Tab& tab) {
  NSView* page = ContentsView(tab);
  if (!page || !tab.window) return;
  const int bars = (int)std::lround(tab.native.contentView.frame.size.height - page.frame.size.height);
  if (bars < 0 || bars > 400 || bars == tab.bars) return;
  tab.bars = bars;
  tab.window->SetSize(CefSize(tab.width, tab.height + bars));
  Send(@{@"event": @"bars", @"tab": @(id.c_str()), @"height": @(bars)});
}
static void SendSharing() {
  Send(@{@"event": @"sharing", @"tab": @(sharing.tab.c_str()), @"source": @(sharing.source.c_str()), @"canSwitch": @(sharing.canSwitch)});
}
// While a share is on: which tab Chromium says it shows, whether it may change, and when it has ended.
static void WatchShare() {
  if (!sharing.on) return;
  bool alive = FloatingStops().count > 0, canSwitch = false;
  std::string source;
  auto to = tabs.find(sharing.tab);
  if (!sharing.source.empty() && to != tabs.end()) for (auto& [id, tab] : tabs) {
    Fit(id, tab);
    Rest(id, tab);  // A bar coming or going shows its page again.
    if (tab.profile != to->second.profile) continue;
    NSArray* bar = TabBar(tab);
    alive = alive || bar;
    if (bar.count == 2) canSwitch = true;
    else if (bar.count == 1 && id != sharing.tab) source = id;
  }
  sharing.quiet = alive ? 0 : sharing.quiet + 1;
  if (sharing.quiet > 10) {  // Two seconds: the bars come a moment after the share starts.
    const std::string tab = sharing.tab;
    sharing = {};
    for (auto& [id, t] : tabs) { Rest(id, t); Fit(id, t); }
    return Send(@{@"event": @"shareEnded", @"tab": @(tab.c_str())});
  }
  const bool other = canSwitch && !source.empty() && source != sharing.source;
  if (other && !sharing.checked) {
    // Not the tab asked for. An earlier share's bar can say so for a moment; longer, and it stops.
    if (++sharing.wrong > 5) StopShare();
  } else if (canSwitch) {
    sharing.checked = true;
    const std::string before = sharing.source;
    const bool news = other || !sharing.canSwitch;
    sharing.canSwitch = true;
    if (other) { sharing.source = source; if (tabs.count(before)) Rest(before, tabs[before]); Rest(source, tabs[source]); }
    if (news) SendSharing();
  }
  if (sharing.stopping) StopShare();
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (sharing.quiet ? 50 : 200) * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ WatchShare(); });
}
static void Sharing(const std::string& tab, const std::string& source) {
  if (sharing.on && sharing.tab != tab) StopShare();  // One page at a time.
  const bool watched = sharing.on;
  const std::string before = sharing.source;
  sharing = {tab, source, true};
  for (auto& id : {before, source}) if (tabs.count(id)) Rest(id, tabs[id]);
  SendSharing();
  if (!watched) WatchShare();
}
// "Share this tab instead", from Vega's sidebar.
static void ShareInstead(Tab& tab) {
  NSArray* bar = TabBar(tab);
  if (!sharing.on || sharing.source.empty() || bar.count != 2) return;
  Press(bar[0]);  // WatchShare then finds it there.
}

// Chromium opens macOS's picker and waits for its pick. Vega has its own picker: macOS's stays shut, and Chromium hears
// Vega's pick as if macOS's had made it.
static NSHashTable* pickListeners;
static void (^onPicker)();
static void AddPickListener(id, SEL, id listener) { [pickListeners addObject:listener]; }
static void RemovePickListener(id, SEL, id listener) { [pickListeners removeObject:listener]; }
static void OpenPicker(id, SEL) {
  void (^pick)() = onPicker;
  onPicker = nil;
  if (pick) pick();
}
static void TakeOverPicker() {
  if (@available(macOS 14.0, *)) {
    pickListeners = [NSHashTable weakObjectsHashTable];
    Class picker = SCContentSharingPicker.class;
    auto set = [&](SEL name, IMP code) { method_setImplementation(class_getInstanceMethod(picker, name), code); };
    set(@selector(addObserver:), (IMP)AddPickListener);
    set(@selector(removeObserver:), (IMP)RemovePickListener);
    for (SEL name : {@selector(present), @selector(presentPickerUsingContentStyle:), @selector(presentPickerForStream:), @selector(presentPickerForStream:usingContentStyle:)}) set(name, (IMP)OpenPicker);
  }
}
// Chromium's answer to the open picker: the window or screen with this id, or nothing if it is gone.
API_AVAILABLE(macos(14.0)) static void Pick(std::string tab, NSWindow* dialog, bool screen, uint32_t source) {
  [SCShareableContent getShareableContentExcludingDesktopWindows:YES onScreenWindowsOnly:NO completionHandler:^(SCShareableContent* content, NSError*) {
    dispatch_async(dispatch_get_main_queue(), ^{
      SCContentFilter* filter = nil;
      if (screen) { for (SCDisplay* d in content.displays) if (d.displayID == source) filter = [[SCContentFilter alloc] initWithDisplay:d excludingWindows:@[]]; }
      else for (SCWindow* w in content.windows) if (w.windowID == source) filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:w];
      if (!filter || dialog != shareDialog) {
        // Chromium holds its dialog open until the picker answers.
        for (id<SCContentSharingPickerObserver> listener in pickListeners.allObjects) [listener contentSharingPicker:SCContentSharingPicker.sharedPicker didCancelForStream:nil];
        return EndShare(dialog);
      }
      shareDialog = nil;
      for (id<SCContentSharingPickerObserver> listener in pickListeners.allObjects)
        [listener contentSharingPicker:SCContentSharingPicker.sharedPicker didUpdateWithFilter:filter forStream:nil];
      Sharing(tab, "");
      // Chrome may close its dialog on the pick by itself; else Share works once it has the pick.
      ShareStep(dialog, 30, ^BOOL {
        id share = ShareAnswers(dialog)[1];
        if (![share isAccessibilityEnabled]) return NO;
        Press(share);
        return YES;
      });
    });
  }];
}

static NSWindow* ShareDialog(const Tab& tab) {
  for (NSWindow* child in tab.native.childWindows) if (child.visible && Elements(child, NSAccessibilityTabGroupRole).count) return child;
  return nil;
}
// Vega asks once Chrome's dialog is there: Chromium refuses some requests itself (no click, a page out of sight).
static void AskShare(std::string id, NSString* origin, bool audio, int tries) {
  auto found = tabs.find(id);
  if (found == tabs.end() || !tries) return;
  if (ShareDialog(found->second)) {
    const bool call = [NSApp.windows indexesOfObjectsPassingTest:^BOOL(NSWindow* w, NSUInteger, BOOL*) { return IsPicture(w); }].count > 0;
    return Send(@{@"event": @"share", @"tab": @(id.c_str()), @"origin": origin, @"audio": @(audio), @"call": @(call)});
  }
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ AskShare(id, origin, audio, tries - 1); });
}

static void ShareSound(NSWindow* dialog, bool audio) {
  id sound = Elements(dialog, NSAccessibilityCheckBoxRole).firstObject;
  if (sound && [[sound accessibilityValue] boolValue] != audio) Press(sound);
}
// A tab, found in the dialog's list by a title it wears only until it is picked: its own can be any other tab's too.
static void ShareTab(std::string to, Tab& tab, NSWindow* dialog, std::string source, bool audio) {
  auto chosen = tabs.find(source);
  if (chosen == tabs.end() || source == to || !chosen->second.browser || chosen->second.profile != tab.profile) return EndShare(dialog);
  // Chromium puts its bars, which can change the tab, only on its last used profile's tabs.
  auto profile = CefValue::Create();
  profile->SetString([@(tab.profile.c_str()) hasPrefix:@"incognito-"] ? "Default" : "profile-" + tab.profile);
  CefString error;
  CefPreferenceManager::GetGlobalPreferenceManager()->SetPreference("profile.last_used", profile, error);
  NSString* mark = [ShareMark stringByAppendingString:NSUUID.UUID.UUIDString];
  auto e = CefDictionaryValue::Create();
  e->SetString("expression", [NSString stringWithFormat:@"(t => { document.title = '%@'; setTimeout(() => { if (document.title === '%@') document.title = t }, 3000) })(document.title)", mark, mark].UTF8String);
  chosen->second.browser->GetHost()->ExecuteDevToolsMethod(0, "Runtime.evaluate", e);
  ShareStep(dialog, 28, ^BOOL {
    for (id row in Elements(dialog, NSAccessibilityRowRole)) {
      if (![[row accessibilityLabel] containsString:mark]) continue;
      // Pressed, never focused: the list picks its first row when it gets focus.
      if (![row isAccessibilitySelected]) { Press(row); return NO; }
      id share = ShareAnswers(dialog)[1];
      if (![share isAccessibilityEnabled]) return NO;
      ShareSound(dialog, audio);
      Press(share);
      Sharing(to, source);
      return YES;
    }
    return NO;
  });
}

// Vega's answer: a tab, a window, a screen, or nothing, and whether its sound goes too.
static void Share(std::string to, Tab& tab, NSDictionary* m) {
  NSWindow* dialog = ShareDialog(tab);
  if (!dialog) return;
  NSString* what = m[@"what"];
  const bool audio = [m[@"audio"] boolValue];
  const int page = [what isEqual:@"window"] ? 1 : [what isEqual:@"screen"] ? 2 : 0;
  NSArray* pages = Elements(dialog, NSAccessibilityRadioButtonRole);
  if (pages.count != 3 || !(page || [what isEqual:@"tab"])) return EndShare(dialog);
  Press(pages[page]);
  if (!page) return ShareTab(to, tab, dialog, [m[@"source"] isKindOfClass:NSString.class] ? [m[@"source"] UTF8String] : "", audio);
  if (@available(macOS 14.0, *)) {
    const uint32_t source = [m[@"source"] isKindOfClass:NSNumber.class] ? [m[@"source"] unsignedIntValue] : 0;
    onPicker = ^{ Pick(to, dialog, page == 2, source); };
  }
  ShareStep(dialog, 30, ^BOOL {
    id chooser = ShareChooser(dialog);
    if (!chooser) return NO;
    ShareSound(dialog, audio);
    shareDialog = dialog;
    Press(chooser);
    return YES;
  });
}

static void Command(NSDictionary* m) {
  NSString* method = m[@"method"], *tab = m[@"tab"];
  if ([method isEqualToString:@"download"]) return Download(m);
  if ([method isEqualToString:@"forget"]) return Forget(m);
  if ([method isEqualToString:@"extensions"]) return Extensions(m);
  if ([method isEqualToString:@"appearance"]) {
    NSString* name = m[@"name"];
    NSApp.appearance = [name isKindOfClass:NSString.class] && name.length ? [NSAppearance appearanceNamed:name] : nil;
    return;
  }
  if (![method isKindOfClass:NSString.class] || ![tab isKindOfClass:NSString.class] || !Safe(tab, IdChars)) return;
  const std::string id = tab.UTF8String;
  auto t = tabs.find(id);
  NSString* url = [m[@"url"] isKindOfClass:NSString.class] ? m[@"url"] : nil;
  const int width = [m[@"width"] intValue], height = [m[@"height"] intValue];

  if ([method isEqualToString:@"create"]) {
    NSString* profile = m[@"profile"];
    if (t != tabs.end() || !url || !(Web(url) || [url hasPrefix:@"chrome-extension://"]) || ![profile isKindOfClass:NSString.class] || !Safe(profile, IdChars)) return;
    Tab fresh;
    if (width > 0 && height > 0) { fresh.width = width; fresh.height = height; }
    if ([m[@"passwords"] isKindOfClass:NSString.class]) fresh.passwords = [m[@"passwords"] UTF8String];
    if ([m[@"notifications"] isKindOfClass:NSString.class]) fresh.notifications = [m[@"notifications"] UTF8String];
    fresh.profile = profile.UTF8String;
    fresh.blocking = [m[@"blocking"] boolValue];
    if ([m[@"scriptlets"] isKindOfClass:NSString.class]) { std::lock_guard<std::mutex> lock(blockerLock); scriptletFile = [m[@"scriptlets"] UTF8String]; }
    if ([m[@"blocker"] isKindOfClass:NSString.class]) fresh.blocker = [m[@"blocker"] UTF8String];
    TakeRules(fresh, m);
    tabs[id] = fresh;
    const std::string address = url.UTF8String;
    WithProfile(profile, [id, address, m](CefRefPtr<CefRequestContext> context) {
      WarnBeforeHTTP(context, m);
      // The page opens once WebKit's sign-ins are in, so it starts signed in where Vega's WebKit pages are.
      TakeCookies(context, m, [id, address, context] {
        if (!tabs.count(id)) return;  // Closed while its profile loaded.
        CefBrowserSettings settings;
        settings.background_color = 0xffffffff;
        if (address != "about:blank") tabs[id].first = address;
        ReadCookies(id, context, address, @"first");
        auto view = CefBrowserView::CreateBrowserView(new Client, "about:blank", settings, nullptr, context, new PageView);
        CefWindow::CreateTopLevelWindow(new PageWindow(id, view));
      });
    });
    return;
  }
  if ([method isEqualToString:@"extensionPopup"] && [m[@"notifications"] isKindOfClass:NSString.class]) return ExtensionPopup(m);
  if (t == tabs.end()) return;
  const bool sized = width > 0 && height > 0 && width < 20000 && height < 20000;
  // A size sent while the page's profile loads is the size its window opens at.
  if (!t->second.browser) { if ([method isEqualToString:@"resize"] && sized) { t->second.width = width; t->second.height = height; } return; }
  auto browser = t->second.browser;
  auto host = browser->GetHost();
  if ([method isEqualToString:@"navigate"] && url && Web(url)) {
    TakeRules(t->second, m);
    t->second.fresh = [m[@"fresh"] boolValue] ? url.UTF8String : "";
    if (!t->second.first.empty()) t->second.first = url.UTF8String; else browser->GetMainFrame()->LoadURL(url.UTF8String);
  }
  else if ([method isEqualToString:@"back"]) browser->GoBack();
  else if ([method isEqualToString:@"forward"]) browser->GoForward();
  else if ([method isEqualToString:@"historyPage"] && [m[@"id"] isKindOfClass:NSNumber.class]) {
    auto e = CefDictionaryValue::Create();
    e->SetInt("entryId", [m[@"id"] intValue]);
    host->ExecuteDevToolsMethod(0, "Page.navigateToHistoryEntry", e);
  }
  else if ([method isEqualToString:@"reload"]) browser->Reload();
  else if ([method isEqualToString:@"stop"]) browser->StopLoad();
  else if ([method isEqualToString:@"cookies"]) TakeCookies(host->GetRequestContext(), m, [id, browser] {
    if (tabs.count(id)) ReadCookies(id, browser->GetHost()->GetRequestContext(), browser->GetMainFrame()->GetURL().ToString(), @"asked"); });
  else if ([method isEqualToString:@"shown"]) {
    t->second.shown = [m[@"on"] boolValue];
    Rest(id, t->second);
  }
  else if ([method isEqualToString:@"permissions"]) {
    auto ask = asks.find(id);
    if (ask == asks.end()) return;
    NSWindow* sheet = ask->second;
    asks.erase(ask);
    if (NSArray* buttons = sheet.visible ? AskButtons(sheet) : nil) Press(buttons[[m[@"allow"] boolValue] ? 1 : 0]);
  }
  else if ([method isEqualToString:@"close"]) {
    if (t->second.downloads.empty()) return t->second.window->Close();
    t->second.closing = true;
    browser->GetMainFrame()->LoadURL("about:blank");
  }
  else if ([method isEqualToString:@"resize"] && sized) {
    t->second.width = width; t->second.height = height;
    t->second.window->SetSize(CefSize(width, height + t->second.bars));
  } else if ([method isEqualToString:@"focus"]) {
    // Its window is hidden and never key, so Chromium would drop keys: the page is told it has focus while Vega's view does.
    const bool on = [m[@"on"] boolValue];
    CefRefPtr<CefDictionaryValue> focus = CefDictionaryValue::Create();
    focus->SetBool("enabled", on);
    host->ExecuteDevToolsMethod(0, "Emulation.setFocusEmulationEnabled", focus);
    host->SetFocus(on);
    FocusPage(t->second, on);
  }
  else if ([method isEqualToString:@"exitFullscreen"]) host->ExitFullscreen(true);
  else if ([method isEqualToString:@"unlockPointer"]) host->ExecuteDevToolsMethod(0, "Runtime.evaluate", [] {
    auto e = CefDictionaryValue::Create(); e->SetString("expression", "document.exitPointerLock()"); return e; }());
  else if ([method isEqualToString:@"location"]) {
    // Where the Mac is, as macOS told Vega; none: it would not.
    auto e = CefDictionaryValue::Create();
    if ([m[@"latitude"] isKindOfClass:NSNumber.class] && [m[@"longitude"] isKindOfClass:NSNumber.class])
      for (NSString* key in @[@"latitude", @"longitude", @"accuracy"]) e->SetDouble(key.UTF8String, [m[key] doubleValue]);
    host->ExecuteDevToolsMethod(0, "Emulation.setGeolocationOverride", e);
  }
  else if ([method isEqualToString:@"grant"]) {
    auto prompt = prompts.find([m[@"prompt"] unsignedLongLongValue]);
    if (prompt == prompts.end() || prompt->second.first != id) return;
    auto answer = prompt->second.second;
    prompts.erase(prompt);
    answer->Continue([m[@"allow"] boolValue] ? CEF_PERMISSION_RESULT_ACCEPT : CEF_PERMISSION_RESULT_DISMISS);
    // Asked again next time: the place is given afresh each time, by Vega.
    if ([m[@"once"] boolValue]) {
      const std::string url = browser->GetMainFrame()->GetURL().ToString();
      auto context = host->GetRequestContext();
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        context->SetContentSetting(url, url, CEF_CONTENT_SETTING_TYPE_GEOLOCATION, CEF_CONTENT_SETTING_VALUE_DEFAULT); });
    }
  }
  else if ([method isEqualToString:@"mouse"]) {
    // Through DevTools' input, as keys go (Yab's route): CEF's click reached the page's handlers but never followed a link.
    NSString* kind = m[@"kind"];
    if ([kind isEqualToString:@"wheel"]) { Wheel(t->second, m); return; }
    WatchPointerLock();
    NSData* held = t->second.pointerLocked && [m[@"event"] isKindOfClass:NSString.class] ? [[NSData alloc] initWithBase64EncodedString:m[@"event"] options:0] : nil;
    if (held) {
      NSView* page = FindView(t->second.native.contentView.superview ?: t->second.native.contentView, @"RenderWidgetHostViewCocoa");
      NSEvent* event = page ? PlacedEvent(held, t->second.native, InWindow(page, t->second.pointer)) : nil;
      if (event) HandOver(page, event);
      return;
    }
    if (![kind isEqualToString:@"leave"]) t->second.pointer = NSMakePoint([m[@"x"] doubleValue], [m[@"y"] doubleValue]);
    const bool down = [kind isEqualToString:@"down"], up = [kind isEqualToString:@"up"];
    if (!down && !up && ![kind isEqualToString:@"move"]) return;  // A leave needs nothing: the next move says where.
    const int button = [m[@"button"] intValue];  // CEF's: left 0, middle 1, right 2; then a mouse's Back 3 and Forward 4.
    if (button < 0 || button > 4) return;
    static const char* const names[] = {"left", "middle", "right", "back", "forward"};
    static const int masks[] = {1, 4, 2, 8, 16};
    const int mask = masks[button];
    if (down) { t->second.option = [m[@"modifiers"] intValue] & EVENTFLAG_ALT_DOWN; t->second.pressed |= mask; host->SetFocus(true); FocusPage(t->second); CancelMenu(id); }
    auto e = CefDictionaryValue::Create();
    e->SetString("type", down ? "mousePressed" : up ? "mouseReleased" : "mouseMoved");
    // Vega sends view points; DevTools wants the page's CSS pixels, which zoom scales.
    const double zoom = std::pow(1.2, host->GetZoomLevel());
    e->SetDouble("x", [m[@"x"] doubleValue] / zoom);
    e->SetDouble("y", [m[@"y"] doubleValue] / zoom);
    e->SetString("button", !down && !up ? (t->second.pressed & 1 ? "left" : t->second.pressed & 2 ? "right" : t->second.pressed & 4 ? "middle" : "none")
                                         : names[button]);
    e->SetInt("buttons", t->second.pressed);
    e->SetInt("clickCount", down || up ? MAX(1, [m[@"clicks"] intValue]) : 0);
    e->SetInt("modifiers", Modifiers([m[@"modifiers"] intValue]));
    if (up) t->second.pressed &= ~mask;
    host->ExecuteDevToolsMethod(0, "Input.dispatchMouseEvent", e);
  } else if ([method isEqualToString:@"key"]) { if (!CapsKey(t->second, m)) Key(host, m); }
  else if ([method isEqualToString:@"text"] || [method isEqualToString:@"compose"]) {
    // Typed text and an input method's composition (Chinese, Japanese, dead keys) through DevTools input, as keys go.
    NSString* text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
    auto e = CefDictionaryValue::Create();
    e->SetString("text", text.UTF8String);
    if ([method isEqualToString:@"text"]) { host->ExecuteDevToolsMethod(0, "Input.insertText", e); return; }
    e->SetInt("selectionStart", [m[@"start"] intValue]);
    e->SetInt("selectionEnd", [m[@"end"] intValue]);
    host->ExecuteDevToolsMethod(0, "Input.imeSetComposition", e);
  } else if ([method isEqualToString:@"passwordReply"]) {
    // Vega's answer, back to the world that asked; JSON is a JavaScript value as it stands.
    NSData* value = [NSJSONSerialization dataWithJSONObject:@[m[@"value"] ?: NSNull.null] options:0 error:nil];
    if (!value || ![m[@"id"] isKindOfClass:NSNumber.class] || ![m[@"context"] isKindOfClass:NSNumber.class]) return;
    NSString* list = [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding];
    auto e = CefDictionaryValue::Create();
    e->SetString("expression", [NSString stringWithFormat:@"__vegaPasswordsReply(%lld, %@[0])", [m[@"id"] longLongValue], list].UTF8String);
    e->SetInt("contextId", [m[@"context"] intValue]);
    host->ExecuteDevToolsMethod(0, "Runtime.evaluate", e);
  } else if ([method isEqualToString:@"answerLoad"]) {
    if (auto relay = relays.find(id); relay != relays.end()) relay->second->Answer(t->second, m);
  } else if ([method isEqualToString:@"notifyReply"] || [method isEqualToString:@"pageScript"]) {
    // Vega's answer to the notification script, or its news (a click, a changed answer), in the main frame's page world.
    NSString* expression = m[@"expression"];
    if ([method isEqualToString:@"notifyReply"]) {
      NSData* value = [NSJSONSerialization dataWithJSONObject:@[m[@"value"] ?: NSNull.null] options:0 error:nil];
      if (!value || ![m[@"id"] isKindOfClass:NSNumber.class]) return;
      expression = [NSString stringWithFormat:@"window.__vegaNotifyReply && __vegaNotifyReply(%lld, %@[0])", [m[@"id"] longLongValue],
                    [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding]];
    }
    if (![expression isKindOfClass:NSString.class]) return;
    if ([m[@"frames"] isEqual:@YES]) {
      std::vector<CefString> frames;
      browser->GetFrameIdentifiers(frames);
      for (auto& frame : frames) if (auto found = browser->GetFrameByIdentifier(frame)) found->ExecuteJavaScript(expression.UTF8String, "", 0);
      return;
    }
    auto e = CefDictionaryValue::Create();
    e->SetString("expression", expression.UTF8String);
    if ([m[@"gesture"] isEqual:@YES]) e->SetBool("userGesture", true);  // The person left the tab: its call may open a window.
    host->ExecuteDevToolsMethod(0, "Runtime.evaluate", e);
  } else if ([method isEqualToString:@"place"]) {
    // The hidden window sits under Vega's view, so Chromium's own menus (a <select>'s list, the right-click menu) open there.
    const double x = [m[@"x"] doubleValue], y = [m[@"y"] doubleValue];
    if (t->second.native && std::isfinite(x) && std::isfinite(y)) [t->second.native setFrameOrigin:NSMakePoint(x, y)];
  } else if ([method isEqualToString:@"drag"]) Drag(id, t->second, m);
  else if ([method isEqualToString:@"menu"]) {
    // The row the person chose in Vega's menu; none (-1) closes it.
    const std::string link = menuLinks[id];
    menuLinks.erase(id);
    auto menu = Take(menus, id);
    if (!menu) return;
    const int command = [m[@"copyImage"] boolValue] ? IDC_CONTENT_CONTEXT_COPYIMAGE
                        : [m[@"id"] isKindOfClass:NSNumber.class] ? [m[@"id"] intValue] : -1;
    if (command == IDC_CONTENT_CONTEXT_OPENLINKNEWTAB || command == IDC_CONTENT_CONTEXT_OPENLINKNEWWINDOW ||
        command == IDC_CONTENT_CONTEXT_OPENLINKOFFTHERECORD) {
      menu->Cancel();  // Vega opens the link itself, so Chrome never makes a tab or window of its own.
      OpenInVega(id, link, command != IDC_CONTENT_CONTEXT_OPENLINKNEWTAB, false, command == IDC_CONTENT_CONTEXT_OPENLINKOFFTHERECORD);
    } else if (command >= 0) menu->Continue(command, EVENTFLAG_NONE);
    else menu->Cancel();
  } else if ([method isEqualToString:@"file"]) {
    // The files the person chose in Vega's panel; none cancels.
    auto pick = Take(picks, id);
    if (!pick) return;
    std::vector<CefString> paths;
    if ([m[@"paths"] isKindOfClass:NSArray.class])
      for (NSString* path in m[@"paths"]) if ([path isKindOfClass:NSString.class] && path.isAbsolutePath) paths.push_back(path.UTF8String);
    if (paths.empty()) pick->Cancel(); else pick->Continue(paths);
  } else if ([method isEqualToString:@"dialog"]) {
    // The person's answer in Vega's sheet.
    // Out of the map first: answering resets the tab's dialog state, which erases it.
    auto dialog = Take(dialogs, id);
    NSString* text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
    if (dialog) dialog->Continue([m[@"ok"] boolValue], text.UTF8String);
  } else if ([method isEqualToString:@"auth"] && [m[@"requestId"] isKindOfClass:NSString.class]) {
    // The login Vega's sheet gave, or none, which cancels.
    NSString* user = m[@"user"], *password = m[@"password"];
    const bool given = [user isKindOfClass:NSString.class] && [password isKindOfClass:NSString.class];
    auto answer = CefDictionaryValue::Create();
    answer->SetString("response", given ? "ProvideCredentials" : "CancelAuth");
    if (given) { answer->SetString("username", user.UTF8String); answer->SetString("password", password.UTF8String); }
    auto e = CefDictionaryValue::Create();
    e->SetString("requestId", [m[@"requestId"] UTF8String]);
    e->SetDictionary("authChallengeResponse", answer);
    host->ExecuteDevToolsMethod(0, "Fetch.continueWithAuth", e);
  } else if ([method isEqualToString:@"script"]) {
    NSString* world = m[@"world"], *expression = m[@"expression"];
    auto relay = relays.find(id);
    if (relay == relays.end() || ![world isKindOfClass:NSString.class] || !world.length || ![expression isKindOfClass:NSString.class])
      return Send(@{@"event": @"scriptResult", @"tab": tab, @"id": m[@"id"] ?: @0, @"value": NSNull.null});
    relay->second->RunScript(host, [m[@"id"] intValue], world, expression);
  } else if ([method isEqualToString:@"capture"]) {
    // Vega's answer: to a permission prompt by its id (this tab's only), else to the tab's devices request.
    const bool allow = [m[@"allow"] boolValue];
    if ([m[@"prompt"] isKindOfClass:NSNumber.class]) {
      auto prompt = prompts.find([m[@"prompt"] unsignedLongLongValue]);
      if (prompt == prompts.end() || prompt->second.first != id) return;
      auto callback = prompt->second.second;
      prompts.erase(prompt);
      callback->Continue(allow ? CEF_PERMISSION_RESULT_ACCEPT : CEF_PERMISSION_RESULT_DENY);
    } else if (captures.count(id)) {
      const Capture capture = captures[id];
      captures.erase(id);
      capture.callback->Continue(allow ? capture.wanted : CEF_MEDIA_PERMISSION_NONE);
      // Chromium keeps its own answer, which pages read (permissions.query, device names): Teams found no devices
      // while it stayed "ask". It follows Vega's; Vega still answers every request.
      const std::string top = browser->GetMainFrame()->GetURL().ToString();
      const auto value = allow ? CEF_CONTENT_SETTING_VALUE_ALLOW : CEF_CONTENT_SETTING_VALUE_DEFAULT;
      if (capture.wanted & CEF_MEDIA_PERMISSION_DEVICE_AUDIO_CAPTURE)
        host->GetRequestContext()->SetContentSetting(capture.origin, top, CEF_CONTENT_SETTING_TYPE_MEDIASTREAM_MIC, value);
      if (capture.wanted & CEF_MEDIA_PERMISSION_DEVICE_VIDEO_CAPTURE)
        host->GetRequestContext()->SetContentSetting(capture.origin, top, CEF_CONTENT_SETTING_TYPE_MEDIASTREAM_CAMERA, value);
    }
  } else if ([method isEqualToString:@"share"]) Share(id, t->second, m);
  else if ([method isEqualToString:@"shareInstead"]) ShareInstead(t->second);
  else if ([method isEqualToString:@"stopShare"]) StopShare();
  else if ([method isEqualToString:@"picture"]) {
    if ([m[@"width"] doubleValue] >= 1 && [m[@"height"] doubleValue] >= 1 && relays.count(id)) relays[id]->Picture(host, m);
    else Send(@{@"event": @"scriptResult", @"tab": tab, @"id": m[@"id"] ?: @0, @"value": NSNull.null});  // Vega waits for an answer.
  }
  else if ([method isEqualToString:@"manifest"]) {
    if (relays.count(id)) relays[id]->Manifest(host, [m[@"id"] intValue]);
    else Send(@{@"event": @"scriptResult", @"tab": tab, @"id": m[@"id"] ?: @0, @"value": NSNull.null});  // As above.
  }
  else if ([method isEqualToString:@"mute"]) host->SetAudioMuted([m[@"on"] boolValue]);
  else if ([method isEqualToString:@"find"]) {
    NSString* text = m[@"text"];
    if (![text isKindOfClass:NSString.class] || !text.length) { host->StopFinding(true); return; }
    host->Find(text.UTF8String, ![m[@"backward"] boolValue], false, [m[@"next"] boolValue]);
  } else if ([method isEqualToString:@"print"]) {
    // To a PDF where Vega asks (its own temporary folder), for its print panel.
    NSString* path = m[@"path"];
    if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath || ![path.pathExtension isEqualToString:@"pdf"]) return;
    CefPdfPrintSettings settings;
    settings.print_background = true;
    const double width = [m[@"width"] doubleValue], height = [m[@"height"] doubleValue];  // Inches, the Mac's paper.
    if (width > 1 && height > 1 && width < 100 && height < 100) { settings.paper_width = width; settings.paper_height = height; }
    host->PrintToPDF(path.UTF8String, settings, new Printed(id));
  } else if ([method isEqualToString:@"hardReload"]) browser->ReloadIgnoreCache();
  else if ([method isEqualToString:@"popups"]) t->second.popups = [m[@"allow"] boolValue];
  else if ([method isEqualToString:@"blocking"]) {
    t->second.blocking = [m[@"on"] boolValue];
    if ([m[@"blocker"] isKindOfClass:NSString.class]) t->second.blocker = [m[@"blocker"] UTF8String];
    SetBlocking(browser->GetIdentifier(), t->second.blocking, "", t->second.blocker);
  }
  else if ([method isEqualToString:@"save"] && url && Web(url)) host->StartDownload(url.UTF8String);
  else if ([method isEqualToString:@"devtools"]) {
    // Chromium's DevTools, in a window of its own, as WebKit's Web Inspector is the engine's own.
    const bool at = [m[@"x"] isKindOfClass:NSNumber.class] && [m[@"y"] isKindOfClass:NSNumber.class];
    host->ShowDevTools(CefWindowInfo(), nullptr, CefBrowserSettings(),
                       at ? CefPoint([m[@"x"] intValue], [m[@"y"] intValue]) : CefPoint());
  } else if ([method isEqualToString:@"zoom"]) {
    const double factor = [m[@"factor"] doubleValue];  // Vega's: 0.5 to 2.
    if (factor >= 0.25 && factor <= 5) host->SetZoomLevel(std::log(factor) / std::log(1.2));
  }
  else if ([method isEqualToString:@"showPasswords"] && [m[@"context"] isKindOfClass:NSNumber.class]) {
    // A text field's Passwords… row: the password script's own list, in its world.
    auto e = CefDictionaryValue::Create();
    e->SetString("expression", "window.__vegaShowPasswords && window.__vegaShowPasswords()");
    e->SetInt("contextId", [m[@"context"] intValue]);
    host->ExecuteDevToolsMethod(0, "Runtime.evaluate", e);
  } else if ([method isEqualToString:@"edit"]) {
    // The Edit menu's commands, on the focused frame.
    NSString* action = m[@"action"];
    auto frame = browser->GetFocusedFrame();
    if (!frame || ![action isKindOfClass:NSString.class]) return;
    if ([action isEqualToString:@"undo"]) frame->Undo();
    else if ([action isEqualToString:@"redo"]) frame->Redo();
    else if ([action isEqualToString:@"cut"]) frame->Cut();
    else if ([action isEqualToString:@"copy"]) frame->Copy();
    else if ([action isEqualToString:@"paste"]) frame->Paste();
    else if ([action isEqualToString:@"pasteAndMatchStyle"]) frame->PasteAndMatchStyle();
    else if ([action isEqualToString:@"delete"]) frame->Delete();
    else if ([action isEqualToString:@"selectAll"]) frame->SelectAll();
  }
}

// MARK: - Process

class App : public CefApp, public CefBrowserProcessHandler {
 public:
  CefRefPtr<CefBrowserProcessHandler> GetBrowserProcessHandler() override { return this; }
  void OnBeforeCommandLineProcessing(const CefString&, CefRefPtr<CefCommandLine> line) override {
    // Added to what CEF itself sets.
    auto add = [&](const char* name, const std::string& value) {
      const std::string had = line->GetSwitchValue(name);
      line->AppendSwitchWithValue(name, had.empty() ? value : had + "," + value);
    };
    line->AppendSwitch("no-first-run");
    line->AppendSwitch("no-default-browser-check");
    // As WebKit in Vega: a site's Auto-Play setting is Vega's to keep.
    line->AppendSwitchWithValue("autoplay-policy", "no-user-gesture-required");
    // Chromium would judge a page by its hidden window, which stays behind other apps' windows when Vega comes to the
    // front: the page then froze on screen. Vega says what shows ("shown").
    line->AppendSwitch("disable-backgrounding-occluded-windows");
    // Chrome then takes a window or screen from macOS's picker, whose answer Pick() gives it from Vega's own.
    add("enable-features", "UseSCContentSharingPicker");
    // Off for pages (much of this after Yab's App): <usermedia>, as allowing its request crashes CEF 158 (try it again on
    // each CEF update; sites then ask the usual way, as in Safari); what asks in a chooser of Chrome's, which nobody sees
    // here, so the page would wait for ever; and speech recognition, which sends the microphone to Google.
    add("disable-blink-features", "UserMediaElement,WebUSB,WebHID,Serial,WebBluetooth,FedCm,"
        "ScriptedSpeechRecognition,UnprefixedSpeechRecognition,WebShare,EyeDropperAPI");
    // Chromium's own calls to Google, for parts of Chrome Vega does not have. Its component updates stay: they carry the
    // certificate revocation and root lists. Then payments and Save to Drive, whose dialogs show nowhere (the second ends the
    // helper), and commands as actions, which go past CEF's OnChromeCommand (cef#4387).
    add("disable-features", "PreconnectToSearch,NetworkTimeServiceQuerying,AimEnabled,AimServerEligibilityEnabled,TranslateRankerQuery,"
        "TranslateRankerEnforcement,OptimizationHints,OptimizationHintsFetching,OptimizationGuideModelDownloading,"
        "AutofillServerCommunication,WebPayments,PdfSaveToDrive,UseActionsForBrowserCommands");
    line->AppendSwitchWithValue("optimization-guide-manifest-override", dataRoot + "/no-model-list");
    for (const char* off : {"disable-domain-reliability", "disable-client-side-phishing-detection", "disable-sync", "disable-stack-profiler"}) line->AppendSwitch(off);
    // A dialog's fade sets the screen's own transparency, so a hidden page's would show.
    line->AppendSwitch("disable-modal-animations");
  }
  CefRefPtr<CefClient> GetDefaultClient() override { return new Stray; }
  void OnContextInitialized() override {
    // Each tab's layer, looked for every 100 ms; Vega hears only when it changes.
    [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer*) {
      for (auto& [id, tab] : tabs) {
        const uint32_t context = Context(tab.native);
        if (!context || context == tab.context) continue;
        tab.context = context;
        Send(@{@"event": @"layer", @"tab": @(id.c_str()), @"contextId": @(context)});
      }
    }];
    // One line per message; the end of the connection is the end of Vega, so of us.
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, client, 0, dispatch_get_main_queue());
    static NSMutableData* pending = [NSMutableData data];
    static dispatch_source_t keep = source;
    dispatch_source_set_event_handler(keep, ^{
      char buffer[65536];
      const ssize_t n = read(client, buffer, sizeof(buffer));
      if (n <= 0) { dispatch_source_cancel(keep); Quit(); return; }
      [pending appendBytes:buffer length:(size_t)n];
      if (pending.length > (8 << 20)) { dispatch_source_cancel(keep); Quit(); return; }  // No message is this big.
      for (NSRange newline; (newline = [pending rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0, pending.length)]).location != NSNotFound;) {
        NSData* line = [pending subdataWithRange:NSMakeRange(0, newline.location)];
        [pending replaceBytesInRange:NSMakeRange(0, newline.location + 1) withBytes:nullptr length:0];
        id message = [NSJSONSerialization JSONObjectWithData:line options:0 error:nil];
        if ([message isKindOfClass:NSDictionary.class]) Command(message);
      }
    });
    dispatch_resume(keep);
    Send(@{@"event": @"ready", @"chromium": @(CEF_VERSION)});
  }
  static void Quit() {
    // A page still being made has no window to close, and would keep this process waiting after Vega is gone.
    std::erase_if(tabs, [](const auto& tab) { return !tab.second.window; });
    if (tabs.empty()) { CefQuitMessageLoop(); return; }
    // Closing the window closes its page; a window left open keeps Chromium from shutting down.
    for (auto& [id, tab] : tabs) if (tab.window) tab.window->Close();
    // The last OnBeforeClose leaves the map empty; then the loop ends, at the latest after 5 s.
    const NSDate* deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer* timer) {
      if (tabs.empty() || deadline.timeIntervalSinceNow < 0) { [timer invalidate]; CefQuitMessageLoop(); }
    }];
  }
  IMPLEMENT_REFCOUNTING(App);
};

int main(int argc, char* argv[]) {
  CefScopedLibraryLoader loader;
  if (!loader.LoadInMain()) return 1;
  @autoreleasepool {
    NSString* socket = Arg(argc, argv, @"socket"), *root = Arg(argc, argv, @"data-root");
    if (!socket.isAbsolutePath || !root.isAbsolutePath) { fprintf(stderr, "usage: --socket=PATH --data-root=PATH\n"); return 2; }
    [VegaChromiumApp sharedApplication];
    // A background app: its windows' layers can then be shown in Vega's (the one thing the first trial lacked).
    NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
    TakeOverPicker();
    KeepHiddenWindowsFromKey();
    SendDragsToVega();
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidBecomeActiveNotification object:NSApp
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification*) { HandActivationBack(); }];
    // A panel or menu of its own went: activation goes back once it has.
    for (NSNotificationName name in @[NSWindowWillCloseNotification, NSWindowDidResignKeyNotification, NSMenuDidEndTrackingNotification])
      [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification*) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ HandActivationBack(); });
      }];
    // And whatever else left it active (a widget hidden again after it showed).
    static dispatch_source_t watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(watch, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 2);
    dispatch_source_set_event_handler(watch, ^{ HandActivationBack(); });
    dispatch_resume(watch);
    // Chromium compares resolved paths: a profile under a linked folder (like /tmp) would silently not be kept.
    [NSFileManager.defaultManager createDirectoryAtPath:root withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:nil];
    char resolved[PATH_MAX];
    if (!realpath(root.fileSystemRepresentation, resolved)) return 2;
    dataRoot = resolved;
    client = Listen(socket);
    if (client < 0) { fprintf(stderr, "Vega did not connect\n"); return 3; }
    CefSettings settings;
    settings.log_severity = LOGSEVERITY_ERROR;
    CefString(&settings.root_cache_path) = dataRoot;
    CefMainArgs args(argc, argv);
    CefRefPtr<App> app(new App);
    if (!CefInitialize(args, settings, app, nullptr)) return 4;
    CefRunMessageLoop();
    // Every Chromium object goes before Chromium does, or the process never ends (as Yab does).
    tabs.clear();
    profiles.clear();
    app = nullptr;
    CefShutdown();
    for (auto& profile : deleteAtExit)
      [NSFileManager.defaultManager removeItemAtPath:[NSString stringWithFormat:@"%s/profile-%s", dataRoot.c_str(), profile.c_str()] error:nil];
    close(client);
  }
  return 0;
}
