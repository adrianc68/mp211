import SwiftUI
import PhotosUI

struct ContentView: View {
    var body: some View { EditorScreen() }
}

/// Pantalla única, igual que EditorActivity de Android: botones "+ bloque" arriba, vista previa fija,
/// tarjetas de elementos que se desplazan y barra inferior (Nuevo · Plantillas · JSON · Imprimir).
struct EditorScreen: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var printer: BlePrinter

    @State private var big = false
    @State private var hint = "Marca \"Libre\" en un elemento para moverlo con un dedo y escalarlo pellizcando aquí."
    @State private var showImpresoras = false
    @State private var showAjustes = false
    @State private var confirmNew = false
    @State private var showMenuPlantillas = false
    @State private var showJSONMenu = false
    @State private var showSaveName = false
    @State private var saveName = ""
    @State private var showPlantillas = false
    @State private var showSets = false
    @State private var showOrientacion = false
    @State private var showLargo = false
    // imágenes
    @State private var pickingId: UUID?
    @State private var showPhotos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var cameraId: UUID?
    @State private var cropId: UUID?
    @State private var filterId: UUID?

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let landscape = geo.size.width > geo.size.height
                VStack(spacing: 0) {
                    addRow
                    Group {
                        if landscape {
                            HStack(spacing: 0) {
                                previewPanel.frame(width: max(120, geo.size.width * (big ? 0.7 : 0.45)))
                                cardsScroll
                            }
                        } else {
                            VStack(spacing: 0) {
                                previewPanel.frame(height: max(120, (geo.size.height - 120) * (big ? 0.7 : 0.43)))
                                cardsScroll
                            }
                        }
                    }
                    bottomBar
                }
                .overlay(alignment: .bottom) {
                    if let t = model.toastText { ToastView(text: t).padding(.bottom, 80) }
                }
                .animation(.easeInOut(duration: 0.2), value: model.toastText)
            }
            .navigationTitle("MP211 Print")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button { showAjustes = true } label: { Image(systemName: "gearshape") } }
                ToolbarItem(placement: .navigationBarTrailing) { Button("Impresoras") { showImpresoras = true } }
            }
            .sheet(isPresented: $showImpresoras) { ImpresorasSheet() }
            .sheet(isPresented: $showAjustes) { AjustesSheet() }
            .sheet(isPresented: $showPlantillas) { PlantillasSheet() }
            .sheet(isPresented: $showSets) { SetsSheet() }
            .sheet(item: Binding(get: { cropId.map { IdBox(id: $0) } }, set: { cropId = $0?.id })) { box in
                CropSheet(blockId: box.id)
            }
            .sheet(item: Binding(get: { filterId.map { IdBox(id: $0) } }, set: { filterId = $0?.id })) { box in
                FilterSheet(blockId: box.id)
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { data in
                    showCamera = false
                    if let d = data, let id = cameraId, let i = model.ticket.blocks.firstIndex(where: { $0.id == id }) {
                        model.ticket.blocks[i].imageData = d
                    }
                }.ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { item in
                guard let item = item, let id = pickingId else { return }
                Task {
                    if let d = try? await item.loadTransferable(type: Data.self),
                       let i = model.ticket.blocks.firstIndex(where: { $0.id == id }) {
                        model.ticket.blocks[i].imageData = d
                        model.ticket.blocks[i].crop = nil
                    }
                    photoItem = nil
                }
            }
            .alert("¿Borrar el ticket actual?", isPresented: $confirmNew) {
                Button("Borrar", role: .destructive) { model.ticket.blocks.removeAll() }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("Guardar plantilla", isPresented: $showSaveName) {
                TextField("Nombre", text: $saveName)
                Button("Aceptar") {
                    let n = saveName.trimmingCharacters(in: .whitespaces)
                    if n.isEmpty { model.toast("Escribe un nombre") } else { model.store.save(name: n, ticket: model.ticket); model.toast("Plantilla guardada: \(n)") }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("Plantillas", isPresented: $showMenuPlantillas, titleVisibility: .visible) {
                Button("Guardar ticket actual como plantilla…") { saveName = ""; showSaveName = true }
                Button("Mis plantillas / ejemplos…") { showPlantillas = true }
                Button("Sets de plantillas…") { showSets = true }
                Button("Orientación de impresión…") { showOrientacion = true }
                Button("Cerrar", role: .cancel) {}
            }
            .confirmationDialog("Orientación de impresión", isPresented: $showOrientacion, titleVisibility: .visible) {
                Button("Vertical (normal)") { model.ticket.rotation = 0; model.toast("Vertical") }
                Button("Horizontal, giro a la derecha (90°)") { model.ticket.rotation = 90; showLargo = true }
                Button("Horizontal, giro a la izquierda (270°)") { model.ticket.rotation = 270; showLargo = true }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("Largo de la hoja horizontal", isPresented: $showLargo, titleVisibility: .visible) {
                ForEach([60, 80, 100, 120, 150, 200, 250], id: \.self) { mm in
                    Button("\(mm) mm") {
                        model.ticket.pageMm = mm
                        model.toast("Horizontal \(mm) mm. La vista previa no se gira; el contenido se reduce si no cabe en el ancho del rollo.")
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("JSON del ticket", isPresented: $showJSONMenu, titleVisibility: .visible) {
                Button("Copiar JSON") {
                    let j = model.ticket.toJSON(includeTemporary: false)
                    UIPasteboard.general.string = j
                    model.toast("JSON copiado (\(j.count / 1024 + 1) KB)")
                }
                Button("Pegar JSON (reemplaza el ticket)") {
                    if let s = UIPasteboard.general.string, let t = try? Ticket.fromJSON(s) { model.ticket = t; model.toast("Ticket pegado") }
                    else { model.toast("El portapapeles no tiene un ticket válido") }
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    // MARK: fila "agregar"

    private var addRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                add("+ Texto") { Block.make(.text) }
                add("+ Imagen") { Block.make(.image) }
                add("+ Foto") { var b = Block.make(.image); b.temporary = true; return b }
                add("+ QR") { Block.make(.qr) }
                add("+ Código") { Block.make(.barcode) }
                add("+ Tabla") { Block.make(.table) }
                add("+ Dibujo") { Block.make(.drawing) }
                add("+ Línea") { Block.make(.separator) }
                add("+ Espacio") { Block.make(.space) }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
    }

    private func add(_ title: String, _ make: @escaping () -> Block) -> some View {
        TonalButton(title: title) {
            let b = make()
            model.ticket.blocks.append(b)
            if b.kind == .image {
                if b.temporary { takePhoto(b.id) } else { pick(b.id) }
            }
        }
    }

    private func pick(_ id: UUID) { pickingId = id; showPhotos = true }

    private func takePhoto(_ id: UUID) {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { model.toast("Este dispositivo no tiene cámara"); return }
        cameraId = id; showCamera = true
    }

    // MARK: vista previa

    private var previewPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Vista previa").font(.headline)
                Spacer()
                TonalButton(title: big ? "Reducir" : "Ampliar") { big.toggle() }
            }
            .padding(.horizontal, 12).padding(.top, 2)
            Text(hint).font(.footnote).foregroundColor(.gray)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.bottom, 2)
            ScrollView {
                PaperView(hint: $hint)
                    .padding(10)
                    .background(Pal.paperFrame)
                    .padding(.horizontal, 12).padding(.bottom, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Pal.panel)
    }

    // MARK: tarjetas

    private var cardsScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Elementos").font(.headline).padding(.top, 8)
                ForEach(Array(model.ticket.blocks.indices), id: \.self) { i in
                    BlockCard(
                        index: i,
                        block: Binding(
                            get: { i < model.ticket.blocks.count ? model.ticket.blocks[i] : Block.make(.space) },
                            set: { if i < model.ticket.blocks.count { model.ticket.blocks[i] = $0 } }),
                        dots: printer.dots,
                        onMove: { d in
                            let t = i + d
                            guard t >= 0, t < model.ticket.blocks.count else { return }
                            model.ticket.blocks.swapAt(i, t)
                        },
                        onDelete: { model.ticket.blocks.remove(at: i) },
                        onPick: { pick(model.ticket.blocks[i].id) },
                        onCamera: { takePhoto(model.ticket.blocks[i].id) },
                        onCrop: { cropId = model.ticket.blocks[i].id },
                        onFilter: { filterId = model.ticket.blocks[i].id }
                    )
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: barra inferior

    private var bottomBar: some View {
        HStack(spacing: 6) {
            Button("Nuevo") { confirmNew = true }.buttonStyle(.bordered).frame(maxWidth: .infinity)
            Button("Plantillas") { showMenuPlantillas = true }.buttonStyle(.bordered).frame(maxWidth: .infinity)
            Button("JSON") { showJSONMenu = true }.buttonStyle(.bordered).frame(maxWidth: .infinity)
            Button { model.print([model.ticket]) } label: { Text(model.printing ? "Imprimiendo…" : "Imprimir").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .disabled(model.printing)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(Pal.bar)
    }
}

struct IdBox: Identifiable { let id: UUID }

// MARK: - Papel con arrastre y pellizco de elementos libres

struct PaperView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var printer: BlePrinter
    @Binding var hint: String
    @State private var selected: Int?
    @State private var startPos: CGPoint?
    @State private var startScale: Double?
    @State private var active = false

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.width / CGFloat(max(1, printer.dots))
            ZStack(alignment: .topLeading) {
                if let img = model.preview {
                    Image(uiImage: img).resizable().interpolation(.none)
                        .frame(width: geo.size.width, height: img.size.height * k)
                    if let s = selected, let r = model.previewRects.first(where: { $0.index == s })?.rect {
                        Rectangle().stroke(Color.blue, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                            .frame(width: r.width * k, height: r.height * k)
                            .offset(x: r.minX * k, y: r.minY * k)
                    }
                }
            }
            .frame(width: geo.size.width, height: (model.preview?.size.height ?? 100) * k, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if !active {
                            active = true
                            let p = CGPoint(x: v.startLocation.x / k, y: v.startLocation.y / k)
                            let hit = model.previewRects.last { $0.rect.insetBy(dx: -10, dy: -10).contains(p) }
                            selected = hit?.index
                            if let i = selected, i < model.ticket.blocks.count {
                                startPos = CGPoint(x: model.ticket.blocks[i].x, y: model.ticket.blocks[i].y)
                                hint = "\(i + 1). \(model.ticket.blocks[i].label): arrastra para mover, pellizca para escalar."
                            } else {
                                startPos = nil
                                hint = "Toca un elemento libre para moverlo o escalarlo."
                            }
                        }
                        if let i = selected, let sp = startPos, i < model.ticket.blocks.count {
                            model.ticket.blocks[i].x = max(0, sp.x + v.translation.width / k)
                            model.ticket.blocks[i].y = max(0, sp.y + v.translation.height / k)
                        }
                    }
                    .onEnded { _ in active = false; startPos = nil },
                including: model.previewRects.isEmpty ? .subviews : .all
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { m in
                        guard let i = selected, i < model.ticket.blocks.count else { return }
                        if startScale == nil { startScale = model.ticket.blocks[i].scale }
                        model.ticket.blocks[i].scale = min(max((startScale ?? 1) * Double(m), 0.15), 8)
                    }
                    .onEnded { _ in startScale = nil }
            )
        }
        .aspectRatio(CGFloat(max(1, printer.dots)) / max(1, (model.preview?.size.height ?? 100)), contentMode: .fit)
    }
}
