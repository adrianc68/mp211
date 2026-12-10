import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Dibuja el ticket como imagen de `width` puntos de ancho (1 punto = 1 px, fondo blanco).
/// Misma lógica que TicketRenderer.kt de Android.
struct TicketRenderer {
    let width: Int
    private static let maxHeight = 8000

    // MARK: API

    /// Imagen final para papel de `paperDots`. En horizontal se compone en una hoja de pageMm, se gira
    /// y, si queda más ancha que el rollo, se reduce.
    static func renderForPrint(_ t: Ticket, paperDots: Int) -> UIImage {
        guard t.rotation == 90 || t.rotation == 270 else {
            return TicketRenderer(width: paperDots).render(t)
        }
        let w = min(max(t.pageMm * 8, paperDots), 2400)
        let flat = TicketRenderer(width: w).render(t)
        let rot = rotate(flat, degrees: t.rotation)
        let k: CGFloat = rot.size.width > CGFloat(paperDots) ? CGFloat(paperDots) / rot.size.width : 1
        let sw = max(1, rot.size.width * k), sh = max(1, rot.size.height * k)
        return canvas(CGSize(width: CGFloat(paperDots), height: ceil(sh))) { _ in
            rot.draw(in: CGRect(x: (CGFloat(paperDots) - sw) / 2, y: 0, width: sw, height: sh))
        }
    }

    struct Rendered {
        let image: UIImage
        /// Rectángulo (en puntos del ticket) de cada elemento libre, para moverlo y escalarlo sobre la vista previa.
        let free: [(index: Int, rect: CGRect)]
    }

    func render(_ t: Ticket) -> UIImage { renderFull(t).image }

    func renderFull(_ t: Ticket) -> Rendered {
        var parts: [UIImage] = []
        var free: [(Int, Block, UIImage)] = []
        for (i, b) in t.blocks.enumerated() {
            if b.free {
                let raw = b.kind == .image ? image(b, apply: false) : renderBlock(b)
                if let raw = raw, let tight = Self.tight(raw) { free.append((i, b, tight)) }
            } else if let img = renderBlock(b) {
                parts.append(img)
            }
        }
        let flowH = max(1, Int(parts.reduce(0) { $0 + $1.size.height }))
        // tamaño final de cada libre
        var placed: [(Int, CGRect, UIImage)] = []
        var total = flowH
        for (i, b, img) in free {
            let s = CGFloat(b.scale)
            let w = max(1, (img.size.width * s).rounded()), h = max(1, (img.size.height * s).rounded())
            var scaled = Self.canvas(CGSize(width: w, height: h)) { _ in img.draw(in: CGRect(x: 0, y: 0, width: w, height: h)) }
            if b.kind == .image { scaled = ImageFx.apply(scaled, style: b.style) }
            let r = CGRect(x: CGFloat(b.x), y: CGFloat(b.y), width: w, height: h)
            placed.append((i, r, scaled))
            total = max(total, Int(r.maxY) + 1)
        }
        total = min(total, Self.maxHeight)
        let img = Self.canvas(CGSize(width: width, height: total)) { _ in
            var y: CGFloat = 0
            for p in parts { p.draw(at: CGPoint(x: 0, y: y)); y += p.size.height }
            for (_, r, s) in placed { s.draw(in: r, blendMode: .multiply, alpha: 1) }
        }
        return Rendered(image: img, free: placed.map { ($0.0, $0.1) })
    }

    /// Recorta los márgenes blancos de un elemento libre (igual que EscPos.contentBounds en Android).
    static func tight(_ img: UIImage) -> UIImage? {
        let w = Int(img.size.width), h = Int(img.size.height)
        guard w > 0, h > 0, let cg = img.cgImage else { return nil }
        let g = Raster.gray(img, width: w, height: h)
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where g[y * w + x] < 250 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        if maxX < 0 { return nil }
        let r = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        let scaleX = CGFloat(cg.width) / CGFloat(w), scaleY = CGFloat(cg.height) / CGFloat(h)
        let cr = CGRect(x: r.minX * scaleX, y: r.minY * scaleY, width: r.width * scaleX, height: r.height * scaleY)
        guard let c = cg.cropping(to: cr) else { return nil }
        return UIImage(cgImage: c, scale: 1, orientation: .up)
    }

    // MARK: utilidades

    static func canvas(_ size: CGSize, _ draw: (CGContext) -> Void) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let r = UIGraphicsImageRenderer(size: CGSize(width: max(1, size.width), height: max(1, size.height)), format: f)
        return r.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            draw(ctx.cgContext)
        }
    }

    static func rotate(_ img: UIImage, degrees: Int) -> UIImage {
        let w = img.size.width, h = img.size.height
        return canvas(CGSize(width: h, height: w)) { c in
            c.translateBy(x: h / 2, y: w / 2)
            c.rotate(by: CGFloat(degrees) * .pi / 180)
            img.draw(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        }
    }

    private func blank(_ h: Int) -> UIImage { Self.canvas(CGSize(width: width, height: max(1, h))) { _ in } }

    private func place(_ src: UIImage, _ align: Align) -> UIImage {
        if Int(src.size.width) >= width { return src }
        let x: CGFloat
        switch align {
        case .center, .justify: x = (CGFloat(width) - src.size.width) / 2
        case .right: x = CGFloat(width) - src.size.width
        case .left: x = 0
        }
        return Self.canvas(CGSize(width: CGFloat(width), height: src.size.height)) { _ in src.draw(at: CGPoint(x: x, y: 0)) }
    }

    private func stack(_ a: UIImage, _ b: UIImage) -> UIImage {
        Self.canvas(CGSize(width: CGFloat(width), height: a.size.height + b.size.height)) { _ in
            a.draw(at: .zero); b.draw(at: CGPoint(x: 0, y: a.size.height))
        }
    }

    // MARK: bloques

    private func renderBlock(_ b: Block) -> UIImage? {
        switch b.kind {
        case .text: return text(b)
        case .image: return image(b, apply: true)
        case .qr: return qr(b)
        case .barcode: return barcode(b)
        case .drawing: return drawing(b)
        case .table: return table(b)
        case .separator: return separator(b)
        case .space: return blank(b.height)
        }
    }

    private func para(_ align: Align) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byWordWrapping
        switch align {
        case .left: p.alignment = .left
        case .center: p.alignment = .center
        case .right: p.alignment = .right
        case .justify: p.alignment = .justified
        }
        return p
    }

    private func measure(_ s: NSAttributedString, _ w: Int) -> CGFloat {
        ceil(s.boundingRect(with: CGSize(width: CGFloat(w), height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    private func text(_ b: Block) -> UIImage? {
        if b.text.isEmpty { return nil }
        let font = b.font.uiFont(size: CGFloat(b.size), bold: b.bold, italic: b.italic)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: b.invert ? UIColor.white : UIColor.black, .paragraphStyle: para(b.align),
        ]
        if b.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        let s = NSAttributedString(string: b.text, attributes: attrs)
        let pad = b.invert ? 4 : 0
        let h = measure(s, width - 2 * pad) + CGFloat(2 * pad)
        return Self.canvas(CGSize(width: CGFloat(width), height: h)) { c in
            if b.invert { UIColor.black.setFill(); c.fill(CGRect(x: 0, y: 0, width: width, height: Int(h))) }
            s.draw(with: CGRect(x: CGFloat(pad), y: CGFloat(pad), width: CGFloat(width - 2 * pad), height: h),
                   options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
    }

    private func caption(_ text: String) -> UIImage {
        let s = NSAttributedString(string: text, attributes: [
            .font: FontChoice.mono.uiFont(size: 18, bold: false, italic: false), .foregroundColor: UIColor.black, .paragraphStyle: para(.center),
        ])
        let h = measure(s, width) + 4
        return Self.canvas(CGSize(width: CGFloat(width), height: h)) { _ in
            s.draw(with: CGRect(x: 0, y: 2, width: CGFloat(width), height: h), options: [.usesLineFragmentOrigin], context: nil)
        }
    }

    /// Imagen del bloque ya con orientación y recorte (sin filtro).
    private static let sourceCache = NSCache<NSString, UIImage>()

    static func sourceImage(_ b: Block) -> UIImage? {
        guard let d = b.imageData else { return nil }
        let key = "\(b.id.uuidString)-\(d.count)-\(b.crop?.map { String(format: "%.3f", $0) }.joined(separator: ",") ?? "")" as NSString
        if let c = sourceCache.object(forKey: key) { return c }
        guard var ui = UIImage(data: d) else { return nil }
        // orientación EXIF aplicada y, de paso, tamaño acotado (las fotos de 12 MP no hacen falta a 384-576 puntos)
        let k = min(1, 1600 / max(ui.size.width, ui.size.height))
        if k < 1 || ui.imageOrientation != .up {
            let s = CGSize(width: max(1, (ui.size.width * k).rounded()), height: max(1, (ui.size.height * k).rounded()))
            let src = ui
            ui = canvas(s) { _ in src.draw(in: CGRect(origin: .zero, size: s)) }
        }
        if let c = b.crop, c.count == 4, let cg = ui.cgImage {
            let W = CGFloat(cg.width), H = CGFloat(cg.height)
            let r = CGRect(x: c[0] * W, y: c[1] * H, width: (c[2] - c[0]) * W, height: (c[3] - c[1]) * H)
            if r.width > 1, r.height > 1, let cut = cg.cropping(to: r) { ui = UIImage(cgImage: cut) }
        }
        sourceCache.setObject(ui, forKey: key)
        return ui
    }

    /// Imagen a su ancho de impresión (sin filtro).
    static func scaledImage(_ b: Block, paper: Int) -> UIImage? {
        guard let ui = sourceImage(b) else { return nil }
        let tw = max(1, paper * b.widthPct / 100)
        let th = max(1, Int(CGFloat(tw) * ui.size.height / max(1, ui.size.width)))
        guard th <= maxHeight else { return nil }
        return canvas(CGSize(width: tw, height: th)) { _ in ui.draw(in: CGRect(x: 0, y: 0, width: tw, height: th)) }
    }

    private func image(_ b: Block, apply: Bool) -> UIImage? {
        guard var scaled = Self.scaledImage(b, paper: width) else { return nil }
        if apply { scaled = ImageFx.apply(scaled, style: b.style) }
        return place(scaled, b.align)
    }

    /// Aplica la orientación EXIF para que la foto no salga girada.
    static func upright(_ img: UIImage) -> UIImage {
        if img.imageOrientation == .up { return img }
        return canvas(img.size) { _ in img.draw(in: CGRect(origin: .zero, size: img.size)) }
    }

    // CIFilter -> matriz de módulos nítida
    private static let ci = CIContext(options: [.useSoftwareRenderer: true])

    private func modulesImage(_ out: CIImage) -> CGImage? {
        Self.ci.createCGImage(out, from: out.extent)
    }

    private func qr(_ b: Block) -> UIImage? {
        if b.content.isEmpty { return nil }
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(b.content.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage, let cg = modulesImage(out) else { return nil }
        let modules = cg.width
        let target = width * b.sizePct / 100
        let cell = max(1, target / max(1, modules))
        let size = cell * modules
        let quiet = 8
        let img = Self.canvas(CGSize(width: size, height: size + 2 * quiet)) { c in
            c.interpolationQuality = .none
            // los módulos del CIFilter incluyen un margen de 0 (la imagen es exactamente la matriz)
            c.saveGState()
            c.translateBy(x: 0, y: CGFloat(quiet + size))
            c.scaleBy(x: 1, y: -1)
            c.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
            c.restoreGState()
        }
        let placed = place(img, b.align)
        return b.caption ? stack(placed, caption(b.content)) : placed
    }

    private func barcode(_ b: Block) -> UIImage? {
        if b.content.isEmpty { return nil }
        guard let data = b.content.data(using: .ascii) else { return nil }
        let f = CIFilter.code128BarcodeGenerator()
        f.message = data
        f.quietSpace = 0
        guard let out = f.outputImage, let cg = modulesImage(out) else { return nil }
        let modules = cg.width
        let maxW = width - 16
        guard modules <= maxW else { return nil }
        let bar = min(max(maxW / modules, 1), 4)
        let w = bar * modules
        let img = Self.canvas(CGSize(width: w, height: b.height + 8)) { c in
            c.interpolationQuality = .none
            c.draw(cg, in: CGRect(x: 0, y: 4, width: w, height: b.height))
        }
        let placed = place(img, b.align)
        return b.caption ? stack(placed, caption(b.content)) : placed
    }

    private func drawing(_ b: Block) -> UIImage? {
        Self.canvas(CGSize(width: width, height: b.height)) { c in
            c.setLineCap(.round); c.setLineJoin(.round)
            for s in b.strokes where s.points.count >= 2 {
                let col = s.erase ? UIColor.white : UIColor.black
                c.setStrokeColor(col.cgColor); c.setFillColor(col.cgColor)
                c.setLineWidth(CGFloat(s.width))
                if s.points.count == 2 {
                    let r = CGFloat(s.width) / 2
                    c.fillEllipse(in: CGRect(x: s.points[0] - Double(r), y: s.points[1] - Double(r), width: Double(2 * r), height: Double(2 * r)))
                    continue
                }
                c.move(to: CGPoint(x: s.points[0], y: s.points[1]))
                var i = 2
                while i + 1 < s.points.count { c.addLine(to: CGPoint(x: s.points[i], y: s.points[i + 1])); i += 2 }
                c.strokePath()
            }
        }
    }

    private func separator(_ b: Block) -> UIImage? {
        Self.canvas(CGSize(width: width, height: 16)) { c in
            UIColor.black.setStroke()
            c.setLineWidth(2)
            if b.sepStyle == "dashed" { c.setLineDash(phase: 0, lengths: [10, 6]) }
            func line(_ y: CGFloat) { c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: CGFloat(width), y: y)); c.strokePath() }
            if b.sepStyle == "double" { line(6); line(11) } else { line(8) }
        }
    }

    private func table(_ b0: Block) -> UIImage? {
        var b = b0
        b.normalize()
        if b.rows.isEmpty { return nil }
        let n = b.cols.count
        let grid = b.border == "grid"
        let line = 2, pad = 4
        let avail = width - (grid ? (n + 1) * line : 0)
        var widths = [Int](repeating: 0, count: n)
        if b.widthFree {
            let sum = max(1, b.cols.reduce(0) { $0 + $1.pct })
            let k: Double = (b.autoFill || sum > 100) ? 100.0 / Double(sum) : 1
            for i in 0..<n { widths[i] = max(2 * pad + 6, Int(Double(avail) * Double(b.cols[i].pct) * k / 100.0)) }
        } else {
            let tw = max(1, b.cols.reduce(0) { $0 + $1.weight })
            for i in 0..<n { widths[i] = max(2 * pad + 8, avail * b.cols[i].weight / tw) }
            widths[n - 1] += max(0, avail - widths.reduce(0, +))
        }
        let total = widths.reduce(0, +) + (grid ? (n + 1) * line : 0)

        var heights: [CGFloat] = []
        var strings: [[NSAttributedString]] = []
        for (r, row) in b.rows.enumerated() {
            var rowS: [NSAttributedString] = []
            var maxH: CGFloat = 0
            for c in 0..<n {
                let bold = b.header && r == 0
                let size = b.cols[c].size > 0 ? b.cols[c].size : b.size
                let s = NSAttributedString(string: row[c], attributes: [
                    .font: b.font.uiFont(size: CGFloat(size), bold: bold, italic: false),
                    .foregroundColor: UIColor.black,
                    .paragraphStyle: para(b.cols[c].align == .justify ? .left : b.cols[c].align),
                ])
                rowS.append(s)
                maxH = max(maxH, measure(s, max(1, widths[c] - 2 * pad)))
            }
            strings.append(rowS)
            heights.append(max(maxH, 8) + CGFloat(2 * pad))
        }
        let lines = grid || b.border == "lines"
        var totalH = grid ? line : 0
        for (r, h) in heights.enumerated() {
            totalH += Int(h)
            if lines { totalH += (b.header && r == 0 && !grid) ? line * 2 : line }
        }
        let img = Self.canvas(CGSize(width: max(total, 1), height: totalH)) { c in
            UIColor.black.setFill()
            var top = grid ? line : 0
            for (r, rowS) in strings.enumerated() {
                var x = grid ? line : 0
                for (ci, s) in rowS.enumerated() {
                    s.draw(with: CGRect(x: x + pad, y: top + pad, width: widths[ci] - 2 * pad, height: Int(heights[r]) - 2 * pad),
                           options: [.usesLineFragmentOrigin], context: nil)
                    x += widths[ci] + (grid ? line : 0)
                }
                top += Int(heights[r])
                if lines {
                    let t = (b.header && r == 0 && !grid) ? line * 2 : line
                    c.fill(CGRect(x: 0, y: top, width: total, height: t))
                    top += t
                }
            }
            if grid {
                var x = 0
                for i in 0...n {
                    c.fill(CGRect(x: x, y: 0, width: line, height: top))
                    if i < n { x += line + widths[i] }
                }
            }
        }
        if total > width {
            let k = CGFloat(width) / CGFloat(total)
            return Self.canvas(CGSize(width: CGFloat(width), height: ceil(img.size.height * k))) { _ in
                img.draw(in: CGRect(x: 0, y: 0, width: CGFloat(width), height: ceil(img.size.height * k)))
            }
        }
        return place(img, .left)
    }
}
