import Foundation

struct Plantilla: Identifiable, Equatable {
    let id: String
    var name: String
    var builtin = false
}

struct SetPlantillas: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var ids: [String]
}

/// Plantillas propias (Documents/templates/<id>.json = {"name","ticket"}) y sets (sets.json), más ejemplos incluidos.
/// El formato del ticket es el mismo que el de Android: se pueden pasar plantillas entre apps copiando el JSON.
final class TemplateStore: ObservableObject {
    @Published var items: [Plantilla] = []
    @Published var sets: [SetPlantillas] = []

    private let dir: URL
    private let setsURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("templates", isDirectory: true)
        setsURL = docs.appendingPathComponent("sets.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var own: [Plantilla] = []
        for f in files where f.pathExtension == "json" {
            if let d = try? Data(contentsOf: f), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                own.append(Plantilla(id: f.deletingPathExtension().lastPathComponent,
                                     name: (o["name"] as? String) ?? f.deletingPathExtension().lastPathComponent))
            }
        }
        own.sort { $0.name.lowercased() < $1.name.lowercased() }
        items = own + Self.builtins.map { Plantilla(id: $0.0, name: $0.1, builtin: true) }
        if let d = try? Data(contentsOf: setsURL), let s = try? JSONDecoder().decode([SetPlantillas].self, from: d) { sets = s } else { sets = [] }
    }

    @discardableResult
    func save(name: String, ticket: Ticket, id: String? = nil) -> String {
        let realId = id ?? "t\(Int(Date().timeIntervalSince1970 * 1000))"
        let tj = (try? JSONSerialization.jsonObject(with: Data(ticket.toJSON(includeTemporary: false).utf8))) ?? [:]
        let o: [String: Any] = ["name": name, "ticket": tj]
        if let d = try? JSONSerialization.data(withJSONObject: o) { try? d.write(to: dir.appendingPathComponent("\(realId).json")) }
        reload()
        return realId
    }

    func load(_ id: String) -> Ticket? {
        if let b = Self.builtins.first(where: { $0.0 == id }) { return b.2() }
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("\(id).json")),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let t = o["ticket"], let td = try? JSONSerialization.data(withJSONObject: t),
              let s = String(data: td, encoding: .utf8) else { return nil }
        return try? Ticket.fromJSON(s)
    }

    func rename(_ id: String, to name: String) {
        let url = dir.appendingPathComponent("\(id).json")
        guard let d = try? Data(contentsOf: url), var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        o["name"] = name
        if let nd = try? JSONSerialization.data(withJSONObject: o) { try? nd.write(to: url) }
        reload()
    }

    func delete(_ id: String) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(id).json"))
        for i in sets.indices { sets[i].ids.removeAll { $0 == id } }
        saveSets()
        reload()
    }

    func name(of id: String) -> String { items.first { $0.id == id }?.name ?? "(eliminada)" }

    func saveSets() {
        if let d = try? JSONEncoder().encode(sets) { try? d.write(to: setsURL) }
    }

    // MARK: ejemplos

    private static func t(_ text: String, size: Int = 24, bold: Bool = false, align: Align = .left, font: FontChoice = .sans,
                          italic: Bool = false) -> Block {
        var b = Block.make(.text); b.text = text; b.size = size; b.bold = bold; b.align = align; b.font = font; b.italic = italic
        return b
    }
    private static func tbl(_ cols: [(Int, Align)], _ rows: [[String]], header: Bool = true, size: Int = 20, border: String = "none") -> Block {
        var b = Block.make(.table)
        b.cols = cols.map { Col(weight: 1, align: $0.1, pct: $0.0, size: 0) }
        b.rows = rows; b.header = header; b.size = size; b.border = border; b.widthFree = true; b.autoFill = true
        return b
    }
    private static func sp(_ h: Int) -> Block { var b = Block.make(.space); b.height = h; return b }

    static let builtins: [(String, String, () -> Ticket)] = [
        ("b_venta", "Ejemplo: Ticket de venta", {
            Ticket(blocks: [
                t("MI NEGOCIO", size: 40, bold: true, align: .center, font: .impact),
                t("RFC · Dirección · Tel.", size: 18, align: .center),
                Block.make(.separator),
                tbl([(15, .left), (55, .left), (30, .right)], [["Cant", "Descripción", "Importe"], ["1", "Producto", "$0.00"]]),
                Block.make(.separator),
                tbl([(60, .left), (40, .right)], [["TOTAL", "$0.00"]], header: false, size: 28),
                t("Gracias por su compra", align: .center),
                { var q = Block.make(.qr); q.sizePct = 40; return q }(),
            ])
        }),
        ("b_recibo", "Ejemplo: Recibo de dinero", {
            Ticket(blocks: [
                t("RECIBO DE DINERO", size: 34, bold: true, align: .center, font: .arial),
                Block.make(.separator),
                t("Folio: ______   Fecha: ___/___/_____", size: 20),
                t("Recibí de: ______________________", size: 22),
                t("La cantidad de: $__________", size: 22, bold: true),
                t("Por concepto de: ________________", size: 22),
                sp(60),
                t("______________________\nFirma", size: 20, align: .center),
            ])
        }),
        ("b_vale", "Ejemplo: Vale de caja", {
            Ticket(blocks: [
                t("VALE DE CAJA", size: 34, bold: true, align: .center, font: .courier),
                { var s = Block.make(.separator); s.sepStyle = "double"; return s }(),
                t("Importe: $__________", size: 24, bold: true),
                t("Concepto: ____________________", size: 22),
                t("Autoriza: ____________________", size: 22),
                sp(50),
                t("Firma: ________________________", size: 20),
            ])
        }),
        ("b_comprobante", "Ejemplo: Comprobante de pago", {
            Ticket(blocks: [
                t("COMPROBANTE DE PAGO", size: 30, bold: true, align: .center),
                Block.make(.separator),
                tbl([(40, .left), (60, .right)], [["Cliente", ""], ["Concepto", ""], ["Forma de pago", ""], ["Monto", "$0.00"]], header: false, border: "lines"),
                t("Este comprobante no es una factura", size: 16, align: .center, italic: true),
            ])
        }),
        ("b_etiqueta", "Ejemplo: Etiqueta de precio", {
            Ticket(blocks: [
                t("PRODUCTO", size: 26, bold: true, align: .center, font: .calibri),
                t("$0.00", size: 64, bold: true, align: .center, font: .black),
                { var b = Block.make(.barcode); b.content = "7501234567890"; b.height = 70; return b }(),
            ])
        }),
    ]
}
