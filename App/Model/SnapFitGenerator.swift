import Foundation
import simd

// Build 206 (Kai: Generatoren nacheinander – hier Schnapphaken und Steckverbindungen): zwei Verbindungen, die ohne
// Schrauben halten.
//
// Schnapphaken: federnder Balken mit Nase auf einem Sockel, dazu als Gegenstück ein Rahmen mit dem passenden
// Fenster. Der Haken ist EIN Seitenprofil, extrudiert um die Breite – er liegt beim Drucken auf der Seite, damit die
// Schichten längs durch den Balken laufen (stehend gedruckt bricht er an der Wurzel).
// Schwalbenschwanz: Zinken und Nut mit Spiel, beide als Profil extrudiert um die Länge der Führung.
// Lage: Profile in X/Y, extrudiert entlang Z.

enum SnapFitKind: String, CaseIterable, Identifiable {
    case hook = "Schnapphaken"
    case dovetail = "Schwalbenschwanz"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .hook: return "Schnapphaken: federt beim Einstecken zur Seite und rastet hinter der Kante ein. Für Deckel, Gehäusehälften und Halter."
        case .dovetail: return "Schwalbenschwanz: zwei Teile werden seitlich ineinandergeschoben und halten quer dazu fest. Für Teile, die größer sind als das Druckbett."
        }
    }
}

enum SnapFitRelease: String, CaseIterable, Identifiable {
    case releasable = "Lösbar"
    case fixed = "Fest"

    var id: Self { self }
}

/// Maße und Wahl des Generators für Schnapphaken und Steckverbindungen
struct SnapFitSpec: Equatable {
    var kind: SnapFitKind = .hook

    // Schnapphaken
    /// Länge des Balkens vom Sockel bis zur Rastfläche
    var length: Double = 15
    /// Dicke des Balkens an der Wurzel
    var thickness: Double = 2
    var width: Double = 6
    /// Hinterschnitt: so weit steht die Nase vor
    var undercut: Double = 1
    /// Dicke an der Spitze in Prozent der Wurzel (100 = gleich dick)
    var taper: Double = 50
    var release: SnapFitRelease = .releasable
    /// Dicke des Sockels
    var base: Double = 3
    var counterpart = true
    var play: Double = 0.3

    // Schwalbenschwanz
    var tailWidth: Double = 10
    var tailHeight: Double = 4
    /// Flankenwinkel gegen die Senkrechte in Grad
    var angle: Double = 30
    /// Länge der Führung
    var slide: Double = 20
    var bar: Double = 3

    // MARK: Schnapphaken

    var ratio: Double { min(max(taper, 50), 100) / 100 }
    var tip: Double { thickness * ratio }
    /// Lage der Rückseite an der Spitze
    var back: Double { thickness - tip }
    /// Rundung an der Wurzel
    var fillet: Double { 0.5 * thickness }
    var margin: Double { max(4, fillet + 2) }
    /// Die Rastfläche steigt bei „lösbar“ unter 45° an
    var rise: Double { release == .releasable ? undercut : 0 }
    var land: Double { 0.4 }
    var topFlat: Double { min(0.8, tip) }
    /// Höhe der Einführschräge (30° zur Balkenachse)
    var ramp: Double { (thickness + undercut - back - topFlat) / tan(Double.pi / 6) }
    /// Gesamthöhe über dem Sockel
    var top: Double { length + rise + land + ramp }
    /// Beiwert der zulässigen Auslenkung: 0,67 bei gleicher Dicke, 1,09 bei Verjüngung auf die Hälfte
    var factor: Double { 0.67 + (1.09 - 0.67) * (1 - ratio) / 0.5 }
    /// Dehnung an der Wurzel beim Einrasten in Prozent
    var strain: Double { undercut * thickness / (factor * length * length) * 100 }
    /// Kraft zum Einrasten in N für den Elastizitätsmodul modulus (MPa), Reibwert 0,3 und 30° Schräge
    func force(modulus: Double) -> Double {
        let bend: Double = width * thickness * thickness / 6 * modulus * (strain / 100) / length
        return bend * 1.06
    }
    /// Gegenstück: Wandstärke und Fenster (entlang der Dicke × entlang der Breite)
    var wallDepth: Double { length - play }
    var windowLow: Double { min(0, back - undercut) - play }
    var windowHigh: Double { thickness + play }
    var windowSize: SIMD2<Double> { SIMD2<Double>(windowHigh - windowLow, width + 2 * play) }

    // MARK: Schwalbenschwanz

    var slope: Double { tan(angle * Double.pi / 180) }
    /// Breite des Zinkens am Fuß
    var tailRoot: Double { tailWidth - 2 * tailHeight * slope }
    /// Hinterschnitt je Seite, der nach Abzug des Spiels übrig bleibt
    var hold: Double { tailHeight * slope - play / cos(angle * Double.pi / 180) }
    /// So weit lässt sich der Zinken abheben, bis die Flanken anliegen
    var lift: Double { play / sin(angle * Double.pi / 180) }
    /// Breite der Leisten
    var barWidth: Double { tailWidth + 2 * play / cos(angle * Double.pi / 180) + 2 * play * slope + 8 }
}

enum SnapFitProfile {
    /// Seitenprofil des Schnapphakens: Sockel unten (Oberkante y = 0), Balken nach oben, Nase nach +X
    static func hook(_ spec: SnapFitSpec, origin: SIMD3<Double>) -> [NSNumber] {
        let h: Double = spec.thickness
        let long: Double = spec.length
        let nose: Double = h + spec.undercut
        let r: Double = spec.fillet
        let m: Double = spec.margin
        let diagonal: Double = 0.5.squareRoot()
        var pen = SpringProfile.Pen(start: SIMD2<Double>(-m, -spec.base), origin: origin)
        pen.line(to: SIMD2<Double>(h + m, -spec.base))
        pen.line(to: SIMD2<Double>(h + m, 0))
        // Rundung an der Wurzel, Seite der Nase
        pen.line(to: SIMD2<Double>(h + r, 0))
        pen.arc(through: SIMD2<Double>(h + r - r * diagonal, r - r * diagonal), to: SIMD2<Double>(h, r))
        pen.line(to: SIMD2<Double>(h, long))
        // Rastfläche, Nase, Einführschräge
        pen.line(to: SIMD2<Double>(nose, long + spec.rise))
        pen.line(to: SIMD2<Double>(nose, long + spec.rise + spec.land))
        pen.line(to: SIMD2<Double>(spec.back + spec.topFlat, spec.top))
        pen.line(to: SIMD2<Double>(spec.back, spec.top))
        pen.line(to: SIMD2<Double>(spec.back, long))
        // Rückseite schräg hinunter, Rundung an der Wurzel
        let lean: Double = atan2(long, spec.back)
        let spread: Double = Double.pi - lean
        let reach: Double = r / tan(spread / 2)
        let along = SIMD2<Double>(cos(lean), sin(lean))
        let middle: Double = (lean + Double.pi) / 2
        let toward = SIMD2<Double>(cos(middle), sin(middle))
        pen.line(to: along * reach)
        pen.arc(through: toward * (r / sin(spread / 2) - r), to: SIMD2<Double>(-reach, 0))
        pen.line(to: SIMD2<Double>(-m, 0))
        pen.line(to: SIMD2<Double>(-m, -spec.base))
        return pen.code
    }

    /// Geschlossene Kontur aus Punkten
    static func polygon(_ points: [SIMD2<Double>], origin: SIMD3<Double>) -> [NSNumber] {
        guard let first = points.first else { return [] }
        var pen = SpringProfile.Pen(start: first, origin: origin)
        for point in points.dropFirst() { pen.line(to: point) }
        pen.line(to: first)
        return pen.code
    }

    /// Leiste mit Zinken (Zinken nach +Y)
    static func tail(_ spec: SnapFitSpec) -> [SIMD2<Double>] {
        let half: Double = spec.barWidth / 2
        let wide: Double = spec.tailWidth / 2
        let narrow: Double = spec.tailRoot / 2
        let top: Double = spec.bar + spec.tailHeight
        return [SIMD2<Double>(-half, 0), SIMD2<Double>(half, 0), SIMD2<Double>(half, spec.bar), SIMD2<Double>(narrow, spec.bar),
                SIMD2<Double>(wide, top), SIMD2<Double>(-wide, top), SIMD2<Double>(-narrow, spec.bar), SIMD2<Double>(-half, spec.bar)]
    }

    /// Leiste mit Nut (Öffnung nach +Y): die Flanken des Zinkens um das Spiel nach außen gesetzt
    static func socket(_ spec: SnapFitSpec) -> [SIMD2<Double>] {
        let half: Double = spec.barWidth / 2
        let shift: Double = spec.play / cos(spec.angle * Double.pi / 180)
        let mouth: Double = spec.tailRoot / 2 + shift
        let ground: Double = spec.tailWidth / 2 + shift + spec.play * spec.slope
        let top: Double = spec.bar + spec.tailHeight + spec.play
        return [SIMD2<Double>(-half, 0), SIMD2<Double>(half, 0), SIMD2<Double>(half, top), SIMD2<Double>(mouth, top),
                SIMD2<Double>(ground, spec.bar), SIMD2<Double>(-ground, spec.bar), SIMD2<Double>(-mouth, top), SIMD2<Double>(-half, top)]
    }
}

/// Ergebnis: das Teil und sein Gegenstück
struct SnapFitResult {
    var first: PCKShape
    var second: PCKShape?
}

extension ModelStore {
    /// Schnapphaken oder Schwalbenschwanz rechnen. origin = Mitte unten.
    func snapFitShapes(_ spec: SnapFitSpec, at origin: SIMD3<Double>) -> (result: SnapFitResult?, error: String?) {
        let failed = "Die Verbindung ließ sich so nicht rechnen – Maße etwas ändern."
        switch spec.kind {
        case .hook:
            guard spec.thickness >= 1, spec.thickness <= 10 else { return (nil, "Dicke zwischen 1 und 10 mm wählen.") }
            guard spec.length >= 3 * spec.thickness, spec.length <= 200 else {
                return (nil, "Der Balken muss mindestens dreimal so lang wie dick sein, sonst federt er nicht.")
            }
            guard spec.width >= 2, spec.width <= 100 else { return (nil, "Breite zwischen 2 und 100 mm wählen.") }
            guard spec.undercut >= 0.3, spec.undercut <= spec.thickness * 1.5 else {
                return (nil, "Hinterschnitt zwischen 0,3 mm und dem Anderthalbfachen der Dicke wählen.")
            }
            guard spec.base >= 1.2, spec.base <= 30 else { return (nil, "Sockel zwischen 1,2 und 30 mm wählen.") }
            guard spec.play >= 0.1, spec.play <= 1 else { return (nil, "Spiel zwischen 0,1 und 1 mm wählen.") }
            // Der Haken liegt auf der Seite: Profil in X/Y, Breite nach oben; Mitte des Sockels im Ursprung
            let shift: SIMD3<Double> = origin + SIMD3<Double>(-spec.thickness / 2, 0, 0)
            let wire = SnapFitProfile.hook(spec, origin: shift)
            guard let hook = PCKShape.prism(profileWires: [wire], direction: SIMD3<Double>(0, 0, spec.width)),
                  hook.volume > 1e-6 else { return (nil, failed) }
            guard spec.counterpart else { return (SnapFitResult(first: hook, second: nil), nil) }
            // Gegenstück: stehender Rahmen mit dem Fenster, in das der Haken einrastet – neben dem Haken
            let window: SIMD2<Double> = spec.windowSize
            let rim: Double = 5
            let size = SIMD2<Double>(window.x + 2 * rim, window.y + 2 * rim)
            let center: SIMD3<Double> = origin + SIMD3<Double>(spec.thickness / 2 + spec.margin + 8 + size.x / 2,
                                                                 (spec.top - spec.base) / 2, 0)
            let outer = BoxProfile.roundedRect(center: center, sizeX: size.x, sizeY: size.y, radius: 1.5)
            let hole = BoxProfile.roundedRect(center: center, sizeX: window.x, sizeY: window.y, radius: 0)
            guard let frame = PCKShape.prism(profileWires: [outer, hole], direction: SIMD3<Double>(0, 0, spec.wallDepth)),
                  frame.volume > 1e-6 else { return (nil, failed) }
            return (SnapFitResult(first: hook, second: frame), nil)
        case .dovetail:
            guard spec.tailHeight >= 2, spec.tailHeight <= 30 else { return (nil, "Höhe des Zinkens zwischen 2 und 30 mm wählen.") }
            guard spec.angle >= 5, spec.angle <= 45 else { return (nil, "Flankenwinkel zwischen 5° und 45° wählen.") }
            guard spec.tailRoot >= 2 else { return (nil, "Der Zinken wird am Fuß zu schmal – breiter, niedriger oder mit kleinerem Winkel wählen.") }
            guard spec.hold >= 0.3 else {
                return (nil, "Der Hinterschnitt ist kaum größer als das Spiel – der Zinken ließe sich herausziehen. Winkel oder Höhe größer wählen.")
            }
            guard spec.slide >= 3, spec.slide <= 400 else { return (nil, "Länge zwischen 3 und 400 mm wählen.") }
            guard spec.bar >= 1.2, spec.bar <= 30 else { return (nil, "Leiste zwischen 1,2 und 30 mm wählen.") }
            guard spec.play >= 0.05, spec.play <= 1 else { return (nil, "Spiel zwischen 0,05 und 1 mm wählen.") }
            let apart: Double = spec.barWidth / 2 + 3
            let direction = SIMD3<Double>(0, 0, spec.slide)
            let tailWire = SnapFitProfile.polygon(SnapFitProfile.tail(spec), origin: origin + SIMD3<Double>(-apart, 0, 0))
            let socketWire = SnapFitProfile.polygon(SnapFitProfile.socket(spec), origin: origin + SIMD3<Double>(apart, 0, 0))
            guard let tail = PCKShape.prism(profileWires: [tailWire], direction: direction),
                  let socket = PCKShape.prism(profileWires: [socketWire], direction: direction),
                  tail.volume > 1e-6, socket.volume > 1e-6 else { return (nil, failed) }
            return (SnapFitResult(first: tail, second: socket), nil)
        }
    }
}
