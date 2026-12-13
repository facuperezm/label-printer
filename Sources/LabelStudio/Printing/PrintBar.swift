import LabelCore
import SwiftUI

extension PrintPhase {
    var tint: Color {
        switch self {
        case .confirmed, .verified: .green
        case .unconfirmed, .interrupted: .orange
        case .failed: .red
        case .cancelled, .disconnected: .secondary
        default: .accentColor
        }
    }

    var symbol: String {
        switch self {
        case .confirmed, .verified: "checkmark.circle.fill"
        case .unconfirmed, .interrupted: "questionmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .cancelled: "xmark.circle"
        default: "printer"
        }
    }
}

struct PrintBar: View {
    @Bindable var studio: StudioSession
    let output: RenderedLabel?
    let printLabel: () -> Void
    let showSettings: () -> Void
    let showHistory: () -> Void
    var showBluetooth: () -> Void = {}
    var showSystem: () -> Void = {}
    var showDirect: () -> Void = {}
    var systemNote: String?
    private var queue: PrintQueue { studio.queue }

    var body: some View {
        VStack(spacing: 0) {
            if let result = queue.result, result.phase == .failed || result.phase == .unconfirmed || result.phase == .cancelled || result.phase == .interrupted {
                HStack {
                    Text(result.detail)
                        .font(.callout).lineLimit(3)
                        .frame(minWidth: 260, maxWidth: .infinity, alignment: .leading)
                        .help(result.detail)
                    if result.total > 0 {
                        Button("Ver detalle", action: showHistory)
                    }
                    Button { queue.clearStatus() } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("Cerrar aviso")
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(result.phase.tint.opacity(0.11))
            }
            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: studio.printer.isSystem ? "printer" : queue.progress.phase.symbol)
                        .font(.title2).foregroundStyle(studio.printer.isSystem ? Color.accentColor : queue.progress.phase.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        destinationMenu
                        // macOS reduces a menu label to its title. Keep the acknowledgement outside it.
                        Text(status)
                            .foregroundStyle(.secondary).font(.callout).lineLimit(1)
                            .help(status)
                    }
                    .frame(minWidth: 128, maxWidth: 250, alignment: .leading)
                }
                if queue.busy {
                    ProgressIndicator(queue: queue)
                    Spacer(minLength: 4)
                    Button("Cancelar") { queue.cancel() }
                } else {
                    if !studio.printer.isSystem, queue.progress.phase == .disconnected || queue.progress.phase == .failed ||
                        queue.progress.phase == .cancelled {
                        Button("Probar conexión") { queue.probe(settings: studio.printer.ble) }
                            .controlSize(.small)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 7) {
                        Text("Copias").foregroundStyle(.secondary)
                        Text("\(studio.copies)").monospacedDigit().frame(minWidth: 16)
                        Stepper("Copias", value: $studio.copies, in: 1...20)
                            .labelsHidden().accessibilityValue("\(studio.copies)")
                    }
                    Button(action: printLabel) {
                        Label(studio.printer.isSystem ? "Imprimir…" : "Imprimir", systemImage: "printer.fill")
                            .frame(minWidth: 92)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(output?.bitmap.isBlank != false)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 13)
        }
        .background(.bar)
    }

    private var destinationMenu: some View {
        Menu {
            Section("Destino") {
                Button {
                    studio.selectPrinter(nil)
                } label: {
                    Label("Impresoras del Mac", systemImage: studio.printer.isSystem ? "checkmark" : "printer")
                }
                .disabled(!studio.canEdit)
                ForEach(studio.library.printers.filter { !$0.isSystem }) { device in
                    Button { studio.selectPrinter(device.id) } label: {
                        Label(device.displayName, systemImage: studio.printer.id == device.id ? "checkmark" : "tag")
                    }
                    .disabled(!studio.canEdit)
                }
            }
            Divider()
            Button("Conectar rotuladora Bluetooth…", systemImage: "plus.circle", action: showBluetooth)
                .disabled(!studio.canEdit)
            Button("Impresoras y papel…", systemImage: "slider.horizontal.3", action: showSettings)
            if !studio.printer.isSystem {
                Divider()
                Button("Imprimir con macOS…", systemImage: "printer", action: showSystem)
                    .disabled(output?.bitmap.isBlank != false)
            }
            Section("Avanzado") {
                Button("Impresión térmica directa…", systemImage: "cable.connector.horizontal", action: showDirect)
                    .disabled(output?.bitmap.isBlank != false)
            }
        } label: {
            Text(studio.printer.displayName).lineLimit(1)
        }
        .font(.headline)
        .menuStyle(.borderlessButton)
        .disabled(queue.busy)
        .help("Elegir destino de impresión")
        .accessibilityLabel("Destino de impresión")
        .accessibilityValue(studio.printer.displayName)
    }

    private var status: String {
        if studio.printer.isSystem { return systemNote ?? "USB, Wi-Fi, AirPrint y Bluetooth" }
        if queue.progress.phase == .disconnected { return "Bluetooth · L11" }
        if queue.progress.phase == .confirmed { return "Confirmada · AA · " + queue.name }
        if queue.progress.phase == .failed && queue.progress.total == 0 { return "Error de conexión" }
        return queue.progress.phase.title
    }
}

struct ProgressIndicator: View {
    let queue: PrintQueue
    var body: some View {
        if queue.progress.total > 0 {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if queue.copies > 1 { Text("Copia \(queue.copy) de \(queue.copies)") }
                    Spacer()
                    Text("\(queue.progress.sent) / \(queue.progress.total) bytes").monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
                ProgressView(value: Double(queue.progress.sent), total: Double(queue.progress.total))
            }.frame(maxWidth: 320)
        } else {
            ProgressView().controlSize(.small)
        }
    }
}
