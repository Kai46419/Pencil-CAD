import Foundation
import simd

// Build 200 (Kai: Generatoren nacheinander – hier Schellen und Kabelclips): Schnappclip, in den ein Rohr oder Kabel
// einrastet, und Sattelschelle, die es an die Wand schraubt.
//
// Der Querschnitt ist ein Profil aus Strecken und exakten Bögen, extrudiert um die Breite. Das Teil liegt dabei auf
// der Seite – genau so wird es gedruckt, denn stehend gedruckt bricht ein Clip an den Schichten.
// Lage: Querschnitt in X/Y (die Anschraubfläche liegt bei y = 0), Breite entlang Z nach oben.

/// Art der Schelle
enum ClipKind: String, CaseIterable, Identifiable {
    case snap = "Schnappclip"
    case saddle = "Sattelschelle"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .snap:
            return "Das Rohr oder Kabel wird von vorn in den offenen Ring gedrückt und rastet ein – lässt sich wieder "
                + "herausnehmen. Mehrere Ringe nebeneinander halten mehrere Leitungen."
        case .saddle:
            return "Ein Bügel über dem Rohr mit zwei Füßen zum Anschrauben. Hält fest, auch größere Rohre."
        }
    }
}

/// Maße und Wahl des Schellen-Generators
struct ClipSpec: Equatable {
    var kind: ClipKind = .snap
    /// Durchmesser des Rohrs oder Kabels
    var diameter: Double = 16
    /// Breite des Clips (Höhe beim Drucken)
    var width: Double = 12
    var wall: Double = 2
    /// Dicke der Grundplatte beim Schnappclip
    var base: Double = 3
    /// Schnappclip: Ringe nebeneinander
    var count = 1
    /// Schnappclip: Öffnung als Anteil des Durchmessers (kleiner = hält fester)
    var opening: Double = 0.85
    /// Schraublöcher in den Laschen
    var screws = true
    var screw: HingeScrew = .m4
    var countersink = true

    /// Luft um das Rohr im Radius
    static let play: Double = 0.1

    /// Innenradius des Rings und Außenradius
    var inner: Double { diameter / 2 + Self.play }
    var outer: Double { inner + wall }
    /// Länge einer Lasche für die Schraube. Beim Schnappclip länger, damit der Schraubenkopf neben dem Bauch des
    /// Rings Platz hat.
    var ear: Double {
        guard screws else { return 1 }
        let bulge: Double = kind == .snap ? max(outer - seat - 2, 0) : 0
        return screw.head + 4 + bulge
    }
    /// Schnappclip: halbe Breite, auf der der Ring auf der Grundplatte steht
    var seat: Double { (outer * outer - inner * inner).squareRoot() }
    /// Schnappclip: Abstand der Ringe
    var pitch: Double { 2 * outer + 1.5 }
    /// Schnappclip: Mitten der Ringe in X
    var centers: [Double] {
        var list: [Double] = []
        for index in 0..<max(count, 1) {
            list.append((Double(index) - Double(max(count, 1) - 1) / 2) * pitch)
        }
        return list
    }
    /// Halbe Gesamtbreite in X
    var half: Double {
        switch kind {
        case .snap: return (centers.last ?? 0) + seat + ear
        case .saddle: return outer + ear
        }
    }
    /// Gesamthöhe über der Anschraubfläche
    var tall: Double {
        switch kind {
        case .snap: return base + inner + outer
        case .saddle: return inner + outer
        }
    }
    /// Schnappclip: Weite der Öffnung in mm
    var mouth: Double { min(opening, 0.98) * diameter }
    /// Schnappclip: grobe Dehnung der Arme beim Einrasten in Prozent
    var strain: Double {
        let spread: Double = max(diameter - mouth, 0) / 2
        let half: Double = asin(min(mouth / 2 / inner, 0.98))
        // Armlänge: Bogen von der Grundplatte bis zur Öffnung, auf der Mitte der Wand gemessen
        let length: Double = (inner + wall / 2) * (Double.pi - half)
        guard length > 0.1 else { return 0 }
        return 1.5 * wall * spread / (length * length) * 100
    }
}

enum ClipProfile {
    /// Querschnitt als Profil in der Ebene z = origin.z (gegen den Uhrzeigersinn)
    static func wire(_ spec: ClipSpec, origin: SIMD3<Double>) -> [NSNumber] {
        var code: [NSNumber] = []
        func add(_ kind: Int, _ points: [SIMD2<Double>]) {
            code.append(NSNumber(value: kind))
            for point in points {
                code.append(NSNumber(value: origin.x + point.x))
                code.append(NSNumber(value: origin.y + point.y))
                code.append(NSNumber(value: origin.z))
            }
        }
        func line(_ a: SIMD2<Double>, _ b: SIMD2<Double>) {
            if simd_distance(a, b) > 1e-9 { add(0, [a, b]) }
        }
        let inner: Double = spec.inner
        let outer: Double = spec.outer
        switch spec.kind {
        case .snap:
            let base: Double = spec.base
            let middle: Double = base + inner
            let seat: Double = spec.seat
            // Winkel der Armspitze (ab der Waagerechten) und des Fußpunkts außen
            let tip: Double = Double.pi / 2 - asin(min(spec.mouth / 2 / inner, 0.98))
            let foot: Double = atan2(-inner, seat)
            let right: Double = spec.half
            line(SIMD2<Double>(-right, 0), SIMD2<Double>(right, 0))
            line(SIMD2<Double>(right, 0), SIMD2<Double>(right, base))
            var current = SIMD2<Double>(right, base)
            for center in spec.centers.reversed() {
                func at(_ radius: Double, _ angle: Double) -> SIMD2<Double> {
                    SIMD2<Double>(center + radius * cos(angle), middle + radius * sin(angle))
                }
                let start = SIMD2<Double>(center + seat, base)
                line(current, start)
                // rechter Arm außen hinauf, Stirn, innen herum, Stirn, linker Arm außen hinunter
                add(1, [start, at(outer, (foot + tip) / 2), at(outer, tip)])
                line(at(outer, tip), at(inner, tip))
                add(1, [at(inner, tip), SIMD2<Double>(center, middle - inner), at(inner, Double.pi - tip)])
                line(at(inner, Double.pi - tip), at(outer, Double.pi - tip))
                let end = SIMD2<Double>(center - seat, base)
                add(1, [at(outer, Double.pi - tip), at(outer, (Double.pi - tip + Double.pi - foot) / 2), end])
                current = end
            }
            line(current, SIMD2<Double>(-right, base))
            line(SIMD2<Double>(-right, base), SIMD2<Double>(-right, 0))
        case .saddle:
            // Das Rohr liegt auf der Wand; der Bügel geht darüber, die Füße liegen flach an
            let thick: Double = spec.wall
            let far: Double = spec.half
            line(SIMD2<Double>(-inner, 0), SIMD2<Double>(-inner, inner))
            add(1, [SIMD2<Double>(-inner, inner), SIMD2<Double>(0, 2 * inner), SIMD2<Double>(inner, inner)])
            line(SIMD2<Double>(inner, inner), SIMD2<Double>(inner, 0))
            line(SIMD2<Double>(inner, 0), SIMD2<Double>(far, 0))
            line(SIMD2<Double>(far, 0), SIMD2<Double>(far, thick))
            line(SIMD2<Double>(far, thick), SIMD2<Double>(outer, thick))
            line(SIMD2<Double>(outer, thick), SIMD2<Double>(outer, inner))
            add(1, [SIMD2<Double>(outer, inner), SIMD2<Double>(0, inner + outer), SIMD2<Double>(-outer, inner)])
            line(SIMD2<Double>(-outer, inner), SIMD2<Double>(-outer, thick))
            line(SIMD2<Double>(-outer, thick), SIMD2<Double>(-far, thick))
            line(SIMD2<Double>(-far, thick), SIMD2<Double>(-far, 0))
            line(SIMD2<Double>(-far, 0), SIMD2<Double>(-inner, 0))
        }
        return code
    }
}

extension ModelStore {
    /// Schelle rechnen. origin = Mitte der Anschraubfläche, unten auf dem Druckbett.
    func clipShape(_ spec: ClipSpec, at origin: SIMD3<Double>) -> (shape: PCKShape?, error: String?) {
        let failed = "Die Schelle ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.diameter >= 2, spec.diameter <= 200 else { return (nil, "Durchmesser zwischen 2 und 200 mm wählen.") }
        guard spec.width >= 4, spec.width <= 100 else { return (nil, "Breite zwischen 4 und 100 mm wählen.") }
        guard spec.wall >= 1, spec.wall <= 8 else { return (nil, "Wand zwischen 1 und 8 mm wählen.") }
        if spec.kind == .snap {
            guard spec.base >= 1.2, spec.base <= 15 else { return (nil, "Grundplatte zwischen 1,2 und 15 mm wählen.") }
            guard spec.count >= 1, spec.count <= 8 else { return (nil, "Zwischen 1 und 8 Ringen wählen.") }
            guard spec.opening >= 0.5, spec.opening <= 0.98 else { return (nil, "Öffnung zwischen 50 % und 98 % wählen.") }
        } else {
            guard spec.inner >= spec.wall + 0.5 else {
                return (nil, "Für so dünne Leitungen eignet sich die Sattelschelle nicht – den Schnappclip nehmen.")
            }
        }
        let thick: Double = spec.kind == .snap ? spec.base : spec.wall
        if spec.screws {
            guard spec.width >= spec.screw.head + 2 else {
                return (nil, "Für diese Schrauben ist die Schelle zu schmal – breiter machen oder kleinere Schrauben wählen.")
            }
        }
        let outline: [NSNumber] = ClipProfile.wire(spec, origin: origin)
        guard let body = PCKShape.prism(profileWires: [outline], direction: SIMD3<Double>(0, 0, spec.width)) else {
            return (nil, failed)
        }
        guard spec.screws else {
            guard let plain = body.validatedSolid() else { return (nil, failed) }
            return (plain, nil)
        }
        // Schraublöcher quer durch die Laschen (entlang Y), Senkung auf der Seite des Rohrs
        let across = SIMD3<Double>(0, 1, 0)
        let holeRadius: Double = spec.screw.hole / 2
        let sink: Double = min((spec.screw.head - spec.screw.hole) / 2, thick - 0.6)
        // Das Loch sitzt außen in der Lasche: halber Kopf plus 2 mm vom Rand
        let place: Double = spec.half - spec.screw.head / 2 - 2
        var tools: [PCKShape] = []
        for side in [-1.0, 1.0] {
            let x: Double = side * place
            let base: SIMD3<Double> = origin + SIMD3<Double>(x, -1, spec.width / 2)
            guard let hole = PCKShape.cylinder(base: base, axis: across, radius: holeRadius, height: thick + 2) else {
                return (nil, failed)
            }
            tools.append(hole)
            if spec.countersink, sink > 0.2 {
                let coneBase: SIMD3<Double> = origin + SIMD3<Double>(x, thick - sink, spec.width / 2)
                guard let cone = PCKShape.cone(base: coneBase, axis: across, bottomRadius: holeRadius,
                                               topRadius: holeRadius + sink + 0.3, height: sink + 0.3) else {
                    return (nil, failed)
                }
                tools.append(cone)
            }
        }
        guard let tool = PCKShape.compound(tools), let cut = body.cutting(tool, fuzzy: 0),
              let checked = cut.validatedSolid() else { return (nil, failed) }
        return (checked, nil)
    }
}
