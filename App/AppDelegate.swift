import AppKit
import SafariServices

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private let bridge = BridgeServer()
    private var panelController: PanelController!
    private var statusItem: NSStatusItem!
    private let setup = SetupWindowController()

    // Latest call state reported by the extension.
    private var extConnected = false
    private var inCall = false
    private var meetTabVisible = true

    /// nil = automatic; true/false = user forced shown/hidden until the auto condition changes.
    private var manualOverride: Bool?
    private var lastAutoDecision = false

    private var autoShow: Bool {
        get { UserDefaults.standard.object(forKey: "autoShow") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoShow"); rebuildMenu() }
    }

    static let extensionBundleID = "com.chdominguez.MeetFloat.Extension"
    static let safariBundleIDs: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]

    func applicationDidFinishLaunching(_ notification: Notification) {
        panelController = PanelController()
        panelController.onPanelMessage = { [weak self] in self?.handlePanelMessage($0) }
        panelController.onUserClosed = { [weak self] in self?.manualOverride = false }

        bridge.onMessage = { [weak self] in self?.handleExtensionMessage($0) }
        bridge.onConnectionChange = { [weak self] connected in
            DebugLog.write("extension connected=\(connected)")
            guard let self else { return }
            self.extConnected = connected
            self.setup.model.extensionConnected = connected
            if !connected { self.inCall = false }
            self.panelController.deliver(#"{"type":"extConnected","connected":\#(connected)}"#)
            self.rebuildMenu()
            self.evaluateAutoShow()
        }
        bridge.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontAppChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pip", accessibilityDescription: "Meet Float")
        rebuildMenu()

        if !UserDefaults.standard.bool(forKey: "didShowSetup") {
            UserDefaults.standard.set(true, forKey: "didShowSetup")
            setup.show()
        }
    }

    /// Double-clicking the app again (it's already running in the menu bar) opens setup.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        setup.show()
        return false
    }

    // MARK: Messages

    private func handleExtensionMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = msg["type"] as? String else { return }

        switch type {
        case "state":
            if let s = msg["state"] as? [String: Any] {
                inCall = s["inCall"] as? Bool ?? false
                meetTabVisible = s["visible"] as? Bool ?? true
                evaluateAutoShow()
            }
        case "debug", "hello", "rtcState":
            DebugLog.write("ext " + String(text.prefix(6000)))
            if type == "debug" { return }
        case "togglePanel":
            togglePanel()
            return
        case "noCall":
            inCall = false
            evaluateAutoShow()
        default:
            break
        }
        // Everything (state, rtc signalling, jpeg frames) also goes to the panel UI.
        panelController.deliver(text)
    }

    private func handlePanelMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = msg["type"] as? String else { return }

        if type == "command", (msg["name"] as? String) == "focusTab" {
            activateSafari()
            manualOverride = nil
        }
        if type == "hidePanel" {
            manualOverride = false
            panelController.hide()
            return
        }
        bridge.send(text)
    }

    // MARK: Auto show / hide

    @objc private func frontAppChanged(_ note: Notification) { evaluateAutoShow() }

    private var safariIsFrontmost: Bool {
        Self.safariBundleIDs.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
    }

    /// Show when you're in a call and the Meet tab isn't what you're looking at.
    private func evaluateAutoShow() {
        let auto = extConnected && inCall && (!meetTabVisible || !safariIsFrontmost)
        if auto != lastAutoDecision {
            lastAutoDecision = auto
            manualOverride = nil  // context changed; drop manual override
        }
        let shouldShow: Bool
        if let manual = manualOverride {
            shouldShow = manual
        } else if autoShow {
            shouldShow = auto
        } else {
            return
        }
        shouldShow ? panelController.show() : panelController.hide()
    }

    private func togglePanel() {
        let show = !panelController.isVisible
        manualOverride = show
        show ? panelController.show() : panelController.hide()
    }

    private func activateSafari() {
        for id in Self.safariBundleIDs {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                app.activate()
                return
            }
        }
    }

    // MARK: Menu bar

    private func rebuildMenu() {
        let menu = NSMenu()
        let status = NSMenuItem(title: extConnected ? "Extension connected" : "Waiting for Safari extension…",
                                action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Show / Hide Floating Window", action: #selector(menuToggle), keyEquivalent: "")
        let auto = NSMenuItem(title: "Auto-show when leaving the Meet tab", action: #selector(menuAutoShow), keyEquivalent: "")
        auto.state = autoShow ? .on : .off
        menu.addItem(auto)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Setup…", action: #selector(showSetup), keyEquivalent: "")
        menu.addItem(withTitle: "Open Safari Extension Settings…", action: #selector(openExtensionSettings), keyEquivalent: "")
        menu.addItem(withTitle: "Project Page…", action: #selector(openProjectPage), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Meet Float", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != nil && item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
        statusItem?.menu = menu
    }

    @objc private func menuToggle() { togglePanel() }
    @objc private func menuAutoShow() { autoShow.toggle(); evaluateAutoShow() }
    @objc private func showSetup() { setup.show() }
    @objc private func openProjectPage() {
        NSWorkspace.shared.open(URL(string: "https://github.com/chdominguez/meet-float")!)
    }
    @objc private func openExtensionSettings() {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: Self.extensionBundleID) { error in
            if let error { NSLog("[MeetFloat] open settings failed: %@", error.localizedDescription) }
        }
    }
}
