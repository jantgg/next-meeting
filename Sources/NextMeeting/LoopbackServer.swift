import Foundation
import Network

/// Servidor HTTP mínimo en 127.0.0.1 que recibe la redirección de Google
/// tras iniciar sesión (flujo OAuth para apps de escritorio).
final class LoopbackServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "NextMeeting.loopback")
    private var waiter: CheckedContinuation<[String: String], Error>?
    private var result: Result<[String: String], Error>?

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
    }

    /// Arranca el servidor y devuelve el puerto asignado.
    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            // El handler se ejecuta siempre en `queue` (serie), así que no hay carreras.
            final class Once: @unchecked Sendable { var done = false }
            let once = Once()
            listener.stateUpdateHandler = { [weak self] state in
                guard !once.done else { return }
                switch state {
                case .ready:
                    once.done = true
                    cont.resume(returning: self?.listener.port?.rawValue ?? 0)
                case .failed(let error):
                    once.done = true
                    cont.resume(throwing: error)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            listener.start(queue: queue)
        }
    }

    /// Espera a que el navegador vuelva con ?code=...&state=...
    func waitForRedirect() async throws -> [String: String] {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                if let result = self.result {
                    cont.resume(with: result)
                } else {
                    self.waiter = cont
                }
            }
        }
    }

    func cancel() {
        queue.async { self.finish(.failure(CancellationError())) }
    }

    private func finish(_ result: Result<[String: String], Error>) {
        guard self.result == nil else { return }
        self.result = result
        listener.cancel()
        if let waiter {
            self.waiter = nil
            waiter.resume(with: result)
        }
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let firstLine = request.split(separator: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            let target = parts.count > 1 ? String(parts[1]) : "/"

            guard let comps = URLComponents(string: "http://127.0.0.1" + target),
                  let items = comps.queryItems, !items.isEmpty else {
                // favicon u otras peticiones: responder y seguir esperando
                self.respond(conn, status: "404 Not Found", body: "")
                return
            }

            var params: [String: String] = [:]
            for item in items { params[item.name] = item.value ?? "" }

            let ok = params["code"] != nil
            let html = """
            <!doctype html><meta charset="utf-8"><title>NextMeeting</title>
            <body style="font-family:-apple-system;text-align:center;padding-top:80px">
            <h2>\(ok ? "Listo ✅" : "No se pudo iniciar sesión")</h2>
            <p>\(ok ? "Ya puedes cerrar esta pestaña y volver a NextMeeting." : "Vuelve a intentarlo desde el menú de NextMeeting.")</p>
            </body>
            """
            self.respond(conn, status: "200 OK", body: html)
            self.finish(.success(params))
        }
    }

    private func respond(_ conn: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + bodyData, completion: .contentProcessed { _ in conn.cancel() })
    }
}
