import Foundation
import simd

// Build 198 (Kai: Generatoren nacheinander – hier Rohrverbinder und Adapter): gerader Verbinder zwischen zwei Rohren
// oder Schläuchen, etwa Staubsauger-Adapter, Muffe, Reduzierung oder Schlauchtülle.
//
// Der Verbinder ist ein Drehkörper: ein Halbprofil (Radius, Höhe) wird einmal um die Achse gedreht. Er steht
// aufrecht – Ende A unten auf dem Druckbett, Ende B oben – und druckt so ohne Stützen: alle Übergänge sind
// flacher als 45°.

/// Wie ein Ende angeschlossen wird
enum PipeEndKind: String, CaseIterable, Identifiable {
    case into = "Steckt in"
    case over = "Geht über"
    case barb = "Schlauchtülle"

    var id: Self { self }

    /// Was der Durchmesser bei dieser Art misst
    var sizeName: String {
        switch self {
        case .into: return "Innen-Ø des Gegenstücks"
        case .over: return "Außen-Ø des Gegenstücks"
        case .barb: return "Innen-Ø des Schlauchs"
        }
    }
}

/// Ein Ende des Verbinders
struct PipeEnd: Equatable {
    var kind: PipeEndKind
    /// Maß des Gegenstücks (siehe PipeEndKind.sizeName)
    var size: Double
    /// Länge, auf der Verbinder und Gegenstück ineinanderstecken
    var length: Double
}

/// Maße und Wahl des Rohrverbinder-Generators
struct PipeSpec: Equatable {
    /// Ende unten auf dem Druckbett und Ende oben
    var lower = PipeEnd(kind: .into, size: 35, length: 30)
    var upper = PipeEnd(kind: .over, size: 32, length: 30)
    var wall: Double = 2
    /// Spiel im Radius zwischen Verbinder und Gegenstück
    var clearance: Double = 0.2
    /// Konus der Steckflächen in Grad (klemmt beim Einstecken)
    var taper: Double = 1
    /// Rippen einer Schlauchtülle
    var ribs = 3
    /// Anschlag innen, an dem ein eingestecktes Rohr anliegt
    var stop = true

    static let stopHeight: Double = 1.5
}

/// Halbprofil eines Endes, von der Öffnung (Höhe 0) bis zum Körper (Höhe = Einstecklänge)
struct PipeEndProfile {
    var outer: [SIMD2<Double>]
    var inner: [SIMD2<Double>]

    /// Radien am Körper
    var outerRadius: Double { outer.last?.x ?? 0 }
    var innerRadius: Double { inner.last?.x ?? 0 }
    /// Radien an der Öffnung
    var openOuter: Double { outer.first?.x ?? 0 }
    var openInner: Double { inner.first?.x ?? 0 }

    init(_ end: PipeEnd, spec: PipeSpec) {
        let slope: Double = tan(spec.taper * Double.pi / 180)
        let length: Double = end.length
        let wall: Double = spec.wall
        switch end.kind {
        case .into:
            // Außenmaß zählt; zur Öffnung hin um den Konus schlanker
            let radius: Double = end.size / 2 - spec.clearance
            outer = [SIMD2<Double>(radius - length * slope, 0), SIMD2<Double>(radius, length)]
            inner = [SIMD2<Double>(radius - length * slope - wall, 0), SIMD2<Double>(radius - wall, length)]
        case .over:
            // Innenmaß zählt; zur Öffnung hin um den Konus weiter
            let radius: Double = end.size / 2 + spec.clearance
            inner = [SIMD2<Double>(radius + length * slope, 0), SIMD2<Double>(radius, length)]
            outer = [SIMD2<Double>(radius + length * slope + wall, 0), SIMD2<Double>(radius + wall, length)]
        case .barb:
            // Schaft etwas dünner als der Schlauch, die Rippen dicker: zur Öffnung hin flach ansteigend (der Schlauch
            // gleitet darüber), zum Körper hin mit 45° abfallend (er hält)
            let shaft: Double = end.size / 2 - 0.3
            let high: Double = max(0.6, 0.05 * end.size)
            let count: Int = max(1, min(spec.ribs, Int(length / (high / 0.35))))
            let pitch: Double = length / (Double(count) + 0.25)
            var points: [SIMD2<Double>] = [SIMD2<Double>(shaft, 0)]
            for index in 0..<count {
                let start: Double = 0.25 * pitch + Double(index) * pitch
                let peak: Double = start + 0.65 * pitch
                points.append(SIMD2<Double>(shaft, start))
                points.append(SIMD2<Double>(shaft + high, peak))
                points.append(SIMD2<Double>(shaft, min(peak + high, start + pitch)))
            }
            if let last = points.last, last.y < length - 1e-9 { points.append(SIMD2<Double>(shaft, length)) }
            outer = points
            inner = [SIMD2<Double>(shaft - wall, 0), SIMD2<Double>(shaft - wall, length)]
        }
    }
}

/// Ergebnis des Generators
struct PipeResult {
    var shape: PCKShape
    /// Gesamtlänge und kleinster Innen-Ø (Durchlass)
    var length: Double
    var passage: Double
    /// Größter Außen-Ø
    var widest: Double
}

enum PipeLayout {
    /// Halbprofil des ganzen Verbinders als geschlossenes Vieleck (x = Radius, y = Höhe), dazu die Gesamtlänge
    static func profile(_ spec: PipeSpec) -> (points: [SIMD2<Double>], length: Double) {
        let lower = PipeEndProfile(spec.lower, spec: spec)
        let upper = PipeEndProfile(spec.upper, spec: spec)
        let stop: Double = PipeSpec.stopHeight
        // Anschlag nur, wo das Rohr sonst durchrutschen würde (das andere Ende ist innen nicht enger)
        let lowerStop: Bool = spec.stop && spec.lower.kind == .over && upper.innerRadius >= lower.innerRadius - 0.5
        let upperStop: Bool = spec.stop && spec.upper.kind == .over && lower.innerRadius >= upper.innerRadius - 0.5
        // Übergang zwischen den Enden: flacher als 45°, damit er ohne Stützen druckt
        let outerStep: Double = abs(lower.outerRadius - upper.outerRadius)
        let innerStep: Double = abs(lower.innerRadius - upper.innerRadius)
        var middle: Double = max(2, 1.5 * max(outerStep, innerStep))
        let needed: Double = 1 + (lowerStop ? 2 * stop + 1 : 0) + (upperStop ? 2 * stop + 1 : 0)
        middle = max(middle, needed)
        let total: Double = spec.lower.length + middle + spec.upper.length
        var points: [SIMD2<Double>] = lower.outer
        for point in upper.outer.reversed() {
            points.append(SIMD2<Double>(point.x, total - point.y))
        }
        // Innen von oben nach unten
        for point in upper.inner {
            points.append(SIMD2<Double>(point.x, total - point.y))
        }
        let upperSeat: Double = total - spec.upper.length
        let lowerSeat: Double = spec.lower.length
        if upperStop {
            // Absatz, auf dem das Rohr von oben aufsitzt; darunter läuft er mit 45° aus
            let radius: Double = upper.innerRadius
            let deep: Double = min(stop, radius - 1)
            points.append(SIMD2<Double>(radius - deep, upperSeat))
            points.append(SIMD2<Double>(radius - deep, upperSeat - 1))
            points.append(SIMD2<Double>(radius, upperSeat - 1 - deep))
        }
        if lowerStop {
            // Anschlag für das Rohr von unten: mit 45° angeschrägt (druckt ohne Stützen)
            let radius: Double = lower.innerRadius
            let deep: Double = min(stop, radius - 1)
            points.append(SIMD2<Double>(radius, lowerSeat + 2 * deep + 1))
            points.append(SIMD2<Double>(radius - deep, lowerSeat + deep + 1))
            points.append(SIMD2<Double>(radius - deep, lowerSeat + deep))
        }
        for point in lower.inner.reversed() {
            points.append(point)
        }
        // Doppelte Punkte entfernen
        var cleaned: [SIMD2<Double>] = []
        for point in points {
            if let last = cleaned.last, simd_distance(last, point) < 1e-9 { continue }
            cleaned.append(point)
        }
        if cleaned.count > 1, let first = cleaned.first, let last = cleaned.last, simd_distance(first, last) < 1e-9 {
            cleaned.removeLast()
        }
        return (cleaned, total)
    }
}

extension ModelStore {
    /// Rohrverbinder rechnen. origin = Mitte der unteren Öffnung auf dem Druckbett.
    func pipeShape(_ spec: PipeSpec, at origin: SIMD3<Double>) -> (result: PipeResult?, error: String?) {
        let failed = "Der Verbinder ließ sich so nicht rechnen – Maße etwas ändern."
        for end in [spec.lower, spec.upper] {
            guard end.size >= 3, end.size <= 250 else { return (nil, "Durchmesser zwischen 3 und 250 mm wählen.") }
            guard end.length >= 5, end.length <= 150 else { return (nil, "Einstecklänge zwischen 5 und 150 mm wählen.") }
        }
        guard spec.wall >= 0.8, spec.wall <= 8 else { return (nil, "Wand zwischen 0,8 und 8 mm wählen.") }
        guard spec.clearance >= 0, spec.clearance <= 1 else { return (nil, "Spiel zwischen 0 und 1 mm wählen.") }
        guard spec.taper >= 0, spec.taper <= 5 else { return (nil, "Konus zwischen 0° und 5° wählen.") }
        let built = PipeLayout.profile(spec)
        let points: [SIMD2<Double>] = built.points
        guard points.count >= 4 else { return (nil, failed) }
        var narrowest: Double = Double.greatestFiniteMagnitude
        var widest: Double = 0
        for point in points {
            narrowest = min(narrowest, point.x)
            widest = max(widest, point.x)
        }
        guard narrowest >= 1 else {
            return (nil, "Innen bleibt kein Durchlass – größeren Durchmesser oder dünnere Wand wählen.")
        }
        // Halbprofil in der X/Z-Ebene als Strecken
        var code: [NSNumber] = []
        for index in 0..<points.count {
            let a: SIMD2<Double> = points[index]
            let b: SIMD2<Double> = points[(index + 1) % points.count]
            code.append(NSNumber(value: 0))
            code += [NSNumber(value: origin.x + a.x), NSNumber(value: origin.y), NSNumber(value: origin.z + a.y)]
            code += [NSNumber(value: origin.x + b.x), NSNumber(value: origin.y), NSNumber(value: origin.z + b.y)]
        }
        guard let turned = PCKShape.revolve(profileWires: [code], axisOrigin: origin, axisDirection: SIMD3<Double>(0, 0, 1),
                                            angle: 2 * Double.pi),
              let checked = turned.validatedSolid() else { return (nil, failed) }
        return (PipeResult(shape: checked, length: built.length, passage: 2 * narrowest, widest: 2 * widest), nil)
    }
}
