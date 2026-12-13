import AppKit
import LabelCore
import SwiftUI

final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // A SwiftPM executable may otherwise retain the generic process icon in the Dock.
        if let file = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: file) {
            NSApplication.shared.applicationIconImage = image
        }
    }
}

@main
struct LabelStudioApp: App {
    @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var appDelegate
    @ViewState private var actions = StudioActions()
    private var studio: StudioSession { actions.studio }

    var body: some Scene {
        Window("Label Studio", id: "editor") {
            Workspace(actions: actions)
                .frame(minWidth: 938, minHeight: 604)
                .onOpenURL(perform: actions.open)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    if studio.needsSave { studio.save() }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    if studio.needsSave { studio.save() }
                }
                .onDisappear { if studio.needsSave { studio.save() } }
        }
        .defaultSize(width: 1224, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuevo diseño") { studio.create() }.keyboardShortcut("n")
                    .disabled(!studio.canEdit || !actions.canPresent)
                Button("Abrir diseño…") { actions.openDesign() }.keyboardShortcut("o")
                    .disabled(!studio.canEdit || !actions.canPresent)
                Button("Duplicar diseño") { studio.duplicate(studio.document) }.keyboardShortcut("d")
                    .disabled(!studio.canEdit || !actions.canPresent)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Guardar") { studio.save() }.keyboardShortcut("s").disabled(!studio.canEdit)
                Button("Guardar una copia editable…") { actions.exportDesign() }
                    .keyboardShortcut("s", modifiers: [.command, .shift]).disabled(!actions.canPresent)
                Divider()
                Button("Exportar PNG…") { actions.exportPNG() }.keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(!actions.canPresent)
                Button("Exportar PDF…") { actions.requestPrint(actions.rendered, via: .system) }.disabled(!actions.canPresent)
                Button("Datos variables…") { actions.sheet = .variableData }
                    .keyboardShortcut("b", modifiers: [.command, .shift]).disabled(!actions.canPresent)
                Button("Exportar archivo térmico…") { actions.presentThermalExport() }.disabled(!actions.canPresent)
            }
            CommandGroup(replacing: .printItem) {
                Button(studio.printer.isSystem ? "Imprimir…" : "Imprimir en \(studio.printer.displayName)") {
                    actions.requestPrint(actions.rendered)
                }.keyboardShortcut("p").disabled(!actions.canPresent)
                Button("Imprimir con macOS…") { actions.requestPrint(actions.rendered, via: .system) }
                    .keyboardShortcut("p", modifiers: [.command, .shift]).disabled(!actions.canPresent)
                Button("Impresión térmica directa…") { actions.requestPrint(actions.rendered, via: .direct) }
                    .disabled(!actions.canPresent)
                Button("Conectar rotuladora Bluetooth…") { actions.sheet = .bluetooth }
                    .disabled(!actions.canPresent || !studio.canEdit)
                Button("Historial de impresión") { actions.sheet = .history }.keyboardShortcut("y")
                    .disabled(!actions.canPresent)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Impresoras y papel…") { actions.sheet = .settings }.keyboardShortcut(",")
                    .disabled(!actions.canPresent)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Deshacer") { studio.undo() }.keyboardShortcut("z").disabled(!studio.canUndo || actions.sheet != nil)
                Button("Rehacer") { studio.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!studio.canRedo || actions.sheet != nil)
            }
            CommandMenu("Insertar") {
                Button("Texto") { actions.addText() }.keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(!actions.canPresent || !studio.canEdit)
                Button("Línea") { studio.add(LabelElement(.line)) }
                    .disabled(!actions.canPresent || !studio.canEdit)
                Button("Imagen…") { actions.importImage() }.keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(!actions.canPresent || !studio.canEdit)
                Button("QR o código de barras…") { actions.sheet = .codes }
                    .disabled(!actions.canPresent || !studio.canEdit)
            }
        }
    }
}

struct Workspace: View {
    @Bindable var actions: StudioActions
    @AppStorage("studio.inspector") private var inspectorVisible = true
    private var studio: StudioSession { actions.studio }

    var body: some View {
        let output = actions.rendered
        NavigationSplitView {
            DesignSidebar(studio: studio, showHistory: showHistory, showSettings: showSettings,
                          openDesign: actions.openDesign, addBluetooth: showBluetooth)
        } detail: {
            VStack(spacing: 0) {
                if let issue = studio.storageIssue {
                    HStack {
                        Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        Spacer()
                        Button("Abrir carpeta") { NSWorkspace.shared.open(studio.store.folder) }
                    }.padding(12)
                }
                HStack(spacing: 0) {
                    if let output {
                        LabelCanvas(studio: studio, output: output, showSettings: showSettings)
                            .dropDestination(for: URL.self) { urls, _ in
                                guard let url = urls.first, url.isFileURL, studio.canEdit, actions.canPresent else { return false }
                                actions.open(url)
                                return true
                            }
                    } else {
                        ContentUnavailableView("No se pudo generar la etiqueta", systemImage: "photo.badge.exclamationmark",
                                               description: Text("Revisá las imágenes del diseño."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if inspectorVisible {
                        Divider()
                        Inspector(studio: studio, showSettings: showSettings).frame(width: 276)
                    }
                }
                Divider()
                PrintBar(studio: studio, output: output, printLabel: { actions.requestPrint(output) },
                         showSettings: showSettings, showHistory: showHistory,
                         showBluetooth: showBluetooth, showSystem: { actions.requestPrint(output, via: .system) },
                         showDirect: { actions.requestPrint(output, via: .direct) }, systemNote: actions.lastSystemMessage)
            }
            .navigationTitle(studio.document.displayName)
            .toolbar { editorToolbar }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: studio.library.selection) { actions.lastSystemMessage = nil }
        .onChange(of: studio.library.activePrinterID) { actions.lastSystemMessage = nil }
        .sheet(item: $actions.sheet, onDismiss: { actions.snapshot = nil }) { sheet in
            sheetView(sheet)
        }
        .alert("Revisá la impresión", isPresented: Binding(get: { actions.pending != nil }, set: {
            if !$0 { actions.pending = nil }
        }), presenting: actions.pending) { request in
            Button(request.destination == .l11 ? "Imprimir" : "Continuar") { actions.send(request) }
            Button("Cancelar", role: .cancel) {}
        } message: { request in
            Text(request.reason)
        }
        .alert("Label Studio", isPresented: Binding(get: { studio.message != nil }, set: {
            if !$0 { studio.message = nil }
        })) {
            Button("Aceptar") { studio.message = nil }
        } message: {
            Text(studio.message ?? "")
        }
    }

    @ViewBuilder private func sheetView(_ sheet: StudioActions.Sheet) -> some View {
        switch sheet {
        case .settings: PrinterSettings(studio: studio)
        case .history: HistoryView(studio: studio)
        case .bluetooth: BluetoothSetup(studio: studio)
        case .codes: CodeSymbolSheet(roll: studio.roll, onInsert: studio.addCode)
        case .variableData: VariableDataSheet(document: studio.document, roll: studio.roll)
        case .systemPrint:
            if let request = actions.snapshot {
                SystemPrintSheet(bitmap: request.label.bitmap, name: request.name, copies: request.count) { message in
                    actions.lastSystemMessage = message
                    studio.copies = 1
                    if !studio.printer.isSystem { studio.message = message }
                }
            }
        case .directPrint:
            if let request = actions.snapshot {
                DirectPrintSheet(bitmap: request.label.bitmap, name: request.name)
            }
        case .thermalExport:
            if let request = actions.snapshot {
                ThermalExportSheet(bitmap: request.label.bitmap, name: request.name)
            }
        }
    }

    private func showHistory() { actions.sheet = .history }
    private func showSettings() { actions.sheet = .settings }
    private func showBluetooth() { actions.sheet = .bluetooth }

    @ToolbarContentBuilder
    private var editorToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { studio.undo() } label: { Label("Deshacer", systemImage: "arrow.uturn.backward") }
                .disabled(!studio.canUndo).help("Deshacer")
            Button { studio.redo() } label: { Label("Rehacer", systemImage: "arrow.uturn.forward") }
                .disabled(!studio.canRedo).help("Rehacer")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: actions.addText) { Label("Texto", systemImage: "textformat") }
                .help("Agregar texto").disabled(!studio.canEdit)
            Button { studio.add(LabelElement(.line)) } label: { Label("Línea", systemImage: "line.diagonal") }
                .help("Agregar línea").disabled(!studio.canEdit)
            Button { actions.importImage() } label: { Label("Imagen", systemImage: "photo") }
                .help("Agregar imagen").disabled(!studio.canEdit || !actions.canPresent)
            Button { actions.sheet = .codes } label: { Label("Insertar código", systemImage: "qrcode") }
                .help("QR o código de barras").disabled(!studio.canEdit || !actions.canPresent)
            Button { actions.sheet = .variableData } label: { Label("Datos variables", systemImage: "tablecells") }
                .help("Generar un lote con CSV o numeración (⇧⌘B)").disabled(!actions.canPresent)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button("Guardar una copia editable…", systemImage: "doc.on.doc", action: actions.exportDesign)
                Divider()
                Button("Imagen PNG…", systemImage: "photo", action: actions.exportPNG)
                Button("PDF a tamaño real…", systemImage: "doc.richtext") {
                    actions.requestPrint(actions.rendered, via: .system)
                }
                Button("PDF desde CSV o numeración…", systemImage: "tablecells") { actions.sheet = .variableData }
                Button("ZPL, TSPL o ESC/POS…", systemImage: "printer", action: actions.presentThermalExport)
            } label: { Label("Exportar", systemImage: "square.and.arrow.up") }
            .menuIndicator(.hidden).help("Exportar diseño, PNG, PDF o archivo térmico").disabled(!actions.canPresent)
            Button { inspectorVisible.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }.help(inspectorVisible ? "Ocultar inspector" : "Mostrar inspector")
                .keyboardShortcut("i", modifiers: [.command, .option])
        }
    }
}
