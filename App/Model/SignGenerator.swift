import Foundation
import simd

// Build 208 (Kai: Generatoren nacheinander – hier Schilder mit Text): Namens-, Tür- und Typenschilder.
//
// Die Platte ist ein Profil mit den Befestigungslöchern, einmal extrudiert. Die Schrift kommt aus den
// Buchstabenumrissen des Text-Werkzeugs (SketchText.localGlyphs): jede Buchstabenfläche wird ein Prisma.
// Erhaben: die Schrift steht als eigener Körper auf der Platte (für einen Farbwechsel getrennt, ohne Vereinigung).
// Vertieft: alle Buchstaben in EINEM Schnitt aus der Platte. Bündig: vertieft, dazu die Schrift als Einlage in
// zweiter Farbe. Ausgeschnitten: die Buchstaben sind Löcher im Profil – ganz ohne Schnitt.
// Lage: Schild liegt flach, Mitte im Ursprung, Schrift nach oben.

enum SignStyle: String, CaseIterable, Identifiable {
    case raised = "Erhaben"
    case engraved = "Vertieft"
    case inlay = "Bündig"
    case cut = "Ausgeschnitten"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .raised: return "Erhaben: die Schrift steht auf der Platte. Für zwei Farben nach der Platte das Filament wechseln."
        case .engraved: return "Vertieft: die Schrift ist in die Platte eingelassen – robust, nichts kann abbrechen."
        case .inlay: return "Bündig: die Schrift liegt als zweiter Körper in der Platte, die Oberfläche ist glatt. Für Drucker mit zwei Farben."
        case .cut: return "Ausgeschnitten: die Buchstaben gehen ganz durch, wie bei einer Schablone."
        }
    }
}

enum SignShape: String, CaseIterable, Identifiable {
    case rounded = "Abgerundet"
    case pill = "Pille"
    case hexagon = "Sechseck"

    var id: Self { self }
}

/// Maße und Wahl des Schilder-Generators
struct SignSpec: Equatable {
    /// Zeilen des Texts (leere Zeilen sind schon entfernt)
    var lines: [String] = ["PencilCAD"]
    var width: Double = 76
    var height: Double = 25
    /// Dicke der Platte
    var plate: Double = 2
    var corner: Double = 3
    var shape: SignShape = .rounded
    var style: SignStyle = .raised
    /// Höhe der erhabenen Schrift bzw. Tiefe der vertieften
    var relief: Double = 0.6
    var fontName = "Helvetica-Bold"
    /// Schrift so groß wie möglich einpassen
    var fit = true
    /// Höhe der Großbuchstaben, wenn nicht eingepasst wird
    var capHeight: Double = 8
    /// Rand zwischen Schrift und Kante
    var margin: Double = 3
    var frame = false
    var frameWidth: Double = 1.5
    /// Befestigungslöcher: 0, 1, 2 oder 4
    var holes = 0
    var holeSize: Double = 4

    /// Rahmen gibt es nur bei erhabener Schrift
    var hasFrame: Bool { frame && style == .raised }
    /// Wirksame Zahl der Löcher: vier nur bei der Rechteckform
    var holeCount: Int {
        if holes >= 4 { return shape == .rounded ? 4 : 2 }
        return max(holes, 0)
    }
    /// Abstand der Lochmitte von der Kante
    var holeEdge: Double { holeSize / 2 + max(2.5, hasFrame ? frameWidth + 1 : 0) }
}

/// Eine Buchstabenfläche: Außenkontur und Löcher (z. B. das Innere von „O“)
struct SignRegion {
    var outer: SketchLoop
    var holes: [SketchLoop]
}

/// Gesetzter Text: Flächen in Schild-Koordinaten und die erreichte Schrifthöhe
struct SignText {
    var regions: [SignRegion]
    var capHeight: Double
    var characters: Int
}

enum SignLayout {
    /// Bezugshöhe, in der die Umrisse geholt und gemessen werden
    static let reference: Double = 10
    /// Zeilenabstand in Schrifthöhen
    static let lineFactor: Double = 1.45

    /// Kontur einer Schleife in der Ebene z = origin.z
    static func wire(_ loop: SketchLoop, origin: SIMD3<Double>) -> [NSNumber] {
        loop.code(normal: SIMD3<Double>(0, 0, 1), xAxis: SIMD3<Double>(1, 0, 0)) { point in
            [NSNumber(value: origin.x + point.x), NSNumber(value: origin.y + point.y), NSNumber(value: origin.z)]
        }
    }

    /// Umriss der Platte, um inset nach innen gesetzt
    static func outline(_ spec: SignSpec, inset: Double, origin: SIMD3<Double>) -> [NSNumber] {
        switch spec.shape {
        case .rounded:
            return BoxProfile.roundedRect(center: origin, sizeX: spec.width - 2 * inset, sizeY: spec.height - 2 * inset,
                                          radius: max(spec.corner - inset, 0))
        case .pill:
            return BoxProfile.roundedRect(center: origin, sizeX: spec.width - 2 * inset, sizeY: spec.height - 2 * inset,
                                          radius: spec.height / 2 - inset)
        case .hexagon:
            // Spitzen links und rechts mit 120° wie beim regelmäßigen Sechseck
            let sine: Double = 0.75.squareRoot()
            let halfWidth: Double = spec.width / 2 - inset / sine
            let halfHeight: Double = spec.height / 2 - inset
            let slant: Double = halfHeight / 3.0.squareRoot()
            let points: [SIMD2<Double>] = [
                SIMD2<Double>(-halfWidth, 0), SIMD2<Double>(-halfWidth + slant, -halfHeight),
                SIMD2<Double>(halfWidth - slant, -halfHeight), SIMD2<Double>(halfWidth, 0),
                SIMD2<Double>(halfWidth - slant, halfHeight), SIMD2<Double>(-halfWidth + slant, halfHeight)
            ]
            return SnapFitProfile.polygon(points, origin: origin)
        }
    }

    /// Mitten der Befestigungslöcher um die Schildmitte
    static func holeCenters(_ spec: SignSpec) -> [SIMD2<Double>] {
        let x: Double = spec.width / 2 - spec.holeEdge
        let y: Double = spec.height / 2 - spec.holeEdge
        switch spec.holeCount {
        case 1: return [SIMD2<Double>(-x, 0)]
        case 2: return [SIMD2<Double>(-x, 0), SIMD2<Double>(x, 0)]
        case 4: return [SIMD2<Double>(-x, -y), SIMD2<Double>(x, -y), SIMD2<Double>(x, y), SIMD2<Double>(-x, y)]
        default: return []
        }
    }

    /// Feld für die Schrift: Mitte und Größe
    static func textArea(_ spec: SignSpec) -> (center: SIMD2<Double>, size: SIMD2<Double>) {
        let edge: Double = spec.margin + (spec.hasFrame ? spec.frameWidth + 0.5 : 0)
        var left: Double = edge
        var right: Double = edge
        let reserve: Double = spec.holeEdge + spec.holeSize / 2 + 1
        if spec.holeCount >= 1 { left = max(left, reserve) }
        if spec.holeCount >= 2 { right = max(right, reserve) }
        switch spec.shape {
        case .rounded:
            break
        case .pill:
            left += 0.15 * spec.height
            right += 0.15 * spec.height
        case .hexagon:
            left += spec.height / (2 * 3.0.squareRoot())
            right += spec.height / (2 * 3.0.squareRoot())
        }
        let size = SIMD2<Double>(spec.width - left - right, spec.height - 2 * edge)
        return (SIMD2<Double>((left - right) / 2, 0), size)
    }

    /// Schleifen einer Zeile zu Flächen ordnen: außen liegt in gerader Tiefe, Löcher in ungerader
    static func regions(_ loops: [SketchLoop]) -> [SignRegion] {
        let polygons: [[Point2]] = loops.map(\.polygon)
        var low: [Point2] = []
        var high: [Point2] = []
        for polygon in polygons {
            var a = Point2(Double.infinity, Double.infinity)
            var b = Point2(-Double.infinity, -Double.infinity)
            for point in polygon {
                a = simd_min(a, point)
                b = simd_max(b, point)
            }
            low.append(a)
            high.append(b)
        }
        // Für jede Schleife: welche anderen umschließen sie?
        var parents: [[Int]] = Array(repeating: [], count: loops.count)
        for index in loops.indices {
            guard let probe = polygons[index].first else { continue }
            for other in loops.indices where other != index {
                guard probe.x >= low[other].x, probe.x <= high[other].x, probe.y >= low[other].y, probe.y <= high[other].y
                else { continue }
                if polygonContains(polygons[other], probe) { parents[index].append(other) }
            }
        }
        var result: [SignRegion] = []
        var slot: [Int: Int] = [:]
        for index in loops.indices where parents[index].count % 2 == 0 && polygons[index].count >= 3 {
            slot[index] = result.count
            result.append(SignRegion(outer: loops[index], holes: []))
        }
        for index in loops.indices where parents[index].count % 2 == 1 && polygons[index].count >= 3 {
            // Das Loch gehört zur engsten umschließenden Außenkontur: die mit den meisten eigenen Eltern
            var best: Int?
            for parent in parents[index] where slot[parent] != nil {
                if let current = best {
                    if parents[parent].count > parents[current].count { best = parent }
                } else {
                    best = parent
                }
            }
            if let owner = best, let place = slot[owner] { result[place].holes.append(loops[index]) }
        }
        return result
    }

    /// Text setzen: Zeilen mittig im Feld, eingepasst oder in der gewählten Höhe
    static func text(_ spec: SignSpec) -> (result: SignText?, error: String?) {
        guard !spec.lines.isEmpty else { return (SignText(regions: [], capHeight: 0, characters: 0), nil) }
        let area = textArea(spec)
        guard area.size.x >= 4, area.size.y >= 2 else {
            return (nil, "Auf dem Schild bleibt kein Platz für Schrift – größer wählen oder Rand und Löcher verkleinern.")
        }
        struct Line {
            var loops: [SketchLoop]
            var low: Point2
            var high: Point2
        }
        var set: [Line] = []
        var characters = 0
        for string in spec.lines {
            let glyphs = SketchText.localGlyphs(string: string, height: reference, fontName: spec.fontName, alignment: .left)
            let loops: [SketchLoop] = glyphs.flatMap(\.loops)
            var a = Point2(Double.infinity, Double.infinity)
            var b = Point2(-Double.infinity, -Double.infinity)
            for loop in loops {
                for point in loop.polygon {
                    a = simd_min(a, point)
                    b = simd_max(b, point)
                }
            }
            guard !loops.isEmpty, a.x.isFinite, b.x.isFinite else {
                return (nil, "Die Zeile „\(string)“ enthält keine Zeichen, die diese Schrift darstellen kann.")
            }
            characters += glyphs.count
            set.append(Line(loops: loops, low: a, high: b))
        }
        guard let first = set.first, let last = set.last else { return (nil, "Kein Text.") }
        // Maße in der Bezugshöhe: breiteste Zeile und Höhe des Blocks von der Oberkante bis zur Unterkante
        let lineStep: Double = lineFactor * reference
        var widest: Double = 0
        for line in set { widest = max(widest, line.high.x - line.low.x) }
        let top: Double = first.high.y
        let bottom: Double = -Double(set.count - 1) * lineStep + last.low.y
        let tall: Double = top - bottom
        guard widest > 1e-6, tall > 1e-6 else { return (nil, "Der Text hat keine Ausdehnung.") }
        var factor: Double = min(area.size.x / widest, area.size.y / tall)
        if spec.fit {
            // Auf Zehntelmillimeter Schrifthöhe abrunden
            factor = (factor * reference * 10).rounded(.down) / 10 / reference
        } else {
            let wanted: Double = spec.capHeight / reference
            guard wanted <= factor + 1e-6 else {
                let most: String = (factor * reference).formatted(.number.precision(.fractionLength(0...1)))
                return (nil, "Der Text ist für das Schild zu groß. Höchstens \(most) mm Schrifthöhe passen – oder „Einpassen“ einschalten.")
            }
            factor = wanted
        }
        guard factor * reference >= 1.5 else {
            return (nil, "Die Schrift würde kleiner als 1,5 mm – kürzerer Text, weniger Zeilen oder ein größeres Schild.")
        }
        // Block senkrecht mittig, jede Zeile für sich waagrecht mittig
        let middle: Double = (top + bottom) / 2
        var regions: [SignRegion] = []
        for (index, line) in set.enumerated() {
            let lineMiddle: Double = (line.low.x + line.high.x) / 2
            let shift = Point2(area.center.x - lineMiddle * factor,
                               area.center.y + (-Double(index) * lineStep - middle) * factor)
            for region in SignLayout.regions(line.loops) {
                regions.append(SignRegion(outer: region.outer.mapped { $0 * factor + shift },
                                          holes: region.holes.map { hole in hole.mapped { $0 * factor + shift } }))
            }
        }
        return (SignText(regions: regions, capHeight: factor * reference, characters: characters), nil)
    }
}

/// Ergebnis: Platte, Schrift als eigener Körper (falls vorhanden) und die erreichte Schrifthöhe
struct SignResult {
    var plate: PCKShape
    var letters: PCKShape?
    var capHeight: Double
    var characters: Int
}

extension ModelStore {
    /// Buchstabenflächen als Prismen ab base um height nach oben; nil, wenn eine Fläche nicht gelingt
    private func signLetters(_ regions: [SignRegion], base: SIMD3<Double>, height: Double) -> [PCKShape]? {
        var solids: [PCKShape] = []
        for region in regions {
            var wires: [[NSNumber]] = [SignLayout.wire(region.outer, origin: base)]
            for hole in region.holes { wires.append(SignLayout.wire(hole, origin: base)) }
            guard let solid = PCKShape.prism(profileWires: wires, direction: SIMD3<Double>(0, 0, height)),
                  solid.volume > 1e-9 else { return nil }
            solids.append(solid)
        }
        return solids
    }

    /// Schild rechnen. origin = Mitte der Platte unten.
    func signShapes(_ spec: SignSpec, at origin: SIMD3<Double>) -> (result: SignResult?, error: String?) {
        let failed = "Das Schild ließ sich so nicht rechnen – Maße etwas ändern."
        let glyphFailed = "Ein Zeichen ließ sich nicht in einen Körper umsetzen – eine andere Schrift wählen."
        guard spec.width >= 10, spec.width <= 400, spec.height >= 6, spec.height <= 400 else {
            return (nil, "Breite zwischen 10 und 400 mm, Höhe zwischen 6 und 400 mm wählen.")
        }
        guard spec.plate >= 0.6, spec.plate <= 20 else { return (nil, "Plattendicke zwischen 0,6 und 20 mm wählen.") }
        guard spec.margin >= 0.5 else { return (nil, "Der Rand muss mindestens 0,5 mm sein.") }
        if spec.shape == .hexagon {
            guard spec.width >= spec.height * 1.3 else { return (nil, "Das Sechseck muss deutlich breiter als hoch sein.") }
        }
        if spec.holeCount > 0 {
            guard spec.holeSize >= 1.5, spec.holeSize <= 12 else { return (nil, "Lochgröße zwischen 1,5 und 12 mm wählen.") }
            guard spec.height >= 2 * spec.holeEdge, spec.width >= 4 * spec.holeEdge else {
                return (nil, "Für diese Löcher ist das Schild zu klein.")
            }
        }
        if spec.style != .cut {
            guard spec.relief >= 0.2, spec.relief <= 10 else { return (nil, "Schrifthöhe bzw. -tiefe zwischen 0,2 und 10 mm wählen.") }
        }
        if spec.style == .engraved || spec.style == .inlay {
            guard spec.relief <= spec.plate - 0.4 else { return (nil, "Unter der vertieften Schrift müssen mindestens 0,4 mm Platte bleiben.") }
        }
        if spec.hasFrame {
            guard spec.frameWidth >= 0.8, spec.frameWidth <= min(spec.height / 4, 10) else {
                return (nil, "Rahmenbreite zwischen 0,8 mm und einem Viertel der Schildhöhe wählen.")
            }
        }
        let set = SignLayout.text(spec)
        guard let text = set.result else { return (nil, set.error ?? failed) }
        let up = SIMD3<Double>(0, 0, 1)
        // Profil der Platte: Umriss, Löcher – und bei „Ausgeschnitten“ die Buchstaben
        var wires: [[NSNumber]] = [SignLayout.outline(spec, inset: 0, origin: origin)]
        for center in SignLayout.holeCenters(spec) {
            wires.append([NSNumber(value: 3), NSNumber(value: origin.x + center.x), NSNumber(value: origin.y + center.y),
                          NSNumber(value: origin.z), NSNumber(value: 0), NSNumber(value: 0), NSNumber(value: 1),
                          NSNumber(value: spec.holeSize / 2)])
        }
        if spec.style == .cut {
            for region in text.regions { wires.append(SignLayout.wire(region.outer, origin: origin)) }
        }
        guard var plate = PCKShape.prism(profileWires: wires, direction: up * spec.plate), plate.volume > 1e-6 else {
            if spec.style == .cut, !text.regions.isEmpty {
                return (nil, "Die Buchstaben berühren sich oder den Rand – so lassen sie sich nicht ausschneiden. Andere Schrift oder mehr Rand wählen.")
            }
            return (nil, failed)
        }
        var letters: PCKShape?
        switch spec.style {
        case .cut:
            break
        case .raised:
            var solids: [PCKShape] = []
            if !text.regions.isEmpty {
                guard let made = signLetters(text.regions, base: origin + up * spec.plate, height: spec.relief) else {
                    return (nil, glyphFailed)
                }
                solids = made
            }
            if spec.hasFrame {
                let level: SIMD3<Double> = origin + up * spec.plate
                guard let rim = PCKShape.prism(profileWires: [SignLayout.outline(spec, inset: 0, origin: level),
                                                              SignLayout.outline(spec, inset: spec.frameWidth, origin: level)],
                                               direction: up * spec.relief) else { return (nil, failed) }
                solids.append(rim)
            }
            if !solids.isEmpty { letters = PCKShape.compound(solids) }
        case .engraved, .inlay:
            guard !text.regions.isEmpty else { break }
            // Werkzeuge ragen 1 mm über die Oberfläche: ein Schnitt, keine deckungsgleichen Flächen
            let level: SIMD3<Double> = origin + up * (spec.plate - spec.relief)
            guard let tools = signLetters(text.regions, base: level, height: spec.relief + 1),
                  let tool = PCKShape.compound(tools) else { return (nil, glyphFailed) }
            guard let cut = plate.cutting(tool, fuzzy: 0), cut.volume > 1e-6, cut.volume < plate.volume else {
                return (nil, "Die Schrift ließ sich nicht in die Platte schneiden – „Erhaben“ wählen oder eine andere Schrift.")
            }
            plate = cut
            if spec.style == .inlay {
                guard let made = signLetters(text.regions, base: level, height: spec.relief) else { return (nil, glyphFailed) }
                letters = PCKShape.compound(made)
            }
        }
        return (SignResult(plate: plate, letters: letters, capHeight: text.capHeight, characters: text.characters), nil)
    }
}
