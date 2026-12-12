import Foundation
import CoreLocation
import Network
import NetworkExtension
import Combine

struct WiFiIdentity: Equatable {
    let ssid: String
    let bssid: String
    let open: Bool
    var target: Bool { ssid == PortalRules.ssid && open }
}

@MainActor final class WiFiMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let location = CLLocationManager()
    private let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
    @Published private(set) var wifiPath = false
    @Published private(set) var permission = "Not requested"
    @Published private(set) var identity: WiFiIdentity?
    override init() {
        super.init()
        location.delegate = self
        updatePermission()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.wifiPath = path.status == .satisfied && path.usesInterfaceType(.wifi) }
        }
        monitor.start(queue: DispatchQueue(label: "ge.usltd.autoconnect.wifi"))
    }
    func requestPermission() { location.requestWhenInUseAuthorization() }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.updatePermission() }
    }
    private func updatePermission() {
        switch location.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: permission = location.accuracyAuthorization == .fullAccuracy ? "Precise" : "Approximate"
        case .denied, .restricted: permission = "Denied / restricted"
        case .notDetermined: permission = "Not requested"
        @unknown default: permission = "Unknown"
        }
    }
    func refresh() async -> WiFiIdentity? {
        let network: NEHotspotNetwork? = await withCheckedContinuation { continuation in
            NEHotspotNetwork.fetchCurrent { continuation.resume(returning: $0) }
        }
        let value = network.map { WiFiIdentity(ssid: $0.ssid, bssid: $0.bssid, open: $0.securityType == .open) }
        identity = value
        return value
    }
    deinit { monitor.cancel() }
}
