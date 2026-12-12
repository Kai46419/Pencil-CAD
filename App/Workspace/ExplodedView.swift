import SwiftUI
import simd

// Build 140 (Kai): Explosionsansicht. Rechte Leiste › „Explosion“: ein blauer Pfeil erscheint; Ziehen schiebt alle
// Körper von der gemeinsamen Mitte weg nach außen (jeder entlang der Richtung Mitte → eigene Mitte). Nur Darstellung –
// die Körper selbst bleiben, wo sie sind; Ausschalten bzw. Pfeil zurück auf 0 setzt alles zusammen.
// Grenze: Zerlegt wird nach Körpern. Ein STEP-Import, der als ein einziger Körper kommt, bewegt sich als Ganzes.

extension ModelStore {
    /// Verschiebung je Körperindex für die Darstellung (leer, wenn die Explosion aus ist).
    func explodeOffsets(_ shown: [SceneBody], factor: Double? = nil) -> [Int: SIMD3<Float>] {
        let explodeFactor = factor ?? self.explodeFactor
        guard explodeFactor > 1e-6 else { return [:] }
        var centers: [Int: SIMD3<Double>] = [:]
        for (index, body) in shown.enumerated() where !body.isHidden && !body.isNegative {
            if let center = explodeCenter(body.shape) { centers[index] = center }
        }
        guard centers.count > 1 else { return [:] }
        let middle = centers.values.reduce(SIMD3<Double>.zero, +) / Double(centers.count)
        var result: [Int: SIMD3<Float>] = [:]
        for (index, center) in centers {
            var away = center - middle
            // Körper genau in der Mitte: nach oben schieben, damit er nicht stehen bleibt
            if simd_length(away) < 1e-6 { away = [0, 0, explodeReferenceLength(shown) * 0.25] }
            // Kai: in alle Richtungen, auch schräg nach oben – zur Richtung von der Mitte weg kommt ein Anteil nach
            // oben (je weiter außen, desto mehr); was schon oben liegt, steigt doppelt
            let lift = simd_length(away) * 0.5 + max(0, away.z)
            result[index] = SIMD3<Float>((away + SIMD3<Double>(0, 0, lift)) * explodeFactor)
        }
        return result
    }

    /// Halbe Diagonale aller sichtbaren Körper – Maßstab für den Pfeil.
    func explodeReferenceLength(_ shown: [SceneBody]? = nil) -> Double {
        var low = SIMD3<Double>(repeating: .infinity), high = SIMD3<Double>(repeating: -.infinity)
        for body in shown ?? bodies where !body.isHidden {
            guard let b = body.shape.boundingBox?.map(\.doubleValue), b.count == 6 else { continue }
            low = simd_min(low, SIMD3(b[0], b[1], b[2]))
            high = simd_max(high, SIMD3(b[3], b[4], b[5]))
        }
        guard low.x <= high.x else { return 50 }
        return max(simd_length(high - low) / 2, 5)
    }

    /// Mitte des Hüllquaders aller sichtbaren Körper
    var explodeMiddle: SIMD3<Double>? {
        var low = SIMD3<Double>(repeating: .infinity), high = SIMD3<Double>(repeating: -.infinity)
        for body in bodies where !body.isHidden {
            guard let b = body.shape.boundingBox?.map(\.doubleValue), b.count == 6 else { continue }
            low = simd_min(low, SIMD3(b[0], b[1], b[2]))
            high = simd_max(high, SIMD3(b[3], b[4], b[5]))
        }
        guard low.x <= high.x else { return nil }
        return (low + high) / 2
    }

    private func explodeCenter(_ shape: PCKShape) -> SIMD3<Double>? {
        let id = ObjectIdentifier(shape)
        if let cached = explodeCenters[id], cached.shape === shape { return cached.center }
        guard let b = shape.boundingBox?.map(\.doubleValue), b.count == 6 else { return nil }
        let center = SIMD3((b[0] + b[3]) / 2, (b[1] + b[4]) / 2, (b[2] + b[5]) / 2)
        if explodeCenters.count > 512 { explodeCenters.removeAll() }
        explodeCenters[id] = (shape, center)
        return center
    }
}

extension Mesh {
    /// Ganzes Netz verschoben (Explosionsansicht)
    func translated(by offset: SIMD3<Float>) -> Mesh {
        var moved = self
        for i in moved.vertices.indices { moved.vertices[i].position += offset }
        for i in moved.edges.indices { moved.edges[i] += offset }
        return moved
    }
}

extension Mesh {
    /// Ganzes Netz starr bewegt (Animation der Baugruppe, Build 159)
    func transformed(by motion: simd_float4x4) -> Mesh {
        var moved = self
        for i in moved.vertices.indices {
            let p = motion * SIMD4<Float>(moved.vertices[i].position, 1)
            let n = motion * SIMD4<Float>(moved.vertices[i].normal, 0)
            moved.vertices[i].position = SIMD3<Float>(p.x, p.y, p.z)
            moved.vertices[i].normal = SIMD3<Float>(n.x, n.y, n.z)
        }
        for i in moved.edges.indices {
            let p = motion * SIMD4<Float>(moved.edges[i], 1)
            moved.edges[i] = SIMD3<Float>(p.x, p.y, p.z)
        }
        return moved
    }
}

extension Workspace {
    /// Explosionsansicht ein/aus
    var isExploding: Bool { explodeActive }

    func toggleExplode() {
        explodeActive.toggle()
        if !explodeActive { model.explodeFactor = 0 }
        model.message = nil
    }

    /// Pfeil der Explosionsansicht: Fuß in der Mitte der Baugruppe, Richtung nach oben, Wert = Faktor × Bezugslänge
    var explodeHandle: DragHandle? {
        guard explodeActive, !sketch.isActive, let middle = model.explodeMiddle else { return nil }
        let length = model.explodeReferenceLength()
        let top = middle + SIMD3<Double>(0, 0, length * 0.6)
        return DragHandle(kind: .explode, axisOrigin: SIMD3<Float>(top), direction: [0, 0, 1],
                          value: model.explodeFactor * length, color: Self.handleBlue)
    }

    func setExplodeHandleValue(_ value: Double) {
        let length = model.explodeReferenceLength()
        let factor = min(max(value / length, 0), 4)
        if abs(factor - model.explodeFactor) > 1e-4 { model.explodeFactor = factor }
    }
}

/// Regler der Explosionsansicht unten über der Zeitleiste
struct ExplodeBar: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var model: ModelStore

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.up.left.and.arrow.down.right.circle")
                .foregroundStyle(Color.accentColor)
            Text("Explosion")
                .font(.footnote.weight(.semibold))
            Slider(value: Binding(get: { model.explodeFactor }, set: { model.explodeFactor = $0 }), in: 0...3)
                .frame(width: 320)
            Text("\(Int((model.explodeFactor * 100).rounded())) %")
                .font(.footnote.monospacedDigit())
                .frame(width: 48, alignment: .trailing)
            Button {
                model.explodeFactor = 0
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.explodeFactor == 0)
            .accessibilityLabel("Zusammensetzen")
            Button {
                workspace.toggleExplode()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Explosion beenden")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .floatingSurface(in: Capsule(), elevation: .floating)
    }
}
