import AppKit
import WebKit

/// Always-on-top, all-Spaces, non-activating panel. Clicking it does not steal
/// focus from whatever app you're working in.
final class FloatingPanel: NSPanel {
    init() {
        let size = NSSize(width: 420, height: 260)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(x: screen.maxX - size.width - 24, y: screen.minY + 24)
        super.init(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .hudWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        title = "Meet Float"
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        minSize = NSSize(width: 240, height: 150)
        setFrameAutosaveName("MeetFloatPanel")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// WKWebView that accepts the first click even when the panel isn't key,
/// so control buttons work in one click from another app.
final class FirstClickWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
