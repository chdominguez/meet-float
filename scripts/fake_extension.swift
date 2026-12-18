// Dev tool: pretends to be the Safari extension so the native app + panel can be
// tested without Safari/Meet. Usage: swift scripts/fake_extension.swift [seconds]
// Sends an in-call state (Meet tab hidden → panel should auto-show), answers
// startStream with JPEG test frames, and prints whatever the panel sends back.
import AppKit
import Foundation

let duration = Double(CommandLine.arguments.dropFirst().first ?? "8") ?? 8
var req = URLRequest(url: URL(string: "ws://127.0.0.1:47823")!)
req.setValue("safari-web-extension://FAKE-TEST", forHTTPHeaderField: "Origin")
let task = URLSession.shared.webSocketTask(with: req)
task.resume()

func send(_ obj: [String: Any]) {
    let data = try! JSONSerialization.data(withJSONObject: obj)
    task.send(.string(String(data: data, encoding: .utf8)!)) { if let e = $0 { print("send error", e) } }
}

func testFrame(_ n: Int) -> String {
    let img = NSImage(size: NSSize(width: 640, height: 360), flipped: false) { r in
        NSColor(hue: CGFloat(n % 60) / 60, saturation: 0.6, brightness: 0.5, alpha: 1).setFill(); r.fill()
        ("Meet Float test frame \(n)" as NSString).draw(at: NSPoint(x: 40, y: 170),
            withAttributes: [.font: NSFont.boldSystemFont(ofSize: 32), .foregroundColor: NSColor.white])
        return true
    }
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7])!
    return "data:image/jpeg;base64," + jpg.base64EncodedString()
}

var streaming = false
func receive() {
    task.receive { result in
        switch result {
        case .success(.string(let s)):
            print("← from app:", s.prefix(160))
            if s.contains("\"startStream\"") {
                // Pretend WebRTC isn't available: the panel times out to JPEG after 6s,
                // or asks for jpeg directly. Either way, send frames when jpeg is requested.
                streaming = s.contains("\"jpeg\"")
            }
            if s.contains("\"stopStream\"") { streaming = false }
        case .failure(let e): print("receive error", e); return
        default: break
        }
        receive()
    }
}
receive()

let state: [String: Any] = [
    "inCall": true, "mic": true, "cam": false, "hand": false, "captions": false, "visible": false,
    "participants": [["name": "Test Person", "self": false], NSNull(), NSNull(), NSNull()],
    "health": ["mic": true, "cam": true, "leave": true, "hand": true, "captions": false],
]
send(["type": "hello", "role": "extension", "version": "fake"])
send(["type": "state", "state": state])

var n = 0
let start = Date()
Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { t in
    n += 1
    if n % 8 == 0 { send(["type": "state", "state": state]) }
    if streaming { send(["type": "frame", "data": testFrame(n)]) }
    if Date().timeIntervalSince(start) > duration { t.invalidate(); task.cancel(with: .goingAway, reason: nil); exit(0) }
}
RunLoop.main.run()
