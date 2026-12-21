import Foundation
import simd

// Build 205 (Kai: Generatoren nacheinander – hier Lager und Drehteller): Rollenlager, das fertig zusammengebaut aus
// dem Drucker kommt.
//
// Innenring, Außenring und Rollen werden in einem Stück gedruckt, mit Spiel dazwischen. Die Rollen sind oben und
// unten unter 45° verjüngt und laufen in passenden Rillen der Ringe: so hält alles zusammen, und kein Überhang ist
// steiler als 45° – ohne Stützen. Der Drehteller ist dasselbe Lager in groß, mit Schraublöchern in beiden Ringen.
// Alle Teile sind Drehkörper aus einem Halbprofil. Lage: Achse auf Z, Unterseite auf dem Druckbett.

enum BearingKind: String, CaseIterable, Identifiable {
    case roller = "Rollenlager"
    case turntable = "Drehteller"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .roller: return "Rollenlager: kommt fertig zusammengebaut aus dem Drucker. Für Rollen, Räder und Gelenke mit wenig Last und Drehzahl."
        case .turntable: return "Drehteller: großes Rollenlager mit Schraublöchern in beiden Ringen – für drehbare Platten, Ständer und Regale."
        }
    }
}

/// Maße und Wahl des Lager-Generators
struct BearingSpec: Equatable {
    var kind: BearingKind = .roller
    var bore: Double = 8
    var outer: Double = 40
    var height: Double = 12
    /// Wandstärke der Ringe an der dünnsten Stelle
    var wall: Double = 2.5
    /// Spiel zwischen Rollen und Ringen
    var play: Double = 0.25
    /// Schraublöcher je Ring (0 = keine)
    var holes = 0
    var screw: HingeScrew = .m4
    /// Innenring steht oben über (für eine aufgeschraubte Platte)
    var raise: Double = 0

    /// Radius der Rollen
    var roller: Double { ((outer - bore) / 2 - 2 * wall - 2 * play) / 2 }
    /// Radius des Kreises, auf dem die Rollen laufen
    var pitch: Double { bore / 2 + wall + play + roller }
    /// Höhe der 45°-Verjüngung an Rollen und Rillen
    var taper: Double { min(0.4 * roller, 0.25 * height) }
    /// So weit greifen die Lippen der Ringe über die Rollen
    var grip: Double { taper - 2.0.squareRoot() * play }
    /// Höhe, ab der die Rille senkrecht verläuft
    var shoulder: Double { taper - (2.0.squareRoot() - 1) * play }
    /// Zahl der Rollen: so viele, wie mit mindestens 0,5 mm Abstand auf den Kreis passen
    var count: Int {
        let ratio: Double = (2 * roller + 0.5) / (2 * pitch)
        guard ratio > 0, ratio < 1 else { return 0 }
        return Int((Double.pi / asin(ratio)).rounded(.down))
    }
    /// Abstand zwischen zwei Rollen
    var spacing: Double {
        guard count > 0 else { return 0 }
        return 2 * pitch * sin(Double.pi / Double(count)) - 2 * roller
    }
    /// Lochkreis-Radius im Innen- und im Außenring
    var innerHoles: Double { bore / 2 + wall / 2 }
    var outerHoles: Double { outer / 2 - wall / 2 }
}

enum BearingLayout {
    /// Halbprofil des Innenrings als Punkte (Radius, Höhe), gegen den Uhrzeigersinn
    static func innerRing(_ spec: BearingSpec) -> [SIMD2<Double>] {
        let lip: Double = spec.pitch - spec.roller + spec.taper - 2.0.squareRoot() * spec.play
        let race: Double = spec.pitch - spec.roller - spec.play
        let top: Double = spec.height
        var points: [SIMD2<Double>] = [
            SIMD2<Double>(spec.bore / 2, 0), SIMD2<Double>(lip, 0), SIMD2<Double>(race, spec.shoulder),
            SIMD2<Double>(race, top - spec.shoulder), SIMD2<Double>(lip, top)
        ]
        if spec.raise > 0.01 { points.append(SIMD2<Double>(lip, top + spec.raise)) }
        points.append(SIMD2<Double>(spec.bore / 2, top + max(spec.raise, 0)))
        return points
    }

    /// Halbprofil des Außenrings
    static func outerRing(_ spec: BearingSpec) -> [SIMD2<Double>] {
        let lip: Double = spec.pitch + spec.roller - spec.taper + 2.0.squareRoot() * spec.play
        let race: Double = spec.pitch + spec.roller + spec.play
        let top: Double = spec.height
        return [
            SIMD2<Double>(lip, 0), SIMD2<Double>(spec.outer / 2, 0), SIMD2<Double>(spec.outer / 2, top),
            SIMD2<Double>(lip, top), SIMD2<Double>(race, top - spec.shoulder), SIMD2<Double>(race, spec.shoulder)
        ]
    }

    /// Halbprofil einer Rolle um ihre eigene Achse (Radius ab Rollenachse, Höhe)
    static func roller(_ spec: BearingSpec) -> [SIMD2<Double>] {
        let full: Double = spec.roller
        let end: Double = spec.roller - spec.taper
        let top: Double = spec.height
        return [
            SIMD2<Double>(0, 0), SIMD2<Double>(end, 0), SIMD2<Double>(full, spec.taper),
            SIMD2<Double>(full, top - spec.taper), SIMD2<Double>(end, top), SIMD2<Double>(0, top)
        ]
    }

    /// Strecken-Kontur eines Halbprofils in der X/Z-Ebene um die Achse durch axis
    static func wire(_ points: [SIMD2<Double>], axis: SIMD3<Double>) -> [NSNumber] {
        var code: [NSNumber] = []
        for index in 0..<points.count {
            let a: SIMD2<Double> = points[index]
            let b: SIMD2<Double> = points[(index + 1) % points.count]
            code.append(NSNumber(value: 0))
            code += [NSNumber(value: axis.x + a.x), NSNumber(value: axis.y), NSNumber(value: axis.z + a.y)]
            code += [NSNumber(value: axis.x + b.x), NSNumber(value: axis.y), NSNumber(value: axis.z + b.y)]
        }
        return code
    }
}

/// Ergebnis: die drei Teile des Lagers
struct BearingResult {
    var outer: PCKShape
    var inner: PCKShape
    var rollers: PCKShape
    var volume: Double
}

extension ModelStore {
    /// Drehkörper aus einem Halbprofil um die senkrechte Achse durch axis
    private func bearingTurned(_ points: [SIMD2<Double>], axis: SIMD3<Double>) -> PCKShape? {
        PCKShape.revolve(profileWires: [BearingLayout.wire(points, axis: axis)], axisOrigin: axis,
                         axisDirection: SIMD3<Double>(0, 0, 1), angle: 2 * Double.pi)
    }

    /// Eine Rolle; falls der Drehkörper mit Kante auf der Achse nicht gelingt, aus Kegeln und Zylinder
    private func bearingRoller(_ spec: BearingSpec, axis: SIMD3<Double>) -> PCKShape? {
        if let turned = bearingTurned(BearingLayout.roller(spec), axis: axis), turned.volume > 1e-6 { return turned }
        let up = SIMD3<Double>(0, 0, 1)
        let end: Double = spec.roller - spec.taper
        guard let low = PCKShape.cone(base: axis, axis: up, bottomRadius: end, topRadius: spec.roller, height: spec.taper),
              let middle = PCKShape.cylinder(base: axis + up * spec.taper, axis: up, radius: spec.roller,
                                             height: spec.height - 2 * spec.taper),
              let high = PCKShape.cone(base: axis + up * (spec.height - spec.taper), axis: up, bottomRadius: spec.roller,
                                       topRadius: end, height: spec.taper),
              let lower = middle.fusing(low), let whole = lower.fusing(high) else { return nil }
        return whole
    }

    /// Lager rechnen. origin = Mitte der Achse auf dem Druckbett.
    func bearingShapes(_ spec: BearingSpec, at origin: SIMD3<Double>) -> (result: BearingResult?, error: String?) {
        let failed = "Das Lager ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.bore >= 2, spec.bore <= 400 else { return (nil, "Bohrung zwischen 2 und 400 mm wählen.") }
        guard spec.height >= 4, spec.height <= 100 else { return (nil, "Höhe zwischen 4 und 100 mm wählen.") }
        guard spec.wall >= 1.2 else { return (nil, "Die Ringe müssen mindestens 1,2 mm Wand haben.") }
        guard spec.play >= 0.1, spec.play <= 0.6 else { return (nil, "Spiel zwischen 0,1 und 0,6 mm wählen.") }
        guard spec.roller >= 1.5 else {
            return (nil, "Zwischen Bohrung und Außendurchmesser ist zu wenig Platz für Rollen – außen größer oder die Wand dünner wählen.")
        }
        guard spec.grip >= 0.4 else {
            return (nil, "Bei diesen Maßen halten die Ringe die Rollen nicht mehr – höher oder größer bauen, oder das Spiel kleiner wählen.")
        }
        guard spec.count >= 3 else { return (nil, "Die Rollen sind für diesen Durchmesser zu groß – Wand dicker oder außen kleiner wählen.") }
        guard spec.raise >= 0, spec.raise <= 10 else { return (nil, "Überstand zwischen 0 und 10 mm wählen.") }
        if spec.holes > 0 {
            guard spec.holes >= 2, spec.holes <= 24 else { return (nil, "Zwischen 2 und 24 Schraublöcher wählen.") }
            guard spec.wall >= spec.screw.hole + 2.4 else {
                let need: String = (spec.screw.hole + 2.4).formatted(.number.precision(.fractionLength(0...1)))
                return (nil, "Für die Schraublöcher brauchen die Ringe mindestens \(need) mm Wand.")
            }
        }
        guard var outer = bearingTurned(BearingLayout.outerRing(spec), axis: origin),
              var inner = bearingTurned(BearingLayout.innerRing(spec), axis: origin),
              outer.volume > 1e-6, inner.volume > 1e-6 else { return (nil, failed) }
        // Schraublöcher: im Außenring um einen halben Schritt versetzt
        if spec.holes > 0 {
            let up = SIMD3<Double>(0, 0, 1)
            var innerTools: [PCKShape] = []
            var outerTools: [PCKShape] = []
            let part: Double = 2 * Double.pi / Double(spec.holes)
            for index in 0..<spec.holes {
                let a: Double = part * Double(index)
                let b: Double = a + part / 2
                let low: SIMD3<Double> = origin - up * 1
                if let tool = PCKShape.cylinder(base: low + SIMD3<Double>(spec.innerHoles * cos(a), spec.innerHoles * sin(a), 0),
                                                axis: up, radius: spec.screw.hole / 2, height: spec.height + spec.raise + 2) {
                    innerTools.append(tool)
                }
                if let tool = PCKShape.cylinder(base: low + SIMD3<Double>(spec.outerHoles * cos(b), spec.outerHoles * sin(b), 0),
                                                axis: up, radius: spec.screw.hole / 2, height: spec.height + 2) {
                    outerTools.append(tool)
                }
            }
            guard innerTools.count == spec.holes, outerTools.count == spec.holes,
                  let innerTool = PCKShape.compound(innerTools), let outerTool = PCKShape.compound(outerTools),
                  let innerCut = inner.cutting(innerTool, fuzzy: 0), let outerCut = outer.cutting(outerTool, fuzzy: 0)
            else { return (nil, failed) }
            inner = innerCut
            outer = outerCut
        }
        // Rollen: eine rechnen, die anderen sind gedrehte Kopien
        guard let first = bearingRoller(spec, axis: origin + SIMD3<Double>(spec.pitch, 0, 0)) else { return (nil, failed) }
        var all: [PCKShape] = []
        let count: Int = spec.count
        for index in 0..<count {
            let angle: Double = 2 * Double.pi * Double(index) / Double(count)
            if index == 0 {
                all.append(first)
            } else if let copy = first.rotated(origin: origin, axis: SIMD3<Double>(0, 0, 1), angle: angle) {
                all.append(copy)
            }
        }
        guard all.count == count, let rollers = PCKShape.compound(all) else { return (nil, failed) }
        let volume: Double = outer.volume + inner.volume + first.volume * Double(count)
        return (BearingResult(outer: outer, inner: inner, rollers: rollers, volume: volume), nil)
    }
}
