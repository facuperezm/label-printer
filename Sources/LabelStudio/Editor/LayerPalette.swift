import LabelCore
import SwiftUI

struct LayerPalette: View {
    let studio: StudioSession
    let maxHeight: CGFloat
    @ViewState private var expanded = true
    @ViewState private var hoveredID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 2) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.caption.weight(.bold)).foregroundStyle(.secondary).frame(width: 12)
                        Text("Capas").font(.headline)
                        Text("\(studio.document.elements.count)").font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Contraer capas" : "Mostrar capas")
                .accessibilityValue("\(studio.document.elements.count) capas")
                Spacer(minLength: 0)
                action("Subir una capa", symbol: "arrow.up") { studio.reorderSelected(.forward) }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(!studio.canReorderSelected(.forward))
                action("Bajar una capa", symbol: "arrow.down") { studio.reorderSelected(.backward) }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(!studio.canReorderSelected(.backward))
                Divider().frame(height: 14).padding(.horizontal, 3)
                action("Duplicar capa", symbol: "plus.square.on.square") {
                    studio.duplicateElement()
                    LabelCanvas.focusSelection(in: studio)
                }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(studio.selected == nil || !studio.canEdit)
                action("Eliminar capa", symbol: "trash") { studio.deleteSelected() }
                    .disabled(!studio.canEditSelected)
            }
            .padding(.horizontal, 4)

            if expanded {
                if studio.document.elements.isEmpty {
                    Text("Agregá un elemento desde la barra de herramientas.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 7)
                } else if maxHeight < 90, studio.document.elements.count > 2 {
                    compactPicker
                } else {
                    rows
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, maxHeight < 150 ? 6 : 10)
    }

    private var compactPicker: some View {
        HStack(spacing: 5) {
            Picker("Capa activa", selection: Binding(get: { studio.selectedID }, set: select)) {
                Text("Sin selección").tag(nil as UUID?)
                Divider()
                ForEach(studio.document.elements.reversed()) { element in
                    let icon = element.isHidden ? "eye.slash" : (element.isLocked ? "lock.fill" : element.symbol)
                    Label(element.title, systemImage: icon).tag(Optional(element.id))
                }
            }
            .labelsHidden().pickerStyle(.menu).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Capa activa")
            if let element = studio.selected {
                switches(for: element)
            }
        }
        .padding(.horizontal, 5)
        .contextMenu {
            if let element = studio.selected { LayerCommands(studio: studio, element: element) }
        }
    }

    private func select(_ id: UUID?) {
        studio.selectedID = id
        if id != nil { LabelCanvas.focusSelection(in: studio) }
    }

    private func switches(for element: LabelElement) -> some View {
        HStack(spacing: 2) {
            LayerStateButtons(studio: studio, element: element)
        }
        .buttonStyle(.plain)
        .labelStyle(.iconOnly)
        .foregroundStyle(.secondary)
        .fixedSize()
    }

    private func action(_ title: String, symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }

    private var rows: some View {
        let elements = studio.document.elements
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(elements.reversed()) { element in
                        row(element)
                            .id(element.id)
                            .contextMenu {
                                LayerCommands(studio: studio, element: element)
                            }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(CGFloat(elements.count) * 30, maxHeight) - 2)
            .onChange(of: studio.selectedID, initial: true) { _, id in
                if let id { scroll.scrollTo(id) }
            }
            .onChange(of: elements.map(\.id)) {
                if let id = studio.selectedID { scroll.scrollTo(id) }
            }
        }
    }

    private func row(_ element: LabelElement) -> some View {
        let selected = studio.selectedID == element.id
        let position = EditorLayout(roll: studio.roll).position(of: element)
        let showSwitches = selected || hoveredID == element.id || !element.isEditable
        return HStack(spacing: 4) {
            Button { select(selected ? nil : element.id) } label: {
                HStack(spacing: 7) {
                    Image(systemName: element.symbol)
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .frame(width: 18)
                    Text(element.title).lineLimit(1).truncationMode(.tail)
                        .fontWeight(selected ? .medium : .regular)
                        .foregroundStyle(element.isHidden ? .secondary : .primary)
                    Spacer(minLength: 0)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(element.title) · X \(Int(position.x)), Y \(Int(position.y)) px")
            .accessibilityValue("\(element.layerStatus ?? "Visible"), X \(Int(position.x)), Y \(Int(position.y)) píxeles")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(selected ? "Volvé a activar para deseleccionar." : "Mostrá las propiedades de esta capa.")
            .accessibilityActions {
                if studio.canEdit { LayerStateButtons(studio: studio, element: element) }
            }
            .onDeleteCommand {
                guard studio.canEdit, element.isEditable else { return }
                studio.selectedID = element.id
                studio.deleteSelected()
            }
            ZStack(alignment: .trailing) {
                Group {
                    if case .text(let style) = element.content {
                        Text("\(style.size) px")
                    } else {
                        Text("\(element.width) × \(element.height)")
                    }
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                .opacity(showSwitches ? 0 : 1).accessibilityHidden(true)
                if showSwitches { switches(for: element) }
            }
            .frame(minWidth: 46, alignment: .trailing)
        }
        .padding(.horizontal, 7)
        .background(selected ? Color.accentColor.opacity(0.15) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hoveredID = element.id }
            else if hoveredID == element.id { hoveredID = nil }
        }
    }
}

extension LabelElement {
    var layerStatus: String? {
        switch (isHidden, isLocked) {
        case (true, true): "Oculta y bloqueada"
        case (true, false): "Oculta"
        case (false, true): "Bloqueada"
        case (false, false): nil
        }
    }
}

private struct LayerStateButtons: View {
    let studio: StudioSession
    let element: LabelElement

    var body: some View {
        Group {
            control(element.isHidden ? "Mostrar capa" : "Ocultar capa", symbol: element.isHidden ? "eye.slash" : "eye") {
                studio.toggleVisibility(element.id)
            }
            control(element.isLocked ? "Desbloquear capa" : "Bloquear capa", symbol: element.isLocked ? "lock.fill" : "lock.open") {
                studio.toggleLock(element.id)
            }
        }
        .disabled(!studio.canEdit)
    }

    private func control(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).frame(width: 22, height: 24).contentShape(Rectangle())
            }
        }
        .help(title)
        .accessibilityLabel("\(title) · \(element.title)")
    }
}

struct LayerCommands: View {
    let studio: StudioSession
    let element: LabelElement

    var body: some View {
        Group {
            LayerStateButtons(studio: studio, element: element)
            Divider()
            Button(element.isEditable ? "Duplicar capa" : "Duplicar para editar", systemImage: "plus.square.on.square") {
                studio.selectedID = element.id
                studio.duplicateElement()
                LabelCanvas.focusSelection(in: studio)
            }
            if element.isEditable, let native = EditorLayout(roll: studio.roll).nativeImageSize(element) {
                Button("Restaurar tamaño original", systemImage: "arrow.counterclockwise") {
                    studio.selectedID = element.id
                    studio.update(native)
                }
                .disabled(native == element)
            }
            Divider()
            order("Traer al frente", .front, symbol: "arrow.up.to.line")
            order("Subir una capa", .forward, symbol: "arrow.up")
            order("Bajar una capa", .backward, symbol: "arrow.down")
            order("Enviar al fondo", .back, symbol: "arrow.down.to.line")
            Divider()
            Button("Eliminar capa", systemImage: "trash", role: .destructive) {
                studio.selectedID = element.id
                studio.deleteSelected()
            }
            .disabled(!element.isEditable)
        }
        .disabled(!studio.canEdit)
    }

    private func order(_ title: String, _ order: StudioSession.LayerOrder, symbol: String) -> some View {
        let elements = studio.document.elements
        let end = order == .forward || order == .front ? elements.last : elements.first
        return Button(title, systemImage: symbol) {
            studio.selectedID = element.id
            studio.reorderSelected(order)
        }
        .disabled(!element.isEditable || end?.id == element.id)
    }
}
