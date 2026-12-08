import Foundation
import simd

// Build 129 (Kai, nach Shapr3D „Schnittkurve“): wo die Skizzenebene durch die Körper läuft, entsteht die Schnittlinie
// als Skizze – z. B. um ein Profil aus einem fertigen Teil abzunehmen. Gerechnet am Anzeigenetz: jedes Dreieck, das
// die Ebene kreuzt, liefert ein Stück; die Stücke werden zu Linienzügen verkettet und vereinfacht (Kreise und
// Geraden erkennt das Projizieren wie beim Umriss).

enum SectionCurve {
    static func polylines(mesh: Mesh, plane: SketchPlane, bodies: Set<Int>? = nil) -> [[Point2]] {
        let normal = simd_normalize(plane.normal)
        let offset = simd_dot(normal, plane.origin)
        var segments: [(Point2, Point2)] = []
        var extent = 0.0
        for t in 0..<mesh.triangleCount {
            guard t < mesh.triangleFaces.count else { break }
            if let bodies, !bodies.contains(mesh.triangleFaces[t].body) { continue }
            var corners: [SIMD3<Double>] = []
            for k in 0..<3 {
                let index = Int(mesh.indices[t * 3 + k])
                guard index < mesh.vertices.count else { break }
                corners.append(SIMD3<Double>(mesh.vertices[index].position))
            }
            guard corners.count == 3 else { continue }
            // Ein winziger Versatz verhindert, dass Ecken genau auf der Ebene doppelte Stücke ergeben
            let d = corners.map { simd_dot(normal, $0) - offset + 1e-9 }
            var hits: [SIMD3<Double>] = []
            for (i, j) in [(0, 1), (1, 2), (2, 0)] where (d[i] < 0) != (d[j] < 0) {
                let s = d[i] / (d[i] - d[j])
                hits.append(corners[i] + (corners[j] - corners[i]) * s)
            }
            guard hits.count == 2 else { continue }
            let a = plane.local(hits[0]), b = plane.local(hits[1])
            guard simd_distance(a, b) > 1e-9 else { continue }
            segments.append((a, b))
            extent = max(extent, abs(a.x), abs(a.y), abs(b.x), abs(b.y))
        }
        guard !segments.isEmpty else { return [] }
        // Enden über ein Raster verknüpfen (gleiche Punkte benachbarter Dreiecke)
        let cell = max(extent, 1) * 1e-7
        func key(_ p: Point2) -> SIMD2<Int64> {
            SIMD2(Int64((p.x / cell).rounded()), Int64((p.y / cell).rounded()))
        }
        var byEnd: [SIMD2<Int64>: [Int]] = [:]
        for (i, s) in segments.enumerated() {
            byEnd[key(s.0), default: []].append(i)
            byEnd[key(s.1), default: []].append(i)
        }
        var used = [Bool](repeating: false, count: segments.count)
        var result: [[Point2]] = []
        for start in segments.indices where !used[start] {
            used[start] = true
            var chain = [segments[start].0, segments[start].1]
            // in beide Richtungen verlängern
            for forward in [true, false] {
                while true {
                    let end = forward ? chain[chain.count - 1] : chain[0]
                    guard let next = byEnd[key(end)]?.first(where: { !used[$0] }) else { break }
                    used[next] = true
                    let s = segments[next]
                    let other = key(s.0) == key(end) ? s.1 : s.0
                    if forward { chain.append(other) } else { chain.insert(other, at: 0) }
                }
            }
            guard chain.count >= 2 else { continue }
            let tolerance = max(extent, 1) * 2e-4
            let simplified = SketchSilhouette.douglasPeucker(chain, tolerance: tolerance)
            if simplified.count >= 2 { result.append(simplified) }
        }
        return result
    }
}
