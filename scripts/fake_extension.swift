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

/// Demo frame: a 2x2 "meeting" of avatar tiles (no real people), animated speaker ring.
func testFrame(_ n: Int) -> String {
    let W: CGFloat = 960, H: CGFloat = 540
    let people: [(String, NSColor, NSColor)] = [
        ("Alex Rivera", .systemIndigo, .systemPurple), ("Sam Lee", .systemTeal, .systemBlue),
        ("Maya Chen", .systemOrange, .systemPink), ("You", .systemGreen, .systemMint),
    ]
    let img = NSImage(size: NSSize(width: W, height: H), flipped: false) { _ in
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        for (i, p) in people.enumerated() {
            let tw = W / 2, th = H / 2
            let r = NSRect(x: CGFloat(i % 2) * tw + 2, y: (i < 2 ? th : 0) + 2, width: tw - 4, height: th - 4)
            NSGradient(starting: p.1.withAlphaComponent(0.85), ending: p.2.withAlphaComponent(0.85))!.draw(in: NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8), angle: -35)
            let d: CGFloat = 110
            let c = NSRect(x: r.midX - d / 2, y: r.midY - d / 2 + 8, width: d, height: d)
            if i == (n / 12) % 3 {   // active speaker ring
                NSColor.white.withAlphaComponent(0.9).setStroke()
                let ring = NSBezierPath(ovalIn: c.insetBy(dx: -7, dy: -7)); ring.lineWidth = 4; ring.stroke()
            }
            NSColor.white.withAlphaComponent(0.25).setFill(); NSBezierPath(ovalIn: c).fill()
            let initial = String(p.0.prefix(1)) as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 52, weight: .semibold), .foregroundColor: NSColor.white]
            let sz = initial.size(withAttributes: attrs)
            initial.draw(at: NSPoint(x: c.midX - sz.width / 2, y: c.midY - sz.height / 2), withAttributes: attrs)
            let label = p.0 as NSString
            let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: NSColor.white]
            let ls = label.size(withAttributes: la)
            NSColor.black.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: NSRect(x: r.minX + 10, y: r.minY + 10, width: ls.width + 16, height: ls.height + 8), xRadius: 5, yRadius: 5).fill()
            label.draw(at: NSPoint(x: r.minX + 18, y: r.minY + 14), withAttributes: la)
        }
        return true
    }
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!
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
    "inCall": true, "mic": true, "cam": true, "hand": false, "captions": false, "visible": false,
    "participants": [["name": "Test Person", "self": false], NSNull(), NSNull(), NSNull()],
    "health": ["mic": true, "cam": true, "leave": true, "hand": true, "captions": true],
]
send(["type": "hello", "role": "extension", "version": "fake"])
send(["type": "state", "state": state])
send(["type": "demo"])   // panel keeps its control bar visible (for screenshots)

var n = 0
let start = Date()
Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { t in
    n += 1
    if n % 8 == 0 { send(["type": "state", "state": state]) }
    if streaming { send(["type": "frame", "data": testFrame(n)]) }
    if Date().timeIntervalSince(start) > duration { t.invalidate(); task.cancel(with: .goingAway, reason: nil); exit(0) }
}
RunLoop.main.run()
