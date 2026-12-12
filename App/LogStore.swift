import Foundation
import Combine

@MainActor final class LogStore: ObservableObject {
    @Published private(set) var lines: [String] = []
    private let file: URL
    private let old: URL
    private let formatter = ISO8601DateFormatter()
    private let limit = 8 * 1024 * 1024
    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appendingPathComponent("autoconnect.log")
        old = folder.appendingPathComponent("autoconnect.previous.log")
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let text = try? String(contentsOf: file, encoding: .utf8) { lines = Array(text.components(separatedBy: "\n").filter { !$0.isEmpty }.suffix(500)) }
    }
    func add(_ message: String) {
        let line = "\(formatter.string(from: Date())) [\(String(format: "%.3f", ProcessInfo.processInfo.systemUptime))] \(message)"
        lines.append(line)
        if lines.count > 500 { lines.removeFirst(lines.count - 500) }
        do {
            let fm = FileManager.default
            if let bytes = (try? fm.attributesOfItem(atPath: file.path)[.size]) as? NSNumber, bytes.intValue >= limit {
                try? fm.removeItem(at: old)
                try fm.moveItem(at: file, to: old)
            }
            if !fm.fileExists(atPath: file.path) { _ = fm.createFile(atPath: file.path, contents: nil, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]) }
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data((line + "\n").utf8))
        } catch { /* the visible log remains usable */ }
    }
    func clear() {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: old)
        lines.removeAll()
    }
    func export() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("autoconnect-\(UUID().uuidString).log")
        var data = (try? Data(contentsOf: old)) ?? Data()
        data.append((try? Data(contentsOf: file)) ?? Data())
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
