import SwiftUI
import WebKit
import UIKit

@main @MainActor struct AutoConnectApp: App {
    @StateObject private var model = PortalSession()
    var body: some Scene { WindowGroup { Dashboard(model: model).preferredColorScheme(.dark) } }
}

struct BrowserView: UIViewRepresentable {
    let browser: AttachedBrowser
    func makeUIView(context: Context) -> AttachedBrowser { browser }
    func updateUIView(_ uiView: AttachedBrowser, context: Context) {}
}

@MainActor struct Dashboard: View {
    @ObservedObject var model: PortalSession
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0
    private var foreground: Bool { phase == .active && tab == 0 }
    var body: some View {
        TabView(selection: $tab) {
            home.tabItem { Label("Home", systemImage: "wifi") }.tag(0)
            diagnostics.tabItem { Label("Diagnostics", systemImage: "waveform.path.ecg") }.tag(1)
            LogsView(store: model.logs, raw: $model.rawURLs).tabItem { Label("Logs", systemImage: "terminal") }.tag(2)
        }
        .tint(.blue)
        .onAppear { model.setActive(foreground) }
        .onChange(of: foreground) { model.setActive($0) }
        .task(id: foreground) {
            if foreground {
                while !Task.isCancelled {
                    await model.tick()
                    try? await Task.sleep(nanoseconds: 700_000_000)
                }
            }
        }
        .task(id: tab) { if tab == 1 { _ = await model.wifi.refresh() } }
    }
    private var statusColor: Color {
        switch model.badge {
        case "ONLINE": return .green
        case "RETRY", "MANUAL": return .orange
        case "OFF", "WAITING", "IDLE": return .gray
        default: return .blue
        }
    }
    private var home: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("Connection", systemImage: "wifi").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(model.badge).font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 3).background(statusColor.opacity(0.18), in: Capsule()).foregroundStyle(statusColor)
                        }
                        Text(model.status).font(.subheadline.weight(.semibold))
                        if model.adapter != "—" {
                            Text([model.adapter, model.hardware, model.method].filter { $0 != "—" }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack {
                            if model.activeAttempt {
                                Button(action: model.stop) { Label("Stop", systemImage: "stop.circle") }.tint(.orange)
                            } else {
                                Button { model.retry() } label: { Label("Check / connect", systemImage: "arrow.clockwise") }
                            }
                            Spacer()
                            if model.wifi.permission != "Precise" {
                                Button { model.wifi.requestPermission() } label: { Label("Location", systemImage: "location") }
                            }
                        }.font(.caption.weight(.medium)).buttonStyle(.bordered)
                    }.panel()
                    VStack(spacing: 4) {
                        Toggle(isOn: Binding(get: { model.automatic }, set: model.setAutomatic)) {
                            Label("Auto-connect", systemImage: "power").font(.subheadline)
                        }
                        Divider()
                        HStack {
                            Label("Mode", systemImage: "bolt").font(.subheadline)
                            Spacer()
                            Text("NORMAL").font(.caption.bold()).foregroundStyle(.blue)
                        }
                    }.panel()
                    if let view = model.browser {
                        BrowserView(browser: view).frame(minHeight: 340).clipShape(RoundedRectangle(cornerRadius: 9)).id(ObjectIdentifier(view))
                    }
                }.padding(12)
            }.navigationTitle("Tbilisi AutoConnect").navigationBarTitleDisplayMode(.inline)
        }
    }
    private var diagnostics: some View {
        NavigationStack {
            List {
                Section("Network") {
                    item("Wi-Fi path", model.wifi.wifiPath ? "Available" : "Unavailable", "wifi")
                    item("SSID", model.wifi.identity?.ssid ?? "Unavailable", "network")
                    if let n = model.wifi.identity {
                        item("BSSID", n.bssid, "antenna.radiowaves.left.and.right")
                        item("Security", n.open ? "Open" : "Protected / unknown", "lock")
                    }
                    item("Protocol", model.adapter, "puzzlepiece.extension")
                }
                Section("Permissions") {
                    item("Location", model.wifi.permission, "location")
                    if model.wifi.permission != "Precise" {
                        Button("Request location access", action: model.wifi.requestPermission)
                        Button("Open app settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                }
                Section("Adapters") {
                    item("Cambium", "GET / POST", "checkmark.circle")
                    item("Cisco WLC", "Detection only", "info.circle")
                    item("Unknown", "System sign-in", "globe")
                }
            }.listStyle(.insetGrouped).navigationTitle("Diagnostics").navigationBarTitleDisplayMode(.inline)
        }
    }
    private func item(_ label: String, _ value: String, _ icon: String) -> some View {
        HStack {
            Label(label, systemImage: icon)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }.font(.caption)
    }
}

@MainActor struct LogsView: View {
    @ObservedObject var store: LogStore
    @Binding var raw: Bool
    @State private var follow = true
    @State private var exportURL: URL?
    @State private var showShare = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 6) {
                HStack {
                    Button {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": store.lines.joined(separator: "\n")]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                    } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Button {
                        do { exportURL = try store.export(); showShare = true }
                        catch { store.add("Export failed: \(error.localizedDescription)") }
                    } label: { Label("Save", systemImage: "square.and.arrow.up") }
                    Spacer()
                    Button(role: .destructive) { store.clear() } label: { Label("Clear", systemImage: "trash") }
                }.buttonStyle(.bordered).font(.caption)
                HStack { Toggle("Full URLs", isOn: $raw); Spacer(); Toggle("Follow", isOn: $follow) }.font(.caption)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(store.lines.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.system(size: 10, design: .monospaced)).foregroundStyle(color(line)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }.padding(6)
                    }.background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    .simultaneousGesture(DragGesture().onChanged { _ in follow = false })
                    .onChange(of: store.lines.last) { _ in if follow { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onChange(of: follow) { if $0 { proxy.scrollTo("bottom", anchor: .bottom) } }
                    .onAppear { if follow { proxy.scrollTo("bottom", anchor: .bottom) } }
                }
            }.padding(10).navigationTitle("Logs").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showShare, onDismiss: {
                if let url = exportURL { try? FileManager.default.removeItem(at: url) }
                exportURL = nil
            }) { if let url = exportURL { ShareSheet(url: url) } }
        }
    }
    private func color(_ line: String) -> Color {
        let s = line.lowercased()
        if s.contains("error") || s.contains("failed") { return .red }
        if s.contains("https 204") { return .green }
        if s.contains("status:") { return .blue }
        return .secondary
    }
}
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
extension View {
    func panel() -> some View { self.padding(10).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10)) }
}
