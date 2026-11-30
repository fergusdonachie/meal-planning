// Shop window: the shopping companion panel (bundled from extension/) beside the chosen supermarket.
// The panel's code is unchanged; chrome-shim.js maps its Chrome API calls onto this controller.
import Cocoa
import WebKit

private let shopScheme = "weeklytable-shop"

/// Supermarkets the panel can read, keyed by the panel's store id (see extension/model.js).
private let stores: [String: (name: String, host: String, domain: String, home: String)] = [
    "morrisons": ("Morrisons", "groceries.morrisons.com", "morrisons.com", "https://groceries.morrisons.com/"),
    "tesco": ("Tesco", "www.tesco.com", "tesco.com", "https://www.tesco.com/groceries/"),
    "sainsburys": ("Sainsbury’s", "www.sainsburys.co.uk", "sainsburys.co.uk", "https://www.sainsburys.co.uk/gol-ui/groceries"),
]

/// A supermarket groceries page the panel may read and click on.
private func isShopPage(_ url: URL?) -> Bool { stores.values.contains { $0.host == url?.host } }
/// Any page of a supported supermarket, including sign-in and account pages; these stay in the Shop window.
func isShopSite(_ url: URL?) -> Bool {
    guard url?.scheme == "https", let host = url?.host else { return false }
    return stores.values.contains { host == $0.domain || host.hasSuffix("." + $0.domain) }
}

/// Serves the bundled panel files (Resources/shop) under weeklytable-shop://panel/.
private final class PanelFiles: NSObject, WKURLSchemeHandler {
    let root = Bundle.main.resourceURL!.appendingPathComponent("shop")
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let name = task.request.url?.lastPathComponent ?? ""
        let file = root.appendingPathComponent(name)
        guard !name.isEmpty, !name.contains(".."), let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let types = ["html": "text/html", "js": "text/javascript", "css": "text/css"]
        let response = HTTPURLResponse(url: task.request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "\(types[file.pathExtension] ?? "application/octet-stream"); charset=utf-8"])!
        task.didReceive(response); task.didReceive(data); task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

final class ShopController: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    var onOpenPlanner: (URL) -> Void = { _ in }
    private var window: NSWindow?
    private var panel: WKWebView!
    private var store: WKWebView!
    private var panelReady = false
    private var whenReady: [() -> Void] = []
    private var observers: [NSKeyValueObservation] = []
    private let storageKey = "shopStorage"

    // MARK: Window

    func show(url: URL? = nil) {
        if window == nil { build() }
        window!.makeKeyAndOrderFront(nil)
        if let url = url { store.load(URLRequest(url: url)) }
    }

    private var selectedStore: String { storage()["store"] as? String ?? "morrisons" }
    private func loadHome(of id: String) {
        guard let site = stores[id], store.url?.host != site.host, let home = URL(string: site.home) else { return }
        store.load(URLRequest(url: home))
    }
    private func updateTitle() {
        let name = stores.values.first { $0.host == store?.url?.host }?.name ?? stores[selectedStore]?.name ?? "Groceries"
        window?.title = "Shop — \(name)"
    }

    /// Imports a list sent from the planner's "Send to Morrisons" button, opening the Shop window.
    func importList(_ payload: Any, reply: @escaping (Any?) -> Void) {
        show()
        let run: () -> Void = { [weak self] in
            self?.panel.callAsyncJavaScript("return await __shop.importList(payload)", arguments: ["payload": payload], in: nil, in: .page) { result in
                switch result {
                case .success(let value): reply(value)
                case .failure: reply(["ok": false, "error": "The Shop window could not import the list."])
                }
            }
        }
        if panelReady { run() } else { whenReady.append(run) }
    }

    private func build() {
        let panelConfig = WKWebViewConfiguration()
        panelConfig.setURLSchemeHandler(PanelFiles(), forURLScheme: shopScheme)
        let shim = try! String(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("shop/chrome-shim.js"), encoding: .utf8)
        panelConfig.userContentController.addUserScript(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        panelConfig.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "shop")
        panel = WKWebView(frame: .zero, configuration: panelConfig)
        panel.navigationDelegate = self
        panel.uiDelegate = self

        let storeConfig = WKWebViewConfiguration()
        storeConfig.websiteDataStore = .default()
        storeConfig.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        store = WKWebView(frame: .zero, configuration: storeConfig)
        store.navigationDelegate = self
        store.uiDelegate = self
        store.allowsBackForwardNavigationGestures = true
        observers = [
            store.observe(\.url, options: [.new]) { [weak self] web, _ in
                self?.notifyTab(["url": web.url?.absoluteString ?? ""]); self?.updateTitle()
            },
            store.observe(\.isLoading, options: [.new]) { [weak self] web, _ in
                self?.notifyTab(["status": web.isLoading ? "loading" : "complete"])
            },
        ]

        let split = NSSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        split.addArrangedSubview(panel)
        split.addArrangedSubview(store)
        panel.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
        panel.widthAnchor.constraint(lessThanOrEqualToConstant: 520).isActive = true
        split.setHoldingPriority(.defaultHigh, forSubviewAt: 0)
        split.autosaveName = "ShopSplit"

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 900),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "Shop"
        w.contentView = split
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.setFrameAutosaveName("ShopWindow")
        if !w.setFrameUsingName("ShopWindow") { w.center() }
        split.setPosition(380, ofDividerAt: 0)
        window = w
        updateTitle()

        panel.load(URLRequest(url: URL(string: "\(shopScheme)://panel/panel.html")!))
        loadHome(of: selectedStore)
    }

    func windowWillClose(_ notification: Notification) {
        // Keep progress (it's stored), but drop the web views so reopening starts clean.
        observers = []; panelReady = false; whenReady = []
        window = nil; panel = nil; store = nil
    }

    // MARK: Panel ↔ app bridge (chrome-shim.js)

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let ok = { (value: Any?) in replyHandler(["ok": true, "value": value ?? NSNull()], nil) }
        let fail = { (error: String) in replyHandler(["ok": false, "error": error], nil) }
        guard message.webView === panel, let body = message.body as? [String: Any], let op = body["op"] as? String else {
            return fail("Unknown request")
        }
        switch op {
        case "storage.get":
            let all = storage()
            let keys = body["keys"] as? [String] ?? Array(all.keys)
            ok(all.filter { keys.contains($0.key) })
        case "storage.set":
            guard let patch = body["patch"] as? [String: Any] else { return fail("Invalid settings") }
            var all = storage()
            var changes: [String: Any] = [:]
            for (key, value) in patch {
                changes[key] = ["oldValue": all[key] ?? NSNull(), "newValue": value]
                all[key] = value
            }
            if let data = try? JSONSerialization.data(withJSONObject: all) { UserDefaults.standard.set(data, forKey: storageKey) }
            ok(nil)
            send("__shop.storageChanged", changes)
            // Choosing another supermarket in the panel brings that shop up beside it.
            if let id = patch["store"] as? String { loadHome(of: id); updateTitle() }
        case "tab":
            ok(tab())
        case "navigate":
            guard let url = URL(string: body["url"] as? String ?? "") else { return fail("Invalid address") }
            if isShopSite(url) { store.load(URLRequest(url: url)); ok(tab()) }
            else { onOpenPlanner(url); fail("Opened in the planner window.") }
        case "exec":
            guard let source = body["source"] as? String else { return fail("Invalid script") }
            guard isShopPage(store.url) else { return fail("Open the supermarket's groceries page first.") }
            store.callAsyncJavaScript("return await (\(source))(...args);", arguments: ["args": body["args"] ?? []],
                                      in: nil, in: .defaultClient) { result in
                switch result {
                case .success(let value): ok(value)
                case .failure(let error):
                    let ns = error as NSError
                    fail(ns.userInfo["WKJavaScriptExceptionMessage"] as? String ?? ns.localizedDescription)
                }
            }
        default:
            fail("Unknown request")
        }
    }

    private func storage() -> [String: Any] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return all
    }

    private func tab() -> [String: Any] {
        ["id": 1, "url": store.url?.absoluteString ?? "", "status": store.isLoading ? "loading" : "complete"]
    }

    private func notifyTab(_ change: [String: Any]) { if panelReady { send("__shop.tabUpdated", change) } }

    private func send(_ function: String, _ value: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: value), let json = String(data: data, encoding: .utf8) else { return }
        panel?.evaluateJavaScript("\(function)(\(json))")
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.allow) }
        if webView === panel, url.scheme != shopScheme, action.targetFrame?.isMainFrame ?? true {
            if isShopSite(url) { store.load(URLRequest(url: url)) } else { openExternal(url) }
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow) // Shop pane: sign-in and checkout (incl. card checks) stay in place.
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === panel, !panelReady else { return }
        panelReady = true
        whenReady.forEach { $0() }; whenReady = []
    }

    // New-window links: supermarket ones stay in the shop pane, everything else goes to the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if isShopSite(url) { store.load(URLRequest(url: url)) } else { openExternal(url) }
        }
        return nil
    }

    // The panel's "Import shopping-list file" button.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.json]
        open.beginSheetModal(for: window!) { completionHandler($0 == .OK ? open.urls : nil) }
    }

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

    @objc func reloadStore() { store?.reload() }
    @objc func storeBack() { store?.goBack() }
}
