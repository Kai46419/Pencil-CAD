import Foundation
import simd

// Build 197 (Kai: Generatoren „alle bitte nacheinander abarbeiten“ – hier das Scharnier): Rollenscharnier mit zwei
// Blättern, am Stück gedruckt oder mit eigenem Stift.
//
// Lage: die Achse läuft entlang X, beide Blätter liegen flach auf dem Druckbett (Blatt A nach +Y, Blatt B nach −Y),
// die Rolle liegt dazwischen und berührt das Bett. So druckt das Scharnier ohne Stützen und lässt sich von flach
// (180°) bis zugeklappt (0°) bewegen.
//
// Aufbau ohne Vereinen: jedes Blatt ist ein Profil (Rolle plus Blatt) über die ganze Länge, aus dem in einem
// Schritt die Bereiche der Rollen des anderen Blatts, die Bohrung und die Schraublöcher geschnitten werden.

/// Art der Achse
enum HingeKind: String, CaseIterable, Identifiable {
    case inPlace = "Am Stück gedruckt"
    case pin = "Mit Stift"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .inPlace:
            return "Kommt fertig beweglich vom Drucker: der Stift gehört zu Blatt A, Blatt B dreht sich darum. "
                + "Nach dem Druck einmal kräftig durchbewegen."
        case .pin:
            return "Beide Blätter haben eine durchgehende Bohrung. Als Stift dient ein Stück Filament, ein Nagel oder "
                + "eine Schraube – hält mehr aus und lässt sich zerlegen."
        }
    }
}

/// Stift bei „Mit Stift“
enum HingePin: String, CaseIterable, Identifiable {
    case filament = "Filament 1,75"
    case nail = "Nagel 2"
    case m3 = "M3"
    case m4 = "M4"

    var id: Self { self }

    /// Durchmesser der Bohrung (mit Luft für den Druck)
    var bore: Double {
        switch self {
        case .filament: return 2.1
        case .nail: return 2.4
        case .m3: return 3.4
        case .m4: return 4.5
        }
    }
}

/// Schrauben in den Blättern
enum HingeScrew: String, CaseIterable, Identifiable {
    case m3 = "M3"
    case m4 = "M4"
    case wood = "Holz 3,5"

    var id: Self { self }

    /// Loch und Kopf (Senkung 90°)
    var hole: Double {
        switch self {
        case .m3: return 3.4
        case .m4: return 4.5
        case .wood: return 3.8
        }
    }
    var head: Double {
        switch self {
        case .m3: return 6.5
        case .m4: return 8.6
        case .wood: return 7.4
        }
    }
}

/// Maße und Wahl des Scharnier-Generators
struct HingeSpec: Equatable {
    var kind: HingeKind = .inPlace
    var length: Double = 40
    /// Breite eines Blatts ab der Rolle
    var leaf: Double = 15
    var thickness: Double = 3
    /// Durchmesser der Rolle (mindestens 2 × Blattdicke, damit die Blätter flach zuklappen)
    var barrel: Double = 6
    /// Zahl der Rollenstücke (ungerade; die äußeren gehören zu Blatt A)
    var knuckles = 5
    /// Spiel zwischen Stift und Bohrung und zwischen Blatt und fremder Rolle, im Radius
    var clearance: Double = 0.3
    /// Spalt zwischen den Rollenstücken
    var gap: Double = 0.3
    var pin: HingePin = .filament
    /// Schraublöcher je Blatt (0 = keine)
    var screws = 2
    var screw: HingeScrew = .m3
    var countersink = true
    /// Öffnung in Grad für die Anzeige: 180 = flach (so wird gedruckt), 0 = zugeklappt
    var angle: Double = 180

    var radius: Double { barrel / 2 }
    /// Länge eines Rollenstücks
    var segment: Double { (length - Double(knuckles - 1) * gap) / Double(knuckles) }
    /// Am Stück: Radius des Stifts (mindestens 1 mm Wand in den Rollen von Blatt B)
    var pinRadius: Double { radius - clearance - max(1, 0.3 * radius) }
    /// Radius der Bohrung
    var boreRadius: Double { kind == .inPlace ? pinRadius + clearance : pin.bore / 2 }
    /// Innenkante der Blätter, von der Achse aus
    var inner: Double { radius + clearance }
    /// Außenkante der Blätter, von der Achse aus
    var outer: Double { radius + clearance + leaf }
    /// Gesamtbreite flach
    var span: Double { 2 * outer }
}

/// Ergebnis des Generators
struct HingeResult {
    var first: PCKShape
    var second: PCKShape
}

extension ModelStore {
    /// Quader zwischen zwei Ecken
    private func hingeBlock(from low: SIMD3<Double>, to high: SIMD3<Double>) -> PCKShape? {
        let size: SIMD3<Double> = high - low
        guard size.x > 1e-6, size.y > 1e-6, size.z > 1e-6 else { return nil }
        let shift = SIMD3<Double>((low.x + high.x) / 2, (low.y + high.y) / 2, low.z)
        return PCKShape.box(width: size.x, depth: size.y, height: size.z).translated(by: shift)
    }

    /// Profil eines Blatts mit Rolle über die ganze Länge: Kreis der Rolle (liegt auf dem Bett) und das Blatt bis
    /// zur Außenkante. side +1 = Blatt A (nach +Y), −1 = Blatt B.
    private func hingeBar(_ spec: HingeSpec, origin: SIMD3<Double>, side: Double) -> PCKShape? {
        let radius: Double = spec.radius
        let thick: Double = spec.thickness
        let x: Double = origin.x - spec.length / 2
        func point(_ y: Double, _ z: Double) -> [NSNumber] {
            [NSNumber(value: x), NSNumber(value: origin.y + side * y), NSNumber(value: origin.z + z)]
        }
        // Stelle, an der die Oberseite des Blatts den Kreis trifft
        let reach: Double = max(radius * radius - (radius - thick) * (radius - thick), 0).squareRoot()
        // Bogen von dort über die Rolle hinweg bis zum Auflagepunkt unten (Winkel um die Achse, in der Y/Z-Ebene)
        let from: Double = atan2(thick - radius, reach)
        let to: Double = -Double.pi / 2 + 2 * Double.pi
        let middle: Double = (from + to) / 2
        var code: [NSNumber] = []
        code.append(NSNumber(value: 0))
        code += point(0, 0)
        code += point(spec.outer, 0)
        code.append(NSNumber(value: 0))
        code += point(spec.outer, 0)
        code += point(spec.outer, thick)
        code.append(NSNumber(value: 0))
        code += point(spec.outer, thick)
        code += point(reach, thick)
        code.append(NSNumber(value: 1))
        code += point(reach, thick)
        code += point(radius * cos(middle), radius + radius * sin(middle))
        code += point(0, 0)
        return PCKShape.prism(profileWires: [code], direction: SIMD3<Double>(spec.length, 0, 0))
    }

    /// Scharnier rechnen. origin = Mitte der Achse auf dem Druckbett.
    func hingeShapes(_ spec: HingeSpec, at origin: SIMD3<Double>) -> (result: HingeResult?, error: String?) {
        let failed = "Das Scharnier ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.length >= 10, spec.length <= 400 else { return (nil, "Länge zwischen 10 und 400 mm wählen.") }
        guard spec.leaf >= 4 else { return (nil, "Die Blätter müssen mindestens 4 mm breit sein.") }
        guard spec.thickness >= 1.2 else { return (nil, "Die Blätter müssen mindestens 1,2 mm dick sein.") }
        guard spec.barrel >= 2 * spec.thickness - 1e-9 else {
            let need: String = (2 * spec.thickness).formatted(.number.precision(.fractionLength(0...1)))
            return (nil, "Die Rolle muss mindestens doppelt so dick sein wie das Blatt – also \(need) mm oder mehr.")
        }
        guard spec.barrel >= 4, spec.barrel <= 40 else { return (nil, "Rollen-Ø zwischen 4 und 40 mm wählen.") }
        guard spec.knuckles >= 3, spec.knuckles <= 21, spec.knuckles % 2 == 1 else {
            return (nil, "Die Zahl der Rollenstücke muss ungerade sein, zwischen 3 und 21.")
        }
        guard spec.clearance >= 0.1, spec.clearance <= 0.8, spec.gap >= 0.1, spec.gap <= 1 else {
            return (nil, "Spiel zwischen 0,1 und 0,8 mm, Spalt zwischen 0,1 und 1 mm wählen.")
        }
        let piece: Double = spec.segment
        guard piece >= 3 else { return (nil, "Die Rollenstücke werden kürzer als 3 mm – weniger Stücke oder ein längeres Scharnier wählen.") }
        let radius: Double = spec.radius
        let bore: Double = spec.boreRadius
        if spec.kind == .inPlace {
            guard spec.pinRadius >= 1 else { return (nil, "Für einen gedruckten Stift ist die Rolle zu dünn – mindestens 6 mm Ø.") }
        } else {
            guard radius - bore >= 1 else { return (nil, "Die Rolle ist für diesen Stift zu dünn – größeren Rollen-Ø wählen.") }
        }
        let along = SIMD3<Double>(1, 0, 0)
        let up = SIMD3<Double>(0, 0, 1)
        let axis: SIMD3<Double> = origin + up * radius
        let left: Double = -spec.length / 2

        guard let barA = hingeBar(spec, origin: origin, side: 1),
              let barB = hingeBar(spec, origin: origin, side: -1) else { return (nil, failed) }
        var toolsA: [PCKShape] = []
        var toolsB: [PCKShape] = []
        // Rollenstücke abwechselnd: gerade Nummern gehören zu Blatt A. Im Bereich der fremden Rolle bleibt vom
        // eigenen Profil nur das Blatt stehen.
        for index in 0..<spec.knuckles {
            let start: Double = left + Double(index) * (piece + spec.gap)
            var low: Double = start - spec.gap
            var high: Double = start + piece + spec.gap
            if index == 0 { low = left - 1 }
            if index == spec.knuckles - 1 { high = spec.length / 2 + 1 }
            if index % 2 == 1 {
                // Rolle von B: aus A alles bis zur Innenkante des Blatts wegnehmen
                guard let cutter = hingeBlock(from: origin + SIMD3<Double>(low, -radius - 2, -1),
                                              to: origin + SIMD3<Double>(high, spec.inner, 2 * radius + 1)) else {
                    return (nil, failed)
                }
                toolsA.append(cutter)
            } else {
                guard let cutter = hingeBlock(from: origin + SIMD3<Double>(low, -spec.inner, -1),
                                              to: origin + SIMD3<Double>(high, radius + 2, 2 * radius + 1)) else {
                    return (nil, failed)
                }
                toolsB.append(cutter)
            }
        }
        // Bohrung: mit Stift durch beide Blätter, am Stück nur durch Blatt B
        guard let drill = PCKShape.cylinder(base: axis + along * (left - 1), axis: along, radius: bore,
                                            height: spec.length + 2) else { return (nil, failed) }
        toolsB.append(drill)
        if spec.kind == .pin { toolsA.append(drill) }
        // Schraublöcher mit Senkung von oben
        if spec.screws > 0 {
            let holeRadius: Double = spec.screw.hole / 2
            guard spec.leaf >= spec.screw.head + 2 else {
                return (nil, "Für diese Schrauben sind die Blätter zu schmal – breitere Blätter oder kleinere Schrauben wählen.")
            }
            guard spec.length / Double(spec.screws) >= spec.screw.head + 2 else {
                return (nil, "So viele Schrauben haben auf dieser Länge keinen Platz.")
            }
            let sink: Double = min((spec.screw.head - spec.screw.hole) / 2, spec.thickness - 0.6)
            for index in 0..<spec.screws {
                let x: Double = left + spec.length * (Double(index) + 0.5) / Double(spec.screws)
                for side in [1.0, -1.0] {
                    let y: Double = side * (spec.inner + spec.leaf / 2)
                    let base: SIMD3<Double> = origin + SIMD3<Double>(x, y, -1)
                    guard let hole = PCKShape.cylinder(base: base, axis: up, radius: holeRadius, height: spec.thickness + 2) else {
                        return (nil, failed)
                    }
                    if side > 0 { toolsA.append(hole) } else { toolsB.append(hole) }
                    if spec.countersink, sink > 0.2 {
                        // Kegel: an der Oberseite so groß wie der Kopf, 0,3 mm darüber hinaus verlängert
                        let coneBase: SIMD3<Double> = origin + SIMD3<Double>(x, y, spec.thickness - sink)
                        guard let cone = PCKShape.cone(base: coneBase, axis: up, bottomRadius: holeRadius,
                                                       topRadius: holeRadius + sink + 0.3, height: sink + 0.3) else {
                            return (nil, failed)
                        }
                        if side > 0 { toolsA.append(cone) } else { toolsB.append(cone) }
                    }
                }
            }
        }
        guard let toolA = toolsA.count == 1 ? toolsA[0] : PCKShape.compound(toolsA),
              let toolB = toolsB.count == 1 ? toolsB[0] : PCKShape.compound(toolsB),
              var leafA = barA.cutting(toolA, fuzzy: 0),
              let leafB = barB.cutting(toolB, fuzzy: 0) else { return (nil, failed) }
        // Am Stück: der Stift gehört zu Blatt A und endet 0,5 mm vor den Stirnflächen
        if spec.kind == .inPlace {
            guard let pin = PCKShape.cylinder(base: axis + along * (left + 0.5), axis: along, radius: spec.pinRadius,
                                              height: spec.length - 1),
                  let joined = leafA.fusing(pin) else { return (nil, failed) }
            leafA = joined
        }
        guard let checkedA = leafA.validatedSolid(), var checkedB = leafB.validatedSolid() else { return (nil, failed) }
        // Anzeige: Blatt B um die Achse hochklappen (180° = flach)
        let closing: Double = (180 - min(max(spec.angle, 0), 180)) * Double.pi / 180
        if closing > 1e-6 {
            guard let turned = checkedB.rotated(origin: axis, axis: along, angle: -closing) else { return (nil, failed) }
            checkedB = turned
        }
        return (HingeResult(first: checkedA, second: checkedB), nil)
    }
}
