import Foundation
import simd

// Build 201 (Kai: Generatoren nacheinander – hier Haken und Wandhalter): Wandhaken aus einem Seitenprofil.
//
// Rückplatte an der Wand, Arm nach vorn, Lippe nach oben – als ein Profil aus Strecken und Bögen, extrudiert um
// die Breite. Der Haken liegt dabei auf der Seite: so gedruckt laufen die Schichten durch Arm und Platte, und er
// trägt am meisten. Mit großer Innenrundung wird daraus eine Gabel für Stangen und Werkzeugstiele.
// Lage: Profil in X/Y (Wand bei x = 0, unten y = 0), Breite entlang Z nach oben.

/// Maße und Wahl des Haken-Generators
struct HookSpec: Equatable {
    /// Lichte Weite zwischen Platte und Lippe
    var opening: Double = 25
    /// Höhe der Lippe über dem Arm
    var lip: Double = 10
    /// Stärke von Platte, Arm und Lippe
    var thickness: Double = 5
    /// Breite des Hakens (Höhe beim Drucken)
    var width: Double = 20
    /// Höhe der Rückplatte
    var plate: Double = 60
    /// Rundung innen zwischen Platte, Arm und Lippe
    var rounding: Double = 4
    /// Schraublöcher in der Platte (0 = keine)
    var screws = 2
    var screw: HingeScrew = .m4
    var countersink = true

    /// Wirksame Innenrundung (höchstens die halbe Weite und die Lippenhöhe)
    var inner: Double {
        var radius: Double = min(rounding, opening / 2 - 0.01)
        if lip > 0.5 { radius = min(radius, lip) }
        return max(radius, 0)
    }
    /// Ausladung von der Wand bis zur Außenkante der Lippe
    var reach: Double { opening + 2 * thickness }
    /// Niedrigste und höchste Mitte eines Schraublochs: über der Lippe, damit der Schraubendreher herankommt
    var lowestHole: Double { thickness + lip + thickness / 2 + screw.head / 2 + 3 }
    var highestHole: Double { plate - screw.head / 2 - 3 }
    /// Höhen der Schraublöcher
    var holes: [Double] {
        guard screws > 0 else { return [] }
        if screws == 1 { return [highestHole] }
        var list: [Double] = []
        for index in 0..<screws {
            list.append(lowestHole + (highestHole - lowestHole) * Double(index) / Double(screws - 1))
        }
        return list
    }
    /// Kleinste Plattenhöhe für die gewählten Schrauben
    var plateNeeded: Double {
        guard screws > 0 else { return thickness + lip + 5 }
        return lowestHole + Double(screws - 1) * (screw.head + 3) + screw.head / 2 + 3
    }
}

enum HookProfile {
    /// Seitenprofil in der Ebene z = origin.z (gegen den Uhrzeigersinn)
    static func wire(_ spec: HookSpec, origin: SIMD3<Double>) -> [NSNumber] {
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
        let s: Double = spec.thickness
        let fillet: Double = spec.inner
        let q: Double = 0.5.squareRoot()
        let front: Double = s
        let lipInner: Double = s + spec.opening
        let lipOuter: Double = spec.opening + 2 * s
        let top: Double = s + spec.lip
        // unten entlang, äußere Ecke mit Radius = Stärke
        line(SIMD2<Double>(0, 0), SIMD2<Double>(lipOuter - s, 0))
        add(1, [SIMD2<Double>(lipOuter - s, 0), SIMD2<Double>(lipOuter - s + s * q, s - s * q), SIMD2<Double>(lipOuter, s)])
        line(SIMD2<Double>(lipOuter, s), SIMD2<Double>(lipOuter, top))
        // Lippe oben rund
        add(1, [SIMD2<Double>(lipOuter, top), SIMD2<Double>(lipOuter - s / 2, top + s / 2), SIMD2<Double>(lipInner, top)])
        line(SIMD2<Double>(lipInner, top), SIMD2<Double>(lipInner, s + fillet))
        if fillet > 0.05 {
            add(1, [SIMD2<Double>(lipInner, s + fillet), SIMD2<Double>(lipInner - fillet + fillet * q, s + fillet - fillet * q),
                    SIMD2<Double>(lipInner - fillet, s)])
        }
        line(SIMD2<Double>(lipInner - fillet, s), SIMD2<Double>(front + fillet, s))
        if fillet > 0.05 {
            add(1, [SIMD2<Double>(front + fillet, s), SIMD2<Double>(front + fillet - fillet * q, s + fillet - fillet * q),
                    SIMD2<Double>(front, s + fillet)])
        }
        line(SIMD2<Double>(front, s + fillet), SIMD2<Double>(front, spec.plate))
        line(SIMD2<Double>(front, spec.plate), SIMD2<Double>(0, spec.plate))
        line(SIMD2<Double>(0, spec.plate), SIMD2<Double>(0, 0))
        return code
    }
}

extension ModelStore {
    /// Haken rechnen. origin = untere Ecke an der Wand, unten auf dem Druckbett.
    func hookShape(_ spec: HookSpec, at origin: SIMD3<Double>) -> (shape: PCKShape?, error: String?) {
        let failed = "Der Haken ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.opening >= 3, spec.opening <= 200 else { return (nil, "Weite zwischen 3 und 200 mm wählen.") }
        guard spec.thickness >= 2, spec.thickness <= 20 else { return (nil, "Stärke zwischen 2 und 20 mm wählen.") }
        guard spec.lip >= 0, spec.lip <= 150 else { return (nil, "Lippe zwischen 0 und 150 mm wählen.") }
        guard spec.width >= 4, spec.width <= 150 else { return (nil, "Breite zwischen 4 und 150 mm wählen.") }
        guard spec.plate >= spec.thickness + spec.lip + 5 else {
            return (nil, "Die Rückplatte muss höher sein als Arm und Lippe zusammen.")
        }
        if spec.screws > 0 {
            guard spec.screws <= 4 else { return (nil, "Höchstens 4 Schrauben.") }
            guard spec.width >= spec.screw.head + 2 else {
                return (nil, "Für diese Schrauben ist der Haken zu schmal – breiter machen oder kleinere Schrauben wählen.")
            }
            guard spec.plate >= spec.plateNeeded - 1e-9 else {
                let need: String = spec.plateNeeded.rounded(.up).formatted(.number.precision(.fractionLength(0)))
                return (nil, "Für \(spec.screws) Schrauben über der Lippe muss die Rückplatte mindestens \(need) mm hoch sein.")
            }
        }
        let outline: [NSNumber] = HookProfile.wire(spec, origin: origin)
        guard let body = PCKShape.prism(profileWires: [outline], direction: SIMD3<Double>(0, 0, spec.width)) else {
            return (nil, failed)
        }
        let heights: [Double] = spec.holes
        guard !heights.isEmpty else {
            guard let plain = body.validatedSolid() else { return (nil, failed) }
            return (plain, nil)
        }
        // Schraublöcher durch die Platte (entlang X), Senkung auf der Vorderseite
        let forward = SIMD3<Double>(1, 0, 0)
        let holeRadius: Double = spec.screw.hole / 2
        let sink: Double = min((spec.screw.head - spec.screw.hole) / 2, spec.thickness - 0.8)
        var tools: [PCKShape] = []
        for height in heights {
            let base: SIMD3<Double> = origin + SIMD3<Double>(-1, height, spec.width / 2)
            guard let hole = PCKShape.cylinder(base: base, axis: forward, radius: holeRadius, height: spec.thickness + 2) else {
                return (nil, failed)
            }
            tools.append(hole)
            if spec.countersink, sink > 0.2 {
                let coneBase: SIMD3<Double> = origin + SIMD3<Double>(spec.thickness - sink, height, spec.width / 2)
                guard let cone = PCKShape.cone(base: coneBase, axis: forward, bottomRadius: holeRadius,
                                               topRadius: holeRadius + sink + 0.3, height: sink + 0.3) else {
                    return (nil, failed)
                }
                tools.append(cone)
            }
        }
        guard let tool = tools.count == 1 ? tools[0] : PCKShape.compound(tools),
              let cut = body.cutting(tool, fuzzy: 0),
              let checked = cut.validatedSolid() else { return (nil, failed) }
        return (checked, nil)
    }
}
