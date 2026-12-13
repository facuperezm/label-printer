import AppKit
import LabelCore
import SwiftUI
import Testing
@testable import LabelStudio

/// Las pruebas de preferencias nunca escriben en el dominio de la app.
private final class SystemPrintMemoryDefaults: UserDefaults {
    private(set) var values: [String: Data] = [:]
    override func data(forKey defaultName: String) -> Data? { values[defaultName] }
    override func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value as? Data }
}

@MainActor
struct SystemPrintServiceTests {
    @Test func cancellingNeverRunsTheJobOrEmitsASuccess() {
        var runs = 0
        let cancelled = SystemPrintOutcome.afterPanel(.cancelled, disposition: .spool) { runs += 1; return true }
        let rejected = SystemPrintOutcome.afterPanel(.printed, disposition: .cancel) { runs += 1; return true }
        #expect(runs == 0)
        #expect(cancelled.result == nil)
        #expect(rejected.result == nil)
        let stopped = SystemPrintOutcome.afterPanel(.printed, disposition: .spool) { false }
        #expect(stopped == .stopped)
        #expect(stopped.result == nil)
    }

    @Test func acceptedPanelDistinguishesSpoolingFromOtherDestinations() {
        var runs = 0
        let outcome = SystemPrintOutcome.afterPanel(.printed, disposition: .spool) { runs += 1; return true }
        #expect(runs == 1)
        #expect(outcome == .submitted)
        #expect(outcome.result?.contains("cola de impresión") == true)
        #expect(SystemPrintOutcome.afterPanel(.printed, disposition: .preview) { true } == .previewed)
        #expect(SystemPrintOutcome.afterPanel(.printed, disposition: .save) { true } == .saved)
    }

    @Test func suggestedPDFNamesAreSafeComponents() {
        #expect(SystemPrintService.pdfName(" ../ ") == "Etiqueta.pdf")
        #expect(SystemPrintService.pdfName("Caja/12:\nLote") == "Caja-12--Lote.pdf")
        #expect(SystemPrintService.pdfName("Caja.PDF") == "Caja.pdf")
        #expect(SystemPrintService.pdfName(String(repeating: "🧾", count: 300)).utf8.count <= 255)
    }

    @Test func settingsAreScopedByBothDimensionsAndDiscardCorruption() throws {
        let memory = SystemPrintMemoryDefaults()
        let taller = try #require(CanvasSize(width: 228, height: 256))
        var draft = SystemPrintDraft(canvas: .standard)
        draft.edit(.width, "40")
        draft.place(.topLeft)
        draft.edit(.left, "15,5")
        draft.settings.save(for: .standard, to: memory)
        #expect(SystemPrintSettings.load(for: .standard, from: memory) == draft.settings)
        #expect(SystemPrintSettings.load(for: .short, from: memory) == SystemPrintSettings(canvas: .short))
        #expect(SystemPrintSettings.load(for: taller, from: memory) == SystemPrintSettings(canvas: taller))
        let entry = try #require(memory.values.first)
        let stored = try #require(JSONSerialization.jsonObject(with: entry.value) as? [String: Any])
        #expect(Set(stored.keys) == ["widthMM", "heightMM", "keepsProportions", "position", "leftMM", "topMM"])
        var invalid = draft.settings
        invalid.heightMM = 0
        memory.set(try JSONEncoder().encode(invalid), forKey: entry.key)
        #expect(SystemPrintSettings.load(for: .standard, from: memory) == SystemPrintSettings(canvas: .standard))
        memory.set(Data("dañado".utf8), forKey: entry.key)
        #expect(SystemPrintSettings.load(for: .standard, from: memory) == SystemPrintSettings(canvas: .standard))
    }

    @Test func sheetFitsTheSmallestEditorWithoutOpeningAWindow() throws {
        let canvas = try #require(CanvasSize(width: 32, height: 2048))
        let bitmap = try MonochromeBitmap(gray: Array(repeating: 0, count: canvas.pixelCount), size: canvas)
        let sheet = SystemPrintSheet(bitmap: bitmap, name: String(repeating: "Etiqueta ", count: 120), copies: 2) { _ in
            Issue.record("Una vista previa no debe iniciar una operación")
        }
        let controller = NSHostingController(rootView: sheet)
        let measured = controller.sizeThatFits(in: CGSize(width: 920, height: 590))
        #expect(measured.width <= 920 && measured.width > 0)
        #expect(measured.height <= 590 && measured.height > 0)
    }
}
