import Foundation
import Network
import UIKit

/// Puente por red: el iPhone manda el ticket por WiFi a un equipo que SÍ habla Bluetooth clásico con la MP211
/// (un teléfono Android con MP211Print, o una Mac/PC con el servicio de impresión). Resuelve que iOS no puede
/// conectarse directo a una impresora Bluetooth clásica.
/// Usa un socket TCP propio (Network.framework) para hablar HTTP, así no depende de la configuración ATS de iOS.
final class NetBridge: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case json, pdf
        var id: String { rawValue }
        var label: String { self == .json ? "Teléfono Android con MP211Print (JSON)" : "Mac / servidor (PDF)" }
    }

    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "net.enabled") } }
    @Published var host: String { didSet { UserDefaults.standard.set(host, forKey: "net.host") } }
    @Published var port: String { didSet { UserDefaults.standard.set(port, forKey: "net.port") } }
    @Published var token: String { didSet { UserDefaults.standard.set(token, forKey: "net.token") } }
    @Published var mode: Mode { didSet { UserDefaults.standard.set(mode.rawValue, forKey: "net.mode") } }
    @Published var status = ""

    private let queue = DispatchQueue(label: "mp211.net")

    init() {
        let d = UserDefaults.standard
        enabled = d.bool(forKey: "net.enabled")
        host = d.string(forKey: "net.host") ?? ""
        port = d.string(forKey: "net.port") ?? "8585"
        token = d.string(forKey: "net.token") ?? ""
        mode = Mode(rawValue: d.string(forKey: "net.mode") ?? "") ?? .json
    }

    var ready: Bool { enabled && !host.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: API

    func test(_ done: @escaping (String) -> Void) {
        request(method: "GET", path: "/", body: nil, contentType: nil) { r in
            switch r {
            case .success(let (code, text)):
                if code == 200 { done("Conectado: \(text.trimmingCharacters(in: .whitespacesAndNewlines))") }
                else if code == 401 { done("Código incorrecto (revisa el código que muestra la app Android)") }
                else { done("Respondió \(code): \(text)") }
            case .failure(let e): done("No se pudo conectar: \(e.localizedDescription)")
            }
        }
    }

    /// Manda el ticket. En modo JSON el teléfono lo dibuja con su propio motor; en modo PDF se manda ya dibujado.
    func send(_ t: Ticket, paperDots: Int, done: @escaping (Result<String, Error>) -> Void) {
        let body: Data
        let type: String
        switch mode {
        case .json:
            body = Data(t.toJSON().utf8); type = "application/json"
        case .pdf:
            let img = TicketRenderer.renderForPrint(t, paperDots: paperDots)
            body = Self.pdf(img, dots: paperDots); type = "application/pdf"
        }
        request(method: "POST", path: "/", body: body, contentType: type) { r in
            switch r {
            case .success(let (code, text)):
                let msg = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if code == 200 { done(.success(msg.isEmpty ? "Enviado" : msg)) }
                else if code == 401 { done(.failure(NetError.msg("Código incorrecto"))) }
                else { done(.failure(NetError.msg("Error \(code): \(msg)"))) }
            case .failure(let e): done(.failure(e))
            }
        }
    }

    enum NetError: LocalizedError {
        case msg(String)
        var errorDescription: String? { if case .msg(let m) = self { return m }; return nil }
    }

    /// PDF de una sola página al ancho real del papel (203 ppp).
    static func pdf(_ img: UIImage, dots: Int) -> Data {
        let k = 72.0 / 203.0
        let rect = CGRect(x: 0, y: 0, width: Double(dots) * k, height: Double(img.size.height) * k)
        return UIGraphicsPDFRenderer(bounds: rect).pdfData { ctx in
            ctx.beginPage()
            img.draw(in: rect)
        }
    }

    // MARK: HTTP mínimo sobre TCP

    private func request(method: String, path: String, body: Data?, contentType: String?,
                         done: @escaping (Result<(Int, String), Error>) -> Void) {
        guard let p = UInt16(port.trimmingCharacters(in: .whitespaces)), let nwPort = NWEndpoint.Port(rawValue: p) else {
            DispatchQueue.main.async { done(.failure(NetError.msg("Puerto no válido"))) }; return
        }
        let conn = NWConnection(host: NWEndpoint.Host(host.trimmingCharacters(in: .whitespaces)), port: nwPort, using: .tcp)
        var finished = false
        func finish(_ r: Result<(Int, String), Error>) {
            if finished { return }
            finished = true
            conn.cancel()
            DispatchQueue.main.async { done(r) }
        }
        var head = "\(method) \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\n"
        if !token.isEmpty { head += "X-Token: \(token.trimmingCharacters(in: .whitespaces))\r\n" }
        if let body = body {
            head += "Content-Type: \(contentType ?? "application/octet-stream")\r\nContent-Length: \(body.count)\r\n"
        }
        head += "\r\n"
        var payload = Data(head.utf8)
        if let body = body { payload.append(body) }

        var received = Data()
        func readMore() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
                if let d = data { received.append(d) }
                if isComplete || error != nil {
                    guard let text = String(data: received, encoding: .utf8) ?? String(data: received, encoding: .isoLatin1),
                          let first = text.components(separatedBy: "\r\n").first,
                          let code = Int(first.split(separator: " ").dropFirst().first ?? "") else {
                        finish(.failure(error ?? NetError.msg("Respuesta no válida"))); return
                    }
                    let bodyText = text.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
                    finish(.success((code, bodyText)))
                } else {
                    readMore()
                }
            }
        }
        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                conn.send(content: payload, completion: .contentProcessed { err in
                    if let err = err { finish(.failure(err)) } else { readMore() }
                })
            case .failed(let e): finish(.failure(e))
            case .waiting(let e): finish(.failure(NetError.msg("Sin ruta a ese equipo (¿misma red WiFi?): \(e.localizedDescription)")))
            default: break
            }
        }
        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 40) { finish(.failure(NetError.msg("Tiempo de espera agotado"))) }
    }
}
