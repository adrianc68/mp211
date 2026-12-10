import SwiftUI
import UIKit

// MARK: - Cámara

struct CameraPicker: UIViewControllerRepresentable {
    let onDone: (Data?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (Data?) -> Void
        init(_ f: @escaping (Data?) -> Void) { onDone = f }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let img = info[.originalImage] as? UIImage
            onDone(img.flatMap { TicketRenderer.upright($0).jpegData(compressionQuality: 0.9) })
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}

// MARK: - Recorte

/// Rectángulo que se arrastra y se ajusta desde esquinas y lados (como CropView de Android).
struct CropSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let blockId: UUID

    @State private var rect = CGRect(x: 0, y: 0, width: 1, height: 1)   // fracciones de la imagen
    @State private var start: CGRect?
    @State private var original: UIImage?

    private enum H: CaseIterable { case tl, t, tr, l, r, bl, b, br }

    var body: some View {
        NavigationStack {
            VStack {
                if let img = original {
                    GeometryReader { geo in
                        let fit = fitted(img.size, in: geo.size)
                        ZStack(alignment: .topLeading) {
                            Image(uiImage: img).resizable().frame(width: fit.width, height: fit.height)
                            // oscurecer lo que queda fuera
                            Path { p in
                                p.addRect(CGRect(origin: .zero, size: fit))
                                p.addRect(CGRect(x: rect.minX * fit.width, y: rect.minY * fit.height, width: rect.width * fit.width, height: rect.height * fit.height))
                            }
                            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                            Rectangle().stroke(Color.white, lineWidth: 2)
                                .frame(width: rect.width * fit.width, height: rect.height * fit.height)
                                .offset(x: rect.minX * fit.width, y: rect.minY * fit.height)
                            // cuerpo
                            Color.clear.contentShape(Rectangle())
                                .frame(width: rect.width * fit.width, height: rect.height * fit.height)
                                .offset(x: rect.minX * fit.width, y: rect.minY * fit.height)
                                .gesture(drag(nil, fit))
                            ForEach(H.allCases, id: \.self) { h in
                                let p = handlePoint(h)
                                Circle().fill(Color.white).overlay(Circle().stroke(Color.blue, lineWidth: 2))
                                    .frame(width: 22, height: 22)
                                    .contentShape(Rectangle().size(width: 44, height: 44))
                                    .position(x: p.x * fit.width, y: p.y * fit.height)
                                    .gesture(drag(h, fit))
                            }
                        }
                        .frame(width: fit.width, height: fit.height)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding()
                }
            }
            .navigationTitle("Recortar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .principal) { Button("Sin recorte") { rect = CGRect(x: 0, y: 0, width: 1, height: 1) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aplicar") {
                        let full = rect.minX <= 0.001 && rect.minY <= 0.001 && rect.maxX >= 0.999 && rect.maxY >= 0.999
                        if let i = model.ticket.blocks.firstIndex(where: { $0.id == blockId }) {
                            model.ticket.blocks[i].crop = full ? nil : [Double(rect.minX), Double(rect.minY), Double(rect.maxX), Double(rect.maxY)]
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard let i = model.ticket.blocks.firstIndex(where: { $0.id == blockId }) else { return }
                var b = model.ticket.blocks[i]
                let c = b.crop
                b.crop = nil
                original = TicketRenderer.sourceImage(b)
                if let c = c, c.count == 4 { rect = CGRect(x: c[0], y: c[1], width: c[2] - c[0], height: c[3] - c[1]) }
            }
        }
    }

    private func fitted(_ s: CGSize, in box: CGSize) -> CGSize {
        let k = min(box.width / max(1, s.width), box.height / max(1, s.height))
        return CGSize(width: s.width * k, height: s.height * k)
    }

    private func handlePoint(_ h: H) -> CGPoint {
        let x: CGFloat, y: CGFloat
        switch h {
        case .tl, .l, .bl: x = rect.minX
        case .t, .b: x = rect.midX
        default: x = rect.maxX
        }
        switch h {
        case .tl, .t, .tr: y = rect.minY
        case .l, .r: y = rect.midY
        default: y = rect.maxY
        }
        return CGPoint(x: x, y: y)
    }

    private func drag(_ h: H?, _ fit: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if start == nil { start = rect }
                guard let s = start else { return }
                let dx = v.translation.width / fit.width, dy = v.translation.height / fit.height
                let minS: CGFloat = 0.05
                var l = s.minX, t = s.minY, r = s.maxX, b = s.maxY
                switch h {
                case nil:
                    let w = s.width, hh = s.height
                    l = min(max(s.minX + dx, 0), 1 - w); t = min(max(s.minY + dy, 0), 1 - hh); r = l + w; b = t + hh
                case .some(let hd):
                    if [.tl, .l, .bl].contains(hd) { l = min(max(s.minX + dx, 0), r - minS) }
                    if [.tr, .r, .br].contains(hd) { r = max(min(s.maxX + dx, 1), l + minS) }
                    if [.tl, .t, .tr].contains(hd) { t = min(max(s.minY + dy, 0), b - minS) }
                    if [.bl, .b, .br].contains(hd) { b = max(min(s.maxY + dy, 1), t + minS) }
                }
                rect = CGRect(x: l, y: t, width: r - l, height: b - t)
            }
            .onEnded { _ in start = nil }
    }
}

// MARK: - Selector de filtro

/// Muestra la imagen procesada con cada filtro, al ancho real de impresión (como showFilterPicker de Android).
struct FilterSheet: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var printer: BlePrinter
    @Environment(\.dismiss) private var dismiss
    let blockId: UUID

    @State private var items: [(ImagePreset, UIImage)] = []
    @State private var current = ImageStyle()

    var body: some View {
        NavigationStack {
            List {
                if items.isEmpty { Text("Preparando vistas…").foregroundColor(.secondary) }
                ForEach(items, id: \.0.label) { p, img in
                    Button {
                        if let i = model.ticket.blocks.firstIndex(where: { $0.id == blockId }) { model.ticket.blocks[i].style = p.style }
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(p.label).bold()
                                if p.style == current { Image(systemName: "checkmark") }
                            }
                            Image(uiImage: img).resizable().interpolation(.none).scaledToFit()
                                .background(Color.white).overlay(Rectangle().stroke(Pal.cardBorder))
                        }
                    }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Elegir filtro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .onAppear {
                guard let i = model.ticket.blocks.firstIndex(where: { $0.id == blockId }) else { return }
                let b = model.ticket.blocks[i]
                current = b.style
                let paper = printer.dots
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let base = TicketRenderer.scaledImage(b, paper: paper) else { return }
                    var list: [(ImagePreset, UIImage)] = []
                    for p in ImageFx.presets { list.append((p, ImageFx.apply(base, style: p.style))) }
                    DispatchQueue.main.async { items = list }
                }
            }
        }
    }
}

// MARK: - Plantillas

struct PlantillasSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Plantilla?
    @State private var renaming: Plantilla?
    @State private var renameText = ""
    @State private var overwrite: Plantilla?
    @State private var deleting: Plantilla?

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.store.items) { p in
                    Button { selected = p } label: {
                        HStack { Text(p.name).foregroundColor(.primary); Spacer(); Image(systemName: "ellipsis").foregroundColor(.secondary) }
                    }
                }
            }
            .navigationTitle("Plantillas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .confirmationDialog(selected?.name ?? "", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible) {
                if let p = selected {
                    Button("Cargar (reemplaza el ticket actual)") {
                        if let t = model.store.load(p.id) { model.ticket = t; model.toast("Plantilla cargada"); dismiss() } else { model.toast("No se pudo leer") }
                    }
                    Button("Agregar al final del ticket") {
                        if let t = model.store.load(p.id) { model.ticket.blocks.append(contentsOf: t.blocks); dismiss() } else { model.toast("No se pudo leer") }
                    }
                    Button("Imprimir ahora") { if let t = model.store.load(p.id) { dismiss(); model.print([t]) } else { model.toast("No se pudo leer") } }
                    if !p.builtin {
                        Button("Sobrescribir con el ticket actual") { overwrite = p }
                        Button("Renombrar") { renameText = p.name; renaming = p }
                        Button("Eliminar", role: .destructive) { deleting = p }
                    }
                }
                Button("Atrás", role: .cancel) {}
            }
            .alert("Renombrar", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nombre", text: $renameText)
                Button("Aceptar") { if let r = renaming, !renameText.isEmpty { model.store.rename(r.id, to: renameText) }; renaming = nil }
                Button("Cancelar", role: .cancel) { renaming = nil }
            }
            .alert("¿Reemplazar «\(overwrite?.name ?? "")» con el ticket actual?", isPresented: Binding(get: { overwrite != nil }, set: { if !$0 { overwrite = nil } })) {
                Button("Sobrescribir") { if let p = overwrite { model.store.save(name: p.name, ticket: model.ticket, id: p.id); model.toast("Guardada") }; overwrite = nil }
                Button("Cancelar", role: .cancel) { overwrite = nil }
            }
            .alert("¿Eliminar «\(deleting?.name ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button("Eliminar", role: .destructive) { if let p = deleting { model.store.delete(p.id) }; deleting = nil }
                Button("Cancelar", role: .cancel) { deleting = nil }
            }
        }
    }
}

// MARK: - Sets

struct SetsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var showNew = false
    @State private var editing: SetPlantillas?
    @State private var acting: SetPlantillas?
    @State private var renameText = ""
    @State private var renaming: SetPlantillas?

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.store.sets) { s in
                    Button { acting = s } label: {
                        HStack { Text("\(s.name) (\(s.ids.count))").foregroundColor(.primary); Spacer(); Image(systemName: "ellipsis").foregroundColor(.secondary) }
                    }
                }
                Button { newName = ""; showNew = true } label: { Label("Nuevo set…", systemImage: "plus") }
            }
            .navigationTitle("Sets de plantillas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .alert("Nuevo set", isPresented: $showNew) {
                TextField("Nombre", text: $newName)
                Button("Aceptar") {
                    let n = newName.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty {
                        let s = SetPlantillas(id: "s\(Int(Date().timeIntervalSince1970 * 1000))", name: n, ids: [])
                        model.store.sets.append(s); model.store.saveSets(); editing = s
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("Renombrar set", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nombre", text: $renameText)
                Button("Aceptar") {
                    if let r = renaming, let i = model.store.sets.firstIndex(where: { $0.id == r.id }), !renameText.isEmpty {
                        model.store.sets[i].name = renameText; model.store.saveSets()
                    }
                    renaming = nil
                }
                Button("Cancelar", role: .cancel) { renaming = nil }
            }
            .confirmationDialog(acting?.name ?? "", isPresented: Binding(get: { acting != nil }, set: { if !$0 { acting = nil } }), titleVisibility: .visible) {
                if let s = acting {
                    Button("Imprimir el set completo") {
                        let list = s.ids.compactMap { model.store.load($0) }
                        if list.isEmpty { model.toast("El set está vacío") } else { dismiss(); model.print(list) }
                    }
                    Button("Elegir plantillas del set") { editing = s }
                    Button("Renombrar") { renameText = s.name; renaming = s }
                    Button("Eliminar set", role: .destructive) {
                        model.store.sets.removeAll { $0.id == s.id }; model.store.saveSets()
                    }
                }
                Button("Atrás", role: .cancel) {}
            }
            .sheet(item: $editing) { s in SetEditor(setId: s.id) }
        }
    }
}

/// Marca qué plantillas forman el set; se imprimen en el orden en que se marcaron.
struct SetEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let setId: String

    private var idx: Int? { model.store.sets.firstIndex { $0.id == setId } }

    var body: some View {
        NavigationStack {
            if let i = idx {
                List(model.store.items) { p in
                    Button {
                        if let k = model.store.sets[i].ids.firstIndex(of: p.id) { model.store.sets[i].ids.remove(at: k) } else { model.store.sets[i].ids.append(p.id) }
                    } label: {
                        HStack {
                            Text(p.name).foregroundColor(.primary)
                            Spacer()
                            if let k = model.store.sets[i].ids.firstIndex(of: p.id) { Text("\(k + 1)").foregroundColor(.accentColor); Image(systemName: "checkmark") }
                        }
                    }
                }
                .navigationTitle("Plantillas de «\(model.store.sets[i].name)»")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Guardar") { model.store.saveSets(); model.toast("Set guardado"); dismiss() } }
                }
            }
        }
    }
}

// MARK: - Impresoras y ajustes

struct ImpresorasSheet: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var printer: BlePrinter
    @EnvironmentObject var net: NetBridge
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Puente por red (para la MP211 con Bluetooth clásico)") {
                    Toggle("Imprimir por el puente de red", isOn: $net.enabled)
                    Picker("Tipo de puente", selection: $net.mode) {
                        ForEach(NetBridge.Mode.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Dirección IP (ej. 192.168.1.50)", text: $net.host)
                        .keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Puerto", text: $net.port).keyboardType(.numberPad)
                    TextField("Código (el que muestra la app Android)", text: $net.token)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    Button("Probar conexión") { net.status = "Probando…"; net.test { net.status = $0 } }
                    if !net.status.isEmpty { Text(net.status).font(.footnote).foregroundColor(.secondary) }
                    Text("Con esto activado, Imprimir manda el ticket por WiFi al teléfono Android (o Mac) que está conectado a la MP211.")
                        .font(.footnote).foregroundColor(.secondary)
                }
                Section("Estado BLE") {
                    Label(printer.status, systemImage: printer.isConnected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(printer.isConnected ? .green : .primary)
                    if printer.isConnected {
                        Button("Imprimir prueba") { dismiss(); model.printTest() }
                        Button("Desconectar", role: .destructive) { printer.disconnect() }
                    }
                }
                Section("Impresoras BLE cercanas") {
                    Toggle("Ocultar los que no tienen nombre", isOn: $printer.showOnlyNamed)
                    Button { printer.startScan() } label: {
                        Label(printer.scanning ? "Buscando…" : "Buscar impresoras", systemImage: "dot.radiowaves.left.and.right")
                    }
                    if printer.scanning || printer.seen > 0 {
                        Text("Dispositivos BLE vistos: \(printer.seen)").font(.footnote).foregroundColor(.secondary)
                    }
                    ForEach(printer.devices) { d in
                        Button { printer.connect(d.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack { Text(d.name).foregroundColor(.primary); Spacer(); Text("\(d.rssi) dBm").font(.footnote).foregroundColor(.secondary) }
                                if !d.services.isEmpty { Text(d.services).font(.system(size: 10, design: .monospaced)).foregroundColor(.secondary) }
                            }
                        }
                    }
                }
                if !printer.servicesDump.isEmpty {
                    Section("Diagnóstico (servicios BLE)") {
                        Text(printer.servicesDump).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    }
                }
                Section {
                    Text("iPhone y iPad solo se comunican con impresoras Bluetooth de bajo consumo (BLE). Si tu MP211 no aparece en la búsqueda, no es BLE y no puede usarse desde iOS.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Impresoras")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }
}

struct AjustesSheet: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var printer: BlePrinter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Papel") {
                    Picker("Papel", selection: $printer.dots) {
                        Text("58 mm (384)").tag(384); Text("76 mm (512)").tag(512); Text("80 mm (576)").tag(576)
                    }.pickerStyle(.segmented)
                    Toggle("Cortar al terminar", isOn: $printer.cut)
                    Stepper("Avance al final: \(printer.feedLines) líneas", value: $printer.feedLines, in: 0...20)
                }
                Section {
                    Text("Los ajustes se aplican a todos los tickets. La orientación (vertical u horizontal) se elige en Plantillas > Orientación de impresión.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .onChange(of: printer.dots) { _ in model.schedulePreview() }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
    }
}
