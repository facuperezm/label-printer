import CoreBluetooth
import Foundation

@MainActor
public protocol PrinterSession: AnyObject {
    func start(job: L11Job?, settings: BLESettings,
               progress: @escaping (PrintProgress) -> Void, completion: @escaping (PrintResult) -> Void)
    func cancel()
}

/// Each instance owns one connection and one job. A nil job verifies GATT without writing.
@MainActor
public final class P11BluetoothSession: NSObject, PrinterSession {
    private let serviceID = CBUUID(string: "FF00")
    private let rxID = CBUUID(string: "FF01")
    private let txID = CBUUID(string: "FF02")
    private let controlID = CBUUID(string: "FF03")

    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var rx: CBCharacteristic?
    private var tx: CBCharacteristic?
    private var control: CBCharacteristic?
    private var subscriptions = Set<CBUUID>()
    private var settings = BLESettings()
    private var transfer: L11Transfer?
    private var progress = PrintProgress()
    private var onProgress: ((PrintProgress) -> Void)?
    private var onCompletion: ((PrintResult) -> Void)?
    private var timer: Task<Void, Never>?
    private var isReady = false
    private var finished = false

    private var now: Int { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }

    public func start(job: L11Job?, settings: BLESettings,
                      progress: @escaping (PrintProgress) -> Void,
                      completion: @escaping (PrintResult) -> Void) {
        guard !finished, onCompletion == nil, settings.isValid else {
            completion(PrintResult(phase: .failed, detail: "Revisá la sesión y los ajustes de Bluetooth.",
                                   sent: 0, total: job?.byteCount ?? 0))
            return
        }
        self.settings = settings
        transfer = job.map { L11Transfer(job: $0, settings: settings) }
        onProgress = progress
        onCompletion = completion
        let needsPermission = CBManager.authorization == .notDetermined
        update(needsPermission ? .permission : .initializing)
        central = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionShowPowerAlertKey: false,
        ])
        // Allow time to read the system prompt. Discovery gets its own timeout.
        schedule(after: needsPermission ? 120_000 : settings.connectionTimeoutMs) { session in
            session.fail("Bluetooth no respondió. Revisá el permiso de Label Studio en Ajustes del Sistema.")
        }
    }

    public func cancel() {
        guard !finished else { return }
        fail("Cancelaste el envío.", cancelled: true)
    }

    private func update(_ phase: PrintPhase) {
        let value = PrintProgress(phase: phase, sent: transfer?.sent ?? 0, total: transfer?.job.byteCount ?? 0)
        if value != progress {
            progress = value
            onProgress?(value)
        }
    }

    private func schedule(after milliseconds: Int, _ action: @escaping @MainActor (P11BluetoothSession) -> Void) {
        timer?.cancel()
        timer = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(max(0, milliseconds))) }
            catch { return }
            guard let self, !Task.isCancelled else { return }
            action(self)
        }
    }

    private func startScanning(_ central: CBCentralManager) {
        guard progress.phase == .initializing || progress.phase == .permission else { return }
        update(.scanning)
        central.scanForPeripherals(withServices: nil)
        schedule(after: settings.connectionTimeoutMs) { session in
            switch session.progress.phase {
            case .scanning:
                session.fail("No se encontró \(session.settings.deviceName). Encendela, acercala y cerrá otras apps de impresión.")
            case .connecting: session.fail("Se agotó el tiempo de conexión con la impresora.")
            default: session.fail("La impresora no terminó de configurar el servicio FF00 y las notificaciones.")
            }
        }
    }

    private func pump() {
        guard isReady, !finished, var engine = transfer, let device, let tx else { return }
        guard device.state == .connected else { fail("Se perdió la conexión Bluetooth."); return }
        while true {
            let action = engine.next(at: now, canSend: device.canSendWriteWithoutResponse,
                                     maximum: device.maximumWriteValueLength(for: .withoutResponse))
            transfer = engine
            switch action {
            case .write(let data):
                device.writeValue(data, for: tx, type: .withoutResponse)
                update(engine.progress.phase)
            case .wait(let until):
                schedule(after: until - now) { $0.pump() }
                return
            case .finish(let result):
                finish(result)
                return
            }
        }
    }

    private func fail(_ message: String, cancelled: Bool = false) {
        guard !finished else { return }
        let result = transfer?.stop(message, cancelled: cancelled)
            ?? PrintResult(phase: cancelled ? .cancelled : .failed, detail: message, sent: 0, total: 0)
        finish(result)
    }

    private func finish(_ result: PrintResult) {
        guard !finished else { return }
        finished = true
        timer?.cancel()
        if central?.isScanning == true { central?.stopScan() }
        update(result.phase)
        let delay = (result.sent == result.total && result.sent > 0) ? settings.disconnectDelayMs : 0
        schedule(after: delay) { session in
            session.device?.delegate = nil
            if let device = session.device, device.state != .disconnected {
                session.central?.cancelPeripheralConnection(device)
            }
            session.central?.delegate = nil
            session.central = nil
            session.device = nil
            session.rx = nil
            session.tx = nil
            session.control = nil
            session.onProgress = nil
            let completion = session.onCompletion
            session.onCompletion = nil
            completion?(result)
        }
    }
}

extension P11BluetoothSession: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard !finished else { return }
        switch central.state {
        case .poweredOn: startScanning(central)
        case .poweredOff: fail("Bluetooth está apagado. Activalo en Ajustes del Sistema.")
        case .unauthorized:
            fail("Permití Bluetooth para Label Studio en Ajustes del Sistema → Privacidad y seguridad → Bluetooth.")
        case .unsupported: fail("Esta Mac no admite Bluetooth Low Energy.")
        case .resetting: fail("Bluetooth se está reiniciando. Esperá a que esté disponible.")
        case .unknown: break
        @unknown default: fail("Estado de Bluetooth desconocido.")
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard !finished, device == nil, progress.phase == .scanning else { return }
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard settings.matches(id: peripheral.identifier, name: peripheral.name, advertised: advertised) else { return }
        central.stopScan()
        device = peripheral
        peripheral.delegate = self
        update(.connecting)
        central.connect(peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard !finished, peripheral === device else { return }
        update(.configuring)
        peripheral.discoverServices([serviceID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === device else { return }
        fail(error?.localizedDescription ?? "No se pudo conectar a la impresora.")
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === device else { return }
        fail("Se perdió la conexión con \(settings.deviceName).")
    }
}

extension P11BluetoothSession: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard !finished, peripheral === device else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == serviceID }) else {
            fail("No se encontró el servicio de impresión FF00."); return
        }
        peripheral.discoverCharacteristics([rxID, txID, controlID], for: service)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard !finished, peripheral === device, service.uuid == serviceID else { return }
        guard error == nil, let characteristics = service.characteristics,
              let tx = characteristics.first(where: { $0.uuid == txID }), tx.properties.contains(.writeWithoutResponse),
              let rx = characteristics.first(where: { $0.uuid == rxID }), rx.properties.contains(.notify),
              let control = characteristics.first(where: { $0.uuid == controlID }), control.properties.contains(.notify) else {
            fail("FF00 no ofrece escritura sin respuesta por FF02 y notificaciones por FF01 y FF03."); return
        }
        self.tx = tx
        self.rx = rx
        self.control = control
        peripheral.setNotifyValue(true, for: rx)
        peripheral.setNotifyValue(true, for: control)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard !finished, peripheral === device, characteristic === rx || characteristic === control else { return }
        guard error == nil, characteristic.isNotifying else {
            fail("No se pudo mantener la suscripción a \(characteristic.uuid.uuidString)."); return
        }
        subscriptions.insert(characteristic.uuid)
        guard subscriptions.count == 2, !isReady else { return }
        isReady = true
        timer?.cancel()
        update(.ready)
        if transfer == nil {
            finish(PrintResult(phase: .verified, detail: "FF00 disponible. Suscripciones a FF01 y FF03 activas.",
                               sent: 0, total: 0))
        } else {
            transfer?.ready(at: now)
            pump()
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard !finished, peripheral === device, characteristic === rx || characteristic === control else { return }
        guard error == nil, let data = characteristic.value else {
            fail("No se pudo leer \(characteristic.uuid.uuidString)."); return
        }
        transfer?.receive(characteristic === rx ? .rx : .control, data)
        pump()
    }

    public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard peripheral === device else { return }
        pump()
    }
}
