import LabelCore
import SwiftUI

struct PrinterSettings: View {
    private enum Page: String, CaseIterable { case roll = "Rollo", calibration = "Calibración", ble = "Bluetooth" }
    let studio: StudioSession
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: StudioLibrary
    @ViewState private var page = Page.roll
    @ViewState private var showAddPrinter = false
    @ViewState private var forgetPrinter = false

    init(studio: StudioSession) {
        self.studio = studio
        _draft = ViewState(initialValue: studio.library)
    }

    private var queue: PrintQueue { studio.queue }

    private var isValid: Bool {
        draft.printers.allSatisfy { device in
            (device.isSystem || device.ble.isValid) && device.rolls.allSatisfy { roll in
                !roll.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                [roll.measuredHeightMM, roll.measuredWidthMM, roll.gapMM].compactMap { $0 }.allSatisfy { $0 > 0 && $0 <= 500 }
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Impresoras y papel").font(.title2.bold())
                Spacer()
                Menu {
                    Button { draft.selectSystemPrinter() } label: {
                        Label("Impresoras del Mac", systemImage: draft.printer.isSystem ? "checkmark" : "printer")
                    }
                    ForEach(draft.printers.filter { !$0.isSystem }) { device in
                        Button { draft.activePrinterID = device.id } label: {
                            Label(device.displayName, systemImage: draft.activePrinterID == device.id ? "checkmark" : "tag")
                        }
                    }
                    Divider()
                    Button("Conectar rotuladora Bluetooth…") { showAddPrinter = true }
                    if !draft.printer.isSystem {
                        Button("Olvidar esta impresora…", role: .destructive) { forgetPrinter = true }
                    }
                } label: {
                    Label(draft.printer.displayName, systemImage: "printer").lineLimit(1)
                }.fixedSize().disabled(queue.busy)
            }
            .padding(.bottom, 18)
            Picker("Configuración", selection: $page) {
                ForEach(Page.allCases.filter { !draft.printer.isSystem || $0 != .ble }, id: \.self) { item in Text(item.rawValue).tag(item) }
            }.labelsHidden().pickerStyle(.segmented)
            .onChange(of: draft.activePrinterID) { page = .roll }
            Spacer().frame(height: 14)
            ScrollView {
                Group {
                    switch page {
                    case .roll: RollEditor(profile: $draft.printer)
                    case .calibration: CalibrationEditor(studio: studio, profile: $draft.printer)
                    case .ble: TransportEditor(settings: $draft.printer.ble)
                    }
                }
                .disabled(queue.busy || !studio.canEdit)
                .id(draft.activePrinterID)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(3)
            }
            if !isValid {
                Text("Revisá los nombres de los rollos y las medidas. Podés dejar las medidas vacías.")
                    .font(.callout).foregroundStyle(.orange).padding(.vertical, 6)
            }
            if !draft.printer.isSystem && queue.progress.phase != .disconnected && queue.deviceName == draft.printer.ble.deviceName {
                HStack(spacing: 8) {
                    Image(systemName: queue.progress.phase.symbol).foregroundStyle(queue.progress.phase.tint)
                    Text(queue.progress.phase.title).font(.callout.weight(.medium))
                    if queue.busy {
                        ProgressIndicator(queue: queue)
                        Spacer()
                        Button("Cancelar envío") { queue.cancel() }
                    } else {
                        Text(queue.result?.detail ?? "").foregroundStyle(.secondary).font(.callout)
                        Spacer()
                    }
                }
                .padding(.vertical, 10)
            }
            Divider().padding(.vertical, 14)
            HStack {
                if draft.printer.isSystem {
                    Button("Conectar rotuladora Bluetooth…") { showAddPrinter = true }.disabled(queue.busy)
                } else {
                    Button("Probar conexión") { queue.probe(settings: draft.printer.ble) }
                        .disabled(!draft.printer.ble.isValid || queue.busy)
                        .help("Verificar Bluetooth sin imprimir")
                }
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Guardar") {
                    studio.applyPrinters(from: draft)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!isValid || !studio.canEdit || queue.busy)
            }
        }
        .padding(22).frame(width: 620, height: 585)
        .interactiveDismissDisabled(queue.busy)
        .sheet(isPresented: $showAddPrinter) {
            BluetoothSetup(studio: studio) { settings in draft.selectBluetoothPrinter(settings) }
        }
        .alert("¿Olvidar \(draft.printer.displayName)?", isPresented: $forgetPrinter) {
            Button("Cancelar", role: .cancel) {}
            Button("Olvidar", role: .destructive) {
                let id = draft.activePrinterID
                draft.selectSystemPrinter()
                draft.printers.removeAll { $0.id == id }
            }
        } message: {
            Text("Al guardar, se quitarán sus ajustes y rollos de esta Mac. Tus diseños y el historial se conservan.")
        }
    }
}

private struct RollEditor: View {
    @Binding var profile: PrinterProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Picker("Rollo activo", selection: $profile.activeRollID) {
                    ForEach(profile.rolls) { roll in Text(roll.name).tag(roll.id) }
                }
                Button("Nuevo rollo") {
                    var next = profile.isSystem ? PrinterProfile.system.roll : RollProfile()
                    next.name = "Rollo \(profile.rolls.count + 1)"
                    profile.roll = next
                }
                Button {
                    guard profile.rolls.count > 1 else { return }
                    let previous = profile.activeRollID
                    profile.rolls.removeAll { $0.id == previous }
                    if let first = profile.rolls.first { profile.activeRollID = first.id }
                } label: {
                    Image(systemName: "trash")
                }.disabled(profile.rolls.count < 2).help("Quitar rollo").accessibilityLabel("Quitar rollo")
            }
            LabeledContent("Nombre") {
                TextField("Nombre del rollo", text: $profile.roll.name)
                    .textFieldStyle(.roundedBorder).frame(width: 330)
            }
            if profile.isSystem {
                PaperSizeEditor(size: $profile.roll.size)
            } else {
                Picker("Tamaño del lienzo", selection: $profile.roll.size) {
                    ForEach(CanvasSize.allCases, id: \.self) { size in
                        Text("\(size.width) × \(size.height) px").tag(size)
                    }
                }.pickerStyle(.segmented)
                Text(profile.roll.size == .standard
                     ? "Perfil L11 probado en etiquetas precortadas. La separación queda fuera del lienzo."
                     : "Revisá el avance del formato corto antes de imprimir varias copias.")
                    .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text(profile.isSystem ? "Medidas de referencia" : "Medidas del rollo").font(.headline)
            HStack(spacing: 14) {
                MeasureField(title: "Ancho (mm)", value: $profile.roll.measuredWidthMM)
                MeasureField(title: "Alto (mm)", value: $profile.roll.measuredHeightMM)
                MeasureField(title: "Separación (mm)", value: $profile.roll.gapMM)
            }
            if !profile.isSystem {
                Text("Referencia estimada · \(RollProfile.estimatedWidthMM) × \(RollProfile.estimatedHeightMM) mm · \(RollProfile.estimatedDPI) ppp")
                    .font(.callout.weight(.medium))
            }
            Text("Medí solo el adhesivo. Las medidas quedan como referencia y no cambian los píxeles enviados.")
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MeasureField: View {
    let title: String
    @Binding var value: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            TextField("Sin medir", value: $value, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder).monospacedDigit()
                .accessibilityLabel(title)
        }
    }
}

private struct TransportEditor: View {
    @Binding var settings: BLESettings

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("L11 · Servicio FF00").font(.headline)
                Spacer()
                Button("Restablecer valores") {
                    let name = settings.deviceName
                    let id = settings.peripheralID
                    settings = BLESettings()
                    settings.deviceName = name
                    settings.peripheralID = id
                }.controlSize(.small)
            }
            Text("FF02 escribe sin respuesta. FF03 informa créditos y MTU. Solo AA por FF01 confirma la impresión.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 11) {
                GridRow {
                    field("Fragmento (bytes)", $settings.chunkLimit, 1...90)
                    field("Pausa entre envíos (ms)", $settings.chunkDelayMs, 1...1000)
                }
                GridRow {
                    field("Inicio (ms)", $settings.readyDelayMs, 0...5000)
                    field("Tras preámbulo (ms)", $settings.preambleDelayMs, 0...5000)
                }
                GridRow {
                    field("Conexión (ms)", $settings.connectionTimeoutMs, 1000...120000)
                    field("Confirmación (ms)", $settings.confirmationTimeoutMs, 1000...60000)
                }
                GridRow {
                    field("Desconexión (ms)", $settings.disconnectDelayMs, 0...5000)
                    field("Esperar crédito (ms)", $settings.creditRecoveryMs, 100...10000)
                }
            }
            Divider()
            field("Envíos seguidos sin crédito", $settings.maxCreditRecoveries, 0...10)
            Text("Recuperación experimental. Cero la desactiva. Si se agotan los intentos, la app detiene el trabajo sin reenviarlo.")
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func field(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title).lineLimit(1)
            Spacer(minLength: 6)
            NumberField(title: title, value: value, range: range)
                .frame(width: 78)
                .help("Entre \(range.lowerBound) y \(range.upperBound)")
        }
    }
}
