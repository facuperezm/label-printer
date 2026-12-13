import AppKit
import UniformTypeIdentifiers

/// La vista abarca solo la etiqueta. AppKit ubica su origen en la hoja, en puntos.
final class SystemPrintView: NSView {
    let label: SystemPrintLabel
    let pageOrigin: CGPoint

    init(label: SystemPrintLabel, pageOrigin: CGPoint) {
        self.label = label
        self.pageOrigin = pageOrigin
        super.init(frame: label.bounds)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: 1)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect { page == 1 ? bounds : .zero }
    override func locationOfPrintRect(_ rect: NSRect) -> NSPoint { pageOrigin }

    override func draw(_ dirtyRect: NSRect) {
        if let context = NSGraphicsContext.current?.cgContext { label.draw(in: context) }
    }
}

enum SystemPrintOutcome: Equatable {
    case cancelled, stopped, submitted, previewed, saved, exported

    var result: String? {
        switch self {
        case .cancelled, .stopped: nil
        case .submitted: "macOS recibió el trabajo. Revisá la cola de impresión para ver el estado."
        case .previewed: "Se abrió la vista previa. No se envió a imprimir."
        case .saved: "macOS guardó el documento como PDF."
        case .exported: "Se guardó el PDF a tamaño real."
        }
    }

    static func afterPanel(_ response: NSPrintPanel.Result, disposition: NSPrintInfo.JobDisposition,
                           run: () throws -> Bool) rethrows -> Self {
        guard response == .printed, disposition != .cancel else { return .cancelled }
        let success: Self
        switch disposition {
        case .spool: success = .submitted
        case .preview: success = .previewed
        case .save: success = .saved
        default: return .stopped
        }
        return try run() ? success : .stopped
    }
}

@MainActor
enum SystemPrintService {
    static func printLabel(_ label: SystemPrintLabel, copies: Int, on window: NSWindow) async throws -> SystemPrintOutcome {
        guard NSPrintOperation.current == nil else { throw SystemPrintError.busy }
        let info = NSPrintInfo(dictionary: [
            .copies: max(1, copies), .allPages: true, .headerAndFooter: false,
            .pagesAcross: 1, .pagesDown: 1,
        ])
        info.scalingFactor = 1
        info.jobDisposition = .spool
        let panel = NSPrintPanel()
        panel.options.formUnion([.showsCopies, .showsPaperSize, .showsOrientation, .showsScaling])
        panel.options.subtract([.showsPageRange, .showsPrintSelection])

        // El panel es obligatorio y se presenta antes de crear la operación. Recién al aceptar
        // conocemos el área imprimible de la impresora, el papel y la orientación elegidos.
        let response = await panel.beginSheet(using: info, on: window)
        return try SystemPrintOutcome.afterPanel(response, disposition: info.jobDisposition) {
            guard NSPrintOperation.current == nil else { throw SystemPrintError.busy }
            let attributes = info.dictionary()
            let across = (attributes[NSPrintInfo.AttributeKey.pagesAcross] as? NSNumber)?.intValue ?? 1
            let down = (attributes[NSPrintInfo.AttributeKey.pagesDown] as? NSNumber)?.intValue ?? 1
            let frame = try label.frame(on: info.paperSize, imageable: info.imageablePageBounds,
                                        scale: info.scalingFactor, pagesAcross: across, pagesDown: down)
            info.horizontalPagination = .clip
            info.verticalPagination = .clip
            info.isHorizontallyCentered = false
            info.isVerticallyCentered = false
            info.leftMargin = 0
            info.rightMargin = 0
            info.topMargin = 0
            info.bottomMargin = 0
            let view = SystemPrintView(label: label, pageOrigin: frame.origin)
            let operation = NSPrintOperation(view: view, printInfo: info)
            operation.jobTitle = "Etiqueta"
            operation.showsPrintPanel = false // Evita repetir el panel que acaba de aceptar el usuario.
            operation.showsProgressPanel = true
            return operation.run()
        }
    }

    static func exportPDF(_ label: SystemPrintLabel, name: String, on window: NSWindow) async throws -> SystemPrintOutcome {
        let panel = NSSavePanel()
        panel.title = "Exportar etiqueta en PDF"
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = pdfName(name)
        guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return .cancelled }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        try await Task.detached(priority: .userInitiated) {
            let data = try label.pdfData()
            do { try data.write(to: url, options: .atomic) }
            catch { throw SystemPrintError.save }
        }.value
        return .exported
    }

    static func pdfName(_ name: String) -> String {
        let separators = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
        var cleaned = name.components(separatedBy: separators).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".-")))
        if cleaned.lowercased().hasSuffix(".pdf") { cleaned.removeLast(4) }
        var base = ""
        for character in cleaned {
            guard base.utf8.count + character.utf8.count <= 240 else { break }
            base.append(character)
        }
        return (base.isEmpty ? "Etiqueta" : base) + ".pdf"
    }
}
