import LabelCore
import SwiftUI

struct Inspector: View {
    let studio: StudioSession
    let showSettings: () -> Void

    var body: some View {
        GeometryReader { space in
            let compact = space.size.height < 620
            let reserved: CGFloat = compact ? 425 : 470
            let rows = min(5, max(2, floor((space.size.height - reserved) / 30)))
            VStack(spacing: 0) {
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: compact ? 9 : 14) {
                            documentHeader
                            Divider()
                            if let element = studio.selected {
                                ElementControls(studio: studio, element: element, compact: compact)
                                    .id(element.id)
                                    .disabled(!studio.canEdit)
                            } else {
                                overview
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, compact ? 10 : 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("design")
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: studio.selectedID) { scroll.scrollTo("design", anchor: .top) }
                }
                Divider()
                LayerPalette(studio: studio, maxHeight: rows * 30)
            }
        }
        .background(.background)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inspector del diseño")
    }

    private var documentHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Diseño").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Group {
                    if !studio.canEdit {
                        Label("Solo lectura", systemImage: "lock")
                    } else if studio.isTemplate {
                        Label("Plantilla", systemImage: "square.on.square")
                            .help("La primera edición guarda una copia en Mis diseños.")
                    } else if studio.storageIssue == nil {
                        Label(studio.needsSave ? "Guardando…" : "Guardado",
                              systemImage: studio.needsSave ? "clock" : "checkmark.circle")
                    } else {
                        Label("Sin guardar", systemImage: "exclamationmark.triangle")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            TextField("Nombre del diseño", text: Binding(get: { studio.document.name }, set: studio.rename))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Nombre del diseño")
                .disabled(!studio.canEdit)
                .onSubmit { studio.save() }
        }
    }

    private var overview: some View {
        let roll = studio.roll
        return VStack(alignment: .leading, spacing: 12) {
            Text("Etiqueta").font(.headline).accessibilityAddTraits(.isHeader)
            if let name = roll.editorName {
                DetailRow(studio.printer.isSystem ? "Papel" : "Rollo", name)
            }
            DetailRow("Tamaño", roll.editorDimensions)
            DetailRow("Umbral", "\(roll.threshold)")
            DetailRow("Ajuste", "X \(roll.offsetX)   Y \(roll.offsetY) px")
            Button(studio.printer.isSystem ? "Configurar papel…" : "Configurar rollo…", action: showSettings)
            if studio.isTemplate {
                Text("Al editar esta plantilla, se guarda una copia en Mis diseños.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct DetailRow: View {
    let title: String
    let value: String
    init(_ title: String, _ value: String) { self.title = title; self.value = value }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.accessibilityElement(children: .combine)
    }
}

private struct ElementControls: View {
    let studio: StudioSession
    let element: LabelElement
    let compact: Bool
    @ViewState private var keepRatio = true
    @ViewState private var imageRatio: CGFloat?
    @ViewState private var previousSize: CGSize?

    private var layout: EditorLayout { EditorLayout(roll: studio.roll) }

    private var current: LabelElement {
        studio.document.elements.first { $0.id == element.id } ?? element
    }

    private var heading: String {
        switch element.content {
        case .text: "Texto"
        case .line: "Línea"
        case .image: "Imagen"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 11) {
            HStack {
                Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    LayerCommands(studio: studio, element: element)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 22, height: 18)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Opciones de capa").accessibilityLabel("Opciones de capa")
            }
            if let status = element.layerStatus {
                protectedLayer(status)
            } else {
                editingControls.disabled(!studio.canEditSelected)
            }
        }
    }

    private func protectedLayer(_ status: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(status, systemImage: element.isHidden ? "eye.slash" : "lock.fill")
                .font(.body.weight(.medium))
            Text(element.isHidden ? "Esta capa no aparece en la etiqueta ni se imprime."
                                  : "Desbloqueá la capa o duplicala para editar una copia.")
                .foregroundStyle(.secondary).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if element.isHidden {
                    Button("Mostrar") { studio.toggleVisibility(element.id) }
                }
                if element.isLocked {
                    Button("Desbloquear") { studio.toggleLock(element.id) }
                }
            }
            Button("Duplicar para editar", systemImage: "plus.square.on.square") {
                studio.duplicateElement()
                LabelCanvas.focusSelection(in: studio)
            }
            .buttonStyle(.link)
        }
    }

    @ViewBuilder
    private var editingControls: some View {
        switch element.content {
        case .text(let text):
            typeControls(text)
        case .line:
            dimensions
        case .image:
            dimensions
            Toggle("Vincular ancho y alto", isOn: $keepRatio)
                .toggleStyle(.checkbox)
                .help("Vinculá el ancho y el alto. Los tiradores de las esquinas siempre conservan la proporción.")
                .onChange(of: keepRatio) { imageRatio = nil }
        }
        Divider()
        HStack {
            Text("Posición").font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(studio.roll.offsetX == 0 && studio.roll.offsetY == 0 ? "px" : "Antes del ajuste · px")
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack(spacing: 12) {
            PixelField("X", value: position(.horizontal), range: layout.xRange)
                .help("Posición horizontal del ancla antes de la calibración")
            PixelField("Y", value: position(.vertical), range: layout.yRange)
                .help("Posición vertical del ancla antes de la calibración")
        }
        alignmentControls
    }

    private var alignmentControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Alinear a la etiqueta").font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                align("Alinear al borde izquierdo", symbol: "align.horizontal.left", to: .left)
                align("Centrar en horizontal", symbol: "align.horizontal.center", to: .horizontalCenter)
                align("Alinear al borde derecho", symbol: "align.horizontal.right", to: .right)
                Divider().frame(height: 17).padding(.horizontal, 2)
                align("Alinear al borde superior", symbol: "align.vertical.top", to: .top)
                align("Centrar en vertical", symbol: "align.vertical.center", to: .verticalCenter)
                align("Alinear al borde inferior", symbol: "align.vertical.bottom", to: .bottom)
            }
            .buttonStyle(.borderless)
            .padding(3)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .accessibilityElement(children: .contain)
    }

    private func align(_ title: String, symbol: String, to alignment: EditorAlignment) -> some View {
        Button {
            studio.alignSelected(alignment)
        } label: {
            Image(systemName: symbol)
                .frame(maxWidth: .infinity).frame(height: 23).contentShape(Rectangle())
        }
        .help(title).accessibilityLabel(title)
    }

    private var dimensions: some View {
        HStack(spacing: 12) {
            PixelField("Ancho (px)", value: dimension(.horizontal), range: 1...studio.roll.size.width)
            PixelField("Alto (px)", value: dimension(.vertical), range: 1...studio.roll.size.height)
        }
    }

    @ViewBuilder
    private func typeControls(_ text: LabelText) -> some View {
        TextField("Escribí el texto", text: style(\.value, fallback: text))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Contenido del texto")
        HStack(spacing: 6) {
            Picker("Tipografía", selection: style(\.family, fallback: text)) {
                ForEach(LabelText.Family.allCases, id: \.self) { family in
                    Text(family.title).tag(family)
                }
            }
            .accessibilityLabel("Tipografía")
            Picker("Peso", selection: style(\.weight, fallback: text)) {
                ForEach(LabelText.Weight.allCases, id: \.self) { weight in
                    Text(weight.title).tag(weight)
                }
            }
            .fixedSize()
            .accessibilityLabel("Peso de la tipografía")
        }
        .labelsHidden()
        .controlSize(.small)
        HStack(spacing: 12) {
            PixelField("Tamaño (px)", value: style(\.size, fallback: text), range: layout.textSizeRange)
            VStack(alignment: .leading, spacing: 5) {
                Text("Espaciado").font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    let kern = style(\.spacing, fallback: text)
                    TextField("Espaciado", value: Binding(get: { kern.wrappedValue }, set: {
                        guard $0.isFinite else { return }
                        kern.wrappedValue = min(15, max(-5, $0))
                    }), format: .number.precision(.fractionLength(0...2)))
                    .textFieldStyle(.roundedBorder).monospacedDigit()
                    .accessibilityLabel("Espaciado entre letras en píxeles")
                    Stepper("Espaciado", value: kern, in: -5...15, step: 0.05).labelsHidden()
                }
            }.frame(maxWidth: .infinity)
        }
        HStack(spacing: 12) {
            Text("Ancla").font(.callout).foregroundStyle(.secondary)
            Picker("Ancla del texto", selection: Binding(get: { text.alignment }, set: {
                studio.update(layout.anchored(current, at: $0))
            })) {
                Label("Izquierda", systemImage: "text.alignleft").tag(LabelText.Alignment.left)
                Label("Centro", systemImage: "text.aligncenter").tag(LabelText.Alignment.center)
                Label("Derecha", systemImage: "text.alignright").tag(LabelText.Alignment.right)
            }
            .labelStyle(.iconOnly).labelsHidden().pickerStyle(.segmented)
            .accessibilityLabel("Ancla del texto")
            .help("Elegí qué parte del texto queda fija al editarlo.")
        }
    }

    private func position(_ axis: Axis) -> Binding<Int> {
        Binding(get: {
            let point = layout.position(of: current)
            return Int(axis == .horizontal ? point.x : point.y)
        }, set: { value in
            let result = axis == .horizontal ? layout.positioned(current, x: value) : layout.positioned(current, y: value)
            studio.update(result, group: axis == .horizontal ? "position.x" : "position.y")
        })
    }

    private func dimension(_ axis: Axis) -> Binding<Int> {
        Binding(get: { axis == .horizontal ? current.width : current.height }, set: { value in
            let item = current
            var ratio: CGFloat?
            if case .image = item.content, keepRatio {
                let size = CGSize(width: item.width, height: item.height)
                if imageRatio == nil || previousSize != size {
                    imageRatio = size.width / size.height
                }
                ratio = imageRatio
            }
            let result = layout.sized(item, width: axis == .horizontal ? value : nil,
                                      height: axis == .vertical ? value : nil, aspectRatio: ratio)
            previousSize = CGSize(width: result.width, height: result.height)
            studio.update(result, group: axis == .horizontal ? "size.width" : "size.height")
        })
    }

    private func style<T>(_ path: WritableKeyPath<LabelText, T>, fallback: LabelText) -> Binding<T> {
        Binding(get: {
            if case .text(let text) = current.content { return text[keyPath: path] }
            return fallback[keyPath: path]
        }, set: { newValue in
            var updated = current
            guard case .text(var text) = updated.content else { return }
            text[keyPath: path] = newValue
            updated.content = .text(text)
            studio.update(updated, group: String(describing: path))
        })
    }
}

struct PixelField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    init(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) {
        self.title = title
        self._value = value
        self.range = range
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                NumberField(title: title, value: $value, range: range)
                Stepper(title, value: $value, in: range).labelsHidden()
            }
        }.frame(maxWidth: .infinity)
    }
}

struct NumberField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        TextField(title, value: Binding(get: { value }, set: { value = min(range.upperBound, max(range.lowerBound, $0)) }),
                  format: .number.grouping(.never))
            .monospacedDigit()
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(title)
            .accessibilityHint("Entre \(range.lowerBound) y \(range.upperBound)")
    }
}
