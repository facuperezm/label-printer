import LabelCore
import SwiftUI

struct DesignSidebar: View {
    let studio: StudioSession
    let showHistory: () -> Void
    let showSettings: () -> Void
    var openDesign: () -> Void = {}
    var addBluetooth: () -> Void = {}
    @ViewState private var filter = ""
    @ViewState private var deleteTarget: LabelDocument?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Buscar diseños", text: $filter).textFieldStyle(.plain)
                if !filter.isEmpty {
                    Button { filter = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Borrar búsqueda")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 13).padding(.vertical, 10)

            List(selection: Binding<DesignSelection?>(get: { studio.library.selection }, set: { selection in
                if let selection { studio.select(selection) }
            })) {
                if !studio.library.designs.isEmpty {
                    Section("Mis diseños") {
                        ForEach(studio.library.designs.filter(matches)) { doc in
                            row(doc).tag(DesignSelection.saved(doc.id))
                                .contextMenu {
                                    duplicate(doc)
                                    Divider()
                                    Button("Eliminar diseño…", role: .destructive) { deleteTarget = doc }
                                }
                        }
                    }
                }
                Section("Plantillas") {
                    ForEach(LabelTemplate.allCases) { template in
                        if let doc = studio.templates[template], matches(doc) {
                            row(doc).tag(DesignSelection.template(template))
                                .contextMenu { duplicate(doc) }
                        }
                    }
                }
                if !filter.isEmpty && !studio.library.designs.contains(where: matches)
                    && !studio.templates.values.contains(where: matches) {
                    Text("Sin diseños para esta búsqueda.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .listStyle(.sidebar)
            .onChange(of: studio.library.selection) {
                if !matches(studio.document) { filter = "" }
            }
            Divider()
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Button { filter = ""; studio.create() } label: {
                        Label("Nuevo diseño", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    Button(action: openDesign) {
                        Image(systemName: "folder").frame(width: 18)
                    }.help("Abrir diseño").accessibilityLabel("Abrir diseño")
                }.controlSize(.large).disabled(!studio.canEdit || studio.queue.busy).padding(.bottom, 6)
                if studio.printer.isSystem && !studio.library.printers.contains(where: { !$0.isSystem }) {
                    footerButton("Conectar Bluetooth", systemImage: "plus.circle", action: addBluetooth)
                        .disabled(!studio.canEdit || studio.queue.busy)
                }
                footerButton("Historial", systemImage: "clock.arrow.circlepath", action: showHistory)
                footerButton("Impresoras y papel", systemImage: "slider.horizontal.3", action: showSettings)
                    .disabled(studio.queue.busy)
            }
            .padding(12)
        }
        .navigationSplitViewColumnWidth(min: 194, ideal: 222, max: 320)
        .alert("¿Eliminar el diseño?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
               presenting: deleteTarget) { target in
            Button("Eliminar", role: .destructive) { studio.delete(target.id) }
            Button("Cancelar", role: .cancel) {}
        } message: { target in
            Text("Se eliminará «\(target.displayName)» de esta Mac.")
        }
    }

    private func row(_ doc: LabelDocument) -> some View {
        HStack(spacing: 10) {
            DocumentThumbnail(document: doc, roll: studio.library.paper(for: doc.id)).equatable()
                .frame(width: 71, height: 38)
            Text(doc.displayName).lineLimit(2).font(.body.weight(.medium))
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    private func matches(_ doc: LabelDocument) -> Bool {
        filter.isEmpty || doc.displayName.localizedCaseInsensitiveContains(filter) ||
            doc.elements.contains { $0.title.localizedCaseInsensitiveContains(filter) }
    }

    private func duplicate(_ doc: LabelDocument) -> some View {
        Button("Duplicar diseño") { filter = ""; studio.duplicate(doc) }.disabled(!studio.canEdit)
    }

    private func footerButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6).padding(.horizontal, 4)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
