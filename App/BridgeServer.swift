import Foundation
import Network

/// Loopback WebSocket server the Safari extension's background page connects to.
/// Only accepts handshakes whose Origin is a Safari web extension, so ordinary
/// web pages (which can also open ws://127.0.0.1) can't drive the call or see video.
final class BridgeServer {
    static let port: NWEndpoint.Port = 47823

    var onMessage: ((String) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private let queue = DispatchQueue(label: "MeetFloat.bridge")
    private var listener: NWListener?
    private var connection: NWConnection?

    func start() {
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 16 * 1024 * 1024
        ws.setClientRequestHandler(queue) { _, headers in
            let origin = headers.first { $0.name.lowercased() == "origin" }?.value ?? ""
            let allowed = origin.hasPrefix("safari-web-extension://")
            if !allowed { NSLog("[MeetFloat] rejected WS handshake from origin '%@'", origin) }
            return NWProtocolWebSocket.Response(status: allowed ? .accept : .reject, subprotocol: nil)
        }

        let params = NWParameters.tcp
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: Self.port)
        params.allowLocalEndpointReuse = true

        do {
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self] state in
                NSLog("[MeetFloat] listener state: %@", String(describing: state))
                if case .failed = state {
                    // Port busy (e.g. a second instance) – retry shortly.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.restart() }
                }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            NSLog("[MeetFloat] failed to create listener: %@", error.localizedDescription)
        }
    }

    private func restart() {
        listener?.cancel()
        listener = nil
        start()
    }

    private func accept(_ c: NWConnection) {
        // One extension client at a time; newest wins (background page reloads reconnect).
        connection?.cancel()
        connection = c
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c else { return }
            switch state {
            case .ready:
                DispatchQueue.main.async { self.onConnectionChange?(true) }
            case .failed, .cancelled:
                self.queue.async {
                    if self.connection === c {
                        self.connection = nil
                        DispatchQueue.main.async { self.onConnectionChange?(false) }
                    }
                }
            default: break
            }
        }
        c.start(queue: queue)
        receive(on: c)
    }

    private func receive(on c: NWConnection) {
        c.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            if let data,
               let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata,
               meta.opcode == .text,
               let text = String(data: data, encoding: .utf8) {
                DispatchQueue.main.async { self.onMessage?(text) }
            }
            if error == nil { self.receive(on: c) } else { c.cancel() }
        }
    }

    func send(_ text: String) {
        queue.async { [weak self] in
            guard let c = self?.connection else { return }
            let meta = NWProtocolWebSocket.Metadata(opcode: .text)
            let ctx = NWConnection.ContentContext(identifier: "text", metadata: [meta])
            c.send(content: text.data(using: .utf8), contentContext: ctx, isComplete: true,
                   completion: .contentProcessed { _ in })
        }
    }
}
