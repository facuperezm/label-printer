import LabelCore
import SwiftUI

struct DirectPrintReview: View {
    let session: DirectPrintSession
    private var job: DirectPrintJob { session.job }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol).font(.headline).accessibilityAddTraits(.isHeader)
            if session.phase != .review {
                status
                Divider()
            }
            Text(job.format.directTitle).font(.body.weight(.medium))
            switch job.destination {
            case .tcp(let printer):
                detail("Red local · TCP RAW", "\(printer.address):\(printer.port)")
            case .ble(let printer):
                detail("Bluetooth LE · GATT", printer.name)
                detail("Servicio", printer.service)
                detail("Característica de escritura", printer.characteristic)
                Text("\(printer.writeType.directTitle) · Hasta \(printer.chunkSize) bytes · Pausa de \(printer.delayMS) ms")
                    .monospacedDigit()
                let minutes = ((job.byteCount - 1) / printer.chunkSize) * printer.delayMS / 60_000
                if session.phase == .review && minutes > 0 {
                    Label("Solo las pausas llevan al menos \(minutes) min.", systemImage: "clock")
                        .font(.callout.weight(.medium))
                }
            }
            if session.phase == .review {
                Divider()
                Text("1 copia · \(job.byteCount) bytes").font(.headline).monospacedDigit()
                Text(reviewNote).font(.callout).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: session.phase, initial: true) {
            AccessibilityNotification.Announcement(title).post()
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            Text(verbatim: value).font(.system(.body, design: .monospaced)).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private var reviewNote: String {
        switch job.destination {
        case .tcp:
            "Verificá la dirección y el puerto. Los datos se envían sin cifrado, una sola vez. TCP no confirma la impresión."
        case .ble:
            "Verificá que solo tu impresora anuncie ese nombre y servicio. Una escritura GATT no confirma la impresión."
        }
    }

    @ViewBuilder private var status: some View {
        if session.phase.busy && session.phase != .sending && session.phase != .draining {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small).accessibilityLabel(title)
                Text(stageHint).font(.callout).foregroundStyle(.secondary)
            }
        } else {
            if session.phase.busy {
                ProgressView(value: Double(session.processed), total: Double(job.byteCount))
                    .accessibilityLabel("Bytes procesados por el transporte")
            }
            Text("\(session.processed) de \(job.byteCount) bytes procesados")
                .monospacedDigit().foregroundStyle(.secondary)
            Text(stageHint).font(.callout)
            if !session.phase.busy && session.phase != .delivered {
                if session.submitted == 0 {
                    Text("No se enviaron datos de la etiqueta.").font(.callout)
                } else {
                    Text("Es posible que la impresora haya recibido parte o toda la etiqueta. Revisá el papel antes de volver a imprimir.")
                        .font(.callout.weight(.medium))
                }
            }
        }
    }

    private var title: String {
        switch session.phase {
        case .review: "Revisá el envío"
        case .initializingBluetooth: "Iniciando Bluetooth"
        case .searching: "Buscando la impresora"
        case .connecting: "Conectando con la impresora"
        case .configuring: "Verificando la escritura GATT"
        case .sending: "Enviando la etiqueta"
        case .draining: "Finalizando el envío Bluetooth"
        case .delivered:
            switch job.destination {
            case .tcp: "Datos entregados a TCP"
            case .ble(let printer) where printer.writeType == .withResponse: "Escrituras GATT aceptadas"
            case .ble: "Datos entregados a Core Bluetooth"
            }
        case .cancelled: "Envío cancelado"
        case .timedOut: "Se agotó el tiempo de espera"
        case .failed: "No se completó el envío"
        }
    }

    private var stageHint: String {
        switch session.phase {
        case .review: ""
        case .initializingBluetooth: "Si macOS solicita acceso a Bluetooth, revisá el permiso. Límite de 60 s."
        case .searching: "Se espera hasta 15 s por el nombre exacto y el servicio anunciado."
        case .connecting:
            switch job.destination {
            case .tcp: "Si macOS solicita acceso a la red local, revisá el permiso. Límite de 30 s."
            case .ble: "La conexión puede tardar hasta 15 s."
            }
        case .configuring: "Se verifican los dos UUID y el tipo de escritura. Límite de 15 s."
        case .sending, .draining: "El envío se detiene si pasan 15 s sin avances."
        case .delivered:
            switch job.destination {
            case .tcp: "macOS procesó los datos TCP. No hay confirmación de recepción. Revisá el papel."
            case .ble(let printer) where printer.writeType == .withResponse:
                "El equipo respondió a las escrituras GATT. Revisá el papel para comprobar la impresión."
            case .ble: "La escritura sin respuesta no garantiza la recepción. Revisá el papel para comprobar la impresión."
            }
        case .cancelled: "Se detuvo el envío. La app no va a reanudarlo."
        case .failed(let message), .timedOut(let message): message
        }
    }

    private var symbol: String {
        switch session.phase {
        case .review: "checklist"
        case .cancelled: "stop.circle"
        case .failed, .timedOut: "exclamationmark.triangle"
        default: "paperplane"
        }
    }
}
