import SwiftUI

/// Tarjeta de un elemento (igual que card() de EditorActivity): encabezado con ▲ ▼ ✕, "Libre" y sus controles.
struct BlockCard: View {
    let index: Int
    @Binding var block: Block
    let dots: Int
    let onMove: (Int) -> Void
    let onDelete: () -> Void
    let onPick: () -> Void
    let onCamera: () -> Void
    let onCrop: () -> Void
    let onFilter: () -> Void

    @State private var penWidth = 4
    @State private var eraser = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(index + 1). \(block.label)").font(.system(size: 15, weight: .bold))
                Spacer()
                Button { onMove(-1) } label: { Image(systemName: "chevron.up").padding(8) }.buttonStyle(.plain)
                Button { onMove(1) } label: { Image(systemName: "chevron.down").padding(8) }.buttonStyle(.plain)
                Button { onDelete() } label: { Image(systemName: "xmark").padding(8) }.buttonStyle(.plain)
            }
            CheckRow(title: "Libre: mover y escalar en la vista previa", isOn: Binding(
                get: { block.free },
                set: { v in
                    block.free = v
                    if v && block.x == 0 && block.y == 0 { block.x = 16; block.y = 16 }
                }))
            if block.free {
                SeekRow(label: "Escala", range: 15...800, value: Binding(
                    get: { Int((block.scale * 100).rounded()) }, set: { block.scale = Double($0) / 100 }), unit: " %")
            }
            switch block.kind {
            case .text: textControls
            case .image: imageControls
            case .qr: qrControls
            case .barcode: barcodeControls
            case .drawing: drawingControls
            case .table: tableControls
            case .separator:
                ChoiceRow(label: "Estilo", options: [("Continua", "solid"), ("Punteada", "dashed"), ("Doble", "double")], selection: $block.sepStyle)
            case .space:
                SeekRow(label: "Alto", range: 4...400, value: $block.height, unit: " px")
            }
        }
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 10)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Pal.cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .environment(\.colorScheme, .light)
        .foregroundColor(.black)
    }

    private func aligns(_ sel: Binding<Align>, justify: Bool = false) -> some View {
        ChoiceRow(label: "Alineación",
                  options: justify ? [("Izq.", Align.left), ("Centro", .center), ("Der.", .right), ("Justif.", .justify)]
                                   : [("Izq.", Align.left), ("Centro", .center), ("Der.", .right)],
                  selection: sel)
    }

    private func fontMenu(_ sel: Binding<FontChoice>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Fuente").font(.subheadline)
            Menu {
                ForEach(FontChoice.allCases) { f in
                    Button { sel.wrappedValue = f } label: {
                        Text(f.label)
                    }
                }
            } label: {
                HStack {
                    Text(sel.wrappedValue.label)
                        .font(Font(sel.wrappedValue.uiFont(size: 17, bold: false, italic: false)))
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.footnote)
                }
                .padding(8)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Pal.cardBorder))
            }
        }
        .padding(.top, 6)
    }

    // MARK: texto

    private var textControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextEditor(text: $block.text)
                .frame(minHeight: 70)
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Pal.cardBorder))
            SeekRow(label: "Tamaño", range: 12...96, value: $block.size, unit: " px")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    CheckRow(title: "Negrita", isOn: $block.bold).fixedSize()
                    CheckRow(title: "Cursiva", isOn: $block.italic).fixedSize()
                    CheckRow(title: "Subrayado", isOn: $block.underline).fixedSize()
                    CheckRow(title: "Invertido", isOn: $block.invert).fixedSize()
                }
            }
            fontMenu($block.font)
            aligns($block.align, justify: true)
        }
    }

    // MARK: imagen

    private var imageControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            if block.imageData != nil, let ui = TicketRenderer.sourceImage(block) {
                Image(uiImage: ui).resizable().scaledToFit().frame(maxHeight: 160)
                HStack { TonalButton(title: block.crop == nil ? "Recortar" : "Cambiar recorte", action: onCrop); Spacer() }
            }
            HStack {
                if block.temporary {
                    TonalButton(title: block.imageData == nil ? "Tomar foto" : "Tomar otra foto", action: onCamera)
                } else {
                    TonalButton(title: block.imageData == nil ? "Elegir imagen" : "Cambiar imagen", action: onPick)
                }
                Spacer()
            }
            SeekRow(label: "Ancho", range: 10...100, value: $block.widthPct, unit: " %")
            aligns($block.align)
            Text("Filtro: \(block.style.summary())").font(.system(size: 15, weight: .bold)).padding(.top, 8)
            if block.imageData != nil {
                HStack { TonalButton(title: "Elegir filtro (ver todos)", action: onFilter); Spacer() }
            }
            ChoiceRow(label: "Tramado", options: DitherMode.allCases.map { ($0.label, $0) }, selection: $block.style.mode)
            SeekRow(label: "Brillo", range: -100...100, value: $block.style.brightness)
            SeekRow(label: "Contraste", range: -100...100, value: $block.style.contrast)
            SeekRow(label: "Nitidez", range: 0...100, value: $block.style.sharpen)
            CheckRow(title: "Auto-contraste", isOn: $block.style.autoLevels)
        }
    }

    // MARK: QR / código de barras

    private var qrControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Contenido del QR (URL, texto…)", text: $block.content)
                .textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
            SeekRow(label: "Tamaño", range: 20...100, value: $block.sizePct, unit: " %")
            aligns($block.align)
            CheckRow(title: "Mostrar el texto debajo", isOn: $block.caption)
        }
    }

    private var barcodeControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Contenido (Code 128, solo ASCII)", text: $block.content)
                .textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
            SeekRow(label: "Alto", range: 30...200, value: $block.height, unit: " px")
            aligns($block.align)
            CheckRow(title: "Mostrar el texto debajo", isOn: $block.caption)
        }
    }

    // MARK: dibujo

    private var drawingControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            DrawCanvas(block: $block, dots: dots, penWidth: Double(penWidth), eraser: eraser)
                .padding(.vertical, 4)
            HStack {
                TonalButton(title: "Deshacer") { if !block.strokes.isEmpty { block.strokes.removeLast() } }
                TonalButton(title: "Borrar") { block.strokes.removeAll() }
                CheckRow(title: "Goma", isOn: $eraser).fixedSize()
                Spacer()
            }
            SeekRow(label: "Grosor", range: 1...24, value: $penWidth, unit: " px")
            SeekRow(label: "Alto del lienzo", range: 80...1200, value: $block.height, unit: " px")
        }
    }

    // MARK: tabla

    private var tableControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(block.rows.indices, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(block.cols.indices, id: \.self) { c in
                        TextField(block.header && r == 0 ? "Encab. \(c + 1)" : "Fila \(r + 1)", text: Binding(
                            get: { r < block.rows.count && c < block.rows[r].count ? block.rows[r][c] : "" },
                            set: { if r < block.rows.count && c < block.rows[r].count { block.rows[r][c] = $0 } }),
                                  axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 14, weight: block.header && r == 0 ? .bold : .regular))
                            .multilineTextAlignment(block.cols[c].align == .center ? .center : (block.cols[c].align == .right ? .trailing : .leading))
                            .frame(maxWidth: .infinity)
                            .layoutPriority(Double(block.widthFree ? block.cols[c].pct : block.cols[c].weight))
                    }
                }
                .padding(.vertical, 1)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    TonalButton(title: "+ Fila") { block.rows.append(Array(repeating: "", count: block.cols.count)) }
                    TonalButton(title: "− Fila") { if block.rows.count > 1 { block.rows.removeLast() } }
                    TonalButton(title: "+ Columna") { if block.cols.count < 8 { block.cols.append(Col()); block.normalize() } }
                    TonalButton(title: "− Columna") { if block.cols.count > 1 { block.cols.removeLast(); block.normalize() } }
                }
            }
            ChoiceRow(label: "Ancho de columnas", options: [("Normal (1-4)", false), ("Libre (%)", true)], selection: $block.widthFree)
            if block.widthFree {
                CheckRow(title: "Completar automáticamente al 100%", isOn: Binding(
                    get: { block.autoFill },
                    set: { v in
                        block.autoFill = v
                        if v && block.cols.reduce(0, { $0 + $1.pct }) != 100 { block.rebalance(changed: 0, value: block.cols[0].pct) }
                    }))
            }
            ForEach(block.cols.indices, id: \.self) { c in
                Text("Columna \(c + 1)").font(.system(size: 15, weight: .bold)).padding(.top, 8)
                if block.widthFree {
                    SeekRow(label: "Ancho (% del papel)", range: 5...100, value: Binding(
                        get: { block.cols[c].pct },
                        set: { v in if block.autoFill { block.rebalance(changed: c, value: v) } else { block.cols[c].pct = v } }), unit: " %")
                } else {
                    SeekRow(label: "Ancho", range: 1...4, value: Binding(
                        get: { min(max(block.cols[c].weight, 1), 4) }, set: { block.cols[c].weight = $0 }))
                }
                SeekRow(label: "Letra (5 = igual que la tabla)", range: 5...48, value: Binding(
                    get: { block.cols[c].size == 0 ? 5 : block.cols[c].size }, set: { block.cols[c].size = $0 <= 5 ? 0 : $0 }), unit: " px")
                ChoiceRow(label: "Alineación", options: [("Izq.", Align.left), ("Centro", .center), ("Der.", .right)],
                          selection: Binding(get: { block.cols[c].align == .justify ? .left : block.cols[c].align }, set: { block.cols[c].align = $0 }))
            }
            SeekRow(label: "Tamaño de letra", range: 6...48, value: $block.size, unit: " px")
            CheckRow(title: "La primera fila es encabezado (negrita)", isOn: $block.header)
            ChoiceRow(label: "Líneas", options: [("Sin líneas", "none"), ("Entre filas", "lines"), ("Cuadrícula", "grid")], selection: $block.border)
            fontMenu($block.font)
        }
    }
}

// MARK: - Lienzo de dibujo

struct DrawCanvas: View {
    @Binding var block: Block
    let dots: Int
    let penWidth: Double
    let eraser: Bool
    @State private var drawing = false

    var body: some View {
        Color.clear
            .aspectRatio(CGFloat(max(1, dots)) / CGFloat(max(1, block.height)), contentMode: .fit)
            .overlay(
                GeometryReader { geo in
                    let k = geo.size.width / CGFloat(max(1, dots))
                    Canvas { ctx, size in
                        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                        for s in block.strokes where s.points.count >= 2 {
                            let col: Color = s.erase ? .white : .black
                            let lw = CGFloat(s.width) * k
                            if s.points.count == 2 {
                                let c = CGPoint(x: s.points[0] * Double(k), y: s.points[1] * Double(k))
                                ctx.fill(Path(ellipseIn: CGRect(x: c.x - lw / 2, y: c.y - lw / 2, width: lw, height: lw)), with: .color(col))
                                continue
                            }
                            var p = Path()
                            p.move(to: CGPoint(x: s.points[0] * Double(k), y: s.points[1] * Double(k)))
                            var i = 2
                            while i + 1 < s.points.count { p.addLine(to: CGPoint(x: s.points[i] * Double(k), y: s.points[i + 1] * Double(k))); i += 2 }
                            ctx.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                let x = min(max(Double(v.location.x / k), 0), Double(dots))
                                let y = min(max(Double(v.location.y / k), 0), Double(block.height))
                                if !drawing {
                                    drawing = true
                                    block.strokes.append(Stroke(width: penWidth, erase: eraser, points: [x, y]))
                                } else if !block.strokes.isEmpty {
                                    block.strokes[block.strokes.count - 1].points += [x, y]
                                }
                            }
                            .onEnded { _ in drawing = false }
                    )
                }
            )
            .overlay(Rectangle().stroke(Pal.cardBorder))
    }
}
