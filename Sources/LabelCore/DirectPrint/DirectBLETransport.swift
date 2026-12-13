import CoreBluetooth
import Foundation

/// Core Bluetooth ya filtra por el servicio anunciado. No elegir por intensidad de señal
/// ni por el primer resultado si aparecen dos periféricos con el mismo nombre.
struct DirectBLESelection {
    enum Match { case ignore, candidate, ambiguous, unavailable }
    let printer: DirectBLEPrinter
    private var first: UUID?

    init(printer: DirectBLEPrinter) { self.printer = printer }

    mutating func observe(_ id: UUID, advertisedName: String?, connectable: Bool?) -> Match {
        guard printer.matches(advertisedName: advertisedName) else { return .ignore }
        if let first, first != id { return .ambiguous }
        guard connectable != false else { return .unavailable }
        guard first == nil else { return .ignore }
        first = id
        return .candidate
    }
}

@MainActor
final class DirectBLETransport: NSObject, DirectPrintTransport {
    private var selection: DirectBLESelection
    private let serviceID: CBUUID
    private let characteristicID: CBUUID
    private let writeType: CBCharacteristicWriteType
    private var receive: (@MainActor (DirectPrintEvent) -> Void)?
    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var service: CBService?
    private var output: CBCharacteristic?
    private var settling: Task<Void, Never>?
    private var connectionRequested = false

    init(printer: DirectBLEPrinter) {
        selection = DirectBLESelection(printer: printer)
        serviceID = CBUUID(string: printer.service)
        characteristicID = CBUUID(string: printer.characteristic)
        writeType = printer.writeType == .withResponse ? .withResponse : .withoutResponse
    }

    func open(_ receive: @escaping @MainActor (DirectPrintEvent) -> Void) {
        self.receive = receive
        central = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionShowPowerAlertKey: false,
        ])
    }

    var maximumWrite: Int {
        device?.maximumWriteValueLength(for: writeType) ?? 0
    }

    var canWrite: Bool {
        writeType == .withResponse || device?.canSendWriteWithoutResponse == true
    }

    func write(_ bytes: Data, last: Bool) {
        guard let device, device.state == .connected, let output else {
            receive?(.failed("Se perdió la conexión Bluetooth."))
            return
        }
        device.writeValue(bytes, for: output, type: writeType)
        // Sin respuesta, solo sabemos que entregamos el fragmento a Core Bluetooth.
        if writeType == .withoutResponse { receive?(.processed) }
    }

    func close(abort: Bool) {
        receive = nil
        settling?.cancel()
        settling = nil
        if central?.isScanning == true { central?.stopScan() }
        if connectionRequested, let device {
            device.delegate = nil
            central?.cancelPeripheralConnection(device)
        }
        central?.delegate = nil
        central = nil
        device = nil
        service = nil
        output = nil
    }

    private func connect() {
        receive?(.connecting)
        guard let central, let device, !connectionRequested else { return }
        central.stopScan()
        connectionRequested = true
        device.delegate = self
        central.connect(device)
    }
}

extension DirectBLETransport: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        switch central.state {
        case .poweredOn:
            guard !central.isScanning, device == nil else { return }
            receive?(.searching)
            self.central?.scanForPeripherals(withServices: [serviceID])
        case .unknown: break
        case .poweredOff: receive?(.failed("Bluetooth está apagado."))
        case .unsupported: receive?(.failed("Esta Mac no admite Bluetooth Low Energy."))
        case .unauthorized:
            receive?(.failed("Revisá el permiso de Bluetooth para Label Studio en Privacidad y seguridad."))
        case .resetting: receive?(.failed("Bluetooth se está reiniciando."))
        @unknown default: receive?(.failed("Bluetooth pasó a un estado desconocido."))
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === self.central, central.isScanning, !connectionRequested else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue
        switch selection.observe(peripheral.identifier, advertisedName: name, connectable: connectable) {
        case .ignore: break
        case .unavailable:
            receive?(.failed("El equipo anunciado no acepta conexiones Bluetooth en este momento."))
        case .ambiguous:
            receive?(.failed("Hay más de un equipo con ese nombre y servicio. Identificá la impresora antes de enviar."))
        case .candidate:
            device = peripheral
            settling = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
                guard !Task.isCancelled else { return }
                self?.connect()
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === device, connectionRequested else { return }
        receive?(.configuring)
        device?.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === device else { return }
        receive?(.failed("No se pudo conectar con la impresora por Bluetooth."))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === device else { return }
        receive?(.failed("Se perdió la conexión Bluetooth."))
    }
}

extension DirectBLETransport: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === device, service == nil else { return }
        guard error == nil, let matches = peripheral.services?.filter({ $0.uuid == serviceID }),
              matches.count == 1, let selected = matches.first else {
            receive?(.failed("No se encontró un único servicio con el UUID indicado."))
            return
        }
        service = selected
        peripheral.discoverCharacteristics([characteristicID], for: selected)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === device, service === self.service, output == nil else { return }
        let property: CBCharacteristicProperties = writeType == .withResponse ? .write : .writeWithoutResponse
        guard error == nil, let matches = service.characteristics?.filter({ $0.uuid == characteristicID }),
              matches.count == 1, let selected = matches.first, selected.properties.contains(property) else {
            receive?(.failed("Revisá el UUID y el tipo de escritura. Hace falta una única característica compatible."))
            return
        }
        output = selected
        receive?(.ready)
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard peripheral === device, invalidatedServices.contains(where: { $0.uuid == serviceID }) else { return }
        receive?(.failed("La impresora cambió el servicio Bluetooth durante el envío."))
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === device, characteristic === output, writeType == .withResponse else { return }
        receive?(error == nil ? .processed : .failed("Falló la escritura en la característica Bluetooth."))
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard peripheral === device, output != nil, writeType == .withoutResponse else { return }
        receive?(.writable)
    }
}
