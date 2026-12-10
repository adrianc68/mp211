import Foundation
import UIKit

// Modelo de ticket 100% compatible con el JSON de la app Android (MP211Print):
// {"blocks":[{"type":"text",...}], "rotation":0|90|270, "pageMm":100}

enum Align: String, CaseIterable, Identifiable {
    case left, center, right, justify
    var id: String { rawValue }
    var label: String {
        switch self {
        case .left: return "Izq."
        case .center: return "Centro"
        case .right: return "Der."
        case .justify: return "Justif."
        }
    }
}

/// Mismas claves que Android. Las que no existen en iOS usan la fuente más parecida.
enum FontChoice: String, CaseIterable, Identifiable {
    case sans, serif, mono, arial, times, courier, verdana, calibri, impact, black, condensed, light, cursive
    var id: String { rawValue }

    var label: String {
        switch self {
        case .sans: return "Sans (sistema)"
        case .serif: return "Serif (sistema)"
        case .mono: return "Mono (sistema)"
        case .arial: return "Arial"
        case .times: return "Times New Roman"
        case .courier: return "Courier New"
        case .verdana: return "Verdana"
        case .calibri: return "Calibri (similar)"
        case .impact: return "Impact"
        case .black: return "Negra ancha"
        case .condensed: return "Condensada"
        case .light: return "Fina"
        case .cursive: return "Cursiva"
        }
    }

    /// Nombres PostScript: regular, negrita, cursiva, negrita cursiva (se prueba en orden hasta que exista).
    private var families: [[String]]? {
        switch self {
        case .arial: return [["ArialMT"], ["Arial-BoldMT"], ["Arial-ItalicMT"], ["Arial-BoldItalicMT"]]
        case .times: return [["TimesNewRomanPSMT"], ["TimesNewRomanPS-BoldMT"], ["TimesNewRomanPS-ItalicMT"], ["TimesNewRomanPS-BoldItalicMT"]]
        case .courier: return [["CourierNewPSMT"], ["CourierNewPS-BoldMT"], ["CourierNewPS-ItalicMT"], ["CourierNewPS-BoldItalicMT"]]
        case .verdana: return [["Verdana"], ["Verdana-Bold"], ["Verdana-Italic"], ["Verdana-BoldItalic"]]
        case .calibri: return [["AvenirNext-Regular"], ["AvenirNext-Bold"], ["AvenirNext-Italic"], ["AvenirNext-BoldItalic"]]
        case .impact: return [["Impact", "HelveticaNeue-CondensedBlack"], ["Impact", "HelveticaNeue-CondensedBlack"],
                              ["Impact", "HelveticaNeue-CondensedBlack"], ["Impact", "HelveticaNeue-CondensedBlack"]]
        case .black: return [["Arial-Black", "AvenirNext-Heavy"], ["Arial-Black", "AvenirNext-Heavy"],
                             ["Arial-Black", "AvenirNext-HeavyItalic"], ["Arial-Black", "AvenirNext-HeavyItalic"]]
        case .condensed: return [["HelveticaNeue-CondensedBold", "AvenirNextCondensed-Medium"], ["HelveticaNeue-CondensedBold"],
                                 ["AvenirNextCondensed-Italic"], ["AvenirNextCondensed-BoldItalic"]]
        case .light: return [["HelveticaNeue-Light"], ["HelveticaNeue-Medium"], ["HelveticaNeue-LightItalic"], ["HelveticaNeue-MediumItalic"]]
        case .cursive: return [["SnellRoundhand"], ["SnellRoundhand-Bold"], ["SnellRoundhand"], ["SnellRoundhand-Bold"]]
        default: return nil
        }
    }

    func uiFont(size: CGFloat, bold: Bool, italic: Bool) -> UIFont {
        if let fam = families {
            let i = (bold ? 1 : 0) + (italic ? 2 : 0)
            // orden del arreglo: 0 regular, 1 negrita, 2 cursiva, 3 negrita cursiva
            let idx = i == 1 ? 1 : (i == 2 ? 2 : (i == 3 ? 3 : 0))
            for name in fam[idx] {
                if let f = UIFont(name: name, size: size) { return f }
            }
        }
        let design: UIFontDescriptor.SystemDesign? = {
            switch self {
            case .serif: return .serif
            case .mono: return .monospaced
            default: return nil
            }
        }()
        var d = UIFont.systemFont(ofSize: size).fontDescriptor
        if let design = design, let dd = d.withDesign(design) { d = dd }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if let dt = d.withSymbolicTraits(traits) { d = dt }
        return UIFont(descriptor: d, size: size)
    }
}

enum BlockKind: String, CaseIterable {
    case text, image, qr, barcode, drawing, table, separator, space
    var label: String {
        switch self {
        case .text: return "Texto"
        case .image: return "Imagen"
        case .qr: return "Código QR"
        case .barcode: return "Código de barras"
        case .drawing: return "Dibujo"
        case .table: return "Tabla"
        case .separator: return "Línea"
        case .space: return "Espacio"
        }
    }
    var icon: String {
        switch self {
        case .text: return "textformat"
        case .image: return "photo"
        case .qr: return "qrcode"
        case .barcode: return "barcode"
        case .drawing: return "pencil.tip"
        case .table: return "tablecells"
        case .separator: return "minus"
        case .space: return "arrow.up.and.down"
        }
    }
}

struct Col: Equatable {
    var weight = 1
    var align: Align = .left
    var pct = 25
    var size = 0
}

struct Stroke: Equatable {
    var width: Double
    var erase: Bool
    var points: [Double]
}

struct Block: Identifiable, Equatable {
    var id = UUID()
    var kind: BlockKind

    // modo libre
    var free = false
    var x = 0.0
    var y = 0.0
    var scale = 1.0

    // texto
    var text = ""
    var size = 24
    var bold = false
    var italic = false
    var underline = false
    var align: Align = .left
    var font: FontChoice = .sans
    var invert = false

    // imagen
    var imageData: Data?
    var widthPct = 100
    var style = ImageStyle()
    var crop: [Double]?   // izq, arriba, der, abajo (0...1)
    var temporary = false   // foto de la cámara: no se guarda en el borrador ni en plantillas

    // qr / código de barras
    var content = ""
    var sizePct = 60
    var caption = false

    // barcode / dibujo / espacio
    var height = 80

    // línea
    var sepStyle = "dashed"

    // dibujo
    var strokes: [Stroke] = []

    // tabla
    var cols: [Col] = [Col(weight: 2, align: .left, pct: 60, size: 0), Col(weight: 1, align: .right, pct: 40, size: 0)]
    var rows: [[String]] = [["Concepto", "Importe"], ["Café", "$30"], ["Pan", "$12"]]
    var header = true
    var border = "lines"       // none | lines | grid
    var widthFree = false
    var autoFill = false

    static func make(_ kind: BlockKind) -> Block {
        var b = Block(kind: kind)
        switch kind {
        case .text: b.text = "Texto"
        case .qr: b.content = "https://"; b.align = .center
        case .barcode: b.content = "123456789"; b.height = 80; b.align = .center; b.caption = true
        case .drawing: b.height = 300
        case .table: b.size = 20
        case .space: b.height = 24
        case .image: b.align = .center
        default: break
        }
        return b
    }

    /// Nombre del bloque en su tarjeta (igual que Android).
    var label: String {
        switch kind {
        case .image: return temporary ? "Foto (temporal)" : "Imagen"
        default: return kind.label
        }
    }

    var title: String {
        switch kind {
        case .text: return text.isEmpty ? "Texto" : String(text.prefix(40))
        case .qr, .barcode: return content.isEmpty ? kind.label : "\(kind.label): \(content.prefix(30))"
        case .table: return "Tabla \(cols.count)×\(rows.count)"
        case .space: return "Espacio \(height) px"
        default: return kind.label
        }
    }
}

struct Ticket: Equatable {
    var blocks: [Block] = []
    /// 0 = vertical, 90 / 270 = horizontal (se compone en una hoja de pageMm y se gira al imprimir)
    var rotation = 0
    var pageMm = 100

    static let ejemplo = Ticket(blocks: {
        var t = Block.make(.text); t.text = "MI NEGOCIO"; t.size = 40; t.bold = true; t.align = .center
        var g = Block.make(.text); g.text = "Gracias por su compra"; g.align = .center
        var q = Block.make(.qr); q.sizePct = 50
        return [t, g, Block.make(.separator), q]
    }())
}

// MARK: - JSON

private func num(_ o: [String: Any], _ k: String) -> NSNumber? { o[k] as? NSNumber }
private func int(_ o: [String: Any], _ k: String, _ d: Int) -> Int { num(o, k)?.intValue ?? d }
private func dbl(_ o: [String: Any], _ k: String, _ d: Double) -> Double { num(o, k)?.doubleValue ?? d }
private func bool(_ o: [String: Any], _ k: String, _ d: Bool = false) -> Bool { num(o, k)?.boolValue ?? d }
private func str(_ o: [String: Any], _ k: String) -> String { (o[k] as? String) ?? "" }
private func clamp(_ v: Int, _ a: Int, _ b: Int) -> Int { min(max(v, a), b) }

extension Ticket {
    enum JSONError: Error, LocalizedError {
        case invalid
        var errorDescription: String? { "JSON de ticket no válido" }
    }

    /// Acepta {"blocks":[...]} o directamente [...].
    static func fromJSON(_ text: String) throws -> Ticket {
        guard let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let any = try? JSONSerialization.jsonObject(with: data) else { throw JSONError.invalid }
        var t = Ticket()
        var arr: [[String: Any]] = []
        if let a = any as? [[String: Any]] {
            arr = a
        } else if let o = any as? [String: Any], let a = o["blocks"] as? [[String: Any]] {
            arr = a
            let r = int(o, "rotation", 0)
            t.rotation = (r == 90 || r == 270) ? r : 0
            t.pageMm = clamp(int(o, "pageMm", 100), 40, 300)
        } else { throw JSONError.invalid }
        for o in arr {
            guard var b = Block.parse(o) else { continue }
            b.free = bool(o, "free")
            b.x = dbl(o, "x", 0)
            b.y = max(0, dbl(o, "y", 0))
            b.scale = min(max(dbl(o, "scale", 1), 0.1), 10)
            if b.kind == .image { b.temporary = bool(o, "temporary") }
            t.blocks.append(b)
        }
        return t
    }

    func toJSON(includeTemporary: Bool = true) -> String {
        var arr: [[String: Any]] = []
        for b in blocks {
            if !includeTemporary && b.kind == .image && b.temporary { continue }
            var o = b.toJSON()
            if b.free { o["free"] = true; o["x"] = b.x; o["y"] = b.y; o["scale"] = b.scale }
            if b.kind == .image && b.temporary { o["temporary"] = true }
            arr.append(o)
        }
        let root: [String: Any] = ["blocks": arr, "rotation": rotation, "pageMm": pageMm]
        let d = (try? JSONSerialization.data(withJSONObject: root)) ?? Data()
        return String(data: d, encoding: .utf8) ?? "{}"
    }
}

extension Block {
    static func parse(_ o: [String: Any]) -> Block? {
        let type = str(o, "type").lowercased()
        func al(_ d: Align) -> Align { Align(rawValue: str(o, "align").lowercased()) ?? d }
        func fo() -> FontChoice { FontChoice(rawValue: str(o, "font").lowercased()) ?? .sans }
        switch type {
        case "text":
            var b = Block(kind: .text)
            b.text = str(o, "text"); b.size = clamp(int(o, "size", 24), 8, 200)
            b.bold = bool(o, "bold"); b.italic = bool(o, "italic"); b.underline = bool(o, "underline")
            b.align = al(.left); b.font = fo(); b.invert = bool(o, "invert")
            return b
        case "image":
            var b = Block(kind: .image)
            let s = str(o, "data")
            if !s.isEmpty {
                let raw = s.components(separatedBy: "base64,").last ?? s
                b.imageData = Data(base64Encoded: raw, options: .ignoreUnknownCharacters)
            }
            b.widthPct = clamp(int(o, "width", 100), 5, 100)
            b.align = al(.center)
            let fallback: DitherMode = bool(o, "dither", true) ? .floyd : .threshold
            b.style = ImageStyle(mode: DitherMode(rawValue: str(o, "filter").lowercased()) ?? fallback,
                                 brightness: clamp(int(o, "brightness", 0), -100, 100),
                                 contrast: clamp(int(o, "contrast", 0), -100, 100),
                                 sharpen: clamp(int(o, "sharpen", 0), 0, 100),
                                 autoLevels: bool(o, "auto"))
            if let c = o["crop"] as? [NSNumber], c.count == 4 { b.crop = c.map { $0.doubleValue } }
            return b
        case "qr":
            var b = Block(kind: .qr)
            b.content = str(o, "content"); b.sizePct = clamp(int(o, "size", 60), 10, 100)
            b.align = al(.center); b.caption = bool(o, "caption")
            return b
        case "barcode":
            var b = Block(kind: .barcode)
            b.content = str(o, "content"); b.height = clamp(int(o, "height", 80), 16, 400)
            b.align = al(.center); b.caption = bool(o, "caption", true)
            return b
        case "drawing":
            var b = Block(kind: .drawing)
            b.height = clamp(int(o, "height", 300), 40, 2000)
            for s in (o["strokes"] as? [[String: Any]]) ?? [] {
                let p = (s["p"] as? [NSNumber])?.map { $0.doubleValue } ?? []
                b.strokes.append(Stroke(width: dbl(s, "w", 4), erase: bool(s, "erase"), points: p))
            }
            return b
        case "table":
            var b = Block(kind: .table)
            let rowsAny = (o["rows"] as? [Any]) ?? []
            b.rows = rowsAny.map { r in
                if let a = r as? [Any] { return a.map { "\($0)" } }
                return ["\(r)"]
            }
            if let cs = o["cols"] as? [[String: Any]], !cs.isEmpty {
                b.cols = cs.map {
                    Col(weight: clamp(int($0, "w", 1), 1, 20), align: Align(rawValue: str($0, "align").lowercased()) ?? .left,
                        pct: clamp(int($0, "pct", 25), 5, 100), size: clamp(int($0, "size", 0), 0, 60))
                }
            } else {
                let n = clamp(b.rows.map { $0.count }.max() ?? 1, 1, 8)
                b.cols = Array(repeating: Col(), count: n)
            }
            b.header = bool(o, "header", true); b.size = clamp(int(o, "size", 20), 6, 60)
            b.font = fo(); b.border = str(o, "border").isEmpty ? "lines" : str(o, "border").lowercased()
            b.widthFree = str(o, "widthMode").lowercased() == "free"
            b.autoFill = bool(o, "autoFill")
            b.normalize()
            return b
        case "separator", "line":
            var b = Block(kind: .separator)
            b.sepStyle = str(o, "style").isEmpty ? "dashed" : str(o, "style").lowercased()
            return b
        case "space", "spacer":
            var b = Block(kind: .space)
            b.height = clamp(int(o, "height", 24), 1, 1000)
            return b
        default:
            return nil
        }
    }

    mutating func normalize() {
        if cols.isEmpty { cols = [Col()] }
        for i in rows.indices {
            while rows[i].count < cols.count { rows[i].append("") }
            while rows[i].count > cols.count { rows[i].removeLast() }
        }
    }

    func toJSON() -> [String: Any] {
        switch kind {
        case .text:
            return ["type": "text", "text": text, "size": size, "bold": bold, "italic": italic, "underline": underline,
                    "align": align.rawValue, "font": font.rawValue, "invert": invert]
        case .image:
            var o: [String: Any] = ["type": "image", "data": imageData?.base64EncodedString() ?? "", "width": widthPct,
                                    "align": align.rawValue, "dither": style.mode != .threshold, "filter": style.mode.rawValue,
                                    "brightness": style.brightness, "contrast": style.contrast, "sharpen": style.sharpen, "auto": style.autoLevels]
            if let c = crop { o["crop"] = c }
            return o
        case .qr:
            return ["type": "qr", "content": content, "size": sizePct, "align": align.rawValue, "caption": caption]
        case .barcode:
            return ["type": "barcode", "content": content, "height": height, "align": align.rawValue, "caption": caption]
        case .drawing:
            return ["type": "drawing", "height": height,
                    "strokes": strokes.map { ["w": $0.width, "erase": $0.erase, "p": $0.points] as [String: Any] }]
        case .table:
            var t = self; t.normalize()
            return ["type": "table", "size": t.size, "font": t.font.rawValue, "border": t.border,
                    "widthMode": t.widthFree ? "free" : "normal", "autoFill": t.autoFill, "header": t.header,
                    "cols": t.cols.map { ["w": $0.weight, "pct": $0.pct, "size": $0.size, "align": $0.align.rawValue] as [String: Any] },
                    "rows": t.rows]
        case .separator:
            return ["type": "separator", "style": sepStyle]
        case .space:
            return ["type": "space", "height": height]
        }
    }

    /// Reparte el % restante entre las demás columnas para que la tabla sume 100.
    mutating func rebalance(changed i: Int, value: Int) {
        let n = cols.count
        if n == 1 { cols[0].pct = 100; return }
        let minP = 5
        let v = min(max(value, minP), 100 - minP * (n - 1))
        cols[i].pct = v
        let others = cols.indices.filter { $0 != i }
        let rest = 100 - v
        let old = max(1, others.reduce(0) { $0 + cols[$1].pct })
        var given = 0
        for (k, j) in others.enumerated() {
            if k == others.count - 1 {
                cols[j].pct = max(minP, rest - given)
            } else {
                let share = max(minP, Int(Double(rest) * Double(cols[j].pct) / Double(old)))
                cols[j].pct = share
                given += share
            }
        }
        let diff = cols.reduce(0) { $0 + $1.pct } - 100
        if diff != 0, let big = others.max(by: { cols[$0].pct < cols[$1].pct }) {
            cols[big].pct = max(minP, cols[big].pct - diff)
        }
    }
}
