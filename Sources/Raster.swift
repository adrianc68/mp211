import UIKit

/// Conversión a blanco y negro y comandos ESC/POS (GS v 0 por bandas de 24 filas), igual que EscPos.kt.
enum Raster {
    static let threshold: Float = 140

    /// Escala de grises 8 bits del tamaño dado.
    static func gray(_ img: UIImage, width: Int, height: Int) -> [UInt8] {
        var px = [UInt8](repeating: 255, count: width * height)
        guard let cg = img.cgImage else { return px }
        let space = CGColorSpaceCreateDeviceGray()
        px.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return px
    }

    /// Floyd-Steinberg; devuelve true = punto negro.
    static func floyd(_ g: [UInt8], w: Int, h: Int) -> [Bool] {
        var f = g.map { Float($0) }
        var out = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                let old = f[i]
                let new: Float = old < 128 ? 0 : 255
                out[i] = new == 0
                let e = old - new
                if x + 1 < w { f[i + 1] += e * 7 / 16 }
                if y + 1 < h {
                    if x > 0 { f[i + w - 1] += e * 3 / 16 }
                    f[i + w] += e * 5 / 16
                    if x + 1 < w { f[i + w + 1] += e / 16 }
                }
            }
        }
        return out
    }

    static func dithered(_ img: UIImage) -> UIImage {
        let w = Int(img.size.width), h = Int(img.size.height)
        guard w > 0, h > 0 else { return img }
        let black = floyd(gray(img, width: w, height: h), w: w, h: h)
        var px = [UInt8](repeating: 255, count: w * h)
        for i in 0..<px.count where black[i] { px[i] = 0 }
        let space = CGColorSpaceCreateDeviceGray()
        let data = Data(px) as CFData
        guard let prov = CGDataProvider(data: data),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: prov,
                               decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return img }
        return UIImage(cgImage: cg)
    }

    /// Trabajo completo: ESC @, imagen, avance y corte.
    static func job(_ img: UIImage, dots: Int, cut: Bool, feedLines: Int) -> Data {
        let h = max(1, Int((img.size.height * CGFloat(dots) / max(1, img.size.width)).rounded()))
        let g = gray(img, width: dots, height: h)
        let widthBytes = dots / 8
        var out = Data([0x1B, 0x40])
        var y = 0
        while y < h {
            let rows = min(24, h - y)
            out.append(contentsOf: [0x1D, 0x76, 0x30, 0x00, UInt8(widthBytes & 0xFF), UInt8(widthBytes >> 8),
                                    UInt8(rows & 0xFF), UInt8(rows >> 8)])
            for r in y..<(y + rows) {
                let start = r * dots
                for bx in 0..<widthBytes {
                    var b: UInt8 = 0
                    for bit in 0..<8 where Float(g[start + bx * 8 + bit]) < threshold { b |= UInt8(0x80 >> bit) }
                    out.append(b)
                }
            }
            y += rows
        }
        out.append(contentsOf: [0x1B, 0x64, UInt8(min(max(feedLines, 0), 255))])
        if cut { out.append(contentsOf: [0x1D, 0x56, 0x01]) }
        return out
    }
}
