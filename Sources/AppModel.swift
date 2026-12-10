import SwiftUI
import UIKit
import Combine

final class AppModel: ObservableObject {
    @Published var ticket: Ticket {
        didSet { if ticket != oldValue { schedulePreview(); saveDraft() } }
    }
    @Published var preview: UIImage?
    @Published var previewRects: [(index: Int, rect: CGRect)] = []
    @Published var previewError: String?
    @Published var toastText: String?
    @Published var printing = false

    let printer = BlePrinter()
    let net = NetBridge()
    let store = TemplateStore()

    private var bag = Set<AnyCancellable>()
    private var work: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private let draftURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("ticket_draft.json")

    init() {
        if let s = try? String(contentsOf: draftURL, encoding: .utf8), let t = try? Ticket.fromJSON(s) {
            ticket = t
        } else {
            ticket = Ticket.ejemplo
        }
        // las plantillas y sets viven en otro objeto: sus cambios también refrescan las pantallas
        store.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }.store(in: &bag)
        schedulePreview()
    }

    private func saveDraft() {
        try? ticket.toJSON(includeTemporary: false).write(to: draftURL, atomically: true, encoding: .utf8)
    }

    func toast(_ s: String) {
        toastText = s
        toastWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.toastText = nil }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    /// Vista previa: el papel sin girar (como en Android); en horizontal el giro se aplica solo al imprimir.
    func schedulePreview(delay: Double = 0.12) {
        work?.cancel()
        let t = ticket
        let dots = printer.dots
        let item = DispatchWorkItem { [weak self] in
            let r = TicketRenderer(width: dots).renderFull(t)
            DispatchQueue.main.async { self?.preview = r.image; self?.previewRects = r.free; self?.previewError = nil }
        }
        work = item
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: item)
    }

    // MARK: impresión

    /// Imprime uno o varios tickets, uno tras otro.
    func print(_ tickets: [Ticket]) {
        guard !tickets.isEmpty else { return }
        if net.ready { printNet(tickets); return }
        guard printer.isConnected else { toast("No hay impresora conectada. Abre «Impresoras»."); return }
        printing = true
        let dots = printer.dots, cut = printer.cut, feed = printer.feedLines
        func next(_ i: Int) {
            if i >= tickets.count { printing = false; toast(tickets.count == 1 ? "Ticket Print OK" : "Set impreso (\(tickets.count))"); return }
            let t = tickets[i]
            DispatchQueue.global(qos: .userInitiated).async {
                let img = TicketRenderer.renderForPrint(t, paperDots: dots)
                let data = Raster.job(img, dots: dots, cut: cut, feedLines: feed)
                DispatchQueue.main.async {
                    self.printer.send(data) { r in
                        switch r {
                        case .success: next(i + 1)
                        case .failure(let e):
                            self.printing = false
                            self.toast("Error en el ticket \(i + 1): \(e.localizedDescription)")
                        }
                    }
                }
            }
        }
        next(0)
    }

    /// Por el puente de red: uno tras otro.
    private func printNet(_ tickets: [Ticket]) {
        printing = true
        let dots = printer.dots
        func next(_ i: Int) {
            if i >= tickets.count { printing = false; return }
            net.send(tickets[i], paperDots: dots) { r in
                switch r {
                case .success(let msg):
                    if i == tickets.count - 1 { self.toast(tickets.count == 1 ? msg : "Set impreso (\(tickets.count))") }
                    next(i + 1)
                case .failure(let e):
                    self.printing = false
                    self.toast("Error en el ticket \(i + 1): \(e.localizedDescription)")
                }
            }
        }
        next(0)
    }

    func printTest() {
        var t = Ticket()
        var a = Block.make(.text); a.text = "MP211 Print iOS"; a.size = 32; a.bold = true; a.align = .center
        var b = Block.make(.text); b.text = "Prueba de impresión\nÁÉÍÓÚ ñ ¿?"; b.align = .center
        t.blocks = [a, b, Block.make(.separator), Block.make(.qr)]
        print([t])
    }
}
