import Darwin
import Foundation
import Network

/// Solo consulta la configuración IP de la Mac. No descubre equipos ni genera tráfico.
struct DirectIPv4Interface {
    let address: UInt32
    let mask: UInt32
    let isLAN: Bool

    static func source(for target: UInt32, interfaces: [Self]) -> UInt32? {
        guard !interfaces.contains(where: { $0.address == target }) else { return nil }
        // Comprobar la superposición antes de descartar difusión o red. La misma IP
        // puede ser un equipo en una subred y una dirección de difusión en otra.
        let matches = interfaces.filter {
            $0.isLAN && $0.mask != 0 && (target & $0.mask) == ($0.address & $0.mask)
        }
        guard matches.count == 1, let item = matches.first else { return nil }
        let host = target & ~item.mask
        guard host != 0, host != ~item.mask else { return nil }
        return item.address
    }

    static func current() -> [Self] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var result: [Self] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let node = cursor {
            let item = node.pointee
            cursor = item.ifa_next
            guard let address = item.ifa_addr, address.pointee.sa_family == AF_INET,
                  let mask = item.ifa_netmask else { continue }
            let flags = Int32(bitPattern: item.ifa_flags)
            let required = IFF_UP | IFF_BROADCAST
            let lan = flags & required == required && flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0
            result.append(Self(address: ipv4(address), mask: ipv4(mask), isLAN: lan))
        }
        return result
    }

    private static func ipv4(_ value: UnsafeMutablePointer<sockaddr>) -> UInt32 {
        value.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
    }
}

@MainActor
final class DirectTCPTransport: DirectPrintTransport {
    private let printer: DirectTCPPrinter
    private var connection: NWConnection?
    private var receive: (@MainActor (DirectPrintEvent) -> Void)?
    private var connected = false
    let maximumWrite = 16_384
    var canWrite: Bool { connected }

    init(printer: DirectTCPPrinter) { self.printer = printer }

    func open(_ receive: @escaping @MainActor (DirectPrintEvent) -> Void) {
        guard let ip = DirectIPv4Interface.source(for: printer.ip, interfaces: DirectIPv4Interface.current()),
              let local = withUnsafeBytes(of: ip.bigEndian, { IPv4Address(Data($0)) }),
              let remote = IPv4Address(printer.address), let port = NWEndpoint.Port(rawValue: printer.port)
        else {
            receive(.failed("Usá la IPv4 de una impresora de tu misma subred Wi-Fi o Ethernet. Revisá si hay redes superpuestas."))
            return
        }
        let parameters = NWParameters.tcp
        parameters.preferNoProxies = true
        parameters.prohibitedInterfaceTypes = [.loopback, .cellular, .other]
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(local), port: .any)
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.hopLimit = 1
        let link = NWConnection(host: .ipv4(remote), port: port, using: parameters)
        connection = link
        self.receive = receive
        link.stateUpdateHandler = { [weak self] state in
            // NWConnection entrega los eventos y las finalizaciones en la cola de start(queue:).
            MainActor.assumeIsolated { self?.changed(state) }
        }
        link.start(queue: .main)
    }

    private func changed(_ state: NWConnection.State) {
        switch state {
        case .setup, .preparing: break
        case .ready:
            guard !connected else { return }
            connected = true
            receive?(.ready)
        case .waiting:
            // El primer permiso de red local puede dejar pendiente esta misma conexión.
            // Conservamos su plazo inicial y nunca llamamos a restart().
            if !connected, connection?.currentPath?.unsatisfiedReason == .localNetworkDenied { return }
            receive?(.failed("La red local dejó de estar disponible. Revisá la conexión y el permiso de red local."))
        case .failed, .cancelled:
            receive?(.failed("Falló la conexión TCP. Revisá la red local, la impresora y el puerto RAW."))
        @unknown default:
            receive?(.failed("La conexión TCP pasó a un estado desconocido."))
        }
    }

    func write(_ bytes: Data, last: Bool) {
        guard let connection, connection.state == .ready else {
            receive?(.failed("Se perdió la conexión TCP."))
            return
        }
        connection.send(content: bytes, contentContext: last ? .finalMessage : .defaultMessage,
                        isComplete: true, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
                self?.receive?(error == nil ? .processed : .failed("Se interrumpió la escritura TCP."))
            }
        })
    }

    func close(abort: Bool) {
        receive = nil
        if abort { connection?.forceCancel() } else { connection?.cancel() }
        connection = nil
        connected = false
    }
}
