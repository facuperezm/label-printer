import AppKit
import LabelCore
import SwiftUI

struct LabelCanvas: View {
    let studio: StudioSession
    let output: RenderedLabel
    let showSettings: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewState private var zoom: CGFloat?
    @ViewState private var showGrid = false
    @ViewState private var snap = true
    @ViewState private var drag: CanvasDrag?
    @ViewState private var ignoreGesture = false
    @ViewState private var hoveredHandle: EditorHandle?
    @GestureState private var tracking = false
    @GestureState private var magnification: CGFloat = 1
    @FocusState private var focused: Bool

    // La paleta y el lienzo son vistas hermanas. Sólo una selección explícita
    // de la paleta pide foco, nunca una actualización del campo de texto.
    private static let focusRequest = Notification.Name("LabelStudio.focusCanvasSelection")

    static func focusSelection(in studio: StudioSession) {
        NotificationCenter.default.post(name: focusRequest, object: studio)
    }

    var body: some View {
        GeometryReader { space in
            let available = CGSize(width: space.size.width, height: max(1, space.size.height - 124))
            let viewport = EditorViewport(canvas: output.bitmap.size, available: available,
                                          zoom: zoom, magnification: magnification)
            VStack(spacing: 0) {
                CanvasHeader(roll: studio.roll, showSettings: showSettings, snap: $snap, grid: $showGrid)
                workspace(viewport)
                    .frame(height: available.height)
                status
                    .frame(height: 28)
                    .padding(.horizontal, 14)
                CanvasZoom(viewport: viewport, zoom: $zoom)
                    .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background)
            .onChange(of: output.bitmap.size) { zoom = nil }
            .onChange(of: studio.roll) { cancelDrag() }
            .onChange(of: studio.document) { cancelDrag() }
            .onChange(of: studio.selectedID) {
                if let drag, drag.element.id != studio.selectedID { cancelDrag() }
            }
            .onChange(of: tracking) {
                if !tracking { drag = nil; ignoreGesture = false }
            }
            .onChange(of: focused) {
                if !focused { cancelDrag() }
            }
            .onReceive(NotificationCenter.default.publisher(for: Self.focusRequest)) { event in
                guard let source = event.object as? StudioSession, source === studio,
                      studio.selectedID != nil else { return }
                focused = true
            }
            .onDisappear { cancelDrag() }
            .task(id: drag?.placement?.element) { await refreshPreview() }
        }
    }

    private var background: Color {
        scheme == .dark ? Color(red: 0.104, green: 0.111, blue: 0.124)
                        : Color(red: 0.924, green: 0.934, blue: 0.946)
    }

    private func workspace(_ viewport: EditorViewport) -> some View {
        let selection = selection(in: viewport)
        return ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                paper(viewport)
                CanvasOverlay(viewport: viewport, selection: selection, placement: drag?.placement,
                              activeHandle: drag?.handle ?? hoveredHandle, canEdit: studio.canEditSelected)
            }
            .frame(width: viewport.contentSize.width, height: viewport.contentSize.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(pointerGesture(viewport))
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    guard drag == nil, studio.canEdit else { return }
                    let handle = studio.canEditSelected ? selection?.handle(at: point) : nil
                    hoveredHandle = handle
                    if let handle { cursor(for: handle).set() }
                    else if viewport.hit(at: point, in: studio.document.elements, bounds: output.bounds) != nil {
                        NSCursor.openHand.set()
                    } else { NSCursor.arrow.set() }
                case .ended:
                    hoveredHandle = nil
                    NSCursor.arrow.set()
                }
            }
        }
        .defaultScrollAnchor(.center)
        .scrollBounceBehavior(.basedOnSize)
        .simultaneousGesture(MagnifyGesture()
            .updating($magnification) { value, state, _ in
                if !tracking { state = value.magnification }
            }
            .onEnded { value in
                guard !tracking else { return }
                let next = (zoom ?? viewport.fit) * value.magnification
                zoom = min(viewport.zoomRange.upperBound, max(viewport.zoomRange.lowerBound, next))
            })
        .focusable().focused($focused)
        .focusEffectDisabled(studio.selected != nil)
        .onKeyPress(phases: [.down, .repeat], action: keyboard)
        .onDeleteCommand {
            if focused, studio.canEditSelected, drag == nil { studio.deleteSelected() }
        }
        .onExitCommand {
            if drag != nil { cancelDrag() } else { studio.selectedID = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lienzo de \(studio.document.displayName)")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(studio.canEditSelected ? "Usá las flechas para mover la capa seleccionada."
                                                 : "Elegí una capa editable desde el inspector.")
        .accessibilityAdjustableAction { direction in
            selectLayer(forward: direction == .increment)
        }
        .accessibilityActions {
            if studio.canEditSelected {
                Button("Mover a la izquierda") { nudge(dx: -1, dy: 0) }
                Button("Mover a la derecha") { nudge(dx: 1, dy: 0) }
                Button("Mover hacia arriba") { nudge(dx: 0, dy: -1) }
                Button("Mover hacia abajo") { nudge(dx: 0, dy: 1) }
                Button("Deseleccionar") { studio.selectedID = nil }
            }
        }
    }

    private func paper(_ viewport: EditorViewport) -> some View {
        let rect = viewport.paper
        return BitmapView(bitmap: drag?.preview?.bitmap ?? output.bitmap,
                          label: "Vista previa de \(studio.document.displayName)")
            .equatable()
            .frame(width: rect.width, height: rect.height)
            .background {
                Rectangle().fill(.white)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.32 : 0.11), radius: 12, y: 5)
                    .shadow(color: .black.opacity(0.07), radius: 1, y: 1)
            }
            .overlay {
                if showGrid { PixelGrid(scale: viewport.scale) }
            }
            .overlay(Rectangle().strokeBorder(.black.opacity(contrast == .increased ? 0.48 : 0.1), lineWidth: 0.7))
            .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder
    private var status: some View {
        if let placement = drag?.placement {
            let element = placement.element
            let point = EditorLayout(roll: studio.roll).position(of: element)
            HStack(spacing: 12) {
                if drag?.handle == nil {
                    Text("X \(Int(point.x))")
                    Text("Y \(Int(point.y)) px")
                } else if case .text(let style) = element.content {
                    Text("Texto · \(style.size) px")
                } else {
                    Text("\(element.width) × \(element.height) px")
                }
                if placement.guideX != nil || placement.guideY != nil {
                    Image(systemName: "scope").accessibilityLabel("Guía activa")
                }
            }
            .font(.callout.monospacedDigit().weight(.medium))
            .accessibilityElement(children: .combine)
        } else if studio.document.elements.isEmpty {
            Text("Agregá un elemento para empezar.").font(.callout).foregroundStyle(.secondary)
        } else if let warning = output.warning {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(warning).lineLimit(2).multilineTextAlignment(.center)
            }
            .font(.callout).accessibilityElement(children: .combine)
        } else {
            Color.clear.accessibilityHidden(true)
        }
    }

    private func selection(in viewport: EditorViewport) -> EditorSelection? {
        guard let item = studio.selected, !item.isHidden,
              let box = drag?.placement?.bounds ?? output.bounds[item.id],
              !box.isEmpty else { return nil }
        return viewport.selection(box, for: item)
    }

    private func pointerGesture(_ viewport: EditorViewport) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($tracking) { _, state, _ in state = true }
            .onChanged { value in
                guard !ignoreGesture else { return }
                if drag == nil { begin(at: value.startLocation, in: viewport) }
                project(value.translation)
            }
            .onEnded { value in
                defer {
                    drag = nil
                    ignoreGesture = false
                    hoveredHandle = nil
                    NSCursor.arrow.set()
                }
                guard !ignoreGesture else { return }
                project(value.translation)
                guard let drag, let result = drag.placement?.element,
                      studio.canEditSelected, studio.selectedID == result.id,
                      studio.document == drag.document, studio.roll == drag.roll else { return }
                // Una sola entrada en Deshacer aunque el gesto se detenga varios segundos.
                studio.update(result)
            }
    }

    private func begin(at point: CGPoint, in viewport: EditorViewport) {
        focused = true
        let handle = studio.canEditSelected ? selection(in: viewport)?.handle(at: point) : nil
        let hit = handle == nil
            ? viewport.hit(at: point, in: studio.document.elements, bounds: output.bounds)
            : studio.selected
        studio.selectedID = hit?.id
        guard let hit, studio.canEditSelected else { ignoreGesture = true; return }
        drag = CanvasDrag(element: hit, document: studio.document, roll: studio.roll, handle: handle,
                          scale: viewport.scale, transform: EditorTransform(element: hit, roll: studio.roll, bounds: output.bounds))
    }

    private func project(_ translation: CGSize) {
        guard let drag else { return }
        if drag.placement == nil, max(abs(translation.width), abs(translation.height)) < 2 { return }
        let flags = NSEvent.modifierFlags
        let tolerance: CGFloat = snap && !flags.contains(.option) ? 5 / drag.scale : 0
        var delta = CGSize(width: translation.width / drag.scale, height: translation.height / drag.scale)
        let next: EditorPlacement
        if let handle = drag.handle {
            next = drag.transform.resize(handle, by: delta, tolerance: tolerance)
            cursor(for: handle).set()
        } else {
            if flags.contains(.shift) {
                if abs(delta.width) > abs(delta.height) { delta.height = 0 } else { delta.width = 0 }
            }
            next = drag.transform.move(by: delta, tolerance: tolerance)
            NSCursor.closedHand.set()
        }
        if next != drag.placement {
            self.drag?.placement = next
            if next.element == drag.element { self.drag?.preview = nil }
        }
    }

    private func refreshPreview() async {
        guard let sample = drag, let element = sample.placement?.element, element != sample.element,
              let index = sample.document.elements.firstIndex(where: { $0.id == element.id }) else { return }
        var document = sample.document
        document.elements[index] = element
        guard let preview = await CanvasRenderer.shared.render(document, roll: sample.roll),
              drag?.id == sample.id, drag?.placement?.element != sample.element else { return }
        drag?.preview = preview
    }

    private func cancelDrag() {
        guard drag != nil else { return }
        drag = nil
        ignoreGesture = tracking
        hoveredHandle = nil
        NSCursor.arrow.set()
    }

    private func cursor(for handle: EditorHandle) -> NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition = switch handle {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .left: .left
            case .right: .right
            case .bottomLeft: .bottomLeft
            case .bottom: .bottom
            case .bottomRight: .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        return switch handle {
        case .left, .right: .resizeLeftRight
        case .top, .bottom: .resizeUpDown
        default: .crosshair
        }
    }

    private func keyboard(_ press: KeyPress) -> KeyPress.Result {
        guard focused, studio.canEdit, studio.selected != nil, drag == nil else { return .ignored }
        if press.modifiers.contains([.command, .shift]), press.characters.lowercased() == "d", press.phase == .down {
            studio.duplicateElement()
            return .handled
        }
        guard studio.canEditSelected else { return .ignored }
        if press.modifiers.contains(.command) {
            let shift = press.modifiers.contains(.shift)
            switch press.characters {
            case "]", "}": studio.reorderSelected(shift ? .front : .forward)
            case "[", "{": studio.reorderSelected(shift ? .back : .backward)
            default: return .ignored
            }
            return .handled
        }
        guard !press.modifiers.contains(.option), !press.modifiers.contains(.control) else { return .ignored }
        let step = press.modifiers.contains(.shift) ? 10 : 1
        switch press.key {
        case .upArrow: nudge(dx: 0, dy: -step)
        case .downArrow: nudge(dx: 0, dy: step)
        case .leftArrow: nudge(dx: -step, dy: 0)
        case .rightArrow: nudge(dx: step, dy: 0)
        default: return .ignored
        }
        return .handled
    }

    private func nudge(dx: Int, dy: Int) {
        guard studio.canEditSelected, let element = studio.selected else { return }
        let layout = EditorLayout(roll: studio.roll)
        let position = layout.position(of: element)
        let moved = layout.positioned(element, x: dx == 0 ? nil : Int(position.x) + dx,
                                      y: dy == 0 ? nil : Int(position.y) + dy)
        studio.update(moved, group: "nudge")
    }

    private var accessibilityValue: String {
        let size = output.bitmap.size
        guard let item = studio.selected else {
            return "\(size.width) por \(size.height) píxeles. \(studio.document.elements.count) capas."
        }
        if let status = item.layerStatus { return "\(item.title), \(status)" }
        let point = EditorLayout(roll: studio.roll).position(of: item)
        return "\(item.title), X \(Int(point.x)), Y \(Int(point.y)) píxeles."
    }

    private func selectLayer(forward: Bool) {
        let elements = studio.document.elements.filter(\.isEditable)
        guard let index = elements.firstIndex(where: { $0.id == studio.selectedID }) else {
            studio.selectedID = elements.last?.id
            return
        }
        let next = index + (forward ? 1 : -1)
        if elements.indices.contains(next) { studio.selectedID = elements[next].id }
    }
}

private struct CanvasDrag {
    let id = UUID()
    let element: LabelElement
    let document: LabelDocument
    let roll: RollProfile
    let handle: EditorHandle?
    let scale: CGFloat
    let transform: EditorTransform
    var placement: EditorPlacement?
    var preview: RenderedLabel?
}

// Sólo se procesa la muestra más reciente en espera. El marco de selección
// responde al puntero sin esperar la conversión de una etiqueta grande.
private actor CanvasRenderer {
    static let shared = CanvasRenderer()

    func render(_ document: LabelDocument, roll: RollProfile) -> RenderedLabel? {
        guard !Task.isCancelled else { return nil }
        return try? LabelRenderer.render(document, roll: roll)
    }
}
