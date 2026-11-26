import Foundation
import simd

// Build 109 (Kai): Negativteil. Ein Körper wird als „Negativteil“ markiert und dann von jedem anderen Körper
// abgezogen, der ihn berührt – sofort beim Einschalten und automatisch bei jedem späteren Schritt (ein neu gezogener
// Körper durch das Negativteil hat sofort die Aussparung). Das Negativteil selbst ist ausgeblendet und wird rot
// durchscheinend gezeigt; über die Ebenen bzw. das Infofenster bleibt es wählbar und lässt sich wieder abschalten.

extension ModelStore {
    var negativeBodyIndices: [Int] { bodies.indices.filter { bodies[$0].isNegative } }

    /// Negativteil ein-/ausschalten
    func setNegative(_ index: Int, _ on: Bool) {
        guard bodies.indices.contains(index), bodies[index].isNegative != on else { return }
        guard requireKernel() else { return }
        var result = bodies
        result[index].isNegative = on
        if on {
            result[index].isHidden = true
        } else {
            result[index].isHidden = false
        }
        // Beim Einschalten alle berührten Körper sofort ausschneiden (previous = [] → alle prüfen)
        commit(result, name: on ? "Negativteil: \(bodies[index].name)" : "Negativteil aus: \(bodies[index].name)")
        if on {
            let cut = bodies.indices.filter { !bodies[$0].isNegative && bodies[$0].shape !== result[$0].shape }
            message = cut.isEmpty
                ? "Negativteil gesetzt – es wird von jedem Körper abgezogen, den es berührt."
                : "Negativteil von \(cut.count == 1 ? "1 Körper" : "\(cut.count) Körpern") abgezogen; gilt auch für neue Körper."
        }
    }

    /// Nach jedem Schritt: Negativteile von berührten Körpern abziehen – nur von Körpern, die neu sind oder sich
    /// geändert haben (oder von allen, wenn gerade ein Negativteil dazugekommen ist).
    func applyingNegativeParts(_ list: [SceneBody], previous: [SceneBody]) -> [SceneBody] {
        let negatives = list.indices.filter { list[$0].isNegative }
        guard !negatives.isEmpty, PCKShape.kernelAvailable else { return list }
        let previousNegatives = Set(previous.indices.filter { previous[$0].isNegative }.map { ObjectIdentifier(previous[$0].shape) })
        let newNegative = negatives.contains { !previousNegatives.contains(ObjectIdentifier(list[$0].shape)) }
        let previousShapes = Set(previous.map { ObjectIdentifier($0.shape) })
        var result = list
        for index in result.indices where !result[index].isNegative && !result[index].isHidden
            && result[index].effectiveStandardPart == nil {
            guard newNegative || !previousShapes.contains(ObjectIdentifier(result[index].shape)) else { continue }
            var shape = result[index].shape
            for negative in negatives where Self.boxesOverlap(shape, list[negative].shape) {
                guard let cut = shape.cutting(list[negative].shape), cut.faceCount > 0,
                      cut.volume < shape.volume - 1e-9 else { continue }
                shape = cut
            }
            if shape !== result[index].shape { result[index] = result[index].with(shape) }
        }
        return result
    }

    static func boxesOverlap(_ a: PCKShape, _ b: PCKShape) -> Bool {
        guard let p = a.boundingBox?.map(\.doubleValue), let q = b.boundingBox?.map(\.doubleValue),
              p.count == 6, q.count == 6 else { return true }
        for k in 0..<3 where p[k + 3] < q[k] - 1e-6 || q[k + 3] < p[k] - 1e-6 { return false }
        return true
    }
}
