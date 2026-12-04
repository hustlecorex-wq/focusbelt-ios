import SwiftUI
import UIKit
import WebKit

/// Instagram's own website, locked to the DMs. One web view for the app's whole life, so switching
/// tabs never reloads a conversation. The blocker script (Web/blocker.js, the same file the Safari
/// extension runs) is injected at document start with the rules inlined.
@MainActor
final class DMWeb: NSObject {
    static let shared = DMWeb()
    static let inbox = URL(string: "https://www.instagram.com/direct/inbox/")!

    let webView: WKWebView
    private var started = false
    private let blockerSource: String

    /// Hosts the DMs need: Instagram itself, its media, and Facebook for "Log in with Facebook".
    private static let allowedHosts = ["instagram.com", "cdninstagram.com", "fbcdn.net", "facebook.com", "fb.com", "fbsbx.com"]

    private override init() {
        blockerSource = Bundle.main.url(forResource: "blocker", withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        // Instagram serves its mobile site to Safari; a bare WKWebView user agent gets nagged.
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.039, green: 0.035, blue: 0.031, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        webView.uiDelegate = self
        config.userContentController.add(WeakHandler(self), name: "focusbelt")
        let refresh = UIRefreshControl()
        refresh.tintColor = UIColor(red: 1.0, green: 0.478, blue: 0.0, alpha: 1)
        refresh.addTarget(self, action: #selector(pulled(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        installScript(Vault.rules)
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        webView.load(URLRequest(url: Self.inbox))
    }

    func goInbox() {
        started = true
        webView.load(URLRequest(url: Self.inbox))
    }

    /// New rules: next page load gets them inline, the open page gets them now.
    func apply(_ rules: WebRules) {
        installScript(rules)
        webView.evaluateJavaScript("window.__FB_apply && window.__FB_apply(\(rules.json));", completionHandler: nil)
    }

    private func installScript(_ rules: WebRules) {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        let source = "window.__FB_RULES = \(rules.json);\n" + blockerSource
        ucc.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    @objc private func pulled(_ sender: UIRefreshControl) {
        webView.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { sender.endRefreshing() }
    }

    fileprivate static func isInstagramFamily(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return allowedHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The same decision the script makes, for full page loads the script never sees.
    fileprivate static func blockedPath(_ url: URL, rules: WebRules) -> String? {
        guard let host = url.host?.lowercased(), host == "instagram.com" || host.hasSuffix(".instagram.com") else { return nil }
        let seg = url.path.split(separator: "/").map { $0.lowercased() }
        guard let first = seg.first else { return rules.blockHome ? "home" : nil }
        switch first {
        case "reels": return rules.blockReelsTab ? "reels" : nil
        case "explore": return rules.blockExplore ? "explore" : nil
        default: return nil
        }
    }
}

extension DMWeb: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], (body["type"] as? String) == "note",
              let what = body["what"] as? String else { return }
        AppModel.shared.note(what)
    }
}

extension DMWeb: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "blob" || scheme == "data" { return decisionHandler(.allow) }
        // instagram://, itms-apps:// and friends would only bounce off the lock screen.
        guard scheme == "https" || scheme == "http" else { return decisionHandler(.cancel) }

        let mainFrame = action.targetFrame?.isMainFrame ?? true
        if mainFrame, !Self.isInstagramFamily(url.host) {
            // A link out of Instagram opens in Safari, not in here.
            UIApplication.shared.open(url)
            return decisionHandler(.cancel)
        }
        if mainFrame, let reason = Self.blockedPath(url, rules: Vault.rules) {
            AppModel.shared.note(reason)
            decisionHandler(.cancel)
            webView.load(URLRequest(url: URL(string: Self.inbox.absoluteString + "#fb=" + reason)!))
            return
        }
        decisionHandler(.allow)
    }

    // target=_blank: open in the same view (Instagram) or in Safari (everything else).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if Self.isInstagramFamily(url.host) { webView.load(URLRequest(url: url)) } else { UIApplication.shared.open(url) }
        }
        return nil
    }

    // Voice notes and video calls in the DMs.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(Self.isInstagramFamily(origin.host) ? .prompt : .deny)
    }
}

/// WKUserContentController holds its handlers strongly; this breaks the cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}

struct WebViewHost: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        DMWeb.shared.startIfNeeded()
        return DMWeb.shared.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
