import Foundation
import simd

// Build 109 (Kai): Negativteil. Ein Körper wird als „Negativteil“ markiert und dann von jedem anderen Körper
// abgezogen, der ihn berührt – sofort beim Einschalten und automatisch bei jedem späteren Schritt (ein neu gezogener
// Körper durch das Negativteil hat sofort die Aussparung). Das Negativteil selbst ist ausgeblendet und wird rot
// durchscheinend gezeigt; über die Ebenen bzw. das Infofenster bleibt es wählbar und lässt sich wieder abschalten.
//
// Build 139 (Kai): Negativteil bleibt „lebendig“. Jede ausgeschnittene Form merkt sich ihre Form davor
// (ModelStore.negativeBases). Wird das Negativteil verschoben, gedreht, geändert, ausgeschaltet oder gelöscht,
// rechnet jeder betroffene Körper aus dieser Form neu – die alte Aussparung verschwindet, die neue entsteht, auch
// schon live in der Vorschau. Einstellungen im Infofenster: Spiel (Negativteil rundum größer, z. B. für 3D-Druck),
// „Wirkt auf“ (alle berührten Körper oder nur bestimmte) und „Fest anwenden“ (Schnitt behalten, Negativteil weg).
// Grenze: Die Form vor dem Schnitt liegt nur im Speicher – nach einem Neustart bleibt eine schon vorhandene
// Aussparung beim Verschieben stehen.

/// Einstellungen eines Negativteils
struct NegativeSettings: Codable, Equatable, Hashable {
    /// Spiel in mm: das Negativteil wird rundum um diesen Betrag größer abgezogen (nil/0 = genau)
    var clearance: Double? = nil
    /// Nur von diesen Körpern (Namen) abziehen; nil = von allen, die es berühren
    var targets: [String]? = nil

    var effectiveClearance: Double { max(0, clearance ?? 0) }
}

extension ModelStore {
    var negativeBodyIndices: [Int] { bodies.indices.filter { bodies[$0].isNegative } }

    /// Negativteil ein-/ausschalten. Ausschalten schließt die Aussparungen wieder (Form vor dem Schnitt).
    func setNegative(_ index: Int, _ on: Bool) {
        guard bodies.indices.contains(index), bodies[index].isNegative != on else { return }
        guard requireKernel() else { return }
        commitPreview()
        var result = bodies
        result[index].isNegative = on
        result[index].isHidden = on
        commit(result, name: on ? "Negativteil: \(bodies[index].name)" : "Negativteil aus: \(bodies[index].name)")
        if on {
            let cut = bodies.indices.filter { !bodies[$0].isNegative && bodies[$0].shape !== result[$0].shape }
            message = cut.isEmpty
                ? "Negativteil gesetzt – es wird von jedem Körper abgezogen, den es berührt."
                : "Negativteil von \(cut.count == 1 ? "1 Körper" : "\(cut.count) Körpern") abgezogen; gilt auch für neue Körper."
        }
    }

    /// Einstellungen ändern (eigener Schritt im Verlauf); die Körper schneiden sofort neu.
    func setNegativeSettings(_ settings: NegativeSettings, body index: Int) {
        guard bodies.indices.contains(index), bodies[index].isNegative else { return }
        let cleaned = NegativeSettings(clearance: (settings.clearance ?? 0) > 0 ? settings.clearance : nil,
                                       targets: settings.targets)
        guard cleaned != (bodies[index].negativeSettings ?? NegativeSettings()) else { return }
        commitPreview()
        var result = bodies
        result[index].negativeSettings = cleaned == NegativeSettings() ? nil : cleaned
        commit(result, name: "Negativteil einstellen: \(bodies[index].name)")
    }

    /// „Fest anwenden“: Aussparungen bleiben, das Negativteil wird gelöscht.
    func applyNegativePermanently(_ index: Int) {
        guard bodies.indices.contains(index), bodies[index].isNegative else { return }
        commitPreview()
        // Vor dem Schnitt gemerkte Formen vergessen, sonst schlössen sich die Aussparungen beim Entfernen
        for body in bodies { negativeBases[ObjectIdentifier(body.shape)] = nil }
        var result = bodies
        let name = result[index].name
        // Build 141: zerfallene Körper in getrennte Körper aufteilen (hinten angehängt, Nummern bleiben)
        for target in result.indices where target != index && !result[target].isNegative {
            result = Self.splittingDisconnected(result, at: target)
        }
        result.remove(at: index)
        resetSelection()
        commit(result, name: "Negativteil anwenden: \(name)")
        message = "„\(name)“ fest abgezogen – die Aussparungen bleiben, das Negativteil ist entfernt."
    }

    /// Nach jedem Schritt (und in jeder Vorschau): Negativteile von berührten Körpern abziehen. Ändern sich die
    /// Negativteile (Lage, Einstellungen, Anzahl), rechnet jeder Körper aus seiner Form vor dem Schnitt neu;
    /// sonst nur neue bzw. geänderte Körper.
    func applyingNegativeParts(_ list: [SceneBody], previous: [SceneBody]) -> [SceneBody] {
        let negatives = list.indices.filter { list[$0].isNegative }
        let signature = Self.negativeSignature(list)
        let negativesChanged = signature != Self.negativeSignature(previous)
        guard !negatives.isEmpty || negativesChanged, PCKShape.kernelAvailable else { return list }
        let previousShapes = Set(previous.map { ObjectIdentifier($0.shape) })
        let tools: [(index: Int, shape: PCKShape, targets: Set<String>?)] = negatives.compactMap { index in
            let settings = list[index].negativeSettings ?? NegativeSettings()
            guard let tool = negativeTool(list[index].shape, clearance: settings.effectiveClearance) else { return nil }
            return (index, tool, settings.targets.map(Set.init))
        }
        var result = list
        for index in result.indices where !result[index].isNegative && !result[index].isHidden
            && result[index].effectiveStandardPart == nil {
            let shape = result[index].shape
            let id = ObjectIdentifier(shape)
            guard negativesChanged || !previousShapes.contains(id) else { continue }
            let base = negativeBases[id].map { $0.cut === shape ? $0.base : shape } ?? shape
            var cutShape = base
            for tool in tools where tool.targets?.contains(result[index].name) ?? true
                && Self.boxesOverlap(cutShape, tool.shape) {
                guard let cut = cutShape.cutting(tool.shape), cut.faceCount > 0,
                      cut.volume < cutShape.volume - 1e-9 else { continue }
                cutShape = cut
            }
            if cutShape !== base {
                negativeBases[ObjectIdentifier(cutShape)] = (cutShape, base)
            }
            if cutShape !== shape { result[index] = result[index].with(cutShape) }
        }
        pruneNegativeCaches(keeping: result)
        return result
    }

    /// Lage und Einstellungen aller Negativteile – ändert sich das, schneiden alle Körper neu.
    private static func negativeSignature(_ list: [SceneBody]) -> [NegativeKey] {
        list.filter(\.isNegative).map { NegativeKey(shape: ObjectIdentifier($0.shape), settings: $0.negativeSettings) }
    }

    private struct NegativeKey: Equatable {
        let shape: ObjectIdentifier
        let settings: NegativeSettings?
    }

    /// Negativteil mit Spiel (rundum größer), zwischengespeichert
    private func negativeTool(_ shape: PCKShape, clearance: Double) -> PCKShape? {
        guard clearance > 1e-6 else { return shape }
        let id = ObjectIdentifier(shape)
        if let cached = negativeTools[id], cached.source === shape, cached.clearance == clearance { return cached.tool }
        guard let grown = shape.offsetSolid(distance: clearance) else {
            message = "Spiel \(clearance.formatted()) mm am Negativteil nicht möglich – ohne Spiel abgezogen."
            return shape
        }
        negativeTools[id] = (shape, clearance, grown)
        return grown
    }

    /// Speicher begrenzen: nur Einträge zu gezeigten, aktuellen und rückgängig machbaren Formen bleiben.
    private func pruneNegativeCaches(keeping list: [SceneBody]) {
        if negativeTools.count > 16 {
            let live = Set((list + bodies).filter(\.isNegative).map { ObjectIdentifier($0.shape) })
            negativeTools = negativeTools.filter { live.contains($0.key) }
        }
        guard negativeBases.count > 96 else { return }
        let live = Set((list + bodies).map { ObjectIdentifier($0.shape) })
        negativeBases = negativeBases.filter { live.contains($0.key) }
    }

    /// Build 141 (Kai): Körper, der nach einem Schnitt aus getrennten Stücken besteht → erstes Stück bleibt, die
    /// übrigen werden eigene Körper (hinten angehängt, damit die Nummern der übrigen Körper gleich bleiben).
    /// Höchstens 24 Stücke (sonst bleibt alles ein Körper); Blech und Normteile bleiben unverändert.
    static func splittingDisconnected(_ list: [SceneBody], at index: Int) -> [SceneBody] {
        guard list.indices.contains(index), list[index].sheetMetal == nil, list[index].effectiveStandardPart == nil,
              list[index].componentID == nil else { return list }
        let pieces = list[index].shape.separatedSolids()
        guard pieces.count > 1, pieces.count <= 24 else { return list }
        var result = list
        let source = list[index]
        result[index] = source.with(pieces[0])
        for (k, piece) in pieces.dropFirst().enumerated() {
            var body = source.with(piece)
            body.name = "\(source.name).\(k + 2)"
            body.color = SceneBody.palette[(result.count + k) % SceneBody.palette.count]
            result.append(body)
        }
        return result
    }

    static func boxesOverlap(_ a: PCKShape, _ b: PCKShape) -> Bool {
        guard let p = a.boundingBox?.map(\.doubleValue), let q = b.boundingBox?.map(\.doubleValue),
              p.count == 6, q.count == 6 else { return true }
        for k in 0..<3 where p[k + 3] < q[k] - 1e-6 || q[k + 3] < p[k] - 1e-6 { return false }
        return true
    }

    /// Build 139: rotes Negativteil unter dem Sehstrahl (selbst ausgeblendet, daher nicht im Netz); t = Abstand.
    func pickNegative(origin: SIMD3<Float>, direction: SIMD3<Float>) -> (body: Int, t: Float)? {
        var best: (body: Int, t: Float)?
        for index in bodies.indices where bodies[index].isNegative && !bodies[index].negativeGhostHidden {
            let mesh = negativePickMesh(index)
            var k = 0
            while k + 2 < mesh.count {
                if let t = Self.rayTriangle(origin, direction, mesh[k], mesh[k + 1], mesh[k + 2]),
                   t < (best?.t ?? .infinity) {
                    best = (index, t)
                }
                k += 3
            }
        }
        return best
    }

    private func negativePickMesh(_ index: Int) -> [SIMD3<Float>] {
        let shape = bodies[index].shape
        if let cached = NegativePickCache.shared.entries[ObjectIdentifier(shape)], cached.shape === shape {
            return cached.triangles
        }
        let mesh = Mesh(shape.triangulate(deflection: 0.1), body: index)
        let triangles = mesh.indices.map { mesh.vertices[Int($0)].position }
        if NegativePickCache.shared.entries.count > 16 { NegativePickCache.shared.entries.removeAll() }
        NegativePickCache.shared.entries[ObjectIdentifier(shape)] = (shape, triangles)
        return triangles
    }

    /// Möller-Trumbore, beidseitig
    private static func rayTriangle(_ o: SIMD3<Float>, _ d: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>,
                                    _ c: SIMD3<Float>) -> Float? {
        let e1 = b - a, e2 = c - a
        let p = simd_cross(d, e2)
        let det = simd_dot(e1, p)
        guard abs(det) > 1e-9 else { return nil }
        let inv = 1 / det
        let s = o - a
        let u = simd_dot(s, p) * inv
        guard u >= 0, u <= 1 else { return nil }
        let q = simd_cross(s, e1)
        let v = simd_dot(d, q) * inv
        guard v >= 0, u + v <= 1 else { return nil }
        let t = simd_dot(e2, q) * inv
        return t > 0 ? t : nil
    }
}

private final class NegativePickCache {
    static let shared = NegativePickCache()
    var entries: [ObjectIdentifier: (shape: PCKShape, triangles: [SIMD3<Float>])] = [:]
}
