import AppKit
import WebKit
import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// LoginWindowController — shows a browser window for Claude.ai OAuth login.
// After successful login it extracts the sessionKey cookie, stores it in
// ClaudeAPIService, then calls onLoginSuccess.
// Does NOT depend on WebScrapingService.
// ─────────────────────────────────────────────────────────────────────────────

final class LoginWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate {

    var onLoginSuccess: (() -> Void)?
    private var webView: WKWebView!
    private var urlObservation: NSKeyValueObservation?

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 680),
            styleMask:   [.titled, .closable, .resizable, .miniaturizable],
            backing:     .buffered,
            defer:       false
        )
        window.title = "Sign in to Claude"
        window.center()
        window.setFrameAutosaveName("LoginWindow")
        window.isReleasedWhenClosed = false

        self.init(window: window)
        window.delegate = self
        setupContent()
    }

    private func setupContent() {
        guard let window else { return }

        // Share the default cookie store so the session persists across app launches
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
        webView.translatesAutoresizingMaskIntoConstraints = false

        // claude.ai is a single-page app: after login it often swaps the URL via
        // client-side routing (history.pushState) instead of a full page load, so
        // `didFinish` never fires. Observe the URL directly as a fallback trigger.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, _ in
            self?.checkLoginState()
        }

        let banner = NSTextField(labelWithString:
            "Log in to Claude to allow the usage monitor to read your data.")
        banner.font = .systemFont(ofSize: 13)
        banner.textColor = .secondaryLabelColor
        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.alignment = .center

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(banner)
        container.addSubview(webView)

        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            banner.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            banner.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),

            webView.topAnchor.constraint(equalTo: banner.bottomAnchor, constant: 10),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        window.contentView = container
        // Load settings/usage — redirects to /login if not authenticated,
        // goes directly to the page if already logged in.
        webView.load(URLRequest(url: URL(string: "https://claude.ai/settings/usage")!))
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        checkLoginState()
    }

    // MARK: - Login state check

    private func checkLoginState() {
        guard let url = webView.url?.absoluteString else { return }
        // Login is complete once we're past the /login and /oauth screens
        guard !url.contains("/login") && !url.contains("/oauth") && url.contains("claude.ai") else {
            return
        }
        extractSessionKey()
    }

    // MARK: - Session key extraction

    private func extractSessionKey() {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }
            // No domain filter — cookie domain varies (.claude.ai vs claude.ai)
            let key = cookies.first { $0.name == "sessionKey" }?.value
            DispatchQueue.main.async {
                // The key the server just refused is a leftover cookie, not a sign-in.
                if let key, key != ClaudeAPIService.shared.rejectedSessionKey {
                    ClaudeAPIService.shared.sessionKey = key
                    self.onLoginSuccess?()
                }
                // If no key found yet, do nothing — user may still be on an intermediate page
            }
        }
    }

    // Windows opened by the page via window.open / target=_blank (e.g. the
    // Google sign-in popup). Kept alive here until the page or the user closes them.
    private var popupWindows: [NSWindow] = []

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        if closing === window {
            // Login window is going away — take any open popups with it.
            popupWindows.forEach { $0.close() }
            popupWindows.removeAll()
        } else {
            popupWindows.removeAll { $0 === closing }
        }
        // Otherwise nothing special — AppDelegate handles the nil case
    }
}

// MARK: - WKUIDelegate (popup windows)

extension LoginWindowController: WKUIDelegate {

    /// Hosts whose new-window requests belong to the sign-in flow and must stay
    /// inside the app, so the popup shares the cookie store and `window.opener`.
    private static let authHosts: Set<String> = [
        "claude.ai",
        "accounts.google.com",
        "appleid.apple.com",
    ]

    /// Called when the page opens a new window (`window.open`, `target="_blank"`).
    /// Without this WebKit silently drops the request, which is why "Continue with
    /// Google" and "Contact support" appeared to do nothing (issue #5).
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let url = navigationAction.request.url

        // Ordinary links to other sites (help pages, docs…) → default browser.
        // An empty or about:blank URL is a popup the page will fill in, so keep it.
        if let url, let host = url.host?.lowercased(), !Self.authHosts.contains(host) {
            // Only hand web links to the OS; never file:, custom app schemes, etc.
            if let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
                NSWorkspace.shared.open(url)
            }
            return nil
        }

        // WebKit requires the returned view to use the configuration it passed in;
        // that also keeps the shared cookie store and the window.opener link.
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.uiDelegate = self
        // customUserAgent is not part of the configuration — copy it, or Google
        // may refuse sign-in from an "insecure browser".
        popup.customUserAgent = self.webView.customUserAgent

        let size = NSSize(
            width:  windowFeatures.width?.doubleValue  ?? 520,
            height: windowFeatures.height?.doubleValue ?? 640
        )
        let popupWindow = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask:   [.titled, .closable, .resizable],
            backing:     .buffered,
            defer:       false
        )
        popupWindow.title = "Sign in to Claude"
        popupWindow.isReleasedWhenClosed = false
        popupWindow.contentView = popup
        popupWindow.delegate = self
        if let parent = window {
            let p = parent.frame
            popupWindow.setFrameOrigin(NSPoint(x: p.midX - size.width / 2,
                                               y: p.midY - size.height / 2))
        } else {
            popupWindow.center()
        }

        popupWindows.append(popupWindow)
        popupWindow.makeKeyAndOrderFront(nil)
        return popup
    }

    /// The popup called `window.close()` (Google does this once sign-in is done).
    func webViewDidClose(_ webView: WKWebView) {
        popupWindows.first { $0.contentView === webView }?.close()
    }
}
