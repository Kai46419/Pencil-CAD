import SwiftUI
import simd

// Build 128 (Kai, nach Shapr3D „9 Kanten · 21,4666 mm“): unten in der Mitte Anzahl und Gesamtmaß der Auswahl –
// Kanten mit Gesamtlänge, Flächen mit Gesamtfläche, in der Skizze Kurven mit Gesamtlänge bzw. Punkte.

struct SelectionInfoBar: View {
    @ObservedObject var model: ModelStore
    @ObservedObject var sketch: SketchController

    var body: some View {
        if let text {
            Text(text)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .transition(.opacity)
        }
    }

    private var text: String? {
        sketch.isActive ? sketchText : modelText
    }

    private var sketchText: String? {
        var curves = 0
        var points = 0
        var length = 0.0
        for ref in sketch.selection {
            switch ref {
            case .curve(let curve):
                curves += 1
                if let polyline = sketch.curvePolyline(curve), polyline.count > 1 {
                    for k in 1..<polyline.count { length += simd_distance(polyline[k - 1], polyline[k]) }
                }
            case .point:
                points += 1
            }
        }
        var parts: [String] = []
        if curves > 0 {
            parts.append(curves == 1 ? "1 Kurve" : "\(curves) Kurven")
            parts.append(LengthUnit.current.format(length))
        }
        if points > 0 { parts.append(points == 1 ? "1 Punkt" : "\(points) Punkte") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var modelText: String? {
        let edges = model.selectedEdges.filter { model.bodies.indices.contains($0.body) }
        if !edges.isEmpty {
            let length = edges.reduce(0.0) { $0 + model.bodies[$1.body].shape.length(ofEdge: $1.edge) }
            return "\(edges.count == 1 ? "1 Kante" : "\(edges.count) Kanten") · \(LengthUnit.current.format(length))"
        }
        let faces = model.selectedFaces.filter { model.bodies.indices.contains($0.body) }
        if !faces.isEmpty {
            let area = faces.reduce(0.0) { $0 + model.bodies[$1.body].shape.area(ofFace: $1.face) }
            let areaText = area >= 10_000 ? String(format: "%.2f cm²", area / 100)
                : String(format: "%.1f mm²", area).replacingOccurrences(of: ".", with: ",")
            return "\(faces.count == 1 ? "1 Fläche" : "\(faces.count) Flächen") · \(areaText.replacingOccurrences(of: ".", with: ","))"
        }
        return nil
    }
}
