import LabelCore
import SwiftUI

struct HistoryView: View {
    let studio: StudioSession
    @Environment(\.dismiss) private var dismiss
    @ViewState private var selectedID: UUID?
    @ViewState private var confirmDeletion = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Historial de impresión L11").font(.title2.bold())
                Spacer()
                Button("Listo") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(18)
            Divider()
            if studio.history.isEmpty {
                ContentUnavailableView("Sin impresiones guardadas", systemImage: "printer",
                                       description: Text("Acá vas a ver el resultado de cada envío y sus respuestas Bluetooth."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    List(studio.history, selection: $selectedID) { item in
                        HStack {
                            Image(systemName: item.result.phase.symbol).foregroundStyle(item.result.phase.tint)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name).fontWeight(.medium).lineLimit(1)
                                Text(item.date, format: .dateTime.day().month().hour().minute().second())
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 4).tag(item.id)
                    }.frame(width: 222)
                    Divider()
                    if let record = studio.history.first(where: { $0.id == selectedID }) ?? studio.history.first {
                        ScrollView {
                            resultDetails(record)
                        }.id(record.id)
                    }
                }.onAppear { selectedID = studio.history.first?.id }
            }
            Divider()
            HStack {
                Toggle("Guardar miniaturas de los próximos envíos", isOn: Binding(get: {
                    studio.library.hidePrintPreviews != true
                }, set: studio.setPreviewStorage)).disabled(!studio.canEdit)
                Spacer()
                Button("Borrar historial…", role: .destructive) { confirmDeletion = true }
                    .disabled(studio.history.isEmpty || studio.queue.busy)
            }.padding(16)
        }.frame(width: 712, height: 544)
        .alert("¿Borrar el historial L11 de esta Mac?", isPresented: $confirmDeletion) {
            Button("Cancelar", role: .cancel) {}
            Button("Borrar historial", role: .destructive) {
                studio.clearHistory()
                selectedID = nil
            }
        } message: {
            Text("Se eliminarán las miniaturas, respuestas y avisos de trabajos sin confirmar. Revisá el papel antes de volver a imprimir. Tus diseños se conservan.")
        }
    }

    private func resultDetails(_ record: PrintRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let png = record.preview, let image = NSImage(data: png) {
                Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 128)
                    .accessibilityLabel("Etiqueta enviada")
            }
            Label(record.result.phase.title, systemImage: record.result.phase.symbol).font(.headline)
            Text(record.result.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            DetailRow("Impresora", record.printer)
            DetailRow("Rollo", record.roll)
            DetailRow("Copia", "\(record.copy) de \(record.copies)")
            if record.result.phase != .interrupted {
                DetailRow("Bytes enviados", "\(record.result.sent) / \(record.result.total)")
            }
            if let recoveries = record.result.recoveryCount {
                DetailRow("Envíos sin crédito", "\(recoveries)")
            }
            if !record.result.notifications.isEmpty {
                Divider()
                Text("Notificaciones Bluetooth").font(.headline)
                Text(record.result.notifications.map { "\($0.channel.rawValue)   \($0.hex)" }.joined(separator: "\n"))
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }
}
