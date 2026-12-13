import CoreBluetooth
import Foundation
import Observation

/// Discovery is read-only. A name or advertisement suggests a candidate; a separate probe checks GATT.
public struct NearbyPrinter: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let advertisesService: Bool

    public init?(id: UUID, name: String?, advertised: String?, advertisesService: Bool) {
        let names = [name, advertised].compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let match = names.first { candidate in
            let value = candidate.uppercased()
            return ["P11", "L11", "MARKLIFE"].contains { value.hasPrefix($0) }
        }
        guard let label = match ?? (advertisesService ? names.first : nil) else { return nil }
        self.id = id
        self.name = label
        self.advertisesService = advertisesService
    }
}

@MainActor @Observable
public final class L11Discovery: NSObject {
    public private(set) var candidates: [NearbyPrinter] = []
    public private(set) var scanning = false
    public private(set) var message: String?
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var timeout: Task<Void, Never>?

    public func search() {
        stop()
        candidates = []
        message = nil
        scanning = true
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        expire(seconds: CBManager.authorization == .notDetermined ? 120 : 15)
    }

    private func expire(seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, scanning else { return }
            if candidates.isEmpty { message = "Sin resultados. Acercá la rotuladora o ingresá el nombre Bluetooth." }
            stop()
        }
    }

    public func stop() {
        timeout?.cancel()
        timeout = nil
        if central?.isScanning == true { central?.stopScan() }
        central?.delegate = nil
        central = nil
        scanning = false
    }
}

extension L11Discovery: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard scanning, central === self.central else { return }
        switch central.state {
        case .poweredOn:
            guard !central.isScanning else { return }
            central.scanForPeripherals(withServices: nil)
            expire(seconds: 12)
            return
        case .unknown, .resetting: return
        case .poweredOff: message = "Activá Bluetooth en Ajustes del Sistema."
        case .unauthorized: message = "Permití el acceso en Ajustes del Sistema → Privacidad y seguridad → Bluetooth."
        case .unsupported: message = "Esta Mac no admite Bluetooth de bajo consumo."
        @unknown default: message = "No se pudo iniciar Bluetooth."
        }
        stop()
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanning, central === self.central, !candidates.contains(where: { $0.id == peripheral.identifier }) else { return }
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        guard let printer = NearbyPrinter(id: peripheral.identifier, name: peripheral.name,
             advertised: advertisementData[CBAdvertisementDataLocalNameKey] as? String,
             advertisesService: services.contains(CBUUID(string: "FF00"))) else { return }
        candidates.append(printer)
    }
}
