import XCTest
@testable import PortalCore

final class AdapterTests: XCTestCase {
    func testCambium() {
        for ip in ["10.1.204.116", "10.1.202.187"] {
            let url = URL(string: "http://delta-comm.connect/?ga_ssid=Tbilisi%20Loves%20You&ga_srvr=\(ip)")!
            XCTAssertEqual(AdapterRegistry().detect(url), .init(kind: .cambium, controller: ip))
            XCTAssertTrue(PortalRules.allowed(URL(string: "http://\(ip):880/cgi-bin/hotspot_login.cgi")!, controller: ip))
        }
    }
    func testCiscoRecognizedOnly() {
        let u = URL(string: "http://delta-comm.connect/?wlan=Tbilisi%20Loves%20You&switch_url=http%3A%2F%2F2.2.2.2%2Flogin.html&client_mac=example")!
        XCTAssertEqual(AdapterRegistry().detect(u).kind, .cisco)
        XCTAssertFalse(PortalRules.allowed(URL(string: "http://2.2.2.2/login.html")!, controller: nil))
    }
    func testRejectUnexpected() {
        for raw in ["http://evil.example/?ga_ssid=Tbilisi%20Loves%20You&ga_srvr=10.1.1.1", "http://delta-comm.connect/?ga_ssid=Other&ga_srvr=10.1.1.1", "http://delta-comm.connect/?ga_ssid=Tbilisi%20Loves%20You&ga_srvr=8.8.8.8", "http://delta-comm.connect/?ga_ssid=Tbilisi%20Loves%20You&ga_srvr=10.1.1.1&ga_srvr=10.2.2.2"] {
            XCTAssertEqual(AdapterRegistry().detect(URL(string: raw)!).kind, .unknown)
        }
        XCTAssertFalse(PortalRules.allowed(URL(string: "http://10.1.1.1:880/other")!, controller: "10.1.1.1"))
        XCTAssertFalse(PortalRules.allowed(URL(string: "https://google.com/")!, controller: "10.1.1.1"))
    }
    func testRedaction() {
        let u = URL(string: "http://delta-comm.connect/connect/check/123?ticket=secret")!
        XCTAssertFalse(PortalRules.logURL(u, raw: false).contains("secret"))
        XCTAssertFalse(PortalRules.logURL(u, raw: false).contains("123"))
        XCTAssertEqual(PortalRules.logURL(u, raw: true), u.absoluteString)
    }
    func testNormalPortalContract() {
        XCTAssertTrue(CambiumAdapter.inspectScript.contains("typeof button"))
        XCTAssertTrue(CambiumAdapter.inspectScript.contains("sessionReady"))
        XCTAssertTrue(CambiumAdapter.clickScript.contains("button.click()"))
        XCTAssertFalse(CambiumAdapter.clickScript.contains("connect.timer="))
        XCTAssertFalse(CambiumAdapter.clickScript.contains("afterBrandTransition="))
    }
}
