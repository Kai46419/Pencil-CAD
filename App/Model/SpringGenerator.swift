import Foundation
import simd

// Build 204 (Kai: Generatoren nacheinander – hier Federn): drei Federn, die sich drucken lassen.
//
// Zickzack: ein Mäanderband zwischen zwei Endplatten – EIN Profil aus Strecken und Bögen, flach extrudiert. Druckt
// ohne Stützen und federt auf Druck und Zug. Spirale: Flachspirale mit Nabe und Haken (Drehfeder, wie im
// Aufziehwerk) – ebenfalls ein Profil; das Band läuft tangential aus der Nabe heraus. Schraubenfeder: der bekannte
// Wendel, wahlweise mit Vierkantdraht und Endringen; die druckt nur mit Stützen sauber.
// Lage: Zickzack und Spirale liegen flach (Profil in X/Y, Höhe entlang Z), die Schraubenfeder steht auf Z.

enum SpringKind: String, CaseIterable, Identifiable {
    case zigzag = "Zickzack"
    case spiral = "Spirale"
    case coil = "Schraubenfeder"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .zigzag: return "Zickzack-Feder: federt auf Druck und Zug, liegt flach und druckt ohne Stützen – die beste Wahl für den 3D-Druck."
        case .spiral: return "Flachspirale: Drehfeder mit Nabe und Haken, zum Aufziehen und Rückstellen. Druckt flach ohne Stützen."
        case .coil: return "Schraubenfeder: der klassische Wendel. Druckt nur mit Stützen sauber und bricht leichter zwischen den Schichten."
        }
    }
}

/// Maße und Wahl des Feder-Generators
struct SpringSpec: Equatable {
    var kind: SpringKind = .zigzag

    // Zickzack
    /// Gesamtlänge über beide Endplatten
    var length: Double = 40
    var width: Double = 16
    /// Stärke des Federbands (Zickzack und Spirale)
    var blade: Double = 1.2
    /// Höhe beim Drucken (Zickzack und Spirale)
    var height: Double = 6
    /// Zahl der federnden Blätter zwischen den Endplatten
    var blades = 6
    var plate: Double = 3

    // Spirale
    var hub: Double = 10
    var bore: GearBore = .round
    var boreSize: Double = 5
    var gap: Double = 1
    var turns: Double = 4
    /// Länge des Hakens am äußeren Ende (0 = ohne)
    var hook: Double = 4

    // Schraubenfeder
    var coilOuter: Double = 20
    var wire: Double = 2.4
    var coilTurns: Double = 5
    var coilLength: Double = 30
    var square = true
    var rings = true

    // MARK: Zickzack

    /// Alle Blätter einschließlich der beiden in den Endplatten
    var count: Int { blades + 2 }
    /// Abstand der Blätter von Mitte zu Mitte
    var pitch: Double { (length - 2 * plate + blade) / Double(max(count - 1, 1)) }
    /// Halbe Länge des geraden Teils der Blätter
    var straight: Double { width / 2 - pitch / 2 - blade / 2 }

    /// Biegeweg-Summe ∫ y² ds über alle federnden Blätter und Kehren (Kraft entlang der Feder durch die Mitte)
    var zigzagSum: Double {
        let radius: Double = pitch / 2
        let yc: Double = max(straight, 0)
        let bladePart: Double = 2 * yc * yc * yc / 3
        let turnPart: Double = radius * (Double.pi * yc * yc + 4 * yc * radius + Double.pi * radius * radius / 2)
        return Double(blades) * bladePart + Double(blades + 1) * turnPart
    }
    /// Federrate in N/mm für den Elastizitätsmodul modulus (MPa)
    func zigzagRate(modulus: Double) -> Double {
        let inertia: Double = height * blade * blade * blade / 12
        guard zigzagSum > 1e-9 else { return 0 }
        return modulus * inertia / zigzagSum
    }
    /// Federweg, bis die Randfaser strain (z. B. 0,01) gedehnt ist
    func zigzagTravel(strain: Double) -> Double {
        let arm: Double = max(straight, 0) + pitch / 2
        guard arm > 1e-9 else { return 0 }
        return strain * zigzagSum / (arm * blade / 2)
    }
    /// Weg, bis die Blätter aneinanderliegen
    var zigzagBlock: Double { Double(count - 1) * (pitch - blade) }

    // MARK: Spirale

    /// Zunahme des Radius je Bogenmaß
    var growth: Double { (blade + gap) / (2 * Double.pi) }
    var sweep: Double { 2 * Double.pi * turns }
    /// Winkel, an dem die Innenkante des Bands die Nabe verlässt
    var release: Double { blade / growth }
    /// Breite der Kerbe, mit der der Spalt an der Nabe beginnt: kein messerscharfer Keil, sondern ein stumpfes Ende
    var notch: Double { min(0.3, gap * 0.6) }
    /// Winkel, ab dem das Band frei von der Nabe ist
    var freeAngle: Double { release + notch / growth }
    func outerEdge(_ angle: Double) -> Double { hub / 2 + growth * angle }
    func innerEdge(_ angle: Double) -> Double { hub / 2 - blade + growth * angle }
    /// Größter Durchmesser (über den Haken)
    var spiralOuter: Double { 2 * (outerEdge(sweep) + max(hook, 0)) }
    /// Länge des freien Bands
    var bandLength: Double {
        let from: Double = freeAngle
        let to: Double = sweep
        let start: Double = hub / 2 - blade / 2
        return start * (to - from) + growth * (to * to - from * from) / 2
    }
    /// Drehfederrate in N·mm je Grad
    func spiralRate(modulus: Double) -> Double {
        guard bandLength > 1e-9 else { return 0 }
        let perRadian: Double = modulus * height * blade * blade * blade / (12 * bandLength)
        return perRadian * Double.pi / 180
    }
    /// Drehwinkel in Grad, bis die Randfaser strain gedehnt ist
    func spiralAngle(strain: Double) -> Double {
        2 * strain * bandLength / blade * 180 / Double.pi
    }

    // MARK: Schraubenfeder

    var coilRadius: Double { (coilOuter - wire) / 2 }
    /// Höhe eines Endrings
    var ringHeight: Double { wire + 0.6 }
    /// Höhe der Schraubenlinie (Mitte des Drahts) und ihr Fußpunkt über dem Boden
    var coilRise: Double { rings ? coilLength - ringHeight : coilLength - wire }
    var coilBase: Double { rings ? ringHeight / 2 : wire / 2 }
    var coilPitch: Double { coilRise / max(coilTurns, 0.1) }
    /// Federrate in N/mm für den Schubmodul shear (MPa)
    func coilRate(shear: Double) -> Double {
        let active: Double = max(coilTurns - (rings ? 1 : 0), 0.5)
        let mean: Double = 2 * coilRadius
        let factor: Double = square ? 5.58 : 8
        return shear * pow(wire, 4) / (factor * pow(mean, 3) * active)
    }
    /// Weg, bis die Windungen aneinanderliegen
    var coilBlock: Double { max(coilTurns * (coilPitch - wire), 0) }
}

enum SpringProfile {
    /// Schreibt Strecken und Bögen einer Kontur fortlaufend mit
    struct Pen {
        var code: [NSNumber] = []
        var at: SIMD2<Double>
        let origin: SIMD3<Double>

        init(start: SIMD2<Double>, origin: SIMD3<Double>) {
            at = start
            self.origin = origin
        }

        private func numbers(_ point: SIMD2<Double>) -> [NSNumber] {
            [NSNumber(value: origin.x + point.x), NSNumber(value: origin.y + point.y), NSNumber(value: origin.z)]
        }

        mutating func line(to point: SIMD2<Double>) {
            guard simd_distance(at, point) > 1e-7 else { return }
            code.append(NSNumber(value: 0))
            code += numbers(at)
            code += numbers(point)
            at = point
        }

        mutating func arc(through middle: SIMD2<Double>, to point: SIMD2<Double>) {
            code.append(NSNumber(value: 1))
            code += numbers(at)
            code += numbers(middle)
            code += numbers(point)
            at = point
        }
    }

    /// Zickzack-Feder: Kontur gegen den Uhrzeigersinn, Mitte der Feder im Ursprung, Länge entlang X
    static func zigzag(_ spec: SpringSpec, origin: SIMD3<Double>) -> [NSNumber] {
        let count: Int = spec.count
        let band: Double = spec.blade
        let plate: Double = spec.plate
        let pitch: Double = spec.pitch
        let half: Double = spec.width / 2
        let radius: Double = pitch / 2
        let outer: Double = radius + band / 2
        let inner: Double = radius - band / 2
        let yc: Double = spec.straight
        let first: Double = -spec.length / 2 + plate - band / 2
        let diagonal: Double = 0.5.squareRoot()
        func bladeX(_ index: Int) -> Double { first + Double(index) * pitch }
        let lastTurn: Int = count - 2
        let lastX: Double = bladeX(count - 1)
        let start = SIMD2<Double>(first + band / 2 - plate, -half)
        var pen = Pen(start: start, origin: origin)
        pen.line(to: SIMD2<Double>(first + band / 2, -half))
        // Hinweg an der Unterseite entlang: Kehre j verbindet Blatt j und j + 1, oben bei geradem j
        for turn in 0...lastTurn {
            let cx: Double = bladeX(turn) + radius
            let top: Bool = turn % 2 == 0
            let sign: Double = top ? 1 : -1
            let r: Double = top ? inner : outer
            pen.line(to: SIMD2<Double>(cx - r, sign * yc))
            if turn == lastTurn, !top {
                // Letzte Kehre unten: nur das erste Viertel außen, dann die Unterkante der Endplatte
                pen.arc(through: SIMD2<Double>(cx - r * diagonal, sign * (yc + r * diagonal)),
                        to: SIMD2<Double>(cx, sign * (yc + r)))
            } else {
                pen.arc(through: SIMD2<Double>(cx, sign * (yc + r)), to: SIMD2<Double>(cx + r, sign * yc))
            }
        }
        // Endplatte und der Rückweg über die letzte Kehre
        let lastTop: Bool = lastTurn % 2 == 0
        let lastCenter: Double = bladeX(lastTurn) + radius
        if lastTop {
            pen.line(to: SIMD2<Double>(lastX - band / 2, -half))
            pen.line(to: SIMD2<Double>(lastX - band / 2 + plate, -half))
            pen.line(to: SIMD2<Double>(lastX - band / 2 + plate, half))
            pen.line(to: SIMD2<Double>(lastCenter, half))
            pen.arc(through: SIMD2<Double>(lastCenter - outer * diagonal, yc + outer * diagonal),
                    to: SIMD2<Double>(lastCenter - outer, yc))
        } else {
            pen.line(to: SIMD2<Double>(lastX - band / 2 + plate, -half))
            pen.line(to: SIMD2<Double>(lastX - band / 2 + plate, half))
            pen.line(to: SIMD2<Double>(lastX - band / 2, half))
            pen.line(to: SIMD2<Double>(lastX - band / 2, -yc))
            pen.arc(through: SIMD2<Double>(lastCenter, -yc - inner), to: SIMD2<Double>(lastCenter - inner, -yc))
        }
        // Rückweg an der Oberseite: oben außen herum, unten innen
        var turn: Int = lastTurn - 1
        while turn >= 0 {
            let cx: Double = bladeX(turn) + radius
            let top: Bool = turn % 2 == 0
            let sign: Double = top ? 1 : -1
            let r: Double = top ? outer : inner
            pen.line(to: SIMD2<Double>(cx + r, sign * yc))
            if turn == 0 {
                // Erste Kehre: nur das Viertel bis zum Scheitel, dann die Oberkante der Endplatte
                pen.arc(through: SIMD2<Double>(cx + r * diagonal, yc + r * diagonal), to: SIMD2<Double>(cx, yc + r))
            } else {
                pen.arc(through: SIMD2<Double>(cx, sign * (yc + r)), to: SIMD2<Double>(cx - r, sign * yc))
            }
            turn -= 1
        }
        pen.line(to: SIMD2<Double>(start.x, half))
        pen.line(to: start)
        return pen.code
    }

    /// Flachspirale: Nabe, Band und Haken als eine Kontur gegen den Uhrzeigersinn, Nabe im Ursprung
    static func spiral(_ spec: SpringSpec, origin: SIMD3<Double>) -> [NSNumber] {
        let hubRadius: Double = spec.hub / 2
        let release: Double = spec.freeAngle
        let sweep: Double = spec.sweep
        func polar(_ radius: Double, _ angle: Double) -> SIMD2<Double> {
            SIMD2<Double>(radius * cos(angle), radius * sin(angle))
        }
        let start: SIMD2<Double> = polar(hubRadius, release)
        var pen = Pen(start: start, origin: origin)
        // Nabe: vom Ablösepunkt des Bands gegen den Uhrzeigersinn bis zum Winkel 0 (in zwei Bögen)
        let rest: Double = 2 * Double.pi - release
        pen.arc(through: polar(hubRadius, release + rest / 4), to: polar(hubRadius, release + rest / 2))
        pen.arc(through: polar(hubRadius, release + rest * 3 / 4), to: polar(hubRadius, 0))
        // Außenkante des Bands nach außen
        let piece: Double = Double.pi / 6
        let outerParts: Int = max(Int((sweep / piece).rounded(.up)), 1)
        for index in 0..<outerParts {
            let from: Double = sweep * Double(index) / Double(outerParts)
            let to: Double = sweep * Double(index + 1) / Double(outerParts)
            let middle: Double = (from + to) / 2
            pen.arc(through: polar(spec.outerEdge(middle), middle), to: polar(spec.outerEdge(to), to))
        }
        // Ende: Haken nach außen oder gerader Abschluss
        let along = SIMD2<Double>(cos(sweep), sin(sweep))
        let ahead = SIMD2<Double>(-sin(sweep), cos(sweep))
        let endOuter: Double = spec.outerEdge(sweep)
        let endInner: Double = spec.innerEdge(sweep)
        if spec.hook > 0.01 {
            let wide: Double = max(2 * spec.blade, 2.4)
            pen.line(to: along * (endOuter + spec.hook))
            pen.line(to: along * (endOuter + spec.hook) + ahead * wide)
            pen.line(to: along * endInner + ahead * wide)
        }
        pen.line(to: along * endInner)
        // Innenkante zurück bis zur Nabe
        let span: Double = sweep - release
        let innerParts: Int = max(Int((span / piece).rounded(.up)), 1)
        for index in 0..<innerParts {
            let from: Double = sweep - span * Double(index) / Double(innerParts)
            let to: Double = sweep - span * Double(index + 1) / Double(innerParts)
            let middle: Double = (from + to) / 2
            pen.arc(through: polar(spec.innerEdge(middle), middle), to: polar(spec.innerEdge(to), to))
        }
        // Stumpfes Ende des Spalts: radial zurück auf die Nabe
        pen.line(to: start)
        return pen.code
    }
}

/// Ergebnis: Feder und Text für das Info-Fenster
struct SpringResult {
    var shape: PCKShape
}

extension ModelStore {
    /// Feder rechnen. origin = Mitte unten.
    func springShape(_ spec: SpringSpec, at origin: SIMD3<Double>) -> (result: SpringResult?, error: String?) {
        let failed = "Die Feder ließ sich so nicht rechnen – Maße etwas ändern."
        switch spec.kind {
        case .zigzag:
            guard spec.blades >= 1, spec.blades <= 40 else { return (nil, "Zwischen 1 und 40 Blätter wählen.") }
            guard spec.blade >= 0.6, spec.blade <= 5 else { return (nil, "Bandstärke zwischen 0,6 und 5 mm wählen.") }
            guard spec.height >= 1, spec.height <= 100 else { return (nil, "Höhe zwischen 1 und 100 mm wählen.") }
            guard spec.plate >= spec.blade else { return (nil, "Die Endplatten müssen mindestens so dick wie das Band sein.") }
            guard spec.length > 2 * spec.plate + 2 else { return (nil, "Die Feder ist für die Endplatten zu kurz.") }
            guard spec.pitch - spec.blade >= 0.4 else {
                return (nil, "Zu viele Blätter für diese Länge – zwischen den Blättern bleiben weniger als 0,4 mm.")
            }
            guard spec.straight >= 0.5 else { return (nil, "Die Feder ist zu schmal für diesen Blattabstand – breiter wählen oder mehr Blätter.") }
            let wire = SpringProfile.zigzag(spec, origin: origin)
            guard let shape = PCKShape.prism(profileWires: [wire], direction: SIMD3<Double>(0, 0, spec.height)),
                  shape.volume > 1e-6 else { return (nil, failed) }
            return (SpringResult(shape: shape), nil)
        case .spiral:
            guard spec.blade >= 0.6, spec.blade <= 5 else { return (nil, "Bandstärke zwischen 0,6 und 5 mm wählen.") }
            guard spec.gap >= 0.3, spec.gap <= 20 else { return (nil, "Spalt zwischen 0,3 und 20 mm wählen.") }
            guard spec.turns >= 1.5, spec.turns <= 20 else { return (nil, "Zwischen 1,5 und 20 Windungen wählen.") }
            guard spec.height >= 1, spec.height <= 100 else { return (nil, "Höhe zwischen 1 und 100 mm wählen.") }
            guard spec.hub >= 4, spec.hub / 2 > spec.blade + 0.5 else { return (nil, "Die Nabe ist für dieses Band zu klein.") }
            var wires: [[NSNumber]] = [SpringProfile.spiral(spec, origin: origin)]
            if spec.bore != .none {
                // Wandstärke der Nabe um die Bohrung
                let reach: Double = spec.bore == .hex ? spec.boreSize / 3.0.squareRoot() : spec.boreSize / 2
                guard spec.boreSize >= 1, reach + 1.2 <= spec.hub / 2 else {
                    return (nil, "Die Bohrung ist für die Nabe zu groß – es bleiben weniger als 1,2 mm Wand.")
                }
                let hole = gearBoreWire(spec.bore, size: spec.boreSize, center: origin)
                if !hole.isEmpty { wires.append(hole) }
            }
            guard let shape = PCKShape.prism(profileWires: wires, direction: SIMD3<Double>(0, 0, spec.height)),
                  shape.volume > 1e-6 else { return (nil, failed) }
            return (SpringResult(shape: shape), nil)
        case .coil:
            guard spec.wire >= 1, spec.wire <= 10 else { return (nil, "Drahtstärke zwischen 1 und 10 mm wählen.") }
            guard spec.coilOuter >= 4 * spec.wire else { return (nil, "Der Außendurchmesser muss mindestens das Vierfache der Drahtstärke sein.") }
            guard spec.coilTurns >= 1.5, spec.coilTurns <= 40 else { return (nil, "Zwischen 1,5 und 40 Windungen wählen.") }
            guard spec.coilRise > 1, spec.coilPitch - spec.wire >= 0.4 else {
                return (nil, "Zu viele Windungen für diese Länge – zwischen den Windungen bleiben weniger als 0,4 mm.")
            }
            let axis = SIMD3<Double>(0, 0, 1)
            let radius: Double = spec.coilRadius
            let base: SIMD3<Double> = origin + axis * spec.coilBase
            var helix: PCKShape?
            if spec.square {
                let h: Double = spec.wire / 2
                let profile: [NSNumber] = [radius - h, -h, radius + h, -h, radius + h, h, radius - h, h].map { NSNumber(value: $0) }
                helix = PCKShape.helixSweep(base: base, axis: axis, radius: radius, pitch: spec.coilPitch,
                                            height: spec.coilRise, leftHanded: false, profileRZ: profile)
            } else {
                helix = PCKShape.spring(base: base, axis: axis, radius: radius, pitch: spec.coilPitch,
                                        height: spec.coilRise, leftHanded: false, wireDiameter: spec.wire)
            }
            guard var shape = helix, shape.volume > 1e-6 else { return (nil, failed) }
            if spec.rings {
                // Endringe: flache Ringe, in denen Anfang und Ende des Drahts stecken – die Feder steht gerade
                let helixVolume: Double = shape.volume
                var ringVolume: Double = 0
                for level in [0, spec.coilLength - spec.ringHeight] {
                    let center: SIMD3<Double> = origin + axis * level
                    let outer: [NSNumber] = [NSNumber(value: 3), NSNumber(value: center.x), NSNumber(value: center.y),
                                             NSNumber(value: center.z), NSNumber(value: 0), NSNumber(value: 0),
                                             NSNumber(value: 1), NSNumber(value: radius + spec.wire / 2 + 0.2)]
                    let inner: [NSNumber] = [NSNumber(value: 3), NSNumber(value: center.x), NSNumber(value: center.y),
                                             NSNumber(value: center.z), NSNumber(value: 0), NSNumber(value: 0),
                                             NSNumber(value: 1), NSNumber(value: radius - spec.wire / 2 - 0.2)]
                    guard let ring = PCKShape.prism(profileWires: [outer, inner],
                                                    direction: SIMD3<Double>(0, 0, spec.ringHeight)),
                          let joined = shape.fusing(ring) else {
                        return (nil, "Die Endringe ließen sich nicht ansetzen – ohne Endringe versuchen.")
                    }
                    ringVolume += ring.volume
                    shape = joined
                }
                // Plausibilität: die Vereinigung ist größer als jedes Teil und kleiner als die Summe
                let total: Double = shape.volume
                guard total > max(helixVolume, ringVolume) * 0.999, total < (helixVolume + ringVolume) * 1.001 else {
                    return (nil, "Die Endringe ließen sich nicht ansetzen – ohne Endringe versuchen.")
                }
            }
            return (SpringResult(shape: shape), nil)
        }
    }
}
