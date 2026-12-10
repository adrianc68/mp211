import Foundation
import CoreBluetooth

struct FoundDevice: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var services: String = ""
    var connectable = true
}

/// Conexión BLE con la impresora térmica. iOS no permite Bluetooth clásico (SPP): la impresora debe exponer
/// una característica BLE escribible (lo habitual: servicios FFE0/FFE1, 18F0/2AF1 o 49535343-FE7D-...).
final class BlePrinter: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var bluetoothReady = false
    @Published var scanning = false
    @Published var devices: [FoundDevice] = []
    @Published var connectedName: String?
    @Published var connecting = false
    @Published var status = "Sin conexión"
    @Published var servicesDump = ""          // diagnóstico: servicios y características
    @Published var showOnlyNamed = false      // muchas impresoras BLE no anuncian nombre hasta conectar
    @Published var seen = 0                   // cuántos dispositivos BLE ha visto el escaneo (diagnóstico)

    // Ajustes de la impresora (se guardan)
    @Published var dots: Int { didSet { UserDefaults.standard.set(dots, forKey: "dots") } }
    @Published var cut: Bool { didSet { UserDefaults.standard.set(cut, forKey: "cut") } }
    @Published var feedLines: Int { didSet { UserDefaults.standard.set(feedLines, forKey: "feed") } }

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var current: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var useResponse = false
    private var pending: [Data] = []
    private var sending = false
    private var done: ((Result<Void, Error>) -> Void)?
    private var wantReconnect = true

    private static let preferred = ["FFE1", "2AF1", "49535343-8841-43F4-A8D4-ECBE34729BB3", "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F"]

    override init() {
        let d = UserDefaults.standard
        dots = d.object(forKey: "dots") as? Int ?? 384
        cut = d.object(forKey: "cut") as? Bool ?? true
        feedLines = d.object(forKey: "feed") as? Int ?? 4
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    var isConnected: Bool { writeChar != nil && current?.state == .connected }

    // MARK: escaneo y conexión

    func startScan() {
        guard central.state == .poweredOn else { status = "Bluetooth apagado o sin permiso"; return }
        devices.removeAll()
        seen = 0
        scanning = true
        // duplicados permitidos: así se actualiza la señal y se ven los que anuncian poco a poco
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self] in self?.stopScan() }
    }

    func stopScan() {
        if scanning { central.stopScan() }
        scanning = false
    }

    func connect(_ id: UUID) {
        guard let p = peripherals[id] else { return }
        stopScan()
        wantReconnect = true
        connecting = true
        status = "Conectando a \(p.name ?? "impresora")…"
        current = p
        p.delegate = self
        central.connect(p, options: nil)
    }

    func disconnect() {
        wantReconnect = false
        UserDefaults.standard.removeObject(forKey: "lastPrinter")
        if let p = current { central.cancelPeripheralConnection(p) }
        writeChar = nil
        connectedName = nil
        status = "Sin conexión"
    }

    private func reconnectLast() {
        guard let s = UserDefaults.standard.string(forKey: "lastPrinter"), let id = UUID(uuidString: s) else { return }
        if let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            peripherals[id] = p
            connect(id)
        }
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        bluetoothReady = c.state == .poweredOn
        switch c.state {
        case .poweredOn: status = "Bluetooth listo"; reconnectLast()
        case .unauthorized: status = "Sin permiso de Bluetooth (Ajustes > MP211 Print)"
        case .poweredOff: status = "Bluetooth apagado"
        default: status = "Bluetooth no disponible"
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        peripherals[p.identifier] = p
        if RSSI.intValue == 127 { return }   // lectura no válida
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        if showOnlyNamed && name.isEmpty { return }
        let uuids = ((advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []).map { $0.uuidString }.joined(separator: ", ")
        let conn = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? true
        let d = FoundDevice(id: p.identifier, name: name.isEmpty ? "(sin nombre) \(p.identifier.uuidString.prefix(8))" : name,
                            rssi: RSSI.intValue, services: uuids, connectable: conn)
        if let i = devices.firstIndex(where: { $0.id == d.id }) {
            var keep = d
            if keep.name.hasPrefix("(sin nombre)") && !devices[i].name.hasPrefix("(sin nombre)") { keep.name = devices[i].name }
            devices[i] = keep
        } else { devices.append(d); seen += 1 }
        devices.sort { $0.rssi > $1.rssi }
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        status = "Buscando servicios…"
        servicesDump = ""
        p.discoverServices(nil)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        connecting = false
        status = "No se pudo conectar: \(error?.localizedDescription ?? "error")"
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        writeChar = nil
        connectedName = nil
        connecting = false
        status = "Desconectada"
        finish(.failure(PrintError.message("La impresora se desconectó")))
        if wantReconnect, p == current { central.connect(p, options: nil) }   // reintenta cuando vuelva a estar a la vista
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        pendingServices = p.services?.count ?? 0
        if pendingServices == 0 { chooseCharacteristic(p); return }
        for s in p.services ?? [] { p.discoverCharacteristics(nil, for: s) }
    }
    private var pendingServices = 0
    private var candidates: [CBCharacteristic] = []

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        servicesDump += "Servicio \(s.uuid.uuidString)\n"
        for ch in s.characteristics ?? [] {
            var props: [String] = []
            if ch.properties.contains(.write) { props.append("write") }
            if ch.properties.contains(.writeWithoutResponse) { props.append("writeNoResp") }
            if ch.properties.contains(.notify) { props.append("notify") }
            if ch.properties.contains(.read) { props.append("read") }
            servicesDump += "   \(ch.uuid.uuidString)  [\(props.joined(separator: ", "))]\n"
            if ch.properties.contains(.write) || ch.properties.contains(.writeWithoutResponse) { candidates.append(ch) }
        }
        pendingServices -= 1
        if pendingServices <= 0 { chooseCharacteristic(p) }
    }

    private func chooseCharacteristic(_ p: CBPeripheral) {
        let best = candidates.first { c in Self.preferred.contains { c.uuid.uuidString.uppercased().hasSuffix($0) || c.uuid.uuidString.uppercased() == $0 } }
            ?? candidates.first { $0.properties.contains(.writeWithoutResponse) }
            ?? candidates.first
        candidates.removeAll()
        connecting = false
        guard let ch = best else {
            status = "Conectada, pero sin característica de escritura BLE (ver diagnóstico)"
            return
        }
        writeChar = ch
        useResponse = !ch.properties.contains(.writeWithoutResponse)
        connectedName = p.name ?? "Impresora"
        status = "Conectada: \(connectedName!)"
        UserDefaults.standard.set(p.identifier.uuidString, forKey: "lastPrinter")
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        if let e = error { finish(.failure(e)); return }
        if useResponse { pump() }
    }

    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) {
        if !useResponse { pump() }
    }

    // MARK: envío

    enum PrintError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    /// Envía los bytes en trozos del tamaño que admita la conexión. `done` se llama al terminar o fallar.
    func send(_ data: Data, done: @escaping (Result<Void, Error>) -> Void) {
        guard let p = current, let ch = writeChar, p.state == .connected else {
            done(.failure(PrintError.message("No hay impresora conectada"))); return
        }
        if sending { done(.failure(PrintError.message("Hay otro trabajo en curso"))); return }
        let mtu = max(20, p.maximumWriteValueLength(for: useResponse ? .withResponse : .withoutResponse))
        let chunk = min(mtu, 180)
        pending = stride(from: 0, to: data.count, by: chunk).map { data.subdata(in: $0..<min($0 + chunk, data.count)) }
        sending = true
        self.done = done
        _ = ch
        pump()
    }

    private func pump() {
        guard sending, let p = current, let ch = writeChar else { return }
        if pending.isEmpty { finish(.success(())); return }
        if useResponse {
            p.writeValue(pending.removeFirst(), for: ch, type: .withResponse)
            return
        }
        while !pending.isEmpty && p.canSendWriteWithoutResponse {
            p.writeValue(pending.removeFirst(), for: ch, type: .withoutResponse)
        }
        if pending.isEmpty {
            // dar un instante a que salga el último paquete antes de dar el trabajo por terminado
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.finish(.success(())) }
        }
    }

    private func finish(_ r: Result<Void, Error>) {
        guard sending || done != nil else { return }
        sending = false
        pending.removeAll()
        let cb = done
        done = nil
        cb?(r)
    }
}
