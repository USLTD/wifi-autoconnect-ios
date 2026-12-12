import Foundation

struct PortalDescriptor: Equatable {
    enum Kind: String { case cambium = "Cambium", cisco = "Cisco WLC", unknown = "Unknown" }
    let kind: Kind
    let controller: String?
}
protocol PortalAdapter {
    var name: String { get }
    func detect(_ url: URL, ssid: String) -> PortalDescriptor?
}
enum PortalRules {
    static let ssid = "Tbilisi Loves You"
    static let portalHost = "delta-comm.connect"
    static let discovery = URL(string: "http://connectivitycheck.gstatic.com/generate_204")!
    static let verify = URL(string: "https://www.google.com/generate_204")!
    static func portal(_ url: URL) -> Bool {
        url.host?.lowercased() == portalHost && url.scheme == "http" &&
        (url.port == nil || url.port == 80) && url.user == nil && url.password == nil
    }
    static func parameters(_ url: URL) -> [String: String]? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        var result: [String: String] = [:]
        for item in items {
            guard result[item.name] == nil else { return nil }
            result[item.name] = item.value ?? ""
        }
        return result
    }
    static func privateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let ints = parts.compactMap { Int($0) }
        guard parts.count == 4, ints.count == 4, ints.allSatisfy({ (0...255).contains($0) }),
              ints.map(String.init).joined(separator: ".") == host else { return false }
        return ints[0] == 10 || (ints[0] == 172 && (16...31).contains(ints[1])) || (ints[0] == 192 && ints[1] == 168)
    }
    static func allowed(_ url: URL, controller: String?) -> Bool {
        if url == discovery || portal(url) || url.absoluteString == "about:blank" { return true }
        guard let controller, url.host == controller else { return false }
        return url.scheme == "http" && url.port == 880 && url.path == "/cgi-bin/hotspot_login.cgi" && url.user == nil && url.password == nil
    }
    static func logURL(_ url: URL, raw: Bool) -> String {
        if raw { return url.absoluteString }
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "[invalid URL]" }
        c.user = nil; c.password = nil; c.fragment = nil
        if let items = c.queryItems { c.queryItems = items.map { URLQueryItem(name: $0.name, value: "[redacted]") } }
        if c.path.hasPrefix("/connect/") {
            let p = c.path.split(separator: "/")
            if p.count > 2 { c.path = "/connect/\(p[1])/[id]" }
        }
        return c.string ?? "[invalid URL]"
    }
}

struct CambiumAdapter: PortalAdapter {
    let name = "Cambium"
    func detect(_ url: URL, ssid: String) -> PortalDescriptor? {
        guard PortalRules.portal(url), let p = PortalRules.parameters(url), p["ga_ssid"] == ssid,
              let controller = p["ga_srvr"], PortalRules.privateIPv4(controller),
              p["switch_url"] == nil else { return nil }
        return .init(kind: .cambium, controller: controller)
    }
    // Port of Android v1.7 readiness recognition; retain original portal timing.
    // The portal owns its session, credentials and GET/POST form submission.
    private static let guardScript = """
    if(location.hostname !== 'delta-comm.connect' || typeof connect === 'undefined' ||
       typeof button === 'undefined' || !button || typeof sessionReady === 'undefined' ||
       typeof waitThenConnect !== 'function' || typeof afterBrandTransition !== 'function' ||
       connect.vendor !== 'cambium' || !connect.can_submit || connect.preview ||
       typeof connect.timer !== 'number' || button.disabled ||
       !button.getClientRects().length) return null;
    """
    static let inspectScript = """
    (function(){try {
      \(guardScript)
      return {product:String(connect.product||''), method:String(connect.login_method||''), timer:connect.timer};
    } catch(e) { return null; }})()
    """
    static let clickScript = """
    (function(){try {
      \(guardScript)
      if(window.__autoConnectClicked) return false;
      window.__autoConnectClicked=true;
      button.click(); return true;
    } catch(e) { return false; }})()
    """
    static let statusScript = """
    (function(){try {
      if(location.hostname !== 'delta-comm.connect') return '';
      const e=document.getElementById('connected-text'), f=document.getElementById('error');
      if(e && getComputedStyle(e).display!=='none' && e.getClientRects().length) return 'connected';
      if(f && getComputedStyle(f).display!=='none' && f.getClientRects().length && f.textContent.trim()) return 'failed';
      return '';
    } catch(e) { return ''; }})()
    """
}
struct CiscoAdapter: PortalAdapter {
    let name = "Cisco WLC"
    func detect(_ url: URL, ssid: String) -> PortalDescriptor? {
        guard PortalRules.portal(url), let p = PortalRules.parameters(url), p["wlan"] == ssid,
              p["ga_srvr"] == nil, let raw = p["switch_url"], let target = URL(string: raw),
              target.path == "/login.html", target.host != nil, p["client_mac"] != nil else { return nil }
        return .init(kind: .cisco, controller: nil)
    }
}
struct AdapterRegistry {
    let adapters: [PortalAdapter] = [CambiumAdapter(), CiscoAdapter()]
    func detect(_ url: URL, ssid: String = PortalRules.ssid) -> PortalDescriptor {
        let matches = adapters.compactMap { $0.detect(url, ssid: ssid) }
        return matches.count == 1 ? matches[0] : .init(kind: .unknown, controller: nil)
    }
}
