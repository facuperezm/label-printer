import Foundation
import Testing
@testable import LabelCore

struct EditorGeometryTests {
    private func profile(_ size: CanvasSize = .standard, x: Int = 0, y: Int = 0) -> RollProfile {
        var roll = RollProfile()
        roll.size = size
        roll.offsetX = x
        roll.offsetY = y
        return roll
    }

    private func rendered(_ elements: [LabelElement], on roll: RollProfile) throws -> [UUID: CGRect] {
        try LabelRenderer.render(LabelDocument(name: "Prueba", elements: elements), roll: roll).bounds
    }

    @Test(arguments: [(228, 96), (176, 96), (32, 32), (107, 301), (2048, 2048)])
    func coordinatesRoundTripAndCenterOnlyOnce(_ dimensions: (Int, Int)) throws {
        let size = try #require(CanvasSize(width: dimensions.0, height: dimensions.1))
        let roll = profile(size, x: 4, y: -3)
        let layout = EditorLayout(roll: roll)
        let original = LabelElement(.line, width: 9, height: 3)
        let placed = layout.positioned(original, x: 7, y: 10)
        #expect(placed.anchor(on: roll) == CGPoint(x: 11, y: 7))
        #expect(layout.position(of: placed) == CGPoint(x: 7, y: 10))
        let centered = layout.aligned(layout.aligned(placed, to: .horizontalCenter), to: .verticalCenter)
        #expect(centered == original)
        #expect(layout.aligned(centered, to: .horizontalCenter) == original)
        #expect(layout.aligned(centered, to: .verticalCenter) == original)
        #expect(layout.textSizeRange.upperBound == (size.supportsL11 ? 96 : 512))
        #expect(layout.sized(original, width: 5000, height: 5000).width == size.width)
        #expect(layout.sized(original, width: 5000, height: 5000).height == size.height)
    }

    @Test func magnetsUseActualFramesAndIgnoreTheMovingObject() throws {
        let roll = profile(.short, x: 4, y: 3)
        let a = LabelElement(.line, x: 50, y: 20, width: 20, height: 8)
        let b = LabelElement(.line, x: 90, y: 60, width: 10, height: 18)
        let bounds = try rendered([a, b], on: roll)
        let transform = EditorTransform(element: a, roll: roll, bounds: bounds)
        let near = transform.move(by: CGSize(width: 23, height: 41), tolerance: 2)
        let box = try #require(rendered([near.element], on: roll)[a.id])
        let target = try #require(bounds[b.id])
        #expect(box.maxX == target.minX)
        #expect(box.midY == target.midY)
        #expect(near.guideX == target.minX && near.guideY == target.midY)
        let raw = transform.move(by: CGSize(width: 23, height: 41))
        #expect(raw.element.x == a.x + 23 && raw.element.y == a.y + 41)
        #expect(raw.guideX == nil && raw.guideY == nil)
        let small = transform.move(by: CGSize(width: 1, height: 0), tolerance: 3)
        #expect(small.element.x == a.x + 1 && small.element.y == a.y)
        #expect(small.guideX == nil && small.guideY == nil)
        #expect(transform.move(by: .zero, tolerance: 6).element == a)
    }

    @Test func snapUsesCalibratedCenterOnEachAxis() throws {
        let roll = profile(try #require(CanvasSize(width: 111, height: 371)), x: 7, y: -8)
        let item = LabelElement(.line, x: 100, y: 20, width: 12, height: 10)
        let transform = EditorTransform(element: item, roll: roll, bounds: try rendered([item], on: roll))
        let result = transform.move(by: CGSize(width: 13, height: 30), tolerance: 3)
        #expect(result.element.x == 114 && result.element.y == 48)
        #expect(result.guideX == result.element.anchor(on: roll).x)
        #expect(result.guideY == result.element.anchor(on: roll).y)
    }

    @Test(arguments: EditorHandle.allCases)
    func lineResizingKeepsOppositeEdgesAndMinimumSize(_ handle: EditorHandle) throws {
        let roll = profile(.short, x: -7, y: 5)
        let line = LabelElement(.line, width: 30, height: 10)
        let bounds = try rendered([line], on: roll)
        let transform = EditorTransform(element: line, roll: roll, bounds: bounds)
        let d = handle.direction
        let resized = transform.resize(handle, by: CGSize(width: 9 * d.dx, height: 5 * d.dy))
        let start = try #require(bounds[line.id])
        let end = try #require(rendered([resized.element], on: roll)[line.id])
        #expect(end.width == (d.dx == 0 ? 30 : 39))
        #expect(end.height == (d.dy == 0 ? 10 : 15))
        #expect(d.dx < 0 ? start.maxX == end.maxX : start.minX == end.minX)
        #expect(d.dy < 0 ? start.maxY == end.maxY : start.minY == end.minY)
        let small = transform.resize(handle, by: CGSize(width: -200 * d.dx, height: -200 * d.dy))
        #expect(small.element.width == (d.dx == 0 ? 30 : 1))
        #expect(small.element.height == (d.dy == 0 ? 10 : 1))
    }

    @Test func draggingAnEdgeSnapsOnlyThatEdge() throws {
        let roll = profile()
        let line = LabelElement(.line, x: 45, width: 24)
        let neighbor = LabelElement(.line, x: 80, width: 12)
        let bounds = try rendered([line, neighbor], on: roll)
        let transform = EditorTransform(element: line, roll: roll, bounds: bounds)
        let resized = transform.resize(.right, by: CGSize(width: 16, height: 8), tolerance: 2)
        let frame = try #require(rendered([resized.element], on: roll)[line.id])
        #expect(frame.minX == bounds[line.id]?.minX)
        #expect(frame.maxX == bounds[neighbor.id]?.minX)
        #expect(resized.guideX == frame.maxX && resized.guideY == nil)
        #expect(resized.element.y == line.y && resized.element.height == line.height)
    }

    @Test(arguments: [1, 2, 3, 10, 17])
    func repeatedAlignmentAndDragAgreeAtThePaperEdge(_ length: Int) throws {
        let roll = profile(.short, x: 7, y: -5)
        let item = LabelElement(.line, width: length, height: length)
        let layout = EditorLayout(roll: roll)
        let bounds = try rendered([item], on: roll)
        let box = try #require(bounds[item.id])
        let drag = EditorTransform(element: item, roll: roll, bounds: bounds)
        let topLeft = drag.move(by: CGSize(width: -box.minX, height: -box.minY), tolerance: 1)
        let aligned = layout.aligned(layout.aligned(item, to: .left), to: .top)
        #expect(topLeft.element == aligned)
        #expect(topLeft.bounds.minX >= 0 && topLeft.bounds.minY >= 0)
        #expect(topLeft.bounds.minX <= 1 && topLeft.bounds.minY <= 1)
        #expect(layout.aligned(layout.aligned(aligned, to: .left), to: .top) == aligned)
        let end = layout.aligned(layout.aligned(aligned, to: .right), to: .bottom)
        let final = try #require(rendered([end], on: roll)[item.id])
        #expect(final.maxX == CGFloat(roll.size.width) && final.maxY == CGFloat(roll.size.height))
        #expect(layout.aligned(layout.aligned(end, to: .right), to: .bottom) == end)
    }

    @Test func handlesStopAtAvailableSpaceWithoutMovingTheFixedCorner() throws {
        let roll = profile(.short, x: 4, y: 2)
        let item = LabelElement(.line, x: 52, y: 18, width: 20, height: 6)
        let bounds = try rendered([item], on: roll)
        let start = try #require(bounds[item.id])
        let drag = EditorTransform(element: item, roll: roll, bounds: bounds)
        let end = drag.resize(.bottomRight, by: CGSize(width: 300, height: 300))
        #expect(end.bounds.origin == start.origin)
        #expect(end.bounds.maxX == CGFloat(roll.size.width))
        #expect(end.bounds.maxY == CGFloat(roll.size.height))
        let back = drag.resize(.topLeft, by: CGSize(width: -300, height: -300))
        #expect(back.bounds.maxX == start.maxX && back.bounds.maxY == start.maxY)
        #expect(back.bounds.minX >= 0 && back.bounds.minY >= 0)
        #expect(back.bounds == (try rendered([back.element], on: roll)[item.id]))
    }

    @Test func squareImagesStaySquareAndKeepTheirData() throws {
        let roll = profile()
        let data = try LabelRenderer.render(LabelTemplate.travel.document, roll: roll).bitmap.png()
        let image = LabelElement(.image(data), width: 42, height: 42)
        let bounds = try rendered([image], on: roll)
        let drag = EditorTransform(element: image, roll: roll, bounds: bounds)
        let resized = drag.resize(.bottomRight, by: CGSize(width: 24, height: 6)).element
        #expect(resized.width == 57 && resized.height == 57)
        #expect(resized.content == image.content)
        #expect(try rendered([resized], on: roll)[image.id]?.origin == bounds[image.id]?.origin)
        let limited = EditorLayout(roll: roll).sized(image, width: 228, aspectRatio: 1)
        #expect(limited.height == 96 && limited.width == 96)
    }

    @Test(arguments: [CodeSymbol.Kind.qr, .code128])
    func resizedCodesKeepTheirOriginalPixels(_ kind: CodeSymbol.Kind) throws {
        let roll = profile()
        let code = try CodeSymbol(kind: kind, text: "LS42", roll: roll)
        let bounds = try rendered([code.element], on: roll)
        let transform = EditorTransform(element: code.element, roll: roll, bounds: bounds)
        let smaller = transform.resize(.bottomRight, by: CGSize(width: -16, height: -10)).element
        #expect(smaller.width < code.element.width && smaller.height < code.element.height)
        #expect(smaller.content == code.element.content)
        if kind == .qr { #expect(smaller.width == smaller.height) }
        let restored = try #require(EditorLayout(roll: roll).nativeImageSize(smaller))
        #expect(restored.width == code.element.width && restored.height == code.element.height)
        #expect(restored.x == smaller.x && restored.y == smaller.y)
        #expect(restored.content == code.element.content)
    }

    @Test(arguments: LabelText.Family.allCases)
    func textControlsRespectRenderedInkAndAnchor(_ family: LabelText.Family) throws {
        let roll = profile(try #require(CanvasSize(width: 313, height: 209)), x: 6, y: -4)
        let layout = EditorLayout(roll: roll)
        let text = LabelElement(.text(LabelText("Tinta", size: 23, spacing: 1.3, family: family)))
        let box = try #require(rendered([text], on: roll)[text.id])
        for alignment in LabelText.Alignment.allCases {
            let changed = layout.anchored(text, at: alignment)
            let anchoredBox = try #require(rendered([changed], on: roll)[text.id])
            #expect(abs(anchoredBox.minX - box.minX) <= 1)
            #expect(anchoredBox.minY == box.minY)
            let drag = EditorTransform(element: changed, roll: roll, bounds: [text.id: anchoredBox])
            let resized = drag.resize(.topLeft, by: CGSize(width: -24, height: -10)).element
            let end = try #require(rendered([resized], on: roll)[text.id])
            #expect(abs(end.maxX - anchoredBox.maxX) <= 0.5)
            #expect(abs(end.maxY - anchoredBox.maxY) <= 0.5)
            #expect(end.width > box.width)
            #expect(layout.measure(resized) == end)
        }
        for edge in [EditorAlignment.top, .bottom, .left, .right] {
            let placed = layout.aligned(text, to: edge)
            let frame = try #require(rendered([placed], on: roll)[placed.id])
            #expect(frame.minX >= 0 && frame.maxX <= CGFloat(roll.size.width))
            #expect(frame.minY >= 0 && frame.maxY <= CGFloat(roll.size.height))
            #expect(layout.aligned(placed, to: edge) == placed)
        }
    }
}
