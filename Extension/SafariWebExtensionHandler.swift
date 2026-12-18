import SafariServices

/// Required principal class for a Safari web extension. Meet Float talks to its
/// host app over a loopback WebSocket, so native messaging just answers pings.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: ["ok": true, "wsPort": 47823]]
        context.completeRequest(returningItems: [response], completionHandler: nil)
    }
}
