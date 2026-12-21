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

    /// Alle Öffnungen des Musters im Feld. error = Grund, warum es nicht geht.
    static func cells(_ spec: GrilleSpec) -> (result: GrilleLayoutResult?, error: String?) {
        let field = window(spec)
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
            let span: Double = 2 * field.extent(along: axisU)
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

        let reach: Double = field.reach + max(stepU, stepV) * 1.5
        let rangeU: Int = Int((reach / stepU).rounded(.up)) + 1
        let rangeV: Int = Int((reach / stepV).rounded(.up))
        guard (2 * rangeU + 1) * (2 * rangeV + 1) <= 60000 else {
            return (nil, "Zu viele Öffnungen – Öffnung oder Steg größer wählen.")
        }
        // Lamellen laufen immer bis an den Rahmen
        let clips: Bool = spec.kind.polygonal && (spec.clipped || spec.kind == .louver)
        let boundary: [SIMD2<Double>] = clips ? field.polygon : []
        func place(_ point: SIMD2<Double>, _ u: Double, _ v: Double) -> SIMD2<Double> {
            axisU * (u + point.x) + axisV * (v + point.y)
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
                    let center: SIMD2<Double> = place(.zero, u, v)
                    guard field.contains(center, margin: a / 2) else { continue }
                    let cell = GrilleCell.circle(center: center, radius: a / 2)
                    cells.append(cell)
                    open += cell.area
                case .slot:
                    let from: SIMD2<Double> = place(SIMD2<Double>(-slotHalf, 0), u, v)
                    let to: SIMD2<Double> = place(SIMD2<Double>(slotHalf, 0), u, v)
                    guard field.contains(from, margin: a / 2), field.contains(to, margin: a / 2) else { continue }
                    let cell = GrilleCell.slot(from: from, to: to, radius: a / 2)
                    cells.append(cell)
                    open += cell.area
                case .honeycomb, .diamond, .triangle, .square, .brick, .louver:
                    for shape in shapes {
                        let placed: [SIMD2<Double>] = shape.map { place($0, u, v) }
                        // Grobe Prüfung: liegt die Zelle überhaupt in der Nähe des Felds?
                        var inside = 0
                        for point in placed where field.contains(point) { inside += 1 }
                        if inside == placed.count {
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

    private static func append(_ code: inout [NSNumber], _ kind: Int, _ points: [SIMD2<Double>], _ origin: SIMD3<Double>) {
        code.append(NSNumber(value: kind))
        for point in points {
            code.append(NSNumber(value: origin.x + point.x))
            code.append(NSNumber(value: origin.y + point.y))
            code.append(NSNumber(value: origin.z))
        }
    }

    /// Kontur einer Öffnung als Profil (Strecken, Bögen bzw. Vollkreis). rounding rundet die Ecken eines Vielecks.
    static func wire(_ cell: GrilleCell, origin: SIMD3<Double>, rounding: Double) -> [NSNumber] {
        var code: [NSNumber] = []
        switch cell {
        case .circle(let center, let radius):
            code = [NSNumber(value: 3), NSNumber(value: origin.x + center.x), NSNumber(value: origin.y + center.y),
                    NSNumber(value: origin.z), NSNumber(value: 0), NSNumber(value: 0), NSNumber(value: 1),
                    NSNumber(value: radius)]
        case .slot(let from, let to, let radius):
            let length: Double = simd_distance(from, to)
            guard length > 1e-6 else {
                return wire(.circle(center: from, radius: radius), origin: origin, rounding: 0)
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
