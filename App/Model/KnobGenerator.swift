import Foundation
import simd

// Build 199 (Kai: Generatoren nacheinander – hier Knäufe und Drehgriffe): Sterngriff, Rändelknopf oder glatter Knopf
// für eine Schraube oder Mutter, wahlweise für eine D-Welle.
//
// Der Griff liegt mit seiner Außenseite auf dem Druckbett, die Nabe zeigt nach oben – so druckt er ohne Stützen.
// Umriss als ein Profil (Mulden als exakte Bögen), Nabe angefügt, danach in einem Schritt Fasen, Loch und Tasche
// geschnitten.

/// Form des Griffs
enum KnobStyle: String, CaseIterable, Identifiable {
    case star = "Stern"
    case knurled = "Rändel"
    case smooth = "Glatt"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .star: return "Sterngriff mit Mulden für die Finger – lässt sich kräftig anziehen, auch mit Handschuhen."
        case .knurled: return "Feine Riffelung rundum – für kleine Knöpfe und feinfühliges Einstellen."
        case .smooth: return "Glatter runder Knopf, etwa als Möbelknauf oder Abdeckung."
        }
    }
}

/// Wie der Knauf befestigt wird
enum KnobMount: String, CaseIterable, Identifiable {
    case nut = "Mutter"
    case head = "Schraubenkopf"
    case hole = "Nur Loch"
    case shaft = "D-Welle"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .nut: return "Sechskantmutter in einer Tasche auf der Außenseite: der Knauf wird auf einen Gewindestift gedreht."
        case .head: return "Sechskantschraube mit dem Kopf in der Tasche: ihr Gewinde schaut aus der Nabe – ein Knauf mit Gewindestift."
        case .hole: return "Nur ein Durchgangsloch, etwa für eine Schraube von außen."
        case .shaft: return "Sackloch mit Abflachung für eine D-Welle, etwa an einem Drehregler."
        }
    }
}

/// Schraubengröße mit den Maßen von Mutter und Sechskantkopf
enum KnobScrew: String, CaseIterable, Identifiable {
    case m3 = "M3"
    case m4 = "M4"
    case m5 = "M5"
    case m6 = "M6"
    case m8 = "M8"
    case m10 = "M10"

    var id: Self { self }

    /// Durchgangsloch, Schlüsselweite, Höhe der Mutter, Höhe des Sechskantkopfs
    var sizes: (hole: Double, flats: Double, nut: Double, head: Double) {
        switch self {
        case .m3: return (3.4, 5.5, 2.4, 2.0)
        case .m4: return (4.5, 7, 3.2, 2.8)
        case .m5: return (5.5, 8, 4.0, 3.5)
        case .m6: return (6.6, 10, 5.0, 4.0)
        case .m8: return (9.0, 13, 6.5, 5.3)
        case .m10: return (11.0, 17, 8.0, 6.4)
        }
    }
}

/// Maße und Wahl des Knauf-Generators
struct KnobSpec: Equatable {
    var style: KnobStyle = .star
    var diameter: Double = 40
    /// Höhe des Griffs
    var height: Double = 14
    /// Zahl der Lappen beim Stern
    var lobes = 5
    /// Nabe: Höhe über dem Griff (0 = keine) und Durchmesser (0 = von selbst)
    var hub: Double = 10
    var hubDiameter: Double = 0
    var mount: KnobMount = .nut
    var screw: KnobScrew = .m6
    /// D-Welle: Durchmesser und Tiefe des Sacklochs
    var shaft: Double = 6
    var shaftDepth: Double = 12
    /// Kanten des Griffs anfasen
    var chamfer = true

    /// Luft der Tasche je Seite (Mutter fällt hinein)
    static let pocketPlay: Double = 0.2

    var radius: Double { diameter / 2 }
    /// Tiefe der Mulden bzw. Rillen
    var scallop: Double {
        switch style {
        case .star: return max(radius * 0.2, 2)
        case .knurled: return 0.6
        case .smooth: return 0
        }
    }
    /// Radius des vollen Kerns innerhalb der Mulden
    var core: Double { radius - scallop }
    /// Eckmaß der Sechskant-Tasche
    var pocketCorner: Double { (screw.sizes.flats + 2 * Self.pocketPlay) / 3.0.squareRoot() }
    /// Tiefe der Tasche
    var pocketDepth: Double {
        switch mount {
        case .nut: return screw.sizes.nut + 0.2
        case .head: return screw.sizes.head + 0.2
        case .hole, .shaft: return 0
        }
    }
    /// Durchmesser der Nabe
    var hubSize: Double {
        if hubDiameter > 0.5 { return hubDiameter }
        let bore: Double = mount == .shaft ? shaft : screw.sizes.hole
        // Build 212 (Kai: bei M8 und M10 verschwand der Knauf): um die Tasche für Mutter oder Kopf bleiben 2 mm
        // stehen – die Nabe wächst mit der Schraube, höchstens bis zum Kern des Griffs
        var wanted: Double = max(diameter * 0.45, bore + 6)
        if mount == .nut || mount == .head { wanted = max(wanted, 2 * (pocketCorner + 2)) }
        return min(wanted, max(2 * core, bore + 6))
    }
    /// Gesamthöhe
    var total: Double { height + max(hub, 0) }
}

extension ModelStore {
    /// Knauf rechnen. origin = Mitte der Außenseite des Griffs auf dem Druckbett.
    func knobShape(_ spec: KnobSpec, at origin: SIMD3<Double>) -> (shape: PCKShape?, error: String?) {
        let failed = "Der Knauf ließ sich so nicht rechnen – Maße etwas ändern."
        let up = SIMD3<Double>(0, 0, 1)
        guard spec.diameter >= 10, spec.diameter <= 150 else { return (nil, "Durchmesser zwischen 10 und 150 mm wählen.") }
        guard spec.height >= 4, spec.height <= 80 else { return (nil, "Griffhöhe zwischen 4 und 80 mm wählen.") }
        guard spec.hub >= 0, spec.hub <= 80 else { return (nil, "Nabenhöhe zwischen 0 und 80 mm wählen.") }
        let radius: Double = spec.radius
        let sizes = spec.screw.sizes
        // Um Loch bzw. Tasche müssen im Kern mindestens 2 mm stehen bleiben
        let inner: Double
        switch spec.mount {
        case .nut, .head: inner = spec.pocketCorner
        case .hole: inner = sizes.hole / 2
        case .shaft: inner = spec.shaft / 2
        }
        guard inner + 2 <= spec.core else {
            return (nil, "Der Knauf ist für diese Befestigung zu klein – größerer Durchmesser oder kleinere Schraube.")
        }
        if spec.mount == .nut || spec.mount == .head {
            guard spec.pocketDepth + 1.5 <= spec.total else {
                return (nil, "Der Knauf ist für diese Tasche zu flach – höher machen oder eine Nabe geben.")
            }
        }
        if spec.mount == .shaft {
            guard spec.shaft >= 2, spec.shaft <= 20 else { return (nil, "Wellen-Ø zwischen 2 und 20 mm wählen.") }
            guard spec.shaftDepth >= 3, spec.shaftDepth <= spec.total - 1.5 else {
                return (nil, "Das Loch für die Welle ist zu tief – es müssen mindestens 1,5 mm Boden bleiben.")
            }
        }
        let hubRadius: Double = spec.hubSize / 2
        if spec.hub > 0.05 {
            guard hubRadius <= spec.core, hubRadius >= inner + 1.5 else {
                return (nil, "Der Naben-Ø passt nicht – er muss kleiner als der Kern des Griffs und größer als Loch bzw. Welle sein.")
            }
        }

        // Umriss des Griffs
        let outline: [NSNumber]
        switch spec.style {
        case .smooth:
            outline = [NSNumber(value: 3), NSNumber(value: origin.x), NSNumber(value: origin.y), NSNumber(value: origin.z),
                       NSNumber(value: 0), NSNumber(value: 0), NSNumber(value: 1), NSNumber(value: radius)]
        case .star:
            guard spec.lobes >= 3, spec.lobes <= 12 else { return (nil, "Zwischen 3 und 12 Lappen wählen.") }
            // Mulden: jede nimmt 60 % ihrer Teilung ein
            let deep: Double = spec.scallop
            let halfChord: Double = radius * sin(0.6 * Double.pi / Double(spec.lobes))
            let cutter: Double = (halfChord * halfChord + deep * deep) / (2 * deep)
            guard let wire = ClosureProfile.fluted(center: origin, radius: radius, count: spec.lobes, cutter: cutter,
                                                   depth: deep) else {
                return (nil, "So viele Lappen passen nicht auf diesen Durchmesser.")
            }
            outline = wire
        case .knurled:
            var count: Int = min(max(12, Int((2 * Double.pi * radius / 3).rounded())), 90)
            var wire: [NSNumber]?
            while count >= 8, wire == nil {
                wire = ClosureProfile.fluted(center: origin, radius: radius, count: count, cutter: 1.0, depth: spec.scallop)
                count -= 2
            }
            guard let found = wire else { return (nil, failed) }
            outline = found
        }
        guard var body = PCKShape.prism(profileWires: [outline], direction: up * spec.height) else { return (nil, failed) }
        // Nabe: steckt 0,5 mm im Griff, damit keine Fläche auf einer anderen liegt
        if spec.hub > 0.05 {
            guard let hub = PCKShape.cylinder(base: origin + up * (spec.height - 0.5), axis: up, radius: hubRadius,
                                              height: spec.hub + 0.5),
                  let joined = body.fusing(hub) else { return (nil, failed) }
            body = joined
        }

        var tools: [PCKShape] = []
        // Fasen oben und unten am Griff: Ringe mit dreieckigem Querschnitt, um die Achse gedreht
        if spec.chamfer {
            let size: Double = min(2, spec.height * 0.2)
            func ring(_ points: [SIMD2<Double>]) -> PCKShape? {
                var code: [NSNumber] = []
                for index in 0..<points.count {
                    let a: SIMD2<Double> = points[index]
                    let b: SIMD2<Double> = points[(index + 1) % points.count]
                    code.append(NSNumber(value: 0))
                    code += [NSNumber(value: origin.x + a.x), NSNumber(value: origin.y), NSNumber(value: origin.z + a.y)]
                    code += [NSNumber(value: origin.x + b.x), NSNumber(value: origin.y), NSNumber(value: origin.z + b.y)]
                }
                return PCKShape.revolve(profileWires: [code], axisOrigin: origin, axisDirection: up, angle: 2 * Double.pi)
            }
            let high: Double = spec.height
            // unten (auf dem Bett) und oben; die Schräge geht durch (Radius − Fase, Kante) und (Radius, Kante ∓ Fase)
            if let lower = ring([SIMD2<Double>(radius - size - 1, -1), SIMD2<Double>(radius + 2, -1),
                                 SIMD2<Double>(radius + 2, size + 2)]) {
                tools.append(lower)
            }
            if let upper = ring([SIMD2<Double>(radius - size - 1, high + 1), SIMD2<Double>(radius + 2, high - size - 2),
                                 SIMD2<Double>(radius + 2, high + 1)]) {
                tools.append(upper)
            }
        }
        switch spec.mount {
        case .nut, .head, .hole:
            guard let drill = PCKShape.cylinder(base: origin - up * 1, axis: up, radius: sizes.hole / 2,
                                                height: spec.total + 2) else { return (nil, failed) }
            tools.append(drill)
            if spec.mount != .hole {
                // Sechskant-Tasche von der Außenseite (unten)
                let corner: Double = spec.pocketCorner
                var xyz: [NSNumber] = []
                for index in 0..<6 {
                    let angle: Double = Double.pi / 3 * Double(index)
                    xyz.append(NSNumber(value: origin.x + corner * cos(angle)))
                    xyz.append(NSNumber(value: origin.y + corner * sin(angle)))
                    xyz.append(NSNumber(value: origin.z - 1))
                }
                guard let pocket = PCKShape.prism(pointsXYZ: xyz, direction: up * (spec.pocketDepth + 1)) else {
                    return (nil, failed)
                }
                tools.append(pocket)
            }
        case .shaft:
            // Sackloch von der Nabenseite (oben): Kreis mit Abflachung, die Welle ist dort 0,9 × Ø hoch
            let bore: Double = spec.shaft / 2 + 0.1
            let flat: Double = 0.4 * spec.shaft + 0.1
            let half: Double = max(bore * bore - flat * flat, 0).squareRoot()
            let level: Double = origin.z + spec.total - spec.shaftDepth
            func numbers(_ x: Double, _ y: Double) -> [NSNumber] {
                [NSNumber(value: origin.x + x), NSNumber(value: origin.y + y), NSNumber(value: level)]
            }
            var code: [NSNumber] = [NSNumber(value: 1)]
            code += numbers(flat, half)
            code += numbers(-bore, 0)
            code += numbers(flat, -half)
            code.append(NSNumber(value: 0))
            code += numbers(flat, -half)
            code += numbers(flat, half)
            guard let socket = PCKShape.prism(profileWires: [code], direction: up * (spec.shaftDepth + 1)) else {
                return (nil, failed)
            }
            tools.append(socket)
        }
        guard !tools.isEmpty else { return (body.validatedSolid(), nil) }
        guard let tool = tools.count == 1 ? tools[0] : PCKShape.compound(tools),
              let cut = body.cutting(tool, fuzzy: 0),
              let checked = cut.validatedSolid() else { return (nil, failed) }
        return (checked, nil)
    }
}
