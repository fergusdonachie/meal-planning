// The Weekly Table — native macOS wrapper around the deployed web app.
// Build with macos/build.sh. Cookies/local storage persist in the default WebKit store,
// so sign-in and per-device menus survive restarts.
import Cocoa
import WebKit

let appURL = URL(string: ProcessInfo.processInfo.environment["WEEKLY_TABLE_URL"] ?? "https://fd-meal-planner.vercel.app/week")!
let appHost = appURL.host!

// External links go to Chrome (or Edge) when installed, so the Morrisons companion extension is there.
// Falls back to the default browser.
func openExternal(_ url: URL) {
    let preferred = ["com.google.Chrome", "com.microsoft.edgemac"]
    guard let browser = preferred.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first else {
        NSWorkspace.shared.open(url); return
    }
    NSWorkspace.shared.open([url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
    var window: NSWindow!
    var webView: WKWebView!
    let shop = ShopController()

    // Stands in for the Chrome extension's bridge: the planner's "Send to Morrisons" button posts the list here.
    private static let bridge = """
    window.addEventListener('message', async (event) => {
      if (event.source !== window || event.origin !== location.origin || event.data?.type !== 'weekly-table-export') return;
      const { requestId, payload } = event.data;
      if (typeof requestId !== 'string' || requestId.length > 100) return;
      let result;
      try { result = await window.webkit.messageHandlers.shopImport.postMessage(payload); }
      catch { result = { ok: false, error: 'The Shop window could not import the list.' }; }
      window.postMessage({ type: 'weekly-table-export-result', requestId, app: 'mac', ...result }, location.origin);
    });
    """

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == appHost else {
            return replyHandler(["ok": false, "error": "Not allowed"], nil)
        }
        shop.importList(message.body) { replyHandler($0, nil) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15 WeeklyTableMac/1.2"
        config.userContentController.addUserScript(WKUserScript(source: Self.bridge, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "shopImport")

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 850),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "The Weekly Table"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 380, height: 500)
        window.contentView = webView
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.makeKeyAndOrderFront(nil)

        shop.onOpenPlanner = { [weak self] url in
            if url.host == appHost { self?.webView.load(URLRequest(url: url)); self?.window.makeKeyAndOrderFront(nil) }
            else { openExternal(url) }
        }
        buildMenu()
        if let pending = pendingSignIn { pendingSignIn = nil; signIn(with: pending) }
        else { webView.load(URLRequest(url: appURL)) }
    }

    // weeklytable://auth/confirm?token_hash=…&type=… — sent by the browser's "Open in The Weekly Table for Mac" link.
    private var pendingSignIn: URL?
    private var autoContinue = false

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.scheme == "weeklytable" }),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        parts.scheme = appURL.scheme; parts.host = appHost; parts.port = appURL.port
        parts.path = "/" + [url.host, url.path].compactMap { $0 }.joined().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard parts.path == "/auth/confirm", let target = parts.url else { return }
        if webView == nil { pendingSignIn = target } else { signIn(with: target) }
        window?.makeKeyAndOrderFront(nil)
    }

    private func signIn(with url: URL) {
        autoContinue = true
        webView.load(URLRequest(url: url))
    }

    // The user already chose "Open in the Mac app", so press Continue for them.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard autoContinue, webView.url?.path == "/auth/confirm" else { return }
        autoContinue = false
        webView.evaluateJavaScript("document.querySelector('form[action=\"/auth/confirm\"]')?.submit()")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // Emailed sign-in links open in the default browser, whose cookies the app can't see.
    // So: copy the link from the email, switch back here, and it is picked up from the clipboard.
    private var lastClipboardChange = NSPasteboard.general.changeCount

    func applicationDidBecomeActive(_ notification: Notification) {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastClipboardChange else { return }
        lastClipboardChange = pb.changeCount
        if webView.url?.path.hasPrefix("/auth") == true, let url = signInLink(from: pb) { webView.load(URLRequest(url: url)) }
    }

    @objc func signInFromClipboard() {
        if let url = signInLink(from: NSPasteboard.general) { webView.load(URLRequest(url: url)); return }
        let a = NSAlert()
        a.messageText = "No sign-in link on the clipboard"
        a.informativeText = "In the sign-in email, right-click “Open The Weekly Table”, choose Copy Link, then try again."
        a.runModal()
    }

    private func signInLink(from pb: NSPasteboard) -> URL? {
        let text = (pb.string(forType: .URL) ?? pb.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.host == appHost, url.path == "/auth/confirm" else { return nil }
        return url
    }

    // Keep the app's own pages in the window; send everything else (supermarkets, docs) to the default browser.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.allow) }
        let isInternal = url.host == appHost || ["about", "blob", "data"].contains(url.scheme ?? "")
        let isMainFrame = action.targetFrame?.isMainFrame ?? true
        if isInternal || !isMainFrame {
            decisionHandler(.allow)
        } else if isMorrisons(url) {
            shop.show(url: url)
            decisionHandler(.cancel)
        } else {
            openExternal(url)
            decisionHandler(.cancel)
        }
    }

    // target="_blank" links: open app-hosted ones in place, external ones in the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if url.host == appHost, !url.path.hasPrefix("/downloads") { webView.load(action.request) }
            else if isMorrisons(url) { shop.show(url: url) }
            else { openExternal(url) }
        }
        return nil
    }

    // JS alert/confirm support.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = message; a.runModal(); completionHandler()
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = message
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { showOffline(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { showOffline(error) }

    private func showOffline(_ error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        let html = """
        <html><body style="font-family:-apple-system;background:#FAF3E8;color:#2A2420;display:flex;align-items:center;justify-content:center;height:100vh;margin:0">
        <div style="text-align:center"><h2>Can't reach The Weekly Table</h2><p>\(ns.localizedDescription)</p>
        <button onclick="location.href='\(appURL.absoluteString)'" style="font-size:16px;padding:8px 18px">Try again</button></div></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    @objc func openShop() { shop.show() }
    @objc func goHome() { webView.load(URLRequest(url: appURL)) }
    @objc func reload() { webView.reload() }
    @objc func goBack() { webView.goBack() }
    @objc func goForward() { webView.goForward() }
    @objc func zoomIn() { webView.pageZoom += 0.1 }
    @objc func zoomOut() { webView.pageZoom = max(0.5, webView.pageZoom - 0.1) }
    @objc func zoomReset() { webView.pageZoom = 1 }
    @objc func openInBrowser() { if let u = webView.url { openExternal(u) } }

    private func buildMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(); let menu = NSMenu(title: title)
            items.forEach(menu.addItem); item.submenu = menu; main.addItem(item)
        }
        func mi(_ t: String, _ s: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i
        }
        add("The Weekly Table", [
            mi("About The Weekly Table", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            mi("Sign In with Copied Link", #selector(signInFromClipboard), "l", [.command, .shift]),
            .separator(),
            mi("Hide The Weekly Table", #selector(NSApplication.hide(_:)), "h"),
            mi("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            .separator(),
            mi("Quit The Weekly Table", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("Edit", [
            mi("Undo", Selector(("undo:")), "z"), mi("Redo", Selector(("redo:")), "Z"), .separator(),
            mi("Cut", #selector(NSText.cut(_:)), "x"), mi("Copy", #selector(NSText.copy(_:)), "c"),
            mi("Paste", #selector(NSText.paste(_:)), "v"), mi("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        add("View", [
            mi("This Week", #selector(goHome), "1"),
            mi("Shop with Morrisons", #selector(openShop), "m", [.command, .shift]), mi("Reload", #selector(reload), "r"), .separator(),
            mi("Actual Size", #selector(zoomReset), "0"), mi("Zoom In", #selector(zoomIn), "+"),
            mi("Zoom Out", #selector(zoomOut), "-"), .separator(),
            mi("Open in Browser", #selector(openInBrowser), "o", [.command, .shift]),
            mi("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        add("History", [mi("Back", #selector(goBack), "["), mi("Forward", #selector(goForward), "]")])
        add("Window", [
            mi("Minimise", #selector(NSWindow.performMiniaturize(_:)), "m"),
            mi("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()
