import Foundation
import simd

// Build 207 (Kai: Generatoren nacheinander – hier Abstandshalter, Buchsen und Scheiben): Kleinteile rund um die
// Schraube.
//
// Scheibe, Buchse (Abstandshalter) und Bundbuchse sind derselbe Körper mit anderen Maßen: ein Drehkörper aus einem
// Halbprofil – Loch, Bund unten und Senkung oben stecken schon im Profil, ohne Booleschen Schnitt. Mit Sechskant
// außen wird der Körper ein Prisma, Bund und Senkung kommen dann als je eine Vereinigung bzw. ein Schnitt dazu.
// Mit „Anzahl“ liegen mehrere Teile druckfertig im Raster. Lage: Achse auf Z, Bund unten auf dem Druckbett.

enum SpacerKind: String, CaseIterable, Identifiable {
    case washer = "Scheibe"
    case sleeve = "Buchse"
    case flanged = "Bundbuchse"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .washer: return "Unterlegscheibe: verteilt den Druck des Schraubenkopfs und gleicht kleine Abstände aus."
        case .sleeve: return "Buchse: hält zwei Teile auf Abstand, die Schraube geht hindurch. Auch als Distanzhülse für Platinen."
        case .flanged: return "Bundbuchse: Buchse mit Kragen – der Bund liegt auf und verhindert, dass sie durch das Loch rutscht."
        }
    }
}

/// Schraubengröße mit den üblichen Maßen (Durchgangsloch mittel, Scheibe nach DIN 125, Senkungen)
enum SpacerScrew: String, CaseIterable, Identifiable {
    case free = "Frei"
    case m3 = "M3"
    case m4 = "M4"
    case m5 = "M5"
    case m6 = "M6"
    case m8 = "M8"

    var id: Self { self }

    /// Durchgangsloch (mittel)
    var hole: Double {
        switch self {
        case .free: return 0
        case .m3: return 3.4
        case .m4: return 4.5
        case .m5: return 5.5
        case .m6: return 6.6
        case .m8: return 9
        }
    }
    /// Scheibe nach DIN 125: Loch, Außen-Ø, Dicke
    var washer: SIMD3<Double> {
        switch self {
        case .free: return SIMD3<Double>(0, 0, 0)
        case .m3: return SIMD3<Double>(3.2, 7, 0.5)
        case .m4: return SIMD3<Double>(4.3, 9, 0.8)
        case .m5: return SIMD3<Double>(5.3, 10, 1)
        case .m6: return SIMD3<Double>(6.4, 12, 1.6)
        case .m8: return SIMD3<Double>(8.4, 16, 1.6)
        }
    }
    /// Zylindersenkung für Zylinderkopfschrauben: Ø und Tiefe
    var counterbore: SIMD2<Double> {
        switch self {
        case .free: return SIMD2<Double>(0, 0)
        case .m3: return SIMD2<Double>(6.5, 3)
        case .m4: return SIMD2<Double>(8.25, 4)
        case .m5: return SIMD2<Double>(9.75, 5)
        case .m6: return SIMD2<Double>(11.25, 6)
        case .m8: return SIMD2<Double>(14.25, 8)
        }
    }
    /// Kopf-Ø der Senkkopfschraube (90°)
    var countersunk: Double {
        switch self {
        case .free: return 0
        case .m3: return 6.72
        case .m4: return 8.96
        case .m5: return 11.2
        case .m6: return 13.44
        case .m8: return 17.92
        }
    }
}

enum SpacerSink: String, CaseIterable, Identifiable {
    case none = "Ohne"
    case counterbore = "Zylinderkopf"
    case countersunk = "Senkkopf"

    var id: Self { self }
}

/// Maße und Wahl des Generators für Scheiben und Buchsen
struct SpacerSpec: Equatable {
    var kind: SpacerKind = .sleeve
    var screw: SpacerScrew = .m4
    var hole: Double = 4.5
    /// Außen-Ø, bei Sechskant die Schlüsselweite
    var outer: Double = 9
    /// Länge der Buchse bzw. Dicke der Scheibe
    var length: Double = 10
    var hex = false
    var flange: Double = 15
    var flangeThickness: Double = 1.6
    var sink: SpacerSink = .none
    var sinkDiameter: Double = 8.25
    var sinkDepth: Double = 4
    var count = 1

    var hasFlange: Bool { kind == .flanged }
    /// Größter Radius des Körpers ohne Bund (bei Sechskant über die Ecken)
    var bodyRadius: Double { hex ? outer / 3.0.squareRoot() : outer / 2 }
    /// Kleinste Wand zwischen Loch und Außenform
    var wall: Double { outer / 2 - hole / 2 }
    /// Tiefe der Senkung: beim Senkkopf ergibt sie sich aus dem Kopf-Ø (90°)
    var sinkReach: Double {
        switch sink {
        case .none: return 0
        case .counterbore: return sinkDepth
        case .countersunk: return max(sinkDiameter / 2 - hole / 2, 0)
        }
    }
    /// Platz eines Teils im Raster
    var footprint: Double { 2 * max(bodyRadius, hasFlange ? flange / 2 : 0) }
    var columns: Int { Int(Double(max(count, 1)).squareRoot().rounded(.up)) }
    var rows: Int { Int((Double(max(count, 1)) / Double(columns)).rounded(.up)) }
    var gridStep: Double { footprint + 3 }
}

enum SpacerLayout {
    /// Halbprofil des runden Körpers (Radius, Höhe) gegen den Uhrzeigersinn: Loch, Bund unten, Senkung oben
    static func profile(_ spec: SpacerSpec) -> [SIMD2<Double>] {
        let inner: Double = spec.hole / 2
        let outer: Double = spec.outer / 2
        var points: [SIMD2<Double>] = [SIMD2<Double>(inner, 0)]
        if spec.hasFlange {
            points.append(SIMD2<Double>(spec.flange / 2, 0))
            points.append(SIMD2<Double>(spec.flange / 2, spec.flangeThickness))
            points.append(SIMD2<Double>(outer, spec.flangeThickness))
        } else {
            points.append(SIMD2<Double>(outer, 0))
        }
        points.append(SIMD2<Double>(outer, spec.length))
        switch spec.sink {
        case .none:
            points.append(SIMD2<Double>(inner, spec.length))
        case .counterbore:
            points.append(SIMD2<Double>(spec.sinkDiameter / 2, spec.length))
            points.append(SIMD2<Double>(spec.sinkDiameter / 2, spec.length - spec.sinkDepth))
            points.append(SIMD2<Double>(inner, spec.length - spec.sinkDepth))
        case .countersunk:
            points.append(SIMD2<Double>(spec.sinkDiameter / 2, spec.length))
            points.append(SIMD2<Double>(inner, spec.length - spec.sinkReach))
        }
        return points
    }

    /// Mitten der Teile im Raster um den Ursprung
    static func places(_ spec: SpacerSpec) -> [SIMD2<Double>] {
        let total: Int = max(spec.count, 1)
        let columns: Int = spec.columns
        let rows: Int = spec.rows
        var list: [SIMD2<Double>] = []
        for index in 0..<total {
            let column: Int = index % columns
            let row: Int = index / columns
            list.append(SIMD2<Double>((Double(column) - Double(columns - 1) / 2) * spec.gridStep,
                                      (Double(row) - Double(rows - 1) / 2) * spec.gridStep))
        }
        return list
    }
}

/// Ergebnis: alle Teile als ein Körper und das Volumen eines Teils
struct SpacerResult {
    var shape: PCKShape
    var single: Double
}

extension ModelStore {
    /// Ein Teil mit der Achse durch axis
    private func spacerPart(_ spec: SpacerSpec, axis: SIMD3<Double>) -> PCKShape? {
        let up = SIMD3<Double>(0, 0, 1)
        if !spec.hex {
            return PCKShape.revolve(profileWires: [BearingLayout.wire(SpacerLayout.profile(spec), axis: axis)],
                                    axisOrigin: axis, axisDirection: up, angle: 2 * Double.pi)
        }
        // Sechskant: Prisma, der Bund als Scheibe darunter (0,3 mm ineinander), Loch und Senkung als ein Schnitt
        let corner: Double = spec.bodyRadius
        let low: Double = spec.hasFlange ? spec.flangeThickness - 0.3 : 0
        var outline = SpringProfile.Pen(start: SIMD2<Double>(corner, 0), origin: axis + up * low)
        for index in 1...6 {
            let angle: Double = Double.pi / 3 * Double(index % 6)
            outline.line(to: SIMD2<Double>(corner * cos(angle), corner * sin(angle)))
        }
        let hexWire: [NSNumber] = outline.code
        guard var body = PCKShape.prism(profileWires: [hexWire], direction: up * (spec.length - low)) else { return nil }
        if spec.hasFlange {
            guard let disc = PCKShape.cylinder(base: axis, axis: up, radius: spec.flange / 2, height: spec.flangeThickness),
                  let joined = body.fusing(disc) else { return nil }
            body = joined
        }
        var tools: [PCKShape] = []
        guard let bore = PCKShape.cylinder(base: axis - up * 1, axis: up, radius: spec.hole / 2, height: spec.length + 2) else {
            return nil
        }
        tools.append(bore)
        switch spec.sink {
        case .none:
            break
        case .counterbore:
            guard let pocket = PCKShape.cylinder(base: axis + up * (spec.length - spec.sinkDepth), axis: up,
                                                 radius: spec.sinkDiameter / 2, height: spec.sinkDepth + 1) else { return nil }
            tools.append(pocket)
        case .countersunk:
            // Kegel 90°, über die Oberseite hinaus verlängert
            let reach: Double = spec.sinkReach
            guard let cone = PCKShape.cone(base: axis + up * (spec.length - reach), axis: up, bottomRadius: spec.hole / 2,
                                           topRadius: spec.hole / 2 + reach + 1, height: reach + 1) else { return nil }
            tools.append(cone)
        }
        guard let tool = PCKShape.compound(tools), let cut = body.cutting(tool, fuzzy: 0) else { return nil }
        return cut
    }

    /// Scheiben oder Buchsen rechnen. origin = Mitte des Rasters auf dem Druckbett.
    func spacerShapes(_ spec: SpacerSpec, at origin: SIMD3<Double>) -> (result: SpacerResult?, error: String?) {
        let failed = "Das Teil ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.hole >= 1, spec.hole <= 100 else { return (nil, "Loch zwischen 1 und 100 mm wählen.") }
        guard spec.wall >= 0.8 else { return (nil, "Zwischen Loch und Außenform bleiben weniger als 0,8 mm Wand – außen größer wählen.") }
        guard spec.outer <= 200 else { return (nil, "Außen höchstens 200 mm.") }
        guard spec.length >= 0.4, spec.length <= 300 else { return (nil, "Länge zwischen 0,4 und 300 mm wählen.") }
        guard spec.count >= 1, spec.count <= 50 else { return (nil, "Zwischen 1 und 50 Stück wählen.") }
        if spec.hasFlange {
            guard spec.flange / 2 >= spec.bodyRadius + 0.8 else { return (nil, "Der Bund muss mindestens 1,6 mm größer als die Buchse sein.") }
            guard spec.flangeThickness >= 0.6, spec.flangeThickness <= spec.length - 0.6 else {
                return (nil, "Der Bund muss mindestens 0,6 mm dick und dünner als die Buchse lang sein.")
            }
        }
        switch spec.sink {
        case .none:
            break
        case .counterbore:
            guard spec.sinkDiameter > spec.hole + 0.4, spec.sinkDiameter / 2 <= spec.outer / 2 - 0.8 else {
                return (nil, "Die Senkung muss größer als das Loch sein und außen 0,8 mm Wand lassen.")
            }
            guard spec.sinkDepth >= 0.4, spec.sinkDepth <= spec.length - 0.8 else {
                return (nil, "Unter der Senkung müssen mindestens 0,8 mm stehen bleiben.")
            }
        case .countersunk:
            guard spec.sinkDiameter > spec.hole + 0.4, spec.sinkDiameter / 2 <= spec.outer / 2 - 0.4 else {
                return (nil, "Der Senkkopf muss größer als das Loch sein und außen 0,4 mm Rand lassen.")
            }
            guard spec.sinkReach <= spec.length - 0.6 else { return (nil, "Für diesen Senkkopf ist das Teil zu kurz.") }
        }
        guard let first = spacerPart(spec, axis: origin), first.volume > 1e-6 else { return (nil, failed) }
        let single: Double = first.volume
        guard spec.count > 1 else { return (SpacerResult(shape: first, single: single), nil) }
        var all: [PCKShape] = []
        for place in SpacerLayout.places(spec) {
            if let copy = first.translated(by: SIMD3<Double>(place.x, place.y, 0)) { all.append(copy) }
        }
        guard all.count == spec.count, let together = PCKShape.compound(all) else { return (nil, failed) }
        return (SpacerResult(shape: together, single: single), nil)
    }
}
