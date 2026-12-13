import LabelCore
import SwiftUI

struct BluetoothSetup: View {
    let studio: StudioSession
    var onChoice: ((BLESettings) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @ViewState private var browser = L11Discovery()
    @ViewState private var typedName = ""
    @ViewState private var choice: NearbyPrinter?
    @ViewState private var checking: BLESettings?
    @ViewState private var manually = false
    private var queue: PrintQueue { studio.queue }

    private var settings: BLESettings {
        if let choice, !manually { return BLESettings(deviceName: choice.name, peripheralID: choice.id) }
        return BLESettings(deviceName: typedName.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var verified: Bool {
        !queue.busy && checking == settings && queue.result?.phase == .verified
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "printer").font(.system(size: 26, weight: .medium)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Rotuladora Bluetooth").font(.title2.bold())
                    Text("Conexión directa para P11 y modelos L11 compatibles.").foregroundStyle(.secondary)
                }
                Spacer()
            }
            Picker("Método", selection: $manually) {
                Text("Cercanas").tag(false)
                Text("Ingresar nombre").tag(true)
            }.pickerStyle(.segmented).labelsHidden().disabled(queue.busy)
                .onChange(of: manually) {
                    checking = nil
                    if manually { browser.stop() }
                }
            if manually {
                TextField("Nombre Bluetooth exacto", text: $typedName)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .disabled(queue.busy).onChange(of: typedName) { checking = nil }
                Text("Usá el nombre que anuncia la impresora. Si hay dos con el mismo nombre, elegila en Cercanas.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                results
            }
            Group {
                if checking != nil && queue.busy {
                    HStack { ProgressView().controlSize(.small); Text(queue.progress.phase.title) }
                } else if verified {
                    Label("Servicio FF00 verificado. Ya podés guardar la impresora.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else if checking != nil, let result = queue.result {
                    Label(result.detail, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else {
                    Label("La prueba comprueba el servicio sin enviar datos de impresión.", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }.font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Divider()
            HStack {
                if queue.busy {
                    Button("Cancelar prueba") { queue.cancel() }
                } else {
                    Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                if verified {
                    Button("Usar impresora") {
                        if let onChoice { onChoice(settings) }
                        else {
                            var draft = studio.library
                            draft.selectBluetoothPrinter(settings)
                            studio.applyPrinters(from: draft)
                        }
                        dismiss()
                    }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Probar conexión") {
                        browser.stop()
                        checking = settings
                        queue.probe(settings: settings)
                    }.keyboardShortcut(.defaultAction).disabled(!settings.isValid || queue.busy)
                }
            }
        }
        .padding(22).frame(width: 500, height: 438)
        .interactiveDismissDisabled(queue.busy)
        .onAppear { if !queue.busy { browser.search() } }
        .onDisappear {
            browser.stop()
            if checking != nil && queue.deviceName != studio.printer.ble.deviceName { queue.clearStatus() }
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            if browser.candidates.isEmpty {
                VStack(spacing: 9) {
                    if browser.scanning { ProgressView().controlSize(.small) }
                    Text(browser.message ?? (browser.scanning ? "Buscando impresoras cercanas…" : "Búsqueda detenida"))
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(browser.candidates) { candidate in
                            Button {
                                choice = candidate
                                checking = nil
                            } label: {
                                HStack {
                                    Image(systemName: "printer")
                                    Text(candidate.name).lineLimit(1)
                                    if browser.candidates.filter({ $0.name == candidate.name }).count > 1 {
                                        Text(candidate.id.uuidString.suffix(4)).font(.caption.monospaced())
                                    }
                                    Spacer()
                                    if choice == candidate { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                                .padding(9).contentShape(Rectangle())
                                .background(choice == candidate ? Color.accentColor.opacity(0.14) : .clear,
                                            in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain).accessibilityAddTraits(choice == candidate ? .isSelected : [])
                        }
                    }.padding(5)
                }
            }
            Divider()
            HStack {
                Text("Solo posibles impresoras L11").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(browser.scanning ? "Detener" : "Volver a buscar") {
                    if browser.scanning { browser.stop() }
                    else { choice = nil; checking = nil; browser.search() }
                }.controlSize(.small)
            }.padding(8)
        }
        .frame(height: 174)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.separator))
        .disabled(queue.busy)
    }
}
