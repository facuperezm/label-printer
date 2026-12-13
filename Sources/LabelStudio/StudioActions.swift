import AppKit
import LabelCore
import Observation
import UniformTypeIdentifiers

extension UTType {
    static let labelStudioDesign = UTType(exportedAs: "local.labelstudio.design", conformingTo: .json)
}

@MainActor @Observable
final class StudioActions {
    enum Sheet: String, Identifiable {
        case settings, history, bluetooth, codes, variableData, systemPrint, thermalExport, directPrint
        var id: String { rawValue }
    }

    enum Destination { case l11, system, direct }

    struct Request {
        let label: RenderedLabel
        let name: String
        let profile: PrinterProfile
        let count: Int
        let reason: String
        let destination: Destination
    }

    let studio: StudioSession
    var sheet: Sheet?
    var pending: Request?
    var snapshot: Request?
    var lastSystemMessage: String?
    var canPresent: Bool { sheet == nil && pending == nil && !studio.queue.busy }

    init(studio: StudioSession = StudioSession()) {
        self.studio = studio
    }

    var rendered: RenderedLabel? {
        try? LabelRenderer.render(studio.document, roll: studio.roll)
    }

    func requestPrint(_ output: RenderedLabel?, via target: Destination? = nil) {
        guard canPresent else { return }
        guard let output, !output.bitmap.isBlank else {
            studio.message = "Agregá contenido visible antes de imprimir."
            return
        }
        let destination = target ?? (studio.printer.isSystem ? .system : .l11)
        var reasons: [String] = []
        if let warning = output.warning { reasons.append(warning) }
        if destination == .l11 {
            guard !studio.printer.isSystem, studio.roll.size.supportsL11 else {
                studio.message = "Elegí una rotuladora L11 y un formato compatible."
                return
            }
            if studio.needsPaperCheck {
                reasons.append("El envío anterior quedó sin confirmar. Revisá el papel para evitar duplicados.")
            }
            if studio.copies > 1 {
                reasons.append("Se enviarán \(studio.copies) copias, una por vez. Si falta una confirmación, se detendrá la tanda.")
                if studio.roll.size != .standard {
                    reasons.append("Verificá que el avance del lienzo corto funcione con este rollo.")
                }
            }
        }
        let request = Request(label: output, name: studio.document.displayName, profile: studio.printer,
                              count: destination == .direct ? 1 : studio.copies,
                              reason: reasons.joined(separator: "\n\n"), destination: destination)
        if reasons.isEmpty { send(request) }
        else { pending = request }
    }

    func send(_ request: Request) {
        guard !studio.queue.busy, sheet == nil else { return }
        switch request.destination {
        case .l11:
            studio.send(request.label, name: request.name, profile: request.profile, count: request.count)
        case .system, .direct:
            snapshot = request
            sheet = request.destination == .system ? .systemPrint : .directPrint
        }
    }

    func presentThermalExport() {
        guard canPresent, let label = rendered, !label.bitmap.isBlank else {
            studio.message = "Agregá contenido visible antes de exportar."
            return
        }
        snapshot = Request(label: label, name: studio.document.displayName, profile: studio.printer,
                           count: 1, reason: "", destination: .direct)
        sheet = .thermalExport
    }

    func addText() {
        let fontSize = min(72, max(12, min(studio.roll.size.width / 6, studio.roll.size.height / 5)))
        studio.add(LabelElement(.text(LabelText("Texto", size: fontSize, weight: .medium))))
    }

    func importImage() {
        chooseFile(title: "Agregar imagen", types: [.image])
    }

    func openDesign() {
        chooseFile(title: "Abrir una copia de un diseño", types: [.labelStudioDesign])
    }

    private func chooseFile(title: String, types: [UTType]) {
        guard canPresent, studio.canEdit else { return }
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = types
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    func open(_ url: URL) {
        guard url.isFileURL, canPresent, studio.canEdit else {
            studio.message = "Terminá la operación actual antes de abrir otro archivo."
            return
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            if url.pathExtension.lowercased() == LabelFile.fileExtension {
                let file = try LabelFile.read(from: url)
                studio.openDesign(file)
            } else {
                studio.add(try LabelRenderer.importImage(from: url, size: studio.roll.size))
            }
        } catch { studio.message = error.localizedDescription }
    }

    func exportDesign() {
        saveFile(title: "Guardar una copia editable", type: .labelStudioDesign, ext: LabelFile.fileExtension) {
            try LabelFile(document: studio.document, canvas: studio.roll.size).data()
        }
    }

    func exportPNG() {
        saveFile(title: "Exportar vista previa", type: .png, ext: "png") {
            try LabelRenderer.render(studio.document, roll: studio.roll).bitmap.png()
        }
    }

    private func saveFile(title: String, type: UTType, ext: String, make: () throws -> Data) {
        guard canPresent else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        if type == .labelStudioDesign, studio.document.elements.contains(where: \.isHidden) {
            panel.message = "La copia editable incluye las capas ocultas. Para compartir solo lo visible, exportá una imagen PNG o un PDF."
        }
        let name = studio.document.displayName.components(separatedBy: CharacterSet(charactersIn: "/:\n")).joined(separator: "-")
        panel.nameFieldStringValue = String(name.prefix(96)) + "." + ext
        panel.title = title
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try make().write(to: url, options: .atomic) }
        catch { studio.message = error.localizedDescription }
    }
}
