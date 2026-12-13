import Foundation
import Testing
@testable import LabelCore

struct EditorViewportTests {
    @Test(arguments: [(32, 32), (176, 96), (228, 96), (301, 911), (2048, 64), (2048, 2048)])
    func fitRespectsBothAxesAndZoomStaysBounded(_ dimensions: (Int, Int)) throws {
        let canvas = try #require(CanvasSize(width: dimensions.0, height: dimensions.1))
        for available in [CGSize(width: 420, height: 261), CGSize(width: 1200, height: 710)] {
            let view = EditorViewport(canvas: canvas, available: available)
            #expect(view.paper.minX >= 25.99 && view.paper.minY >= 25.99)
            #expect(view.paper.maxX <= available.width - 25.99)
            #expect(view.paper.maxY <= available.height - 25.99)
            #expect(abs(view.paper.midX - available.width / 2) < 0.001)
            #expect(abs(view.paper.midY - available.height / 2) < 0.001)
            #expect(view.scale == view.fit)
            #expect(view.zoomOut <= view.scale && view.scale <= view.zoomIn)
            let high = EditorViewport(canvas: canvas, available: available, zoom: 500)
            let low = EditorViewport(canvas: canvas, available: available, zoom: -1)
            #expect(high.scale == high.zoomIn && high.zoomOut < high.scale)
            #expect(low.scale == low.zoomOut && low.zoomIn > low.scale)
            #expect(high.contentSize.width >= available.width && high.contentSize.height >= available.height)
        }
    }

    @Test func zeroLayoutProposalIsSafe() {
        let view = EditorViewport(canvas: .standard, available: .zero)
        #expect(view.scale.isFinite && view.scale > 0)
        #expect(!view.paper.isEmpty)
    }

    @Test func hitTestPrefersInkBeforeExtraPaddingAndTopLayerBeforeBottom() {
        let view = EditorViewport(canvas: .standard, available: CGSize(width: 420, height: 270), zoom: 2)
        let bottom = LabelElement(.text(LabelText("Etiqueta")))
        let top = LabelElement(.line)
        let box = CGRect(x: 10, y: 15, width: 24, height: 10)
        let point = CGPoint(x: view.screenRect(box).midX, y: view.screenRect(box).midY)
        var bounds = [bottom.id: box, top.id: box]
        #expect(view.hit(at: point, in: [bottom, top], bounds: bounds)?.id == top.id)
        bounds[top.id] = CGRect(x: box.minX, y: box.midY + 1, width: 24, height: 1)
        #expect(view.hit(at: point, in: [bottom, top], bounds: bounds)?.id == bottom.id)
        #expect(view.hit(at: point, in: [top], bounds: bounds)?.id == top.id)
        #expect(view.hit(at: .zero, in: [bottom, top], bounds: bounds) == nil)
    }

    @Test func tinyObjectsKeepAFreeCenterAndReachableHandles() {
        let view = EditorViewport(canvas: .standard, available: CGSize(width: 420, height: 270), zoom: 0.1)
        for item in [LabelElement(.text(LabelText("i"))), LabelElement(.line), LabelElement(.image(Data()))] {
            let region = view.selection(CGRect(x: 18, y: 62, width: 2, height: 1), for: item)
            #expect(region.handle(at: CGPoint(x: region.rect.midX, y: region.rect.midY)) == nil)
            #expect(region.handles.count == 4)
            for handle in region.handles {
                #expect(region.handle(at: handle.point(in: region.rect)) == handle)
            }
        }
    }
}
