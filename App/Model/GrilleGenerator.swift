import Foundation
import simd

// Build 194 (Kai: „Ich möchte auch einen Mustergenerator haben. Zum Beispiel Wabengitter … oder aus Dreiecken oder
// allen möglichen Formen, was man als Gitter erstellen kann“): Mustergenerator, erster Teil – eine neue Platte mit
// Rahmen (Rechteck oder Kreis) und einem Muster aus Öffnungen darin.
//
// Die Platte ist EIN Profil: Außenkontur plus alle Öffnungen als Loch-Konturen, einmal extrudiert. Kein Boolescher
// Schnitt – darum bleibt es auch bei vielen Öffnungen exakt. Die Stege rechnet der Generator selbst: jede Zelle
// eines lückenlosen Rasters wird um den halben Steg nach innen versetzt, so ist der Steg überall gleich breit, auch
// bei gestreckten Zellen.
//
// Alle Maße in mm; die Platte liegt flach, ihre Mitte unten auf origin.

/// Art der Öffnungen
enum GrilleKind: String, CaseIterable, Identifiable {
    case honeycomb = "Wabe"
    case diamond = "Raute"
    case triangle = "Dreieck"
    case square = "Quadrat"
    case brick = "Ziegel"
    case roundStaggered = "Rundloch versetzt"
    case roundStraight = "Rundloch gerade"
    case slot = "Langloch"
    case louver = "Lamellen"

    var id: Self { self }

    /// Zellen mit Ecken: lassen sich am Rand anschneiden und an den Ecken runden
    var polygonal: Bool {
        switch self {
        case .honeycomb, .diamond, .triangle, .square, .brick, .louver: return true
        case .roundStaggered, .roundStraight, .slot: return false
        }
    }

    /// Streckung wirkt auf dieses Muster
    var stretches: Bool {
        switch self {
        case .honeycomb, .diamond, .triangle, .square, .brick, .slot: return true
        case .roundStaggered, .roundStraight, .louver: return false
        }
    }

    /// Übliche Streckung, wenn man das Muster wählt
    var usualStretch: Double {
        switch self {
        case .diamond: return 1.7
        case .brick: return 2
        case .slot: return 3
        case .honeycomb, .triangle, .square, .roundStaggered, .roundStraight, .louver: return 1
        }
    }

    /// Was die „Öffnung“ bei diesem Muster misst
    var openingName: String {
        switch self {
        case .honeycomb: return "Schlüsselweite"
        case .diamond, .square, .brick: return "Kantenlänge"
        case .triangle: return "Seitenlänge"
        case .roundStaggered, .roundStraight: return "Loch-Ø"
        case .slot: return "Lochbreite"
        case .louver: return "Schlitzhöhe"
        }
    }

    var purpose: String {
        switch self {
        case .honeycomb:
            return "Sehr steif bei wenig Material und viel Durchlass – das klassische Gitter für Lüftung und Lautsprecher."
        case .diamond:
            return "Gestreckte Rauten wie beim Renn- und Kühlergitter. Lässt viel Luft durch und wirkt sportlich."
        case .triangle:
            return "Dreiecke sind das steifste Muster – gut für tragende Platten, lässt etwas weniger durch."
        case .square:
            return "Schlichtes Quadratgitter, etwa als Abdeckung, Sieb oder Ablage."
        case .brick:
            return "Rechtecke im Verband versetzt wie Mauerwerk – ruhig und stabil."
        case .roundStaggered:
            return "Lochblech mit versetzten Reihen (60°): die meiste offene Fläche bei runden Löchern."
        case .roundStraight:
            return "Lochblech mit geraden Reihen – wirkt technisch, etwas weniger offene Fläche."
        case .slot:
            return "Langlöcher, versetzt. Gut für Abläufe, Lüftung und zum Durchstecken von Bändern."
        case .louver:
            return "Lange Schlitze quer über die Fläche mit Stegen dazwischen, wie ein Lüftungsgitter."
        }
    }
}

/// Form der Platte
enum GrilleFrame: String, CaseIterable, Identifiable {
    case rectangle = "Rechteck"
    case circle = "Kreis"

    var id: Self { self }
}

/// Maße und Wahl des Mustergenerators
struct GrilleSpec: Equatable {
    var frame: GrilleFrame = .rectangle
    /// Rechteck: Außenmaße und Eckenradius
    var length: Double = 120
    var width: Double = 80
    var corner: Double = 4
    /// Kreis: Außen-Ø
    var diameter: Double = 100
    var thickness: Double = 2
    /// Breite des Rahmens rundum
    var border: Double = 6
    var kind: GrilleKind = .honeycomb
    /// Größe einer Öffnung (je Muster: Schlüsselweite, Kantenlänge, Loch-Ø, Schlitzhöhe)
    var opening: Double = 8
    /// Steg zwischen den Öffnungen
    var web: Double = 1.6
    /// Streckung der Zellen in ihrer Längsrichtung (1 = gleichmäßig)
    var stretch: Double = 1
    /// Drehung des Musters in Grad
    var angle: Double = 0
    /// Radius, mit dem die Ecken der Öffnungen gerundet werden (0 = scharf)
    var rounding: Double = 0
    /// Zellen am Rand anschneiden statt weglassen
    var clipped = false

    /// Höchstzahl der Öffnungen (darüber wird die Platte träge)
    static let limit = 1200

    /// Größe der Platte in X und Y
    var size: SIMD2<Double> {
        frame == .circle ? SIMD2<Double>(diameter, diameter) : SIMD2<Double>(length, width)
    }
}

/// Eine Öffnung in der Platte (Koordinaten relativ zur Plattenmitte)
enum GrilleCell {
    /// Konvexes Vieleck, gegen den Uhrzeigersinn
    case polygon([SIMD2<Double>])
    case circle(center: SIMD2<Double>, radius: Double)
    /// Langloch: zwei Mittelpunkte und der Radius der Enden
    case slot(from: SIMD2<Double>, to: SIMD2<Double>, radius: Double)

    var area: Double {
        switch self {
        case .polygon(let points): return GrilleLayout.area(points)
        case .circle(_, let radius): return Double.pi * radius * radius
        case .slot(let from, let to, let radius): return Double.pi * radius * radius + 2 * radius * simd_distance(from, to)
        }
    }
}

/// Das Feld innerhalb des Rahmens, in dem das Muster liegt (Mitte = Plattenmitte)
struct GrilleWindow {
    var round: Bool
    var halfX: Double
    var halfY: Double
    /// Kreis: Radius; Rechteck: Eckenradius
    var radius: Double

    /// Abstand zum Rand des Felds, innen negativ
    func distance(_ point: SIMD2<Double>) -> Double {
        if round { return simd_length(point) - radius }
        let corner: Double = min(radius, min(halfX, halfY))
        let qx: Double = abs(point.x) - (halfX - corner)
        let qy: Double = abs(point.y) - (halfY - corner)
        let outside: Double = simd_length(SIMD2<Double>(max(qx, 0), max(qy, 0)))
        return outside + min(max(qx, qy), 0) - corner
    }

    /// Liegt der Punkt im Feld und mindestens margin vom Rand entfernt?
    func contains(_ point: SIMD2<Double>, margin: Double = 0) -> Bool {
        distance(point) <= -margin + 1e-9
    }

    /// Weitester Punkt des Felds von der Mitte
    var reach: Double { round ? radius : simd_length(SIMD2<Double>(halfX, halfY)) }

    var area: Double {
        if round { return Double.pi * radius * radius }
        let corner: Double = min(radius, min(halfX, halfY))
        return 4 * halfX * halfY - (4 - Double.pi) * corner * corner
    }

    /// Halbe Ausdehnung des Felds entlang einer Richtung (Einheitsvektor)
    func extent(along direction: SIMD2<Double>) -> Double {
        if round { return radius }
        let corner: Double = min(radius, min(halfX, halfY))
        return abs(direction.x) * (halfX - corner) + abs(direction.y) * (halfY - corner) + corner
    }

    /// Rand des Felds als konvexes Vieleck gegen den Uhrzeigersinn (Bögen fein unterteilt) – zum Anschneiden
    var polygon: [SIMD2<Double>] {
        var points: [SIMD2<Double>] = []
        if round {
            let count = 144
            for index in 0..<count {
                let angle: Double = 2 * Double.pi * Double(index) / Double(count)
                points.append(SIMD2<Double>(radius * cos(angle), radius * sin(angle)))
            }
            return points
        }
        let corner: Double = min(radius, min(halfX, halfY))
        guard corner > 0.05 else {
            return [SIMD2<Double>(-halfX, -halfY), SIMD2<Double>(halfX, -halfY), SIMD2<Double>(halfX, halfY),
                    SIMD2<Double>(-halfX, halfY)]
        }
        // Vier Eckbögen: unten rechts, oben rechts, oben links, unten links
        let centers: [SIMD2<Double>] = [SIMD2<Double>(halfX - corner, -halfY + corner), SIMD2<Double>(halfX - corner, halfY - corner),
                                        SIMD2<Double>(-halfX + corner, halfY - corner), SIMD2<Double>(-halfX + corner, -halfY + corner)]
        let steps = 12
        for (index, center) in centers.enumerated() {
            let start: Double = -Double.pi / 2 + Double.pi / 2 * Double(index)
            for step in 0...steps {
                let angle: Double = start + Double.pi / 2 * Double(step) / Double(steps)
                points.append(center + SIMD2<Double>(corner * cos(angle), corner * sin(angle)))
            }
        }
        return points
    }
}

/// Ebene, in der ein Muster liegt: Ursprung und zwei Achsen im Raum
struct GrilleAxes {
    var origin: SIMD3<Double>
    var u: SIMD3<Double>
    var v: SIMD3<Double>

    var normal: SIMD3<Double> { simd_normalize(simd_cross(u, v)) }

    func world(_ point: SIMD2<Double>) -> SIMD3<Double> {
        origin + u * point.x + v * point.y
    }

    func local(_ point: SIMD3<Double>) -> SIMD2<Double> {
        let offset: SIMD3<Double> = point - origin
        return SIMD2<Double>(simd_dot(offset, u), simd_dot(offset, v))
    }
}

/// Build 195 (Kai: „ich habe jetzt einen viereckigen Rahmen und ich möchte das da reinmachen … vielleicht auch ein
/// Kreis“): eine beliebige ebene Form als Feld für das Muster. Der Rand liegt als Strecken vor, das Innere als
/// Dreiecke (Körperfläche) oder Vielecke (Skizzenform mit Löchern).
struct GrilleOutline {
    /// Randstrecken: Außenrand und Löcher
    var segments: [(a: SIMD2<Double>, b: SIMD2<Double>)] = []
    /// Inneres als Dreiecke (je drei Punkte) – oder als Außenvieleck mit Löchern
    var triangles: [SIMD2<Double>] = []
    var outer: [SIMD2<Double>] = []
    var holes: [[SIMD2<Double>]] = []
    /// Hüllrechteck
    var low = SIMD2<Double>(0, 0)
    var high = SIMD2<Double>(0, 0)

    /// Fläche der Form in mm²
    var area: Double {
        if !triangles.isEmpty {
            var sum: Double = 0
            for index in stride(from: 0, to: triangles.count - 2, by: 3) {
                let a: SIMD2<Double> = triangles[index], b: SIMD2<Double> = triangles[index + 1], c: SIMD2<Double> = triangles[index + 2]
                sum += abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2
            }
            return sum
        }
        var sum: Double = abs(GrilleLayout.area(outer))
        for hole in holes { sum -= abs(GrilleLayout.area(hole)) }
        return max(sum, 0)
    }

    /// Build 224: Randstrecken zu geschlossenen Zügen ordnen (gegen den Uhrzeigersinn, der größte zuerst, Punkte auf
    /// einer Geraden zusammengefasst). nil, wenn sich die Strecken nicht eindeutig zu Zügen ordnen lassen.
    func rings() -> [[SIMD2<Double>]]? {
        func node(_ point: SIMD2<Double>) -> SIMD2<Int32> {
            SIMD2<Int32>(Int32((point.x * 1000).rounded()), Int32((point.y * 1000).rounded()))
        }
        var usable: [(a: SIMD2<Double>, b: SIMD2<Double>)] = []
        for segment in segments where node(segment.a) != node(segment.b) { usable.append(segment) }
        guard usable.count >= 3 else { return nil }
        var links: [SIMD2<Int32>: [Int]] = [:]
        for (index, segment) in usable.enumerated() {
            links[node(segment.a), default: []].append(index)
            links[node(segment.b), default: []].append(index)
        }
        for (_, list) in links where list.count != 2 { return nil }
        var used = [Bool](repeating: false, count: usable.count)
        var found: [[SIMD2<Double>]] = []
        for begin in usable.indices where !used[begin] {
            let home: SIMD2<Int32> = node(usable[begin].a)
            var ring: [SIMD2<Double>] = [usable[begin].a]
            var tip: SIMD2<Double> = usable[begin].b
            used[begin] = true
            var steps = 0
            while node(tip) != home {
                ring.append(tip)
                guard let list = links[node(tip)], let next = list.first(where: { !used[$0] }) else { return nil }
                used[next] = true
                let piece = usable[next]
                tip = node(piece.a) == node(tip) ? piece.b : piece.a
                steps += 1
                guard steps <= usable.count else { return nil }
            }
            // Punkte auf einer Geraden herausnehmen (das Netz teilt gerade Kanten in Stücke)
            var slim: [SIMD2<Double>] = []
            let count = ring.count
            for index in 0..<count {
                let before: SIMD2<Double> = ring[(index + count - 1) % count]
                let here: SIMD2<Double> = ring[index]
                let after: SIMD2<Double> = ring[(index + 1) % count]
                let turn: Double = (here.x - before.x) * (after.y - here.y) - (here.y - before.y) * (after.x - here.x)
                let scale: Double = simd_distance(before, here) * simd_distance(here, after)
                if scale > 1e-12, abs(turn) > 1e-6 * scale { slim.append(here) }
            }
            guard slim.count >= 3 else { return nil }
            if GrilleLayout.area(slim) < 0 { slim.reverse() }
            found.append(slim)
        }
        guard !found.isEmpty else { return nil }
        found.sort { abs(GrilleLayout.area($0)) > abs(GrilleLayout.area($1)) }
        return found
    }

    /// Hüllrechteck aus den Randstrecken setzen
    mutating func measure() {
        guard let first = segments.first else { return }
        var least: SIMD2<Double> = first.a
        var most: SIMD2<Double> = first.a
        for segment in segments {
            least = simd_min(least, simd_min(segment.a, segment.b))
            most = simd_max(most, simd_max(segment.a, segment.b))
        }
        low = least
        high = most
    }

    private static func inPolygon(_ polygon: [SIMD2<Double>], _ point: SIMD2<Double>) -> Bool {
        var inside = false
        var j: Int = polygon.count - 1
        for i in 0..<polygon.count {
            let a: SIMD2<Double> = polygon[i]
            let b: SIMD2<Double> = polygon[j]
            if (a.y > point.y) != (b.y > point.y) {
                let x: Double = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    func contains(_ point: SIMD2<Double>) -> Bool {
        guard point.x >= low.x, point.x <= high.x, point.y >= low.y, point.y <= high.y else { return false }
        if !triangles.isEmpty {
            for index in stride(from: 0, to: triangles.count - 2, by: 3) {
                let a: SIMD2<Double> = triangles[index], b: SIMD2<Double> = triangles[index + 1], c: SIMD2<Double> = triangles[index + 2]
                let d1: Double = (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
                let d2: Double = (c.x - b.x) * (point.y - b.y) - (c.y - b.y) * (point.x - b.x)
                let d3: Double = (a.x - c.x) * (point.y - c.y) - (a.y - c.y) * (point.x - c.x)
                let negative: Bool = d1 < 0 || d2 < 0 || d3 < 0
                let positive: Bool = d1 > 0 || d2 > 0 || d3 > 0
                if !(negative && positive) { return true }
            }
            return false
        }
        guard Self.inPolygon(outer, point) else { return false }
        for hole in holes where Self.inPolygon(hole, point) { return false }
        return true
    }

    private static func pointDistance(_ point: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let edge: SIMD2<Double> = b - a
        let squared: Double = simd_length_squared(edge)
        guard squared > 1e-18 else { return simd_distance(point, a) }
        let t: Double = min(max(simd_dot(point - a, edge) / squared, 0), 1)
        return simd_distance(point, a + edge * t)
    }

    private static func side(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Double {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }

    /// Abstand zweier Strecken (0, wenn sie sich kreuzen)
    static func segmentDistance(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>) -> Double {
        let s1: Double = side(a, b, c), s2: Double = side(a, b, d), s3: Double = side(c, d, a), s4: Double = side(c, d, b)
        if (s1 > 0) != (s2 > 0), (s3 > 0) != (s4 > 0) { return 0 }
        return min(min(pointDistance(a, c, d), pointDistance(b, c, d)), min(pointDistance(c, a, b), pointDistance(d, a, b)))
    }

    /// Kleinster Abstand eines Streckenzugs zum Rand; bricht ab, sobald er unter limit fällt
    private func clearance(_ points: [SIMD2<Double>], closed: Bool, limit: Double) -> Bool {
        guard let first = points.first else { return false }
        var least: SIMD2<Double> = first
        var most: SIMD2<Double> = first
        for point in points {
            least = simd_min(least, point)
            most = simd_max(most, point)
        }
        least -= SIMD2<Double>(limit, limit)
        most += SIMD2<Double>(limit, limit)
        let last: Int = closed ? points.count : points.count - 1
        for segment in segments {
            // Strecken des Rands, die weit weg liegen, überspringen
            if max(segment.a.x, segment.b.x) < least.x || min(segment.a.x, segment.b.x) > most.x { continue }
            if max(segment.a.y, segment.b.y) < least.y || min(segment.a.y, segment.b.y) > most.y { continue }
            if points.count == 1 {
                if Self.pointDistance(first, segment.a, segment.b) < limit { return false }
                continue
            }
            for index in 0..<last {
                let p: SIMD2<Double> = points[index]
                let q: SIMD2<Double> = points[(index + 1) % points.count]
                if Self.segmentDistance(p, q, segment.a, segment.b) < limit { return false }
            }
        }
        return true
    }

    /// Liegt die Öffnung ganz in der Form und hält rundum margin Abstand zum Rand?
    func fits(_ cell: GrilleCell, margin: Double) -> Bool {
        switch cell {
        case .polygon(let points):
            for point in points where !contains(point) { return false }
            return clearance(points, closed: true, limit: margin)
        case .circle(let center, let radius):
            guard contains(center) else { return false }
            return clearance([center], closed: false, limit: margin + radius)
        case .slot(let from, let to, let radius):
            guard contains(from), contains(to) else { return false }
            return clearance([from, to], closed: false, limit: margin + radius)
        }
    }
}

/// Ergebnis: die Öffnungen und Zahlen dazu
struct GrilleLayoutResult {
    var cells: [GrilleCell]
    /// Davon am Rand angeschnitten
    var cut: Int
    /// Summe der Öffnungen in mm²
    var open: Double
}

/// Rechnet das Muster: Raster, Stege, Auswahl der Zellen im Feld
enum GrilleLayout {
    static func area(_ points: [SIMD2<Double>]) -> Double {
        guard points.count >= 3 else { return 0 }
        var sum: Double = 0
        for index in 0..<points.count {
            let a: SIMD2<Double> = points[index]
            let b: SIMD2<Double> = points[(index + 1) % points.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum / 2
    }

    static func perimeter(_ points: [SIMD2<Double>]) -> Double {
        var sum: Double = 0
        for index in 0..<points.count {
            sum += simd_distance(points[index], points[(index + 1) % points.count])
        }
        return sum
    }

    /// Konvexes Vieleck (gegen den Uhrzeigersinn) um margin nach innen versetzen; nil, wenn nichts übrig bleibt
    static func inset(_ points: [SIMD2<Double>], by margin: Double) -> [SIMD2<Double>]? {
        let count = points.count
        guard count >= 3 else { return nil }
        // Je Kante: ein Punkt der versetzten Geraden und ihre Richtung
        var bases: [SIMD2<Double>] = []
        var directions: [SIMD2<Double>] = []
        for index in 0..<count {
            let a: SIMD2<Double> = points[index]
            let b: SIMD2<Double> = points[(index + 1) % count]
            let length: Double = simd_distance(a, b)
            guard length > 1e-9 else { return nil }
            let direction: SIMD2<Double> = (b - a) / length
            let normal = SIMD2<Double>(-direction.y, direction.x)
            bases.append(a + normal * margin)
            directions.append(direction)
        }
        var result: [SIMD2<Double>] = []
        for index in 0..<count {
            // Ecke index = Schnitt der Kante davor mit der Kante index
            let before: Int = (index + count - 1) % count
            let d1: SIMD2<Double> = directions[before]
            let d2: SIMD2<Double> = directions[index]
            let cross: Double = d1.x * d2.y - d1.y * d2.x
            guard abs(cross) > 1e-9 else { return nil }
            let delta: SIMD2<Double> = bases[index] - bases[before]
            let t: Double = (delta.x * d2.y - delta.y * d2.x) / cross
            result.append(bases[before] + d1 * t)
        }
        // Zu weit versetzt: Kanten kehren sich um
        for index in 0..<count {
            let edge: SIMD2<Double> = result[(index + 1) % count] - result[index]
            guard simd_dot(edge, directions[index]) > 1e-6 else { return nil }
        }
        return result
    }

    /// Konvexes Vieleck an einem konvexen Feld abschneiden (beide gegen den Uhrzeigersinn)
    static func clip(_ subject: [SIMD2<Double>], to window: [SIMD2<Double>]) -> [SIMD2<Double>] {
        var output: [SIMD2<Double>] = subject
        let count = window.count
        for index in 0..<count {
            guard output.count >= 3 else { return [] }
            let a: SIMD2<Double> = window[index]
            let b: SIMD2<Double> = window[(index + 1) % count]
            let edge: SIMD2<Double> = b - a
            let input: [SIMD2<Double>] = output
            output = []
            for k in 0..<input.count {
                let current: SIMD2<Double> = input[k]
                let next: SIMD2<Double> = input[(k + 1) % input.count]
                // links der Kante = innen
                let sideCurrent: Double = edge.x * (current.y - a.y) - edge.y * (current.x - a.x)
                let sideNext: Double = edge.x * (next.y - a.y) - edge.y * (next.x - a.x)
                if sideCurrent >= 0 { output.append(current) }
                if (sideCurrent >= 0) != (sideNext >= 0) {
                    let t: Double = sideCurrent / (sideCurrent - sideNext)
                    output.append(current + (next - current) * t)
                }
            }
        }
        // Doppelte Punkte entfernen
        var cleaned: [SIMD2<Double>] = []
        for point in output {
            if let last = cleaned.last, simd_distance(last, point) < 1e-6 { continue }
            cleaned.append(point)
        }
        if cleaned.count > 1, let first = cleaned.first, let last = cleaned.last, simd_distance(first, last) < 1e-6 {
            cleaned.removeLast()
        }
        return cleaned.count >= 3 ? cleaned : []
    }

    /// Das Feld innerhalb des Rahmens
    static func window(_ spec: GrilleSpec) -> GrilleWindow {
        if spec.frame == .circle {
            return GrilleWindow(round: true, halfX: 0, halfY: 0, radius: spec.diameter / 2 - spec.border)
        }
        return GrilleWindow(round: false, halfX: spec.length / 2 - spec.border, halfY: spec.width / 2 - spec.border,
                            radius: max(spec.corner - spec.border, 0))
    }

    /// Alle Öffnungen des Musters in einer neuen Platte (Feld = Rechteck oder Kreis innerhalb des Rahmens).
    /// error = Grund, warum es nicht geht.
    static func cells(_ spec: GrilleSpec) -> (result: GrilleLayoutResult?, error: String?) {
        let field = window(spec)
        let turn: Double = spec.angle * Double.pi / 180
        // Lamellen laufen immer bis an den Rahmen
        let clips: Bool = spec.kind.polygonal && (spec.clipped || spec.kind == .louver)
        let span: Double = 2 * field.extent(along: SIMD2<Double>(cos(turn), sin(turn)))
        return cells(spec, center: .zero, reach: field.reach, span: span, boundary: clips ? field.polygon : []) { cell in
            switch cell {
            case .polygon(let points):
                return points.allSatisfy { field.contains($0) }
            case .circle(let center, let radius):
                return field.contains(center, margin: radius)
            case .slot(let from, let to, let radius):
                return field.contains(from, margin: radius) && field.contains(to, margin: radius)
            }
        }
    }

    /// Build 195: alle Öffnungen des Musters in einer beliebigen ebenen Form – nur ganze Öffnungen, die rundum
    /// margin Abstand zum Rand der Form halten.
    static func cells(_ spec: GrilleSpec, in outline: GrilleOutline, margin: Double) -> (result: GrilleLayoutResult?, error: String?) {
        guard spec.kind != .louver else {
            return (nil, "Lamellen gibt es bisher nur in der neuen Platte – für eine vorhandene Form ein anderes Muster wählen.")
        }
        let middle: SIMD2<Double> = (outline.low + outline.high) / 2
        let reach: Double = simd_distance(outline.low, outline.high) / 2
        return cells(spec, center: middle, reach: reach, span: 2 * reach, boundary: []) { cell in
            outline.fits(cell, margin: margin)
        }
    }

    /// Build 218 (Kai: „dass dann auch halbe Muster eingefügt werden, so dass wir einen gleichmäßigen Randabstand
    /// haben“): Öffnungen, die über den Randabstand hinausragen, aber noch in die Form reichen. Sie werden am
    /// Randabstand abgeschnitten (grillePlate).
    static func edgeCells(_ spec: GrilleSpec, in outline: GrilleOutline, margin: Double) -> [GrilleCell] {
        guard spec.kind != .louver else { return [] }
        let middle: SIMD2<Double> = (outline.low + outline.high) / 2
        let reach: Double = simd_distance(outline.low, outline.high) / 2
        let built = cells(spec, center: middle, reach: reach, span: 2 * reach, boundary: []) { cell in
            guard !outline.fits(cell, margin: margin) else { return false }
            switch cell {
            case .polygon(let points):
                for point in points where outline.contains(point) { return true }
                return false
            case .circle(let center, _):
                return outline.contains(center)
            case .slot(let from, let to, _):
                return outline.contains(from) || outline.contains(to)
            }
        }
        return built.result?.cells ?? []
    }

    /// Kern: Raster, Stege, Auswahl. center = Mitte des Felds, fieldReach = sein größter Abstand davon, span = seine
    /// Ausdehnung in Längsrichtung des Musters (für Lamellen), boundary = Rand zum Anschneiden (leer = nur ganze
    /// Öffnungen), fits = liegt die Öffnung ganz im Feld?
    private static func cells(_ spec: GrilleSpec, center: SIMD2<Double>, reach fieldReach: Double, span: Double,
                              boundary: [SIMD2<Double>], fits: (GrilleCell) -> Bool) -> (result: GrilleLayoutResult?, error: String?) {
        let a: Double = spec.opening
        let w: Double = spec.web
        let pitch: Double = a + w
        let stretch: Double = spec.kind.stretches ? min(max(spec.stretch, 1), 6) : 1
        let turn: Double = spec.angle * Double.pi / 180
        let axisU = SIMD2<Double>(cos(turn), sin(turn))
        let axisV = SIMD2<Double>(-sin(turn), cos(turn))
        let root3: Double = 3.0.squareRoot()

        // Raster: Schritt in u und v, jede zweite Reihe um einen halben Schritt versetzt?, Zellen je Rasterpunkt
        var stepU: Double = pitch
        var stepV: Double = pitch
        var staggered = false
        var shiftU: Double = 0
        var tiles: [[SIMD2<Double>]] = []
        var slotHalf: Double = 0
        switch spec.kind {
        case .honeycomb:
            // Sechsecke mit senkrechten Flanken: Schlüsselweite in u = pitch
            stepU = pitch * stretch
            stepV = pitch * root3 / 2
            staggered = true
            let radius: Double = pitch / root3
            var hexagon: [SIMD2<Double>] = []
            for index in 0..<6 {
                let angle: Double = Double.pi / 6 + Double.pi / 3 * Double(index)
                hexagon.append(SIMD2<Double>(radius * cos(angle) * stretch, radius * sin(angle)))
            }
            tiles = [hexagon]
        case .square, .brick:
            stepU = pitch * stretch
            stepV = pitch
            staggered = spec.kind == .brick
            let hx: Double = stepU / 2, hy: Double = stepV / 2
            tiles = [[SIMD2<Double>(-hx, -hy), SIMD2<Double>(hx, -hy), SIMD2<Double>(hx, hy), SIMD2<Double>(-hx, hy)]]
        case .diamond:
            // Auf der Spitze stehendes Quadrat mit Kante pitch, in u gestreckt
            let diagonal: Double = pitch * 2.0.squareRoot()
            stepU = diagonal * stretch
            stepV = diagonal / 2
            staggered = true
            let hx: Double = stepU / 2, hy: Double = diagonal / 2
            tiles = [[SIMD2<Double>(hx, 0), SIMD2<Double>(0, hy), SIMD2<Double>(-hx, 0), SIMD2<Double>(0, -hy)]]
        case .triangle:
            // Seite der Zelle so, dass die Öffnung nach dem Versatz die gewünschte Seitenlänge hat
            let side: Double = a + w * root3
            let high: Double = side * root3 / 2
            stepU = side * stretch
            stepV = high
            staggered = true
            let s: Double = stepU
            let lift: Double = high / 3
            tiles = [[SIMD2<Double>(-s / 2, -lift), SIMD2<Double>(s / 2, -lift), SIMD2<Double>(0, high - lift)],
                     [SIMD2<Double>(s / 2, -lift), SIMD2<Double>(s, high - lift), SIMD2<Double>(0, high - lift)]]
        case .roundStaggered:
            stepU = pitch
            stepV = pitch * root3 / 2
            staggered = true
        case .roundStraight:
            stepU = pitch
            stepV = pitch
        case .slot:
            let long: Double = a * max(stretch, 1.5)
            slotHalf = (long - a) / 2
            stepU = long + w
            stepV = pitch
            staggered = true
        case .louver:
            // Schlitze quer über das Feld; ab 60 mm Länge teilen Querstege sie gleichmäßig
            let parts: Int = max(1, Int((span / 60).rounded(.up)))
            stepU = span / Double(parts)
            stepV = pitch
            if parts % 2 == 0 { shiftU = stepU / 2 }
            let hx: Double = stepU / 2, hy: Double = stepV / 2
            tiles = [[SIMD2<Double>(-hx, -hy), SIMD2<Double>(hx, -hy), SIMD2<Double>(hx, hy), SIMD2<Double>(-hx, hy)]]
        }
        guard stepU > 0.2, stepV > 0.2 else { return (nil, "Öffnung und Steg sind zu klein.") }

        // Zellen um den halben Steg nach innen versetzen
        var shapes: [[SIMD2<Double>]] = []
        for tile in tiles {
            guard let shrunk = inset(tile, by: w / 2) else {
                return (nil, "Der Steg ist für diese Öffnung zu breit – es bleibt keine Öffnung übrig.")
            }
            shapes.append(shrunk)
        }
        let fullArea: Double = shapes.first.map { area($0) } ?? 0

        let reach: Double = fieldReach + max(stepU, stepV) * 1.5
        let rangeU: Int = Int((reach / stepU).rounded(.up)) + 1
        let rangeV: Int = Int((reach / stepV).rounded(.up))
        guard (2 * rangeU + 1) * (2 * rangeV + 1) <= 60000 else {
            return (nil, "Zu viele Öffnungen – Öffnung oder Steg größer wählen.")
        }
        func place(_ point: SIMD2<Double>, _ u: Double, _ v: Double) -> SIMD2<Double> {
            center + axisU * (u + point.x) + axisV * (v + point.y)
        }
        var cells: [GrilleCell] = []
        var cut = 0
        var open: Double = 0
        for row in -rangeV...rangeV {
            let v: Double = Double(row) * stepV
            let offset: Double = staggered && row % 2 != 0 ? stepU / 2 : 0
            for column in -rangeU...rangeU {
                let u: Double = Double(column) * stepU + offset + shiftU
                switch spec.kind {
                case .roundStaggered, .roundStraight:
                    let cell = GrilleCell.circle(center: place(.zero, u, v), radius: a / 2)
                    guard fits(cell) else { continue }
                    cells.append(cell)
                    open += cell.area
                case .slot:
                    let from: SIMD2<Double> = place(SIMD2<Double>(-slotHalf, 0), u, v)
                    let to: SIMD2<Double> = place(SIMD2<Double>(slotHalf, 0), u, v)
                    let cell = GrilleCell.slot(from: from, to: to, radius: a / 2)
                    guard fits(cell) else { continue }
                    cells.append(cell)
                    open += cell.area
                case .honeycomb, .diamond, .triangle, .square, .brick, .louver:
                    for shape in shapes {
                        let placed: [SIMD2<Double>] = shape.map { place($0, u, v) }
                        if fits(.polygon(placed)) {
                            cells.append(.polygon(placed))
                            open += area(placed)
                            continue
                        }
                        guard !boundary.isEmpty else { continue }
                        let clipped: [SIMD2<Double>] = clip(placed, to: boundary)
                        guard clipped.count >= 3 else { continue }
                        // Reste, die zu klein oder zu schmal zum Drucken sind, entfallen
                        let rest: Double = area(clipped)
                        guard rest >= max(0.2 * fullArea, 1.5), rest / perimeter(clipped) >= 0.3 else { continue }
                        cells.append(.polygon(clipped))
                        cut += 1
                        open += rest
                    }
                }
                guard cells.count <= GrilleSpec.limit else {
                    return (nil, "Mehr als \(GrilleSpec.limit) Öffnungen – Öffnung oder Steg größer wählen.")
                }
            }
        }
        guard !cells.isEmpty else {
            return (nil, "In dieses Feld passt keine Öffnung – Öffnung kleiner oder die Platte größer wählen.")
        }
        return (GrilleLayoutResult(cells: cells, cut: cut, open: open), nil)
    }

    // MARK: Konturen für den Kernel

    private static func append(_ code: inout [NSNumber], _ kind: Int, _ points: [SIMD2<Double>], _ origin: GrilleAxes) {
        code.append(NSNumber(value: kind))
        for point in points {
            let world: SIMD3<Double> = origin.world(point)
            code.append(NSNumber(value: world.x))
            code.append(NSNumber(value: world.y))
            code.append(NSNumber(value: world.z))
        }
    }

    /// Kontur einer Öffnung in der waagerechten Ebene durch origin
    static func wire(_ cell: GrilleCell, origin: SIMD3<Double>, rounding: Double) -> [NSNumber] {
        wire(cell, axes: GrilleAxes(origin: origin, u: SIMD3<Double>(1, 0, 0), v: SIMD3<Double>(0, 1, 0)), rounding: rounding)
    }

    /// Kontur einer Öffnung als Profil (Strecken, Bögen bzw. Vollkreis) in der Ebene axes. rounding rundet die Ecken
    /// eines Vielecks.
    static func wire(_ cell: GrilleCell, axes origin: GrilleAxes, rounding: Double) -> [NSNumber] {
        var code: [NSNumber] = []
        switch cell {
        case .circle(let center, let radius):
            let middle: SIMD3<Double> = origin.world(center)
            let normal: SIMD3<Double> = origin.normal
            code = [NSNumber(value: 3), NSNumber(value: middle.x), NSNumber(value: middle.y), NSNumber(value: middle.z),
                    NSNumber(value: normal.x), NSNumber(value: normal.y), NSNumber(value: normal.z),
                    NSNumber(value: radius)]
        case .slot(let from, let to, let radius):
            let length: Double = simd_distance(from, to)
            guard length > 1e-6 else {
                return wire(.circle(center: from, radius: radius), axes: origin, rounding: 0)
            }
            let along: SIMD2<Double> = (to - from) / length
            let side = SIMD2<Double>(-along.y, along.x)
            // gegen den Uhrzeigersinn: untere Seite hin, Bogen um „to“, obere Seite zurück, Bogen um „from“
            append(&code, 0, [from - side * radius, to - side * radius], origin)
            append(&code, 1, [to - side * radius, to + along * radius, to + side * radius], origin)
            append(&code, 0, [to + side * radius, from + side * radius], origin)
            append(&code, 1, [from + side * radius, from - along * radius, from - side * radius], origin)
        case .polygon(let points):
            let count = points.count
            // Je Ecke: Anfang und Ende des Eckbogens (ohne Rundung beide = Ecke) und ein Punkt auf dem Bogen
            var starts: [SIMD2<Double>] = []
            var ends: [SIMD2<Double>] = []
            var middles: [SIMD2<Double>?] = []
            for index in 0..<count {
                let corner: SIMD2<Double> = points[index]
                let before: SIMD2<Double> = points[(index + count - 1) % count]
                let after: SIMD2<Double> = points[(index + 1) % count]
                let lengthIn: Double = simd_distance(before, corner)
                let lengthOut: Double = simd_distance(corner, after)
                var start: SIMD2<Double> = corner
                var end: SIMD2<Double> = corner
                var middle: SIMD2<Double>?
                if rounding > 0.05, lengthIn > 1e-6, lengthOut > 1e-6 {
                    let directionIn: SIMD2<Double> = (corner - before) / lengthIn
                    let directionOut: SIMD2<Double> = (after - corner) / lengthOut
                    let cosine: Double = min(max(simd_dot(directionIn, directionOut), -1), 1)
                    // Richtungsänderung an der Ecke; fast gerade Stellen (angeschnittener Kreisrand) bleiben, wie sie sind
                    let bend: Double = acos(cosine)
                    if bend > 0.14, bend < Double.pi - 0.05 {
                        let tangent: Double = tan(bend / 2)
                        let radius: Double = min(rounding, 0.45 * min(lengthIn, lengthOut) / tangent)
                        if radius > 0.05 {
                            let reach: Double = radius * tangent
                            start = corner - directionIn * reach
                            end = corner + directionOut * reach
                            let bisector: SIMD2<Double> = simd_normalize(directionOut - directionIn)
                            let center: SIMD2<Double> = corner + bisector * (radius / cos(bend / 2))
                            middle = center - bisector * radius
                        }
                    }
                }
                starts.append(start)
                ends.append(end)
                middles.append(middle)
            }
            for index in 0..<count {
                if let middle = middles[index] {
                    append(&code, 1, [starts[index], middle, ends[index]], origin)
                }
                let next: Int = (index + 1) % count
                if simd_distance(ends[index], starts[next]) > 1e-7 {
                    append(&code, 0, [ends[index], starts[next]], origin)
                }
            }
        }
        return code
    }
}

extension ModelStore {
    /// Gitterplatte rechnen: Außenkontur plus alle Öffnungen als ein Profil, einmal extrudiert.
    func grilleShape(_ spec: GrilleSpec, at origin: SIMD3<Double>) -> (shape: PCKShape?, layout: GrilleLayoutResult?, error: String?) {
        let failed = "Die Platte ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.thickness >= 0.4, spec.thickness <= 50 else { return (nil, nil, "Dicke zwischen 0,4 und 50 mm wählen.") }
        guard spec.border >= 0.8 else { return (nil, nil, "Der Rahmen muss mindestens 0,8 mm breit sein.") }
        guard spec.opening >= 1 else { return (nil, nil, "Die Öffnung muss mindestens 1 mm groß sein.") }
        guard spec.web >= 0.4 else { return (nil, nil, "Der Steg muss mindestens 0,4 mm breit sein.") }
        let outer: [NSNumber]
        if spec.frame == .circle {
            guard spec.diameter >= 10 else { return (nil, nil, "Der Durchmesser muss mindestens 10 mm sein.") }
            guard spec.diameter / 2 - spec.border >= spec.opening / 2 + 1 else {
                return (nil, nil, "Der Rahmen lässt kein Feld für das Muster – Rahmen schmaler oder Platte größer wählen.")
            }
            outer = [NSNumber(value: 3), NSNumber(value: origin.x), NSNumber(value: origin.y), NSNumber(value: origin.z),
                     NSNumber(value: 0), NSNumber(value: 0), NSNumber(value: 1), NSNumber(value: spec.diameter / 2)]
        } else {
            guard spec.length >= 10, spec.width >= 10 else { return (nil, nil, "Länge und Breite müssen mindestens 10 mm sein.") }
            guard spec.corner >= 0, spec.corner <= min(spec.length, spec.width) / 2 - 0.5 else {
                return (nil, nil, "Der Eckenradius ist zu groß für diese Platte.")
            }
            guard min(spec.length, spec.width) / 2 - spec.border >= spec.opening / 2 + 1 else {
                return (nil, nil, "Der Rahmen lässt kein Feld für das Muster – Rahmen schmaler oder Platte größer wählen.")
            }
            outer = BoxProfile.roundedRect(center: origin, sizeX: spec.length, sizeY: spec.width, radius: spec.corner)
        }
        let built = GrilleLayout.cells(spec)
        guard let layout = built.result else { return (nil, nil, built.error ?? failed) }
        var wires: [[NSNumber]] = [outer]
        let rounding: Double = spec.kind.polygonal ? spec.rounding : 0
        for cell in layout.cells {
            let code = GrilleLayout.wire(cell, origin: origin, rounding: rounding)
            if !code.isEmpty { wires.append(code) }
        }
        guard let plate = PCKShape.prism(profileWires: wires, direction: SIMD3<Double>(0, 0, spec.thickness)),
              plate.volume > 1e-6 else { return (nil, nil, failed) }
        return (plate, layout, nil)
    }
}

// MARK: - Build 195: Muster in eine vorhandene Form oder Fläche

extension ModelStore {
    /// Muster in eine geschlossene Skizzenform legen (Kai: „wenn ich diesen Kreis dann ausgewählt habe, möchte ich
    /// sagen können: da möchte ich eine Wabenstruktur drin haben“). Die Form wird zur Platte, das Muster hält rundum
    /// spec.border Abstand zu ihrem Rand. area = Fläche der Form.
    func grillePlate(in ref: RegionRef, spec: GrilleSpec) -> (shape: PCKShape?, layout: GrilleLayoutResult?, area: Double, error: String?) {
        let failed = "Die Platte ließ sich so nicht rechnen – Maße etwas ändern."
        guard sketches.indices.contains(ref.sketch), sketches[ref.sketch].regions.indices.contains(ref.region) else {
            return (nil, nil, 0, "Die gewählte Skizzenform gibt es nicht mehr – bitte neu antippen.")
        }
        guard spec.thickness >= 0.4, spec.thickness <= 50 else { return (nil, nil, 0, "Dicke zwischen 0,4 und 50 mm wählen.") }
        guard spec.border >= 0.8 else { return (nil, nil, 0, "Der Abstand zum Rand muss mindestens 0,8 mm sein.") }
        guard spec.opening >= 1 else { return (nil, nil, 0, "Die Öffnung muss mindestens 1 mm groß sein.") }
        guard spec.web >= 0.4 else { return (nil, nil, 0, "Der Steg muss mindestens 0,4 mm breit sein.") }
        let sketch = sketches[ref.sketch]
        let region = sketch.regions[ref.region]
        let plane = sketch.plane
        var outline = GrilleOutline()
        outline.outer = region.polygon
        outline.holes = region.holes.map { $0.polygon }
        for loop in [outline.outer] + outline.holes {
            for index in 0..<loop.count {
                outline.segments.append((a: loop[index], b: loop[(index + 1) % loop.count]))
            }
        }
        outline.measure()
        guard outline.outer.count >= 3 else { return (nil, nil, 0, "Die Skizzenform ist nicht geschlossen.") }
        let built = GrilleLayout.cells(spec, in: outline, margin: spec.border)
        guard let layout = built.result else { return (nil, nil, 0, built.error ?? failed) }
        let axes = GrilleAxes(origin: plane.origin, u: plane.u, v: plane.v)
        var wires: [[NSNumber]] = profileWires(region, plane: plane)
        let rounding: Double = spec.kind.polygonal ? spec.rounding : 0
        for cell in layout.cells {
            let code = GrilleLayout.wire(cell, axes: axes, rounding: rounding)
            if !code.isEmpty { wires.append(code) }
        }
        guard let plate = PCKShape.prism(profileWires: wires, direction: plane.normal * spec.thickness),
              plate.volume > 1e-6 else { return (nil, nil, 0, failed) }
        guard spec.clipped else { return (plate, layout, outline.area, nil) }
        // Build 218: Öffnungen am Rand anschneiden. Sie werden als Prismen gebaut, um ein Band der Breite des
        // Randabstands entlang des Umrisses gekürzt und dann aus der Platte geschnitten – so bleibt rundum genau
        // der Randabstand stehen. Gelingt ein Schritt nicht, bleibt die Platte mit den ganzen Öffnungen.
        let edge: [GrilleCell] = GrilleLayout.edgeCells(spec, in: outline, margin: spec.border)
        guard !edge.isEmpty, edge.count <= 500 else { return (plate, layout, outline.area, nil) }
        let normal: SIMD3<Double> = plane.normal
        let lowAxes = GrilleAxes(origin: plane.origin - normal * 1, u: plane.u, v: plane.v)
        var tools: [PCKShape] = []
        for cell in edge {
            let code = GrilleLayout.wire(cell, axes: lowAxes, rounding: rounding)
            if !code.isEmpty, let prism = PCKShape.prism(profileWires: [code], direction: normal * (spec.thickness + 2)) {
                tools.append(prism)
            }
        }
        guard !tools.isEmpty,
              let band = PCKShape.thinPrism(profileWires: profileWires(region, plane: plane, offset: -2),
                                            planeOrigin: plane.origin - normal * 2, planeNormal: normal,
                                            thickness: spec.border, side: 1, direction: normal * (spec.thickness + 4)),
              let all = PCKShape.compound(tools),
              let inside = all.cutting(band, fuzzy: 0), inside.volume > 1e-6,
              let trimmed = plate.cutting(inside, fuzzy: 0),
              trimmed.volume > 1e-6, trimmed.volume < plate.volume else { return (plate, layout, outline.area, nil) }
        var result: GrilleLayoutResult = layout
        result.cut = tools.count
        result.cells += edge
        result.open += (plate.volume - trimmed.volume) / spec.thickness
        return (trimmed, result, outline.area, nil)
    }

    /// Build 223 (Kai: „nur als Skizzenvorschau … so dass ich die Auswahl schneller treffen kann“): das Muster in einer
    /// Skizzenform nur als Linien – kein Körper, kein Schnitt, deshalb sofort da. Öffnungen am Rand sind ganz
    /// gezeichnet; abgeschnitten werden sie erst beim Bauen der Platte.
    func grilleLines(in ref: RegionRef, spec: GrilleSpec) -> (lines: [[SIMD3<Float>]], layout: GrilleLayoutResult?, area: Double, error: String?) {
        guard sketches.indices.contains(ref.sketch), sketches[ref.sketch].regions.indices.contains(ref.region) else {
            return ([], nil, 0, "Die gewählte Skizzenform gibt es nicht mehr – bitte neu antippen.")
        }
        guard spec.border >= 0.8 else { return ([], nil, 0, "Der Abstand zum Rand muss mindestens 0,8 mm sein.") }
        guard spec.opening >= 1 else { return ([], nil, 0, "Die Öffnung muss mindestens 1 mm groß sein.") }
        guard spec.web >= 0.4 else { return ([], nil, 0, "Der Steg muss mindestens 0,4 mm breit sein.") }
        let sketch = sketches[ref.sketch]
        let region = sketch.regions[ref.region]
        let plane = sketch.plane
        var outline = GrilleOutline()
        outline.outer = region.polygon
        outline.holes = region.holes.map { $0.polygon }
        for loop in [outline.outer] + outline.holes {
            for index in 0..<loop.count {
                outline.segments.append((a: loop[index], b: loop[(index + 1) % loop.count]))
            }
        }
        outline.measure()
        guard outline.outer.count >= 3 else { return ([], nil, 0, "Die Skizzenform ist nicht geschlossen.") }
        let built = GrilleLayout.cells(spec, in: outline, margin: spec.border)
        guard var layout = built.result else { return ([], nil, 0, built.error ?? "Maße ungültig.") }
        var cells: [GrilleCell] = layout.cells
        if spec.clipped {
            let edge: [GrilleCell] = GrilleLayout.edgeCells(spec, in: outline, margin: spec.border)
            cells += edge
            layout.cut = edge.count
            layout.cells = cells
        }
        // Knapp über der Skizzenebene, damit die Linien nicht in der Fläche flimmern
        let lift: SIMD3<Double> = plane.normal * 0.05
        func lifted(_ point: SIMD2<Double>) -> SIMD3<Float> { SIMD3<Float>(plane.world(point) + lift) }
        var lines: [[SIMD3<Float>]] = []
        for cell in cells {
            var points: [SIMD2<Double>] = []
            switch cell {
            case .polygon(let corners):
                points = corners
            case .circle(let center, let radius):
                for index in 0..<20 {
                    let turn: Double = 2 * Double.pi * Double(index) / 20
                    points.append(center + SIMD2<Double>(cos(turn), sin(turn)) * radius)
                }
            case .slot(let from, let to, let radius):
                let length: Double = simd_distance(from, to)
                let along: SIMD2<Double> = length > 1e-9 ? (to - from) / length : SIMD2<Double>(1, 0)
                let base: Double = atan2(along.y, along.x)
                for index in 0...8 {
                    let turn: Double = base - Double.pi / 2 + Double.pi * Double(index) / 8
                    points.append(to + SIMD2<Double>(cos(turn), sin(turn)) * radius)
                }
                for index in 0...8 {
                    let turn: Double = base + Double.pi / 2 + Double.pi * Double(index) / 8
                    points.append(from + SIMD2<Double>(cos(turn), sin(turn)) * radius)
                }
            }
            guard points.count >= 3, let first = points.first else { continue }
            lines.append((points + [first]).map(lifted))
        }
        return (lines, layout, outline.area, nil)
    }

    /// Muster in eine ebene Fläche eines Körpers schneiden (Kai: „Ja, ich möchte die auch schneiden können“).
    /// depth = Tiefe ab der Fläche, 0 = durch den ganzen Körper. Liefert den geänderten Körper.
    func grilleCut(_ face: FaceRef, spec: GrilleSpec, depth: Double) -> (shape: PCKShape?, layout: GrilleLayoutResult?, area: Double, error: String?) {
        let failed = "Das Muster ließ sich nicht in den Körper schneiden – Öffnung, Steg oder Abstand etwas ändern."
        guard bodies.indices.contains(face.body) else {
            return (nil, nil, 0, "Den gewählten Körper gibt es nicht mehr – Fläche neu antippen.")
        }
        guard spec.border >= 0.8 else { return (nil, nil, 0, "Der Abstand zum Rand muss mindestens 0,8 mm sein.") }
        guard spec.opening >= 1 else { return (nil, nil, 0, "Die Öffnung muss mindestens 1 mm groß sein.") }
        guard spec.web >= 0.4 else { return (nil, nil, 0, "Der Steg muss mindestens 0,4 mm breit sein.") }
        let shape: PCKShape = bodies[face.body].shape
        guard let numbers = shape.plane(ofFace: face.face)?.map(\.doubleValue), numbers.count == 6 else {
            return (nil, nil, 0, "Das Muster braucht eine ebene Fläche.")
        }
        let point = SIMD3<Double>(numbers[0], numbers[1], numbers[2])
        let normal: SIMD3<Double> = simd_normalize(SIMD3<Double>(numbers[3], numbers[4], numbers[5]))
        let plane = SketchPlane(point: point, normal: normal, isOnFace: true)
        let axes = GrilleAxes(origin: plane.origin, u: plane.u, v: plane.v)

        // Form der Fläche aus dem Netz des Körpers: ihre Dreiecke, und als Rand alle Dreieckskanten, die nur
        // einmal vorkommen
        let faceMesh = Mesh(shape.triangulate(deflection: 0.05), body: face.body)
        var outline = GrilleOutline()
        var uses: [SIMD4<Int32>: Int] = [:]
        var ends: [SIMD4<Int32>: (a: SIMD2<Double>, b: SIMD2<Double>)] = [:]
        func key(_ p: SIMD2<Double>, _ q: SIMD2<Double>) -> SIMD4<Int32> {
            let px = Int32((p.x * 1000).rounded()), py = Int32((p.y * 1000).rounded())
            let qx = Int32((q.x * 1000).rounded()), qy = Int32((q.y * 1000).rounded())
            let swapped: Bool = px > qx || (px == qx && py > qy)
            return swapped ? SIMD4<Int32>(qx, qy, px, py) : SIMD4<Int32>(px, py, qx, qy)
        }
        let triangleCount: Int = min(faceMesh.triangleCount, faceMesh.triangleFaces.count)
        for triangle in 0..<triangleCount where faceMesh.triangleFaces[triangle].face == face.face {
            var corners: [SIMD2<Double>] = []
            for offset in 0..<3 {
                let index = Int(faceMesh.indices[triangle * 3 + offset])
                guard faceMesh.vertices.indices.contains(index) else { break }
                let position: SIMD3<Float> = faceMesh.vertices[index].position
                let local: SIMD2<Double> = axes.local(SIMD3<Double>(Double(position.x), Double(position.y), Double(position.z)))
                // Nur endliche Punkte in vernünftiger Entfernung (die Kanten werden auf 1/1000 mm gerastert)
                guard local.x.isFinite, local.y.isFinite, abs(local.x) < 1e6, abs(local.y) < 1e6 else { break }
                corners.append(local)
            }
            guard corners.count == 3 else { continue }
            outline.triangles += corners
            for offset in 0..<3 {
                let a: SIMD2<Double> = corners[offset]
                let b: SIMD2<Double> = corners[(offset + 1) % 3]
                let id = key(a, b)
                uses[id, default: 0] += 1
                ends[id] = (a: a, b: b)
            }
        }
        for (id, count) in uses where count == 1 {
            if let segment = ends[id] { outline.segments.append(segment) }
        }
        outline.measure()
        guard outline.triangles.count >= 3, outline.segments.count >= 3 else {
            return (nil, nil, 0, "Die Fläche ließ sich nicht auswerten – eine andere ebene Fläche antippen.")
        }
        let built = GrilleLayout.cells(spec, in: outline, margin: spec.border)
        guard let layout = built.result else { return (nil, nil, 0, built.error ?? failed) }
        guard layout.cells.count <= 300 else {
            return (nil, nil, 0, "In eine Körperfläche schneidet der Generator höchstens 300 Öffnungen, hier wären es "
                + "\(layout.cells.count) – Öffnung oder Steg größer wählen.")
        }
        // Tiefe: ein Maß, oder durch den ganzen Körper (der liegt hinter der Fläche)
        var reach: Double = depth
        if depth <= 0 {
            guard let box = shape.boundingBox?.map(\.doubleValue), box.count == 6 else { return (nil, nil, 0, failed) }
            var deepest: Double = 0
            for x in [box[0], box[3]] {
                for y in [box[1], box[4]] {
                    for z in [box[2], box[5]] {
                        deepest = min(deepest, simd_dot(SIMD3<Double>(x, y, z) - point, normal))
                    }
                }
            }
            reach = -deepest + 1
        }
        guard reach > 0.05 else { return (nil, nil, 0, "Die Tiefe muss größer als 0 sein.") }
        // Die Werkzeuge beginnen 0,5 mm vor der Fläche, damit keine Fläche auf ihr liegt
        let start = GrilleAxes(origin: axes.origin + normal * 0.5, u: axes.u, v: axes.v)
        let direction: SIMD3<Double> = normal * -(reach + 0.5)
        let rounding: Double = spec.kind.polygonal ? spec.rounding : 0
        var tools: [PCKShape] = []
        for cell in layout.cells {
            let code = GrilleLayout.wire(cell, axes: start, rounding: rounding)
            guard !code.isEmpty, let tool = PCKShape.prism(profileWires: [code], direction: direction) else {
                return (nil, nil, 0, failed)
            }
            tools.append(tool)
        }
        guard let tool = tools.count == 1 ? tools[0] : PCKShape.compound(tools),
              let cut = shape.cutting(tool, fuzzy: 0),
              let checked = cut.validatedSolid() else { return (nil, nil, 0, failed) }
        guard spec.clipped else { return (checked, layout, outline.area, nil) }
        // Build 224 (Kai: „dass dann auch halbe Muster eingefügt werden, so dass wir einen gleichmäßigen Randabstand
        // haben“ – jetzt auch beim Schneiden in eine Körperfläche): die Öffnungen am Rand werden auf den Bereich der
        // Fläche innerhalb des Randabstands gekürzt und in einem zweiten Schnitt herausgenommen. Der Bereich ist die
        // Säule über der Fläche ohne ein Band der Breite des Randabstands entlang ihres Rands – so schneidet nichts
        // neben der Fläche in den Körper. Gelingt ein Schritt nicht, bleibt es bei den ganzen Öffnungen.
        let edge: [GrilleCell] = GrilleLayout.edgeCells(spec, in: outline, margin: spec.border)
        guard !edge.isEmpty, edge.count <= 300, let borders = outline.rings() else {
            return (checked, layout, outline.area, nil)
        }
        func ringWire(_ points: [SIMD2<Double>], _ frame: GrilleAxes) -> [NSNumber] {
            var code: [NSNumber] = []
            for index in 0..<points.count {
                let a: SIMD3<Double> = frame.world(points[index])
                let b: SIMD3<Double> = frame.world(points[(index + 1) % points.count])
                code.append(NSNumber(value: 0))
                for value in [a.x, a.y, a.z, b.x, b.y, b.z] { code.append(NSNumber(value: value)) }
            }
            return code
        }
        var edgeTools: [PCKShape] = []
        for cell in edge {
            let code = GrilleLayout.wire(cell, axes: start, rounding: rounding)
            if !code.isEmpty, let prism = PCKShape.prism(profileWires: [code], direction: direction) {
                edgeTools.append(prism)
            }
        }
        // Säule und Band beginnen unter dem tiefsten Punkt der Werkzeuge und enden über ihnen
        let columnAxes = GrilleAxes(origin: axes.origin - normal * (reach + 1), u: axes.u, v: axes.v)
        let bandAxes = GrilleAxes(origin: axes.origin - normal * (reach + 2.5), u: axes.u, v: axes.v)
        let columnWires: [[NSNumber]] = borders.map { ringWire($0, columnAxes) }
        let bandWires: [[NSNumber]] = borders.map { ringWire($0, bandAxes) }
        guard !edgeTools.isEmpty,
              let column = PCKShape.prism(profileWires: columnWires, direction: normal * (reach + 2.5)),
              let band = PCKShape.thinPrism(profileWires: bandWires, planeOrigin: bandAxes.origin, planeNormal: normal,
                                            thickness: spec.border, side: 1, direction: normal * (reach + 5)),
              let allowed = column.cutting(band, fuzzy: 0), allowed.volume > 1e-6,
              let all = PCKShape.compound(edgeTools),
              let inside = all.intersecting(allowed), inside.volume > 1e-6,
              let trimmed = checked.cutting(inside, fuzzy: 0),
              trimmed.volume > 1e-6, trimmed.volume < checked.volume,
              let solid = trimmed.validatedSolid() else { return (checked, layout, outline.area, nil) }
        var result: GrilleLayoutResult = layout
        result.cut = edgeTools.count
        result.cells += edge
        result.open += inside.volume / (reach + 0.5)
        return (solid, result, outline.area, nil)
    }
}
