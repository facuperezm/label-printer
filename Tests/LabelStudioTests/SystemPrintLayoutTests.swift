import CoreGraphics
import Foundation
import LabelCore
import Testing
@testable import LabelStudio

struct SystemPrintLayoutTests {
    private let paper = CGSize(width: 500, height: 700)
    private let area = CGRect(x: 12, y: 25, width: 450, height: 614)

    private func solid(_ settings: SystemPrintSettings) throws -> SystemPrintLabel {
        let pixels = [UInt8](repeating: 0, count: CanvasSize.standard.pixelCount)
        return try SystemPrintLabel(bitmap: MonochromeBitmap(gray: pixels), settings: settings)
    }

    @Test func defaultsUseEightDotsPerMillimeterForBothAxes() throws {
        let standard = SystemPrintSettings(canvas: .standard)
        #expect(standard.widthMM == 28.5)
        #expect(standard.heightMM == 12)
        #expect(SystemPrintSettings(canvas: .short).widthMM == 22)
        let custom = SystemPrintSettings(canvas: try #require(CanvasSize(width: 32, height: 2048)))
        #expect(custom.widthMM == 4)
        #expect(custom.heightMM == 256)
        #expect(abs(custom.sizeInPoints.height - 256 * 72 / 25.4) < 1e-9)
    }

    @Test func decimalInputLocksBothAxesWithoutRoundingAndCanBeUnlocked() {
        var draft = SystemPrintDraft(canvas: .standard)
        draft.edit(.width, " 30,25 ")
        #expect(draft.validSize)
        #expect(draft.settings.widthMM == 30.25)
        #expect(abs(draft.settings.heightMM - 30.25 * 96 / 228) < 1e-10)
        draft.edit(.height, "15.5")
        #expect(draft.settings.widthMM == 15.5 * 228 / 96)
        draft.edit(.density, "12")
        #expect(draft.settings.widthMM == 19)
        #expect(draft.settings.heightMM == 8)
        draft.keepProportions(false)
        draft.edit(.width, "38")
        #expect(draft.validSize && draft.settings.heightMM == 8)
        draft.keepProportions(true)
        #expect(draft.settings.heightMM == 16)
        #expect(draft.text(.density) == "6")
    }

    @Test(arguments: ["", "-8", "0", "1..2", "2,3.4", "NaN", "inf", "1e9", "500,01", "20 mm"])
    func invalidInputCannotPrintThePreviousSize(_ text: String) {
        var draft = SystemPrintDraft(canvas: .standard)
        draft.edit(.width, text)
        #expect(!draft.validSize)
        draft.edit(.width, "28,5")
        #expect(draft.validSize)
    }

    @Test func invalidMarginsDoNotAffectTheLabelOrCentering() {
        var draft = SystemPrintDraft(canvas: .standard)
        draft.place(.topLeft)
        draft.edit(.left, "501")
        #expect(!draft.validMargins)
        #expect(draft.validSize)
        draft.edit(.left, "0")
        draft.edit(.top, "")
        #expect(!draft.validMargins)
        draft.place(.centered)
        #expect(draft.validMargins)
    }

    @Test func invalidDensityCanBeCorrectedWithoutInfiniteDimensions() throws {
        let canvas = try #require(CanvasSize(width: 32, height: 2048))
        var draft = SystemPrintDraft(canvas: canvas)
        for invalid in ["", "0", "-1", "0,001", "33", "NaN"] {
            draft.edit(.density, invalid)
            #expect(!draft.validSize)
            #expect(draft.settings.widthMM.isFinite && draft.settings.heightMM.isFinite)
        }
        draft.edit(.density, "32")
        #expect(draft.validSize)
        #expect(draft.settings.widthMM == 1)
        #expect(draft.settings.heightMM == 64)
    }

    @Test func panelSettingsThatWouldRescaleTheOutputAreRejected() throws {
        let label = try solid(.init(canvas: .standard))
        #expect(throws: SystemPrintError.self) { try label.frame(on: paper, imageable: area, scale: 0.97) }
        #expect(throws: SystemPrintError.self) { try label.frame(on: paper, imageable: area, pagesAcross: 2) }
        #expect(throws: SystemPrintError.self) { try label.frame(on: paper, imageable: area, pagesDown: 2) }
    }

    @Test func placementCentersOnTheHardwareAreaAndClipsBorderlessBoundsToPaper() throws {
        let label = try solid(.init(canvas: .standard))
        let centered = try label.frame(on: paper, imageable: area)
        #expect(abs(centered.midX - area.midX) < 1e-8)
        #expect(abs(centered.midY - area.midY) < 1e-8)
        #expect(centered.size == label.bounds.size)
        let overprint = CGRect(origin: .zero, size: paper).insetBy(dx: -15, dy: -8)
        let borderless = try label.frame(on: paper, imageable: overprint)
        #expect(abs(borderless.midX - paper.width / 2) < 1e-8)
        #expect(abs(borderless.midY - paper.height / 2) < 1e-8)
    }

    @Test func topLeftMeasuresFromPaperAndNeverAddsHardwareMarginsTwice() throws {
        var settings = SystemPrintSettings(canvas: .standard)
        settings.position = .topLeft
        let automatic = try solid(settings).frame(on: paper, imageable: area)
        #expect(automatic.minX == area.minX)
        #expect(automatic.maxY == area.maxY)
        settings.leftMM = 25.4
        settings.topMM = 50.8
        let manual = try solid(settings).frame(on: paper, imageable: area)
        #expect(abs(manual.minX - 72) < 1e-8)
        #expect(abs(manual.maxY - (paper.height - 144)) < 1e-8)
        #expect(manual.size == automatic.size)
    }

    @Test func exactStockAcceptsWhiteEdgesButRejectsEvenOneClippedDot() throws {
        let settings = SystemPrintSettings(canvas: .standard)
        let size = settings.sizeInPoints
        let printable = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
        var pixels = [UInt8](repeating: 255, count: CanvasSize.standard.pixelCount)
        pixels[12 * CanvasSize.standard.width + 10] = 0
        let label = try SystemPrintLabel(bitmap: MonochromeBitmap(gray: pixels), settings: settings)
        #expect(try label.frame(on: size, imageable: printable) == label.bounds)
        #expect(label.ink.midY > label.bounds.midY)
        pixels[0] = 0
        let clipped = try SystemPrintLabel(bitmap: MonochromeBitmap(gray: pixels), settings: settings)
        #expect(throws: SystemPrintError.self) { try clipped.frame(on: size, imageable: printable) }
    }

    @Test func invalidPaperOverflowAndBlankDesignsAreRejected() throws {
        let settings = SystemPrintSettings(canvas: .standard)
        let label = try solid(settings)
        #expect(throws: SystemPrintError.self) { try label.frame(on: paper, imageable: .zero) }
        #expect(throws: SystemPrintError.self) {
            try label.frame(on: paper, imageable: CGRect(x: 1, y: 1, width: -300, height: 500))
        }
        #expect(throws: SystemPrintError.self) { try label.frame(on: .zero, imageable: area) }
        #expect(throws: SystemPrintError.self) { try label.frame(on: CGSize(width: 5, height: 9), imageable: area) }
        var shifted = settings
        shifted.position = .topLeft
        shifted.topMM = 240
        #expect(throws: SystemPrintError.self) { try solid(shifted).frame(on: paper, imageable: area) }
        let blank = try MonochromeBitmap(gray: [UInt8](repeating: 255, count: CanvasSize.standard.pixelCount))
        #expect(throws: SystemPrintError.self) { try SystemPrintLabel(bitmap: blank, settings: settings) }
    }
}
