import AppKit
import SafariServices
import ServiceManagement
import SwiftUI

/// State shown in the setup window.
final class SetupModel: ObservableObject {
    @Published var extensionEnabled: Bool?
    @Published var extensionConnected = false
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginItemError: String?

    func refresh() {
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: AppDelegate.extensionBundleID) { state, _ in
            DispatchQueue.main.async { self.extensionEnabled = state?.isEnabled }
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openExtensionSettings() {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: AppDelegate.extensionBundleID) { _ in }
    }
}

private struct Step: View {
    let number: Int
    let title: String
    let detail: String
    var done: Bool? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(done == true ? Color.green : Color.accentColor.opacity(0.15)).frame(width: 24, height: 24)
                if done == true {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                } else {
                    Text("\(number)").font(.system(size: 12, weight: .semibold)).foregroundColor(.accentColor)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

struct SetupView: View {
    @ObservedObject var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Meet Float").font(.system(size: 20, weight: .bold))
                    Text("A floating Google Meet window for Safari.").foregroundColor(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Step(number: 1, title: "Show Safari's developer features",
                     detail: "Safari → Settings → Advanced → turn on “Show features for web developers”.")
                Step(number: 2, title: "Allow unsigned extensions",
                     detail: "Safari → Settings → Developer → “Allow unsigned extensions” (asks for your password). Safari turns this off every time it quits, so repeat it after restarting Safari.")
                Step(number: 3, title: "Turn on Meet Float",
                     detail: "Safari → Settings → Extensions → tick Meet Float, then allow it on meet.google.com.",
                     done: model.extensionEnabled)
                Step(number: 4, title: "Join a call",
                     detail: "Switch to another tab or app and the floating window appears. Press ⌥⌘P in Safari or use the menu-bar icon to toggle it.",
                     done: model.extensionConnected ? true : nil)
            }

            HStack {
                Button("Open Safari Extension Settings") { model.openExtensionSettings() }
                    .keyboardShortcut(.defaultAction)
                Button("Check Again") { model.refresh() }
                Spacer()
            }

            Divider()

            HStack(spacing: 8) {
                Circle().fill(model.extensionConnected ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
                Text(model.extensionConnected ? "Connected to Safari" : "Waiting for Safari (open meet.google.com)")
                    .font(.system(size: 12)).foregroundColor(.secondary)
                Spacer()
                Toggle("Open at login", isOn: Binding(get: { model.launchAtLogin },
                                                      set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.switch).controlSize(.small)
            }
            if let err = model.loginItemError {
                Text(err).font(.system(size: 11)).foregroundColor(.red)
            }
            Text("Meet Float lives in the menu bar and must be running for the floating window to work.")
                .font(.system(size: 11)).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 480)
    }
}

final class SetupWindowController: NSObject, NSWindowDelegate {
    let model = SetupModel()
    private lazy var window: NSWindow = {
        let w = NSWindow(contentViewController: NSHostingController(rootView: SetupView(model: model)))
        w.title = "Meet Float Setup"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.delegate = self
        return w
    }()

    func show() {
        model.refresh()
        NSApp.setActivationPolicy(.regular)   // so the window can come to the front
        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // back to a menu-bar-only app
    }
}
