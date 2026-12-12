import Foundation
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
struct ProbeResult {
    let code: Int?
    let detail: String
    var online: Bool { code == 204 }
}
struct ConnectivityVerifier {
    func probe() async -> ProbeResult {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = false
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            var req = URLRequest(url: PortalRules.verify, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
            req.allowsCellularAccess = false
            let (_, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode
            return .init(code: status, detail: "HTTPS \(status.map(String.init) ?? "non-HTTP") (cellular disallowed, redirects disabled)")
        } catch { return .init(code: nil, detail: "HTTPS error: \(error.localizedDescription)") }
    }
}
