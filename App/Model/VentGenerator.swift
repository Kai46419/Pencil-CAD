import Foundation
import simd

// Build 203 (Kai: „Lüftungsgitter“; baut auf dem Mustergenerator auf): Schutzgitter für Lüfter in den üblichen
// Größen – quadratische Platte mit vier Schraublöchern im Lochabstand des Lüfters und einem runden Feld mit Muster.
//
// Wie der Mustergenerator: ein Profil mit allen Öffnungen als Loch-Konturen, einmal extrudiert. Neu ist das
// klassische Lüftergitter aus Ringen und Speichen; es nimmt dem Lüfter am wenigsten Luft.

/// Lüftergröße mit Lochabstand und Schraubloch
enum VentSize: String, CaseIterable, Identifiable {
    case s40 = "40"
    case s50 = "50"
    case s60 = "60"
    case s70 = "70"
    case s80 = "80"
    case s92 = "92"
    case s120 = "120"
    case s140 = "140"

    var id: Self { self }

    var size: Double { Double(rawValue) ?? 80 }

    /// Abstand der Schraublöcher (Mitte zu Mitte)
    var spacing: Double {
        switch self {
        case .s40: return 32
        case .s50: return 40
        case .s60: return 50
        case .s70: return 60
        case .s80: return 71.5
        case .s92: return 82.5
        case .s120: return 105
        case .s140: return 124.5
        }
    }
    /// Durchmesser der Schraublöcher
    var hole: Double { self == .s40 ? 3.4 : 4.4 }
}

/// Muster im Feld
enum VentPattern: String, CaseIterable, Identifiable {
    case rings = "Ringe"
    case honeycomb = "Wabe"
    case round = "Rundloch"
    case diamond = "Raute"
    case square = "Quadrat"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .rings: return "Ringe mit Speichen: das klassische Lüftergitter. Nimmt am wenigsten Luft und ist am leisesten."
        case .honeycomb: return "Wabengitter: stabil und fein, hält auch kleine Teile ab, bremst die Luft etwas mehr."
        case .round: return "Lochblech: schlicht, guter Fingerschutz, deutlich weniger Durchlass."
        case .diamond: return "Rauten wie beim Renngitter – viel Durchlass, sportlich."
        case .square: return "Quadratgitter: schlicht und offen."
        }
    }
}

/// Maße und Wahl des Lüftungsgitter-Generators
struct VentSpec: Equatable {
    var fan: VentSize = .s80
    var pattern: VentPattern = .rings
    var thickness: Double = 2
    var corner: Double = 4
    /// Weite der Öffnungen (Ringe: Abstand der Ringe) und Breite der Stege
    var opening: Double = 6
    var web: Double = 1.6
    /// Ringe: Zahl der Speichen
    var spokes = 4
    /// Schraublöcher mit Senkung für Senkkopfschrauben
    var countersink = false

    var size: Double { fan.size }
    /// Radius des runden Felds (2,5 mm Rand zur Plattenkante)
    var field: Double { size / 2 - 2.5 }
    /// Ringe: Radius der vollen Mitte über der Nabe des Lüfters
    var core: Double { max(size * 0.13, 6) }
}

/// Ergebnis: Platte und Zahlen
struct VentResult {
    var shape: PCKShape
    var openings: Int
    /// Summe der Öffnungen in mm²
    var open: Double
}

enum VentLayout {
    /// Öffnungen des Ringgitters als Konturen (Ringabschnitte zwischen den Speichen) und ihre Fläche
    static func rings(_ spec: VentSpec, origin: SIMD3<Double>) -> (wires: [[NSNumber]], area: Double) {
        var wires: [[NSNumber]] = []
        var area: Double = 0
        let count: Int = max(spec.spokes, 3)
        // Speichen sind etwas kräftiger als die Ringe
        let half: Double = spec.web * 1.5 / 2
        let part: Double = 2 * Double.pi / Double(count)
        func point(_ radius: Double, _ angle: Double) -> [NSNumber] {
            [NSNumber(value: origin.x + radius * cos(angle)), NSNumber(value: origin.y + radius * sin(angle)),
             NSNumber(value: origin.z)]
        }
        var inner: Double = spec.core
        while inner + 1 < spec.field {
            // Der äußerste Ring endet am Rand des Felds
            var outer: Double = inner + spec.opening
            if outer > spec.field - 0.5 * spec.opening { outer = spec.field }
            guard outer - inner >= 1 else { break }
            // Winkel, um den die Kante der Speiche am jeweiligen Kreis von ihrer Mitte entfernt ist
            let insideLean: Double = asin(min(half / inner, 1))
            let outsideLean: Double = asin(min(half / outer, 1))
            for index in 0..<count {
                // Speichen stehen diagonal (zu den Schraublöchern hin), die Öffnungen dazwischen
                let from: Double = Double.pi / 4 + part * Double(index)
                let to: Double = from + part
                let a0: Double = from + insideLean, a1: Double = to - insideLean
                let b0: Double = from + outsideLean, b1: Double = to - outsideLean
                guard a1 - a0 > 0.05, b1 - b0 > 0.05 else { continue }
                var code: [NSNumber] = []
                code.append(NSNumber(value: 0))
                code += point(inner, a0)
                code += point(outer, b0)
                code.append(NSNumber(value: 1))
                code += point(outer, b0)
                code += point(outer, (b0 + b1) / 2)
                code += point(outer, b1)
                code.append(NSNumber(value: 0))
                code += point(outer, b1)
                code += point(inner, a1)
                code.append(NSNumber(value: 1))
                code += point(inner, a1)
                code += point(inner, (a0 + a1) / 2)
                code += point(inner, a0)
                wires.append(code)
                // Fläche des Ringabschnitts (Mittelwert der beiden Bogenwinkel)
                area += ((a1 - a0) + (b1 - b0)) / 4 * (outer * outer - inner * inner)
            }
            if outer >= spec.field - 1e-9 { break }
            inner = outer + spec.web
        }
        return (wires, area)
    }
}

extension ModelStore {
    /// Lüftungsgitter rechnen. origin = Mitte der Platte unten.
    func ventShape(_ spec: VentSpec, at origin: SIMD3<Double>) -> (result: VentResult?, error: String?) {
        let failed = "Das Gitter ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.thickness >= 0.8, spec.thickness <= 10 else { return (nil, "Dicke zwischen 0,8 und 10 mm wählen.") }
        guard spec.opening >= 2, spec.opening <= 40 else { return (nil, "Öffnung zwischen 2 und 40 mm wählen.") }
        guard spec.web >= 0.8, spec.web <= 10 else { return (nil, "Steg zwischen 0,8 und 10 mm wählen.") }
        guard spec.corner >= 0, spec.corner <= spec.size / 2 - 1 else { return (nil, "Der Eckenradius ist zu groß.") }
        let size: Double = spec.size
        var wires: [[NSNumber]] = [BoxProfile.roundedRect(center: origin, sizeX: size, sizeY: size, radius: spec.corner)]
        var openings = 0
        var open: Double = 0
        if spec.pattern == .rings {
            guard spec.spokes >= 3, spec.spokes <= 12 else { return (nil, "Zwischen 3 und 12 Speichen wählen.") }
            let built = VentLayout.rings(spec, origin: origin)
            guard !built.wires.isEmpty else { return (nil, "Bei diesen Maßen bleibt keine Öffnung – Öffnung größer oder Steg schmaler wählen.") }
            wires += built.wires
            openings = built.wires.count
            open = built.area
        } else {
            // Rundes Feld mit einem Muster des Mustergenerators: am Rand angeschnitten, soweit das Muster es erlaubt
            var grille = GrilleSpec()
            grille.frame = .circle
            grille.diameter = 2 * spec.field + 2
            grille.border = 1
            grille.opening = spec.opening
            grille.web = spec.web
            grille.clipped = true
            switch spec.pattern {
            case .honeycomb: grille.kind = .honeycomb
            case .round: grille.kind = .roundStaggered
            case .diamond:
                grille.kind = .diamond
                grille.stretch = 1.7
            case .square: grille.kind = .square
            case .rings: grille.kind = .honeycomb
            }
            let built = GrilleLayout.cells(grille)
            guard let layout = built.result else { return (nil, built.error ?? failed) }
            for cell in layout.cells {
                let code = GrilleLayout.wire(cell, origin: origin, rounding: 0)
                if !code.isEmpty { wires.append(code) }
            }
            openings = layout.cells.count
            open = layout.open
        }
        // Vier Schraublöcher im Lochabstand des Lüfters
        let half: Double = spec.fan.spacing / 2
        let holeRadius: Double = spec.fan.hole / 2
        for x in [-half, half] {
            for y in [-half, half] {
                wires.append([NSNumber(value: 3), NSNumber(value: origin.x + x), NSNumber(value: origin.y + y),
                              NSNumber(value: origin.z), NSNumber(value: 0), NSNumber(value: 0), NSNumber(value: 1),
                              NSNumber(value: holeRadius)])
            }
        }
        guard var plate = PCKShape.prism(profileWires: wires, direction: SIMD3<Double>(0, 0, spec.thickness)),
              plate.volume > 1e-6 else { return (nil, failed) }
        // Senkungen von oben
        if spec.countersink {
            let sink: Double = min(holeRadius * 0.9, spec.thickness - 0.6)
            if sink > 0.2 {
                var cones: [PCKShape] = []
                for x in [-half, half] {
                    for y in [-half, half] {
                        let base: SIMD3<Double> = origin + SIMD3<Double>(x, y, spec.thickness - sink)
                        if let cone = PCKShape.cone(base: base, axis: SIMD3<Double>(0, 0, 1), bottomRadius: holeRadius,
                                                    topRadius: holeRadius + sink + 0.3, height: sink + 0.3) {
                            cones.append(cone)
                        }
                    }
                }
                if let tool = PCKShape.compound(cones), let sunk = plate.cutting(tool, fuzzy: 0) { plate = sunk }
            }
        }
        return (VentResult(shape: plate, openings: openings, open: open), nil)
    }
}
