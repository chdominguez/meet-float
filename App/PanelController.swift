import AppKit
import WebKit

/// Hosts the panel UI (Panel/panel.html) in a WKWebView and relays JSON
/// messages between it and the bridge.
final class PanelController: NSObject, WKScriptMessageHandler, NSWindowDelegate {
    let panel = FloatingPanel()
    private var webView: FirstClickWebView!
    private var pageLoaded = false
    private var pending: [String] = []

    /// Panel JS → app.
    var onPanelMessage: ((String) -> Void)?
    /// User closed the panel with the close button.
    var onUserClosed: (() -> Void)?

    override init() {
        super.init()
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "bridge")
        webView = FirstClickWebView(frame: panel.contentView!.bounds, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        #if DEBUG
        if #available(macOS 13.3, *) { webView.isInspectable = true }
        #endif
        panel.contentView!.addSubview(webView)
        panel.delegate = self

        if let url = Bundle.main.url(forResource: "panel", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    var isVisible: Bool { panel.isVisible }

    func show() {
        guard !panel.isVisible else { return }
        panel.orderFrontRegardless()
        deliver(#"{"type":"panelVisible","visible":true}"#)
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        deliver(#"{"type":"panelVisible","visible":false}"#)
    }

    /// App → panel JS.
    func deliver(_ json: String) {
        guard pageLoaded else { pending.append(json); return }
        webView.callAsyncJavaScript("window.bridgeReceive && window.bridgeReceive(m)",
                                    arguments: ["m": json], in: nil, in: .page, completionHandler: nil)
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? String else { return }
        if body.contains(#""type":"ready""#) {
            pageLoaded = true
            let queued = pending
            pending.removeAll()
            queued.forEach(deliver)
            return
        }
        onPanelMessage?(body)
    }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        onUserClosed?()
        return false
    }
}
