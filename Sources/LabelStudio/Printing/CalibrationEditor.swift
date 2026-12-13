import LabelCore
import SwiftUI

struct CalibrationEditor: View {
    let studio: StudioSession
    @Binding var profile: PrinterProfile
    @ViewState private var confirmPattern = false
    @ViewState private var showMargins = false
    @ViewState private var left: Double?
    @ViewState private var right: Double?
    @ViewState private var top: Double?
    @ViewState private var bottom: Double?

    private var pattern: LabelDocument { LabelTemplate.calibration(size: profile.roll.size) }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(profile.roll.name).font(.headline)
                    HStack(spacing: 12) {
                        PixelField("Ajuste X (px)", value: $profile.roll.offsetX, range: -114...114)
                        PixelField("Ajuste Y (px)", value: $profile.roll.offsetY, range: -48...48)
                    }
                    Text("X positivo mueve a la derecha. Y positivo mueve hacia abajo.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Text("Umbral")
                        Slider(value: Binding(get: { Double(profile.roll.threshold) }, set: {
                            profile.roll.threshold = UInt8($0.rounded())
                        }), in: 1...255, step: 1).accessibilityLabel("Umbral de gris")
                        Text("\(profile.roll.threshold)").monospacedDigit().frame(width: 26)
                    }
                    Text("Un umbral mayor imprime más píxeles negros sin cambiar la potencia térmica.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Restablecer ajustes") {
                        let initial = profile.isSystem ? PrinterProfile.system.roll : RollProfile()
                        profile.roll.offsetX = initial.offsetX
                        profile.roll.offsetY = initial.offsetY
                        profile.roll.threshold = initial.threshold
                    }.controlSize(.small)
                }
                VStack(spacing: 10) {
                    if let preview = try? LabelRenderer.render(studio.document, roll: profile.roll) {
                        BitmapView(bitmap: preview.bitmap).frame(width: 228, height: 96)
                    }
                    if !profile.isSystem, let test = try? LabelRenderer.render(pattern, roll: profile.roll) {
                        BitmapView(bitmap: test.bitmap, label: "Patrón de calibración")
                            .frame(width: 228, height: 96)
                        Button("Imprimir un patrón…") { confirmPattern = true }
                            .disabled(test.bitmap.isBlank || !test.clipped.isEmpty)
                            .alert("¿Imprimir un patrón de calibración?", isPresented: $confirmPattern) {
                                Button("Cancelar", role: .cancel) {}
                                Button("Imprimir una etiqueta") { studio.send(test, name: pattern.name, profile: profile, count: 1) }
                            } message: {
                                Text("Se usará una etiqueta en \(profile.displayName). Si el envío anterior no se confirmó, revisá el papel primero.")
                            }
                        if !test.clipped.isEmpty {
                            Text("El marco quedó fuera del lienzo.").font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
            Divider()
            if !profile.isSystem { marginCalculator }
        }
    }

    private var marginCalculator: some View {
            DisclosureGroup("Calcular ajuste con los márgenes impresos", isExpanded: $showMargins) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Medí en milímetros desde el marco hasta cada borde del adhesivo, con la marca arriba a la izquierda. Se estiman 8 puntos/mm.")
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        MeasureField(title: "Izquierdo", value: $left)
                        MeasureField(title: "Derecho", value: $right)
                        MeasureField(title: "Superior", value: $top)
                        MeasureField(title: "Inferior", value: $bottom)
                    }
                    if let left, let right, let top, let bottom,
                       [left, right, top, bottom].allSatisfy({ (0...100).contains($0) }) {
                        let adjusted = profile.roll.adjusted(left: left, right: right, top: top, bottom: bottom)
                        Button("Aplicar X \(adjusted.offsetX) · Y \(adjusted.offsetY) px") {
                            profile.roll = adjusted
                            self.left = nil
                            self.right = nil
                            self.top = nil
                            self.bottom = nil
                        }
                    }
                }.padding(.top, 8)
            }
    }
}
