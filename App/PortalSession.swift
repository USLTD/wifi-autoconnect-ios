import Foundation
import WebKit
import UIKit
import Combine

final class AttachedBrowser: WKWebView {
    var onAttach: (() -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onAttach?() }
    }
}

@MainActor final class PortalSession: NSObject, ObservableObject, WKNavigationDelegate {
    let wifi = WiFiMonitor()
    let logs = LogStore()
    private let verifier = ConnectivityVerifier()
    private let registry = AdapterRegistry()
    @Published var automatic = UserDefaults.standard.object(forKey: "automatic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "automatic") }
    }
    @Published var rawURLs = UserDefaults.standard.bool(forKey: "rawURLs") {
        didSet { UserDefaults.standard.set(rawURLs, forKey: "rawURLs") }
    }
    @Published private(set) var status = "Waiting for Wi-Fi"
    @Published private(set) var badge = "IDLE"
    @Published private(set) var adapter = "—"
    @Published private(set) var hardware = "—"
    @Published private(set) var method = "—"
    @Published private(set) var browser: AttachedBrowser?
    @Published private(set) var activeAttempt = false
    private var descriptor: PortalDescriptor?
    private var selected: WiFiIdentity?
    private var active = false
    private var busy = false
    private var clicked = false
    private var documentReady = false
    private var pendingRequest = false
    private var manual = false
    private var generation = 0
    private var nextCheck = Date.distantPast
    private var started = Date.distantPast
    private var lastProbe = Date.distantPast
    private var clickAt = Date.distantPast
    private var lastPortalStatus = ""
    private var forwarding = Set<AnyCancellable>()
    override init() {
        super.init()
        wifi.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &forwarding)
        logs.add("AutoConnect iOS 0.1.1; Android v1.7 normal-flow port; iOS \(UIDevice.current.systemVersion)")
    }
    func setActive(_ value: Bool) {
        guard active != value else { return }
        active = value
        if !value { cancel("Foreground session paused"); selected = nil; manual = false }
        else { nextCheck = .distantPast }
    }
    func setAutomatic(_ value: Bool) {
        automatic = value
        if !value { manual = false; cancel("Auto-connect disabled") }
        else { nextCheck = .distantPast }
    }
    func retry() { guard active else { return }; cancel("Manual check"); manual = true; nextCheck = .distantPast }
    func stop() { cancel("Stopped by user"); manual = false; nextCheck = Date().addingTimeInterval(30) }
    private func state(_ text: String, _ tag: String) {
        if text != status || tag != badge { status = text; badge = tag; logs.add("Status: \(tag) · \(text)") }
    }
    private func resetBrowser() {
        browser?.onAttach = nil
        browser?.navigationDelegate = nil
        browser?.stopLoading()
        browser = nil
        descriptor = nil
        clicked = false
        documentReady = false
        pendingRequest = false
        activeAttempt = false
        lastPortalStatus = ""
    }
    private func cancel(_ reason: String) {
        generation += 1
        resetBrowser()
        state(reason, "IDLE")
    }
    private func complete(_ message: String, _ tag: String, delay: TimeInterval) {
        generation += 1
        resetBrowser()
        manual = false
        nextCheck = Date().addingTimeInterval(delay)
        state(message, tag)
    }
    private func valid(_ token: Int) -> Bool { active && token == generation }

    func tick() async {
        guard active, !busy else { return }
        busy = true
        defer { busy = false }
        let token = generation
        let current = await wifi.refresh()
        guard valid(token) else { return }
        if current != selected {
            generation += 1
            resetBrowser()
            selected = current
            nextCheck = .distantPast
            adapter = "—"; hardware = "—"; method = "—"
            logs.add("Wi-Fi: \(current?.ssid ?? "unavailable"); BSSID: \(current?.bssid ?? "unknown"); open: \(current?.open.description ?? "unknown")")
        }
        guard let current, current.target, wifi.wifiPath else {
            if activeAttempt { cancel("Target Wi-Fi lost") }
            state(current == nil ? "Wi-Fi identity unavailable" : current?.target == true ? "Wi-Fi path unavailable" : "Waiting for target open Wi-Fi", "WAITING")
            return
        }
        guard automatic || manual else { state("Auto-connect disabled", "OFF"); return }
        let id = generation
        if activeAttempt {
            if Date().timeIntervalSince(started) > 45 {
                complete("Login or verification timed out", "RETRY", delay: 20); return
            }
            if clicked {
                if let view = browser, let signal = (try? await view.evaluateJavaScript(CambiumAdapter.statusScript)) as? String,
                   valid(id), !signal.isEmpty, signal != lastPortalStatus {
                    lastPortalStatus = signal
                    logs.add("Portal reports \(signal) (not proof of Internet access)")
                }
                guard valid(id), Date().timeIntervalSince(lastProbe) > 1 else { return }
                lastProbe = Date()
                let result = await verifier.probe()
                guard valid(id) else { return }
                logs.add(result.detail)
                let after = await wifi.refresh()
                guard valid(id) else { return }
                if after != current || !wifi.wifiPath {
                    cancel("Network changed during verification"); selected = after; nextCheck = .distantPast; return
                }
                if result.online {
                    logs.add(String(format: "HTTPS 204; %.2f s after Continue", Date().timeIntervalSince(clickAt)))
                    complete("HTTPS 204 · cellular disallowed", "ONLINE", delay: 30)
                }
                return
            }
            guard documentReady, descriptor?.kind == .cambium, let view = browser else { return }
            do {
                let value = try await view.evaluateJavaScript(CambiumAdapter.inspectScript)
                guard valid(id), browser === view, let info = value as? [String: Any] else { return }
                hardware = info["product"] as? String ?? "Unknown"
                method = (info["method"] as? String ?? "Unknown").uppercased()
                logs.add("Portal ready: \(hardware), method=\(method), timer=\(info["timer"] ?? "unknown")")
                let beforeClick = await wifi.refresh()
                guard valid(id), browser === view else { return }
                guard beforeClick == current, wifi.wifiPath else { cancel("Network changed before Continue"); return }
                clicked = true
                clickAt = Date()
                lastProbe = Date()
                state("Authenticating · normal countdown", "LOGIN")
                let didClick = try await view.evaluateJavaScript(CambiumAdapter.clickScript) as? Bool
                guard valid(id) else { return }
                if didClick != true { clicked = false; state("Waiting for portal readiness", "PORTAL") }
                else { logs.add("Continue invoked; original portal timing retained") }
            } catch {
                if valid(id) { logs.add("JavaScript evaluation failed: \((error as NSError).code)") }
            }
            return
        }
        guard Date() >= nextCheck else { return }
        state("Checking Internet access", "CHECK")
        let result = await verifier.probe()
        guard valid(id) else { return }
        logs.add(result.detail)
        let after = await wifi.refresh()
        guard valid(id) else { return }
        guard after == current, wifi.wifiPath else {
            cancel("Network changed during check"); selected = after; nextCheck = .distantPast; return
        }
        if result.online { complete("HTTPS 204 · cellular disallowed", "ONLINE", delay: 30); return }
        begin()
    }
    private func begin() {
        descriptor = nil; adapter = "—"; hardware = "—"; method = "—"
        clicked = false; documentReady = false
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let view = AttachedBrowser(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = false
        activeAttempt = true; started = Date(); pendingRequest = true
        let id = generation
        view.onAttach = { [weak self, weak view] in
            DispatchQueue.main.async {
                guard let self, let view, self.valid(id), self.browser === view, view.window != nil, self.pendingRequest else { return }
                self.pendingRequest = false
                var req = URLRequest(url: PortalRules.discovery, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
                req.allowsCellularAccess = false
                self.logs.add("Attached WKWebView; starting HTTP discovery")
                view.load(req)
            }
        }
        state("Discovering captive portal", "DISCOVER")
        browser = view
    }
    private func recognize(_ url: URL) -> Bool {
        let found = registry.detect(url)
        adapter = found.kind.rawValue
        guard found.kind == .cambium else { return false }
        descriptor = found
        state("Cambium portal detected", "PORTAL")
        return true
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard active, browser === webView, let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        logs.add("Navigation \(navigationAction.request.httpMethod ?? "?") \(PortalRules.logURL(url, raw: rawURLs))")
        let main = navigationAction.targetFrame?.isMainFrame == true
        if main, PortalRules.portal(url), descriptor == nil, !recognize(url) {
            decisionHandler(.cancel)
            complete("\(adapter) · use iOS Wi-Fi sign-in", "MANUAL", delay: 300)
            return
        }
        if PortalRules.allowed(url, controller: descriptor?.controller) { decisionHandler(.allow) }
        else { decisionHandler(.cancel); if clicked && main { state("Verifying Internet access", "VERIFY") } }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard active, browser === webView else { decisionHandler(.cancel); return }
        if let http = navigationResponse.response as? HTTPURLResponse, let url = http.url {
            logs.add("HTTP \(http.statusCode) \(PortalRules.logURL(url, raw: rawURLs))")
            if navigationResponse.isForMainFrame, PortalRules.portal(url), descriptor == nil, !recognize(url) {
                decisionHandler(.cancel)
                complete("\(adapter) · use iOS Wi-Fi sign-in", "MANUAL", delay: 300)
                return
            }
            // HTTP 400 alone is not proof of failure; verify independently.
            if !PortalRules.allowed(url, controller: descriptor?.controller) { decisionHandler(.cancel); return }
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard active, browser === webView else { return }
        if let url = webView.url {
            logs.add("Page finished \(PortalRules.logURL(url, raw: rawURLs))")
            if PortalRules.portal(url) { documentReady = true }
        }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { navigationError(webView, error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { navigationError(webView, error) }
    private func navigationError(_ view: WKWebView, _ error: Error) {
        guard active, browser === view else { return }
        let e = error as NSError
        logs.add("WebKit error \(e.domain)/\(e.code)")
        if !clicked && e.code != NSURLErrorCancelled { complete("Portal discovery failed", "RETRY", delay: 20) }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if browser === webView { complete("WebKit process terminated", "RETRY", delay: 20) }
    }
}
