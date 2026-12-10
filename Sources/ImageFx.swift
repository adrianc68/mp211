import UIKit

/// Forma de pasar los grises a puntos negros (mismos modos que Android).
enum DitherMode: String, CaseIterable, Identifiable {
    case floyd, atkinson, stucki, bayer, halftone, threshold, sketch
    var id: String { rawValue }
    var label: String {
        switch self {
        case .floyd: return "Floyd-Steinberg"
        case .atkinson: return "Atkinson"
        case .stucki: return "Stucki"
        case .bayer: return "Trama ordenada"
        case .halftone: return "Medio tono"
        case .threshold: return "Blanco y negro"
        case .sketch: return "Contornos"
        }
    }
}

struct ImageStyle: Equatable {
    var mode: DitherMode = .floyd
    var brightness = 0     // -100...100
    var contrast = 0       // -100...100
    var sharpen = 0        // 0...100
    var autoLevels = false

    func summary() -> String {
        func signed(_ v: Int) -> String { v > 0 ? "+\(v)" : "\(v)" }
        var p = [mode.label]
        if autoLevels { p.append("auto-contraste") }
        if brightness != 0 { p.append("brillo \(signed(brightness))") }
        if contrast != 0 { p.append("contraste \(signed(contrast))") }
        if sharpen != 0 { p.append("nitidez \(sharpen)") }
        return p.joined(separator: " · ")
    }
}

struct ImagePreset: Identifiable {
    let label: String
    let style: ImageStyle
    var id: String { label }
}

/// Filtros y tramados para impresoras térmicas (solo blanco y negro). Port de ImageFx.kt.
enum ImageFx {
    static let threshold: Float = 140

    static let presets: [ImagePreset] = [
        ImagePreset(label: "Floyd-Steinberg", style: ImageStyle(mode: .floyd)),
        ImagePreset(label: "Floyd + auto-contraste", style: ImageStyle(mode: .floyd, autoLevels: true)),
        ImagePreset(label: "Atkinson", style: ImageStyle(mode: .atkinson)),
        ImagePreset(label: "Atkinson + auto-contraste", style: ImageStyle(mode: .atkinson, autoLevels: true)),
        ImagePreset(label: "Stucki (suave)", style: ImageStyle(mode: .stucki, autoLevels: true)),
        ImagePreset(label: "Trama ordenada", style: ImageStyle(mode: .bayer, autoLevels: true)),
        ImagePreset(label: "Medio tono (periódico)", style: ImageStyle(mode: .halftone, autoLevels: true)),
        ImagePreset(label: "Más claro", style: ImageStyle(mode: .floyd, brightness: 30, autoLevels: true)),
        ImagePreset(label: "Más oscuro", style: ImageStyle(mode: .floyd, brightness: -25, autoLevels: true)),
        ImagePreset(label: "Alto contraste", style: ImageStyle(mode: .atkinson, contrast: 40, sharpen: 40, autoLevels: true)),
        ImagePreset(label: "Nítido", style: ImageStyle(mode: .floyd, sharpen: 60, autoLevels: true)),
        ImagePreset(label: "Blanco y negro", style: ImageStyle(mode: .threshold, autoLevels: true)),
        ImagePreset(label: "Contornos (dibujo)", style: ImageStyle(mode: .sketch, autoLevels: true)),
    ]

    /// Imagen del mismo tamaño solo con blanco y negro.
    static func apply(_ img: UIImage, style: ImageStyle) -> UIImage {
        let w = Int(img.size.width), h = Int(img.size.height)
        guard w > 0, h > 0 else { return img }
        let black = toBlack(img, style: style)
        var px = [UInt8](repeating: 255, count: w * h)
        for i in 0..<px.count where black[i] { px[i] = 0 }
        guard let prov = CGDataProvider(data: Data(px) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                               provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return img }
        return UIImage(cgImage: cg)
    }

    static func toBlack(_ img: UIImage, style: ImageStyle) -> [Bool] {
        let w = Int(img.size.width), h = Int(img.size.height)
        var g = Raster.gray(img, width: w, height: h).map { Float($0) }
        if style.autoLevels { autoLevels(&g) }
        if style.brightness != 0 || style.contrast != 0 { brightnessContrast(&g, style.brightness, style.contrast) }
        if style.sharpen > 0 { sharpen(&g, w, h, Float(style.sharpen) / 50) }
        switch style.mode {
        case .floyd: return diffuse(&g, w, h, floyd, 16)
        case .atkinson: return diffuse(&g, w, h, atkinson, 8)
        case .stucki: return diffuse(&g, w, h, stucki, 42)
        case .bayer: return ordered(g, w, h, bayer8, 8)
        case .halftone: return ordered(g, w, h, halftoneCell, halftoneSize)
        case .threshold: return g.map { $0 < threshold }
        case .sketch: return edges(g, w, h)
        }
    }

    // MARK: ajustes

    private static func autoLevels(_ g: inout [Float]) {
        var hist = [Int](repeating: 0, count: 256)
        for v in g { hist[min(max(Int(v), 0), 255)] += 1 }
        let cut = Int(Double(g.count) * 0.01)
        var lo = 0, acc = 0
        while lo < 255 && acc + hist[lo] <= cut { acc += hist[lo]; lo += 1 }
        var hi = 255; acc = 0
        while hi > 0 && acc + hist[hi] <= cut { acc += hist[hi]; hi -= 1 }
        if hi - lo < 16 { return }
        let scale = 255 / Float(hi - lo)
        for i in g.indices { g[i] = min(max((g[i] - Float(lo)) * scale, 0), 255) }
    }

    private static func brightnessContrast(_ g: inout [Float], _ brightness: Int, _ contrast: Int) {
        let b = Float(brightness) * 1.28
        let c = min(max(Float(contrast) * 1.28, -254), 254)
        let f = (259 * (c + 255)) / (255 * (259 - c))
        for i in g.indices { g[i] = min(max(f * (g[i] + b - 128) + 128, 0), 255) }
    }

    private static func sharpen(_ g: inout [Float], _ w: Int, _ h: Int, _ amount: Float) {
        let blur = boxBlur(g, w, h)
        for i in g.indices { g[i] = min(max(g[i] + amount * (g[i] - blur[i]), 0), 255) }
    }

    private static func boxBlur(_ g: [Float], _ w: Int, _ h: Int) -> [Float] {
        var out = [Float](repeating: 0, count: g.count)
        for y in 0..<h {
            for x in 0..<w {
                var sum: Float = 0, n: Float = 0
                for dy in -1...1 {
                    let yy = y + dy
                    if yy < 0 || yy >= h { continue }
                    for dx in -1...1 {
                        let xx = x + dx
                        if xx < 0 || xx >= w { continue }
                        sum += g[yy * w + xx]; n += 1
                    }
                }
                out[y * w + x] = sum / n
            }
        }
        return out
    }

    // MARK: tramados

    private static let floyd: [(Int, Int, Int)] = [(1, 0, 7), (-1, 1, 3), (0, 1, 5), (1, 1, 1)]
    private static let atkinson: [(Int, Int, Int)] = [(1, 0, 1), (2, 0, 1), (-1, 1, 1), (0, 1, 1), (1, 1, 1), (0, 2, 1)]
    private static let stucki: [(Int, Int, Int)] = [
        (1, 0, 8), (2, 0, 4), (-2, 1, 2), (-1, 1, 4), (0, 1, 8), (1, 1, 4), (2, 1, 2),
        (-2, 2, 1), (-1, 2, 2), (0, 2, 4), (1, 2, 2), (2, 2, 1),
    ]

    private static func diffuse(_ g: inout [Float], _ w: Int, _ h: Int, _ kernel: [(Int, Int, Int)], _ divisor: Float) -> [Bool] {
        var black = [Bool](repeating: false, count: g.count)
        for y in 0..<h {
            let ltr = y % 2 == 0
            var x = ltr ? 0 : w - 1
            while x >= 0 && x < w {
                let i = y * w + x
                let old = g[i]
                let isBlack = old < 128
                black[i] = isBlack
                let err = old - (isBlack ? 0 : 255)
                for k in kernel {
                    let xx = ltr ? x + k.0 : x - k.0
                    let yy = y + k.1
                    if xx < 0 || xx >= w || yy >= h { continue }
                    g[yy * w + xx] += err * Float(k.2) / divisor
                }
                x += ltr ? 1 : -1
            }
        }
        return black
    }

    private static let bayer8: [Int] = {
        var n = 1
        var m = [0]
        while n < 8 {
            let n2 = n * 2
            var next = [Int](repeating: 0, count: n2 * n2)
            for y in 0..<n2 {
                for x in 0..<n2 {
                    let base = 4 * m[(y % n) * n + (x % n)]
                    let q: Int
                    if y < n && x < n { q = 0 } else if y < n { q = 2 } else if x < n { q = 3 } else { q = 1 }
                    next[y * n2 + x] = base + q
                }
            }
            m = next; n = n2
        }
        return m
    }()

    private static let halftoneSize = 6
    private static let halftoneCell: [Int] = {
        let n = halftoneSize
        let c = Float(n - 1) / 2
        let order = (0..<(n * n)).sorted { a, b in
            let da = hypot(Float(a % n) - c, Float(a / n) - c), db = hypot(Float(b % n) - c, Float(b / n) - c)
            return da != db ? da < db : a < b
        }
        var m = [Int](repeating: 0, count: n * n)
        for (rank, idx) in order.enumerated() { m[idx] = rank }
        return m
    }()

    private static func ordered(_ g: [Float], _ w: Int, _ h: Int, _ matrix: [Int], _ n: Int) -> [Bool] {
        let levels = Float(n * n)
        var out = [Bool](repeating: false, count: g.count)
        for i in 0..<g.count {
            let x = i % w, y = i / w
            let rank = matrix[(y % n) * n + (x % n)]
            out[i] = (255 - g[i]) > (Float(rank) + 0.5) * 255 / levels
        }
        return out
    }

    private static func edges(_ g: [Float], _ w: Int, _ h: Int) -> [Bool] {
        let s = boxBlur(g, w, h)
        var black = [Bool](repeating: false, count: g.count)
        func at(_ x: Int, _ y: Int) -> Float { s[min(max(y, 0), h - 1) * w + min(max(x, 0), w - 1)] }
        for y in 0..<h {
            for x in 0..<w {
                let gx = (at(x + 1, y - 1) + 2 * at(x + 1, y) + at(x + 1, y + 1)) - (at(x - 1, y - 1) + 2 * at(x - 1, y) + at(x - 1, y + 1))
                let gy = (at(x - 1, y + 1) + 2 * at(x, y + 1) + at(x + 1, y + 1)) - (at(x - 1, y - 1) + 2 * at(x, y - 1) + at(x + 1, y - 1))
                black[y * w + x] = abs(gx) + abs(gy) > 110
            }
        }
        return black
    }
}
