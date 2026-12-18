import Foundation

/// Opt-in diagnostics (they include participant names and Meet's button labels).
/// Enable:  defaults write ~/Library/Containers/com.chdominguez.MeetFloat/Data/Library/Preferences/com.chdominguez.MeetFloat debugLog -bool true
/// Then:    tail -f ~/Library/Containers/com.chdominguez.MeetFloat/Data/tmp/meetfloat.log
enum DebugLog {
    private static let queue = DispatchQueue(label: "MeetFloat.log")
    static let url = FileManager.default.temporaryDirectory.appendingPathComponent("meetfloat.log")

    static var enabled: Bool { UserDefaults.standard.bool(forKey: "debugLog") }

    static func write(_ message: String) {
        guard enabled else { return }
        queue.async {
            let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
}
