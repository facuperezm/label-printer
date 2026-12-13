import LabelCore
import SwiftUI

struct VariableSourceControls: View {
    @Binding var draft: VariableDraft
    @Binding var highlighted: UUID?
    let config: VariableConfiguration
    let chooseFile: () -> Void
    let setDelimiter: @MainActor (VariableCSV.Delimiter) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if draft.source == .csv { fileControls }
                else { seriesControls }
                if let error = config.sourceError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                assignments
            }
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private var fileControls: some View {
        HStack(spacing: 10) {
            Image(systemName: "tablecells").font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.file?.name ?? "Archivo CSV o TSV")
                    .font(.headline).lineLimit(1).truncationMode(.middle)
                if let table = config.table {
                    let rows = table.rowCount == 1 ? "1 fila" : "\(table.rowCount) filas"
                    let columns = table.columns.count == 1 ? "1 columna" : "\(table.columns.count) columnas"
                    Text("\(rows) · \(columns)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Text("Texto UTF-8").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Button(draft.file == nil ? "Elegir…" : "Cambiar…", action: chooseFile)
                .help("Elegir un archivo CSV o TSV")
        }
        Picker("Separador", selection: Binding(get: { draft.delimiter }, set: { setDelimiter($0) })) {
            Text("Automático").tag(VariableCSV.Delimiter.automatic)
            Text("Coma (,)").tag(VariableCSV.Delimiter.comma)
            Text("Punto y coma (;)").tag(VariableCSV.Delimiter.semicolon)
            Text("Tabulación").tag(VariableCSV.Delimiter.tab)
        }
        if draft.file == nil {
            Text("Usá la primera fila para los nombres de las columnas. Cada fila siguiente genera una etiqueta.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var seriesControls: some View {
        HStack(alignment: .top, spacing: 14) {
            field("Inicio", text: $draft.start)
            field("Cantidad", text: $draft.count)
        }
        HStack(alignment: .top, spacing: 14) {
            field("Prefijo", text: $draft.prefix, prompt: "Opcional")
            VStack(alignment: .leading, spacing: 4) {
                Text("Dígitos mínimos").font(.callout).foregroundStyle(.secondary)
                HStack {
                    Text("\(draft.digits)").monospacedDigit()
                    Spacer()
                    Stepper("Dígitos mínimos", value: $draft.digits, in: VariableDataTable.digitRange)
                        .labelsHidden().accessibilityValue("\(draft.digits)")
                }
                .frame(minHeight: 22)
                .help("Completá con ceros a la izquierda sin acortar los números más largos.")
            }
            .frame(maxWidth: .infinity)
        }
        if let table = config.table,
           let first = try? table.values(at: 0).first, let last = try? table.values(at: table.rowCount - 1).first {
            HStack(spacing: 8) {
                Text(verbatim: first)
                if table.rowCount > 1 {
                    Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityLabel("hasta")
                    Text(verbatim: last)
                }
            }
            .font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            .accessibilityElement(children: .combine)
        }
    }

    private func field(_ title: String, text: Binding<String>, prompt: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            TextField(title, text: text, prompt: Text(prompt ?? ""))
                .textFieldStyle(.roundedBorder).monospacedDigit().autocorrectionDisabled()
                .accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity)
    }

    private var assignments: some View {
        let columns = config.table?.columns ?? []
        let values = (try? config.table?.values(at: config.row)) ?? []
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Textos del diseño").font(.headline)
                Spacer()
                if !draft.assignments.isEmpty {
                    Button("Restablecer") { draft.assignments = [:] }
                        .buttonStyle(.link).controlSize(.small)
                        .help("Conservar todos los textos originales")
                }
            }
            if draft.source == .series {
                Text("Marcá los textos que van a llevar el número.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if config.table != nil {
                Text("Elegí una columna para cada texto que quieras cambiar.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            LazyVStack(spacing: 3) {
                ForEach(draft.texts.indices, id: \.self) { index in
                    mapping(index, columns: columns, values: values)
                }
            }
        }
    }

    private func mapping(_ index: Int, columns: [String], values: [String]) -> some View {
        let element = draft.texts[index]
        let selected = draft.assignments[element.id]
        let title = "Texto \(index + 1), \(element.title)"
        return HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(selected != nil ? Color.accentColor : .secondary)
                .frame(minWidth: 16, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: element.title).lineLimit(1).truncationMode(.middle)
                    .help(element.title)
                if let selected, let i = columns.firstIndex(of: selected), values.indices.contains(i) {
                    let value = values[i]
                    Text(verbatim: value.isEmpty ? "Sin datos" : value)
                        .lineLimit(1).truncationMode(.middle)
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        .help(value)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if draft.source == .csv {
                Picker(title, selection: Binding(
                    get: { draft.assignments[element.id] },
                    set: { draft.assignments[element.id] = $0 }
                )) {
                    Text("Conservar").tag(nil as String?)
                    ForEach(columns.indices, id: \.self) { i in
                        Text(verbatim: columns[i]).tag(Optional(columns[i]))
                    }
                }
                .labelsHidden().lineLimit(1).frame(width: 138)
                .disabled(columns.isEmpty)
                .accessibilityLabel("Columna para \(title)")
            } else {
                Toggle("Usar número", isOn: Binding(
                    get: { draft.assignments[element.id] != nil },
                    set: { draft.assignments[element.id] = $0 ? VariableDataTable.numberColumn : nil }
                ))
                .toggleStyle(.checkbox)
                .accessibilityLabel("Numerar \(title)")
            }
        }
        .padding(.horizontal, 5).frame(minHeight: 39)
        .background(highlighted == element.id ? Color.accentColor.opacity(0.12) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { over in
            if over { highlighted = element.id }
            else if highlighted == element.id { highlighted = nil }
        }
    }
}
