import AppKit
import LabelCore
import SwiftUI
import Testing
@testable import LabelStudio

@MainActor
private final class OfflinePrinter: PrinterSession {
    let result: PrintResult
    init(result: PrintResult) { self.result = result }

    func start(job: L11Job?, settings: BLESettings, progress: @escaping (PrintProgress) -> Void,
               completion: @escaping (PrintResult) -> Void) {
        completion(result)
    }

    func cancel() {}
}

@MainActor
struct PrintBarLayoutTests {
    @Test(arguments: [
        PrintResult(phase: .failed,
            detail: "Bluetooth no respondió. Revisá el permiso de Label Studio en Ajustes del Sistema.",
            sent: 0, total: 0),
        PrintResult(phase: .failed,
            detail: "No llegaron créditos por FF03. Revisá la impresora antes de volver a imprimir. Se enviaron 109 de 2769 bytes. Revisá el papel. El envío no se reanudará.",
            sent: 109, total: 2769),
        PrintResult(phase: .unconfirmed,
            detail: "No llegó AA por FF01. Revisá el papel antes de imprimir otra vez.",
            sent: 2769, total: 2769),
    ])
    func connectionAlertsStayInsideTheWindow(result: PrintResult) {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let queue = PrintQueue { OfflinePrinter(result: result) }
        let studio = StudioSession(store: LibraryStore(folder: folder), queue: queue)
        queue.probe(settings: .init(deviceName: "P11-DEMO"))
        let view = PrintBar(studio: studio, output: nil, printLabel: {}, showSettings: {}, showHistory: {})
        let controller = NSHostingController(rootView: view)
        // SwiftUI asks for minimum dimensions before sizing the split view.
        let minimum = controller.sizeThatFits(in: .zero)
        let normal = controller.sizeThatFits(in: CGSize(width: 640, height: 600))
        #expect(minimum.height < 150)
        #expect(normal.height < 150)
        #expect(normal.width <= 640)
    }
}
