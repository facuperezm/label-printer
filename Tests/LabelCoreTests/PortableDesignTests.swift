import Foundation
import Testing
@testable import LabelCore

struct PortableDesignTests {
    @Test func oldFilesKeepTheirCoordinatesAndFont() throws {
        let source = Data(#"{"value":"ALBA","size":22,"weight":"HelveticaNeue-Medium","spacing":0.2,"alignment":"center"}"#.utf8)
        let title = try JSONDecoder().decode(LabelText.self, from: source)
        #expect(title.family == .sans)
        #expect(title.weight == .medium)
        for size in CanvasSize.allCases {
            let old = Data(String(size.width).utf8)
            #expect(try JSONDecoder().decode(CanvasSize.self, from: old) == size)
            #expect(try JSONEncoder().encode(size) == old)
        }
        let printer = PrinterProfile(ble: .init(deviceName: "L11-DEMO"))
        let oldSettings = try JSONDecoder().decode(PrinterProfile.self, from: JSONEncoder().encode(printer))
        #expect(!oldSettings.isSystem && oldSettings.ble.peripheralID == nil)
        #expect(oldSettings.roll.offsetX == 4 && oldSettings.roll.offsetY == 3)
    }

    @Test func customFormatsAreBoundedAndDoNotReachL11() throws {
        for invalid in [0, 1, 31, 2049, Int.max, Int.min] {
            #expect(CanvasSize(width: invalid, height: 96) == nil)
            #expect(CanvasSize(width: 228, height: invalid) == nil)
        }
        let custom = try #require(CanvasSize(width: 315, height: 163))
        #expect(!custom.supportsL11)
        #expect(try JSONDecoder().decode(CanvasSize.self, from: JSONEncoder().encode(custom)) == custom)
        var library = StudioLibrary()
        #expect(library.printer.isSystem)
        #expect(!library.printer.ble.isValid)
        library.printer.roll.size = custom
        #expect(library.isValid)
        library.selectBluetoothPrinter(.init(deviceName: "P11-DEMO"))
        library.printer.roll.size = custom
        #expect(!library.isValid)
    }

    @Test func designRoundTripUsesOnlyTheDrawing() throws {
        let design = LabelTemplate.orbit.document
        let archive = try LabelFile(document: design, canvas: .standard)
        let bytes = try archive.data()
        let keys = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Set(keys.keys) == Set(["version", "canvas", "document"]))
        let decoded = try LabelFile.decode(bytes)
        let before = try LabelRenderer.render(design, roll: .init())
        let after = try LabelRenderer.render(decoded.document, roll: .init())
        #expect(before.bitmap == after.bitmap)
        #expect(after.warning == nil)
        #expect(L11Job(bitmap: after.bitmap).byteCount == 2769)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("peripheralID"))
    }

    @Test func invalidImagesVersionsAndPositionsNeverBecomeDocuments() throws {
        var doc = LabelTemplate.inventory.document
        doc.elements[0].x = Int.max
        #expect(throws: LabelFileError.self) { try LabelFile(document: doc, canvas: .standard) }
        let broken = LabelDocument(name: "PNG", elements: [.init(.image(Data([0x01])))])
        #expect(throws: LabelFileError.self) { try LabelFile(document: broken, canvas: .standard) }
        let file = try LabelFile(document: .init(name: "Prueba"), canvas: .short)
        var json = try #require(JSONSerialization.jsonObject(with: file.data()) as? [String: Any])
        json["version"] = 1000
        let future = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: LabelFileError.self) { try LabelFile.decode(future) }
        let fakeCanvas = Data(#"{"width":2049,"height":99}"#.utf8)
        #expect(throws: BitmapError.self) { try JSONDecoder().decode(CanvasSize.self, from: fakeCanvas) }
    }

    @Test func discoveryDoesNotPairWithUnrelatedDevicesOrDuplicateNames() throws {
        let a = UUID(), b = UUID()
        #expect(NearbyPrinter(id: a, name: "Auriculares", advertised: nil, advertisesService: false) == nil)
        let ad = try #require(NearbyPrinter(id: a, name: nil, advertised: "P11-DEMO", advertisesService: false))
        let matching = BLESettings(deviceName: ad.name)
        #expect(matching.matches(id: a, name: nil, advertised: ad.name))
        #expect(matching.matches(id: a, name: ad.name, advertised: nil))
        #expect(!matching.matches(id: a, name: "P11-OTRA", advertised: nil))
        let bound = BLESettings(deviceName: ad.name, peripheralID: a)
        #expect(!bound.matches(id: b, name: ad.name, advertised: ad.name))
        #expect(bound.matches(id: a, name: nil, advertised: nil))
        var library = StudioLibrary()
        library.selectBluetoothPrinter(matching)
        let existing = library.activePrinterID
        library.printer.roll.offsetX = 8
        library.selectBluetoothPrinter(bound)
        #expect(library.activePrinterID == existing && library.printer.roll.offsetX == 8)
        library.selectBluetoothPrinter(BLESettings(deviceName: ad.name, peripheralID: b))
        #expect(library.activePrinterID != existing)
        #expect(library.printers.count == 3)
    }

    @MainActor @Test func openingAnotherFormatPreservesBothDesignsAndTheOriginalPrinter() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(folder: directory)
        let studio = StudioSession(store: store)
        let original = LabelTemplate.inventory.document
        let size = try #require(CanvasSize(width: 400, height: 240))
        let file = try LabelFile(document: original, canvas: size)
        var draft = studio.library
        draft.selectBluetoothPrinter(.init(deviceName: "P11-DEMO"))
        studio.applyPrinters(from: draft)
        let device = studio.printer
        studio.openDesign(file)
        let first = studio.document
        #expect(studio.printer.isSystem && studio.roll.size == size)
        studio.openDesign(try LabelFile(document: original, canvas: .standard))
        #expect(studio.roll.size == .standard && studio.document.id != first.id)
        #expect(studio.document.name == "Inventario 2")
        studio.select(.saved(first.id))
        #expect(studio.roll.size == size && studio.document == first)
        studio.selectPrinter(device.id)
        #expect(studio.printer == device)
        studio.selectPrinter(nil)
        #expect(studio.roll.size == size && studio.library.designs.count == 2)
        #expect(try store.loadLibrary() == studio.library)
        #expect(!studio.queue.busy && studio.history.isEmpty)
    }
}
