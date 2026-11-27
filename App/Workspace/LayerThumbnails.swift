import SwiftUI
import simd

// Build 112 (Kai): Miniaturen im Ebenenfenster (Schalter oben rechts). Körper werden schräg von vorne-rechts-oben
// (isometrisch, Z nach oben) in ihrer Farbe gezeichnet, Skizzen flach in ihrer Ebene. Experimentell: Kanten und
// Dreiecke kommen aus derselben Vernetzung wie die Ansicht, zwischengespeichert je Form.

@MainActor
final class LayerThumbnailCache {
    static let shared = LayerThumbnailCache()

    struct Drawing {
        var triangles: [SIMD2<Float>] = []
        var lines: [[SIMD2<Float>]] = []
        var shade: [Float] = []
    }

    private var bodies: [ObjectIdentifier: Drawing] = [:]

    /// Isometrische Projektion (Z oben, Blick von vorne rechts)
    private static func iso(_ p: SIMD3<Float>) -> SIMD2<Float> {
        let c: Float = 0.866, s: Float = 0.5
        return SIMD2((p.x - p.y) * c, -((p.x + p.y) * s + p.z))
    }

    func body(_ shape: PCKShape) -> Drawing {
        let key = ObjectIdentifier(shape)
        if let cached = bodies[key] { return cached }
        let mesh = Mesh(shape.triangulate(deflection: 0.2), body: 0)
        var drawing = Drawing()
        let light = simd_normalize(SIMD3<Float>(0.3, -0.5, 0.8))
        var k = 0
        let indices = mesh.indices
        while k + 2 < indices.count {
            let a = mesh.vertices[Int(indices[k])].position
            let b = mesh.vertices[Int(indices[k + 1])].position
            let c = mesh.vertices[Int(indices[k + 2])].position
            let n = simd_cross(b - a, c - a)
            // Nur zum Betrachter zeigende Dreiecke (Blickrichtung von (1,-1,1) her)
            if simd_dot(n, SIMD3<Float>(1, -1, 1)) > 0, simd_length(n) > 0 {
                drawing.triangles += [Self.iso(a), Self.iso(b), Self.iso(c)]
                drawing.shade.append(0.55 + 0.45 * max(0, simd_dot(simd_normalize(n), light)))
            }
            k += 3
        }
        var e = 0
        while e + 1 < mesh.edges.count {
            drawing.lines.append([Self.iso(mesh.edges[e]), Self.iso(mesh.edges[e + 1])])
            e += 2
        }
        if bodies.count > 200 { bodies.removeAll() }
        bodies[key] = drawing
        return drawing
    }

    func sketch(_ stored: StoredSketch) -> Drawing {
        let plane = stored.plane
        let u = SIMD3<Float>(Float(plane.u.x), Float(plane.u.y), Float(plane.u.z))
        let v = SIMD3<Float>(Float(plane.v.x), Float(plane.v.y), Float(plane.v.z))
        var drawing = Drawing()
        drawing.lines = stored.lines.map { line in line.map { SIMD2(simd_dot($0, u), -simd_dot($0, v)) } }
        return drawing
    }
}

/// Kleines Vorschaubild für Körper bzw. Skizze
struct LayerThumbnail: View {
    let drawing: LayerThumbnailCache.Drawing
    let color: Color
    var size: CGFloat = 46

    var body: some View {
        Canvas { context, canvasSize in
            var points = drawing.triangles
            for line in drawing.lines { points += line }
            guard let first = points.first else { return }
            var lo = first, hi = first
            for p in points {
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
            let span = max(hi.x - lo.x, hi.y - lo.y, 1e-6)
            let inset: CGFloat = 5
            let scale = (min(canvasSize.width, canvasSize.height) - 2 * inset) / CGFloat(span)
            let offset = CGPoint(x: (canvasSize.width - CGFloat(hi.x - lo.x) * scale) / 2,
                                 y: (canvasSize.height - CGFloat(hi.y - lo.y) * scale) / 2)
            func map(_ p: SIMD2<Float>) -> CGPoint {
                CGPoint(x: offset.x + CGFloat(p.x - lo.x) * scale, y: offset.y + CGFloat(p.y - lo.y) * scale)
            }
            var t = 0
            while t + 2 < drawing.triangles.count {
                var path = Path()
                path.move(to: map(drawing.triangles[t]))
                path.addLine(to: map(drawing.triangles[t + 1]))
                path.addLine(to: map(drawing.triangles[t + 2]))
                path.closeSubpath()
                let shade = t / 3 < drawing.shade.count ? Double(drawing.shade[t / 3]) : 1
                context.fill(path, with: .color(color.opacity(0.35 + 0.5 * shade)))
                t += 3
            }
            var edges = Path()
            for line in drawing.lines where line.count > 1 {
                edges.move(to: map(line[0]))
                for p in line.dropFirst() { edges.addLine(to: map(p)) }
            }
            context.stroke(edges, with: .color(drawing.triangles.isEmpty ? color : Color.primary.opacity(0.55)),
                           lineWidth: drawing.triangles.isEmpty ? 1.3 : 0.6)
        }
        .frame(width: size, height: size)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
    }
}
