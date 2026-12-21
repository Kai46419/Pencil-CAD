import Foundation
import simd

// Build 202 (Kai: Generatoren nacheinander – hier Riemenscheiben und Zahnriemenräder): Zahnriemenscheiben für GT2
// und HTD, dazu glatte Umlenkrollen und Keilrillen-Scheiben.
//
// Zahnriemen: Die Nut ist aus den Kennradien des Riemenprofils aufgebaut (GT2: Grundradius 0,555 mm, Flankenradius
// 1,0 mm, Zahnhöhe 0,75 mm; HTD: Halbkreis mit geraden Wänden), der Außen-Ø folgt aus Teilung und Zähnezahl. Der
// Zahnkranz ist ein Profil, einmal extrudiert; Borde mit 45°-Schräge werden als Drehkörper angefügt (sie stecken
// 0,3 mm im Zahnkranz), danach kommt die Bohrung. Die Scheibe steht aufrecht auf einem Bord und druckt ohne Stützen.

/// Riemenprofil bzw. Art der Scheibe
enum PulleyKind: String, CaseIterable, Identifiable {
    case gt2 = "GT2 2 mm"
    case htd3 = "HTD 3M"
    case htd5 = "HTD 5M"
    case flat = "Glatt"
    case vee = "Keilrille"

    var id: Self { self }

    var timing: Bool { self == .gt2 || self == .htd3 || self == .htd5 }

    /// Teilung des Riemens und Abstand der Wirklinie vom Außen-Ø (nur Zahnriemen)
    var pitch: Double {
        switch self {
        case .gt2: return 2
        case .htd3: return 3
        case .htd5: return 5
        case .flat, .vee: return 0
        }
    }
    var lineOffset: Double {
        switch self {
        case .gt2: return 0.254
        case .htd3: return 0.381
        case .htd5: return 0.5715
        case .flat, .vee: return 0
        }
    }
    /// Kleinste sinnvolle Zähnezahl
    var fewest: Int {
        switch self {
        case .gt2: return 12
        case .htd3: return 10
        case .htd5: return 12
        case .flat, .vee: return 0
        }
    }

    var purpose: String {
        switch self {
        case .gt2: return "Der übliche Zahnriemen in 3D-Druckern und kleinen Antrieben: 2 mm Teilung, meist 6 mm breit."
        case .htd3: return "Zahnriemen mit runden Zähnen, 3 mm Teilung – für mehr Kraft als GT2."
        case .htd5: return "Kräftiger Zahnriemen mit 5 mm Teilung, etwa für Fräsen und Antriebe."
        case .flat: return "Glatte Rolle mit Borden – als Umlenkrolle für den Riemenrücken oder für Flachriemen und Seile."
        case .vee: return "Scheibe mit V-förmiger Rille für Rundriemen, Keilriemen oder Schnur."
        }
    }
}

/// Maße und Wahl des Riemenscheiben-Generators
struct PulleySpec: Equatable {
    var kind: PulleyKind = .gt2
    var teeth = 20
    /// Breite des Riemens
    var belt: Double = 6
    /// Zugabe an der Zahnnut für den Druck
    var allowance: Double = 0.05
    /// Borde: 0, 1 (unten) oder 2
    var flanges = 2
    /// Glatt und Keilrille: Durchmesser der Lauffläche bzw. außen
    var diameter: Double = 30
    var bore: GearBore = .round
    var boreSize: Double = 5
    /// Nabe oben: Höhe (0 = keine)
    var hub: Double = 6
    /// Querloch in der Nabe für eine Madenschraube M3
    var setScrew = true

    static let flangeThickness: Double = 1
    static let flangeHeight: Double = 1.4

    /// Außenradius des Zahnkranzes bzw. der Lauffläche
    var radius: Double {
        guard kind.timing else { return diameter / 2 }
        return Double(teeth) * kind.pitch / Double.pi / 2 - kind.lineOffset
    }
    /// Wirk-Ø des Zahnriemens
    var pitchDiameter: Double { kind.timing ? Double(teeth) * kind.pitch / Double.pi : diameter }
    /// Höhe eines Bords samt Schräge
    var flangeStack: Double { Self.flangeThickness + Self.flangeHeight }
    /// Freie Breite für den Riemen (mit etwas Luft)
    var track: Double { belt + 1 }
    /// Höhe der Scheibe ohne Nabe
    var height: Double { track + Double(flanges) * flangeStack }
    var hubRadius: Double { max(boreSize / 2 + 4, min(radius, 8)) }
}

enum PulleyProfile {
    /// Punkt auf einem Kreis um center in der Mitte zwischen den Richtungen zu a und b
    private static func between(_ center: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>, _ radius: Double) -> SIMD2<Double> {
        let sum: SIMD2<Double> = (a - center) + (b - center)
        let length: Double = simd_length(sum)
        guard length > 1e-12 else { return a }
        return center + sum / length * radius
    }

    /// Schnittpunkt zweier Kreise – der mit dem größeren x
    private static func crossing(_ first: SIMD2<Double>, _ firstRadius: Double, _ second: SIMD2<Double>,
                                 _ secondRadius: Double) -> SIMD2<Double>? {
        let distance: Double = simd_distance(first, second)
        guard distance > 1e-9 else { return nil }
        let along: Double = (firstRadius * firstRadius - secondRadius * secondRadius + distance * distance) / (2 * distance)
        let rest: Double = firstRadius * firstRadius - along * along
        guard rest >= 0 else { return nil }
        let direction: SIMD2<Double> = (second - first) / distance
        let foot: SIMD2<Double> = first + direction * along
        let side = SIMD2<Double>(direction.y, -direction.x) * rest.squareRoot()
        let a: SIMD2<Double> = foot + side
        let b: SIMD2<Double> = foot - side
        return a.x > b.x ? a : b
    }

    /// Eine Zahnnut im Rahmen der Scheibe (Achse im Ursprung, Nutmitte auf +y), von links nach rechts. Die
    /// Kantenrundungen schließen tangential an den Außenkreis an. Liefert die Segmente und den rechten Endpunkt auf
    /// dem Außenkreis; nil, wenn die Nut für diesen Radius nicht aufgeht.
    static func groove(_ kind: PulleyKind, radius: Double, allowance: Double) -> (segments: [(arc: Bool, points: [SIMD2<Double>])], end: SIMD2<Double>)? {
        func mirror(_ point: SIMD2<Double>) -> SIMD2<Double> { SIMD2<Double>(-point.x, point.y) }
        var segments: [(arc: Bool, points: [SIMD2<Double>])] = []
        let origin = SIMD2<Double>(0, 0)
        if kind == .gt2 {
            let bottom: Double = 0.555 + allowance
            let flank: Double = 1.0 + allowance
            let edge: Double = 0.15
            // Grundkreis mittig, Flankenkreis der rechten Flanke 0,4 mm links der Mitte auf Höhe des Außen-Ø
            let bottomCenter = SIMD2<Double>(0, radius - 0.195)
            let flankCenter = SIMD2<Double>(-0.4, radius)
            let meet: SIMD2<Double> = flankCenter + simd_normalize(bottomCenter - flankCenter) * flank
            // Kantenrundung: innen am Außenkreis, außen am Flankenkreis
            guard radius > edge + 0.5, let edgeCenter = crossing(origin, radius - edge, flankCenter, flank + edge) else { return nil }
            let leave: SIMD2<Double> = flankCenter + simd_normalize(edgeCenter - flankCenter) * flank
            let end: SIMD2<Double> = edgeCenter * (radius / (radius - edge))
            segments.append((arc: true, points: [mirror(end), between(mirror(edgeCenter), mirror(end), mirror(leave), edge), mirror(leave)]))
            segments.append((arc: true, points: [mirror(leave), between(mirror(flankCenter), mirror(leave), mirror(meet), flank), mirror(meet)]))
            segments.append((arc: true, points: [mirror(meet), SIMD2<Double>(0, bottomCenter.y - bottom), meet]))
            segments.append((arc: true, points: [meet, between(flankCenter, meet, leave, flank), leave]))
            segments.append((arc: true, points: [leave, between(edgeCenter, leave, end, edge), end]))
            return (segments, end)
        }
        // HTD: Halbkreis am Grund, gerade Wände, gerundete Kanten
        let curve: Double = (kind == .htd3 ? 0.89 : 1.55) + allowance
        let deep: Double = (kind == .htd3 ? 1.21 : 2.16) + allowance
        let edge: Double = kind == .htd3 ? 0.26 : 0.48
        let middle: Double = radius - deep + curve
        let lowest = SIMD2<Double>(0, radius - deep)
        let reach: Double = (radius - edge) * (radius - edge) - (curve + edge) * (curve + edge)
        guard radius > edge + 0.5, reach > 0 else { return nil }
        let straight = SIMD2<Double>(curve + edge, reach.squareRoot())
        if straight.y > middle + 1e-6 {
            // gerade Wand zwischen Halbkreis und Kantenrundung
            let end: SIMD2<Double> = straight * (radius / (radius - edge))
            let wallTop = SIMD2<Double>(curve, straight.y)
            let wallFoot = SIMD2<Double>(curve, middle)
            segments.append((arc: true, points: [mirror(end), between(mirror(straight), mirror(end), mirror(wallTop), edge), mirror(wallTop)]))
            segments.append((arc: false, points: [mirror(wallTop), mirror(wallFoot)]))
            segments.append((arc: true, points: [mirror(wallFoot), lowest, wallFoot]))
            segments.append((arc: false, points: [wallFoot, wallTop]))
            segments.append((arc: true, points: [wallTop, between(straight, wallTop, end, edge), end]))
            return (segments, end)
        }
        // kleine Scheibe: die Kantenrundung schließt direkt an den Grundkreis an
        let bottomCenter = SIMD2<Double>(0, middle)
        guard let edgeCenter = crossing(origin, radius - edge, bottomCenter, curve + edge) else { return nil }
        let meet: SIMD2<Double> = bottomCenter + simd_normalize(edgeCenter - bottomCenter) * curve
        let end: SIMD2<Double> = edgeCenter * (radius / (radius - edge))
        segments.append((arc: true, points: [mirror(end), between(mirror(edgeCenter), mirror(end), mirror(meet), edge), mirror(meet)]))
        segments.append((arc: true, points: [mirror(meet), lowest, meet]))
        segments.append((arc: true, points: [meet, between(edgeCenter, meet, end, edge), end]))
        return (segments, end)
    }

    /// Steg zwischen zwei Nuten auf dem Außenkreis (negativ = die Nuten laufen ineinander)
    static func land(_ spec: PulleySpec, allowance: Double) -> Double {
        guard let built = groove(spec.kind, radius: spec.radius, allowance: allowance) else { return -1 }
        let part: Double = 2 * Double.pi / Double(max(spec.teeth, 3))
        return spec.radius * (part - 2 * atan2(built.end.x, built.end.y))
    }

    /// Größte Zugabe, bei der zwischen den Nuten noch 0,3 mm Steg bleiben
    static func allowance(_ spec: PulleySpec) -> Double {
        var value: Double = max(spec.allowance, 0)
        while value > 0.001, land(spec, allowance: value) < 0.3 {
            value -= 0.01
        }
        return max(value, 0)
    }

    /// Umriss des Zahnkranzes als Profil in der Ebene z = center.z (gegen den Uhrzeigersinn)
    static func wire(_ spec: PulleySpec, center: SIMD3<Double>) -> [NSNumber] {
        let radius: Double = spec.radius
        let count: Int = spec.teeth
        guard let built = groove(spec.kind, radius: radius, allowance: allowance(spec)) else { return [] }
        var code: [NSNumber] = []
        func add(_ kind: Int, _ points: [SIMD2<Double>]) {
            code.append(NSNumber(value: kind))
            for point in points {
                code.append(NSNumber(value: center.x + point.x))
                code.append(NSNumber(value: center.y + point.y))
                code.append(NSNumber(value: center.z))
            }
        }
        // örtlicher Rahmen einer Nut beim Winkel angle: x entlang des Umfangs, y radial
        func world(_ point: SIMD2<Double>, _ angle: Double) -> SIMD2<Double> {
            SIMD2<Double>(point.y * cos(angle) - point.x * sin(angle), point.y * sin(angle) + point.x * cos(angle))
        }
        for index in 0..<count {
            let angle: Double = 2 * Double.pi * Double(index) / Double(count)
            let next: Double = 2 * Double.pi * Double(index + 1) / Double(count)
            for segment in built.segments {
                add(segment.arc ? 1 : 0, segment.points.map { world($0, angle) })
            }
            // Zahnkopf: Bogen auf dem Außen-Ø bis zur nächsten Nut
            let midway: Double = angle + Double.pi / Double(count)
            add(1, [world(built.end, angle),
                    SIMD2<Double>(radius * cos(midway), radius * sin(midway)),
                    world(SIMD2<Double>(-built.end.x, built.end.y), next)])
        }
        return code
    }
}

extension ModelStore {
    /// Drehkörper aus einem Halbprofil (x = Radius, y = Höhe über origin)
    private func pulleyTurned(_ points: [SIMD2<Double>], origin: SIMD3<Double>) -> PCKShape? {
        var code: [NSNumber] = []
        for index in 0..<points.count {
            let a: SIMD2<Double> = points[index]
            let b: SIMD2<Double> = points[(index + 1) % points.count]
            guard simd_distance(a, b) > 1e-9 else { continue }
            code.append(NSNumber(value: 0))
            code += [NSNumber(value: origin.x + a.x), NSNumber(value: origin.y), NSNumber(value: origin.z + a.y)]
            code += [NSNumber(value: origin.x + b.x), NSNumber(value: origin.y), NSNumber(value: origin.z + b.y)]
        }
        return PCKShape.revolve(profileWires: [code], axisOrigin: origin, axisDirection: SIMD3<Double>(0, 0, 1),
                                angle: 2 * Double.pi)
    }

    /// Riemenscheibe rechnen. origin = Mitte unten auf dem Druckbett.
    func pulleyShape(_ spec: PulleySpec, at origin: SIMD3<Double>) -> (shape: PCKShape?, error: String?) {
        let failed = "Die Scheibe ließ sich so nicht rechnen – Maße etwas ändern."
        let up = SIMD3<Double>(0, 0, 1)
        guard spec.belt >= 2, spec.belt <= 60 else { return (nil, "Riemenbreite zwischen 2 und 60 mm wählen.") }
        guard spec.flanges >= 0, spec.flanges <= 2 else { return (nil, "0, 1 oder 2 Borde wählen.") }
        guard spec.hub >= 0, spec.hub <= 60 else { return (nil, "Nabenhöhe zwischen 0 und 60 mm wählen.") }
        let radius: Double = spec.radius
        if spec.kind.timing {
            guard spec.teeth >= spec.kind.fewest, spec.teeth <= 200 else {
                return (nil, "Für \(spec.kind.rawValue) zwischen \(spec.kind.fewest) und 200 Zähnen wählen.")
            }
        } else {
            guard spec.diameter >= 8, spec.diameter <= 300 else { return (nil, "Durchmesser zwischen 8 und 300 mm wählen.") }
        }
        // Um die Bohrung müssen bis zum Nutgrund mindestens 1,5 mm stehen bleiben
        let depth: Double
        switch spec.kind {
        case .gt2: depth = 0.75 + spec.allowance
        case .htd3: depth = 1.21 + spec.allowance
        case .htd5: depth = 2.16 + spec.allowance
        case .flat: depth = 0
        case .vee: depth = min(spec.belt * 0.8, radius * 0.5)
        }
        let boreReach: Double = spec.bore == .none ? 0 : (spec.bore == .hex ? spec.boreSize / 3.0.squareRoot() : spec.boreSize / 2)
        if spec.bore != .none {
            guard spec.boreSize >= 1 else { return (nil, "Die Bohrung muss mindestens 1 mm groß sein.") }
            guard boreReach + 1.5 <= radius - depth else {
                return (nil, "Die Bohrung ist für diese Scheibe zu groß – mehr Zähne bzw. größerer Durchmesser oder kleinere Bohrung.")
            }
        }
        let rim: Double = radius + PulleySpec.flangeHeight
        let thick: Double = PulleySpec.flangeThickness
        let slope: Double = PulleySpec.flangeHeight
        let stack: Double = spec.flangeStack
        let lower: Double = spec.flanges >= 1 ? stack : 0
        let total: Double = spec.height

        var body: PCKShape
        if spec.kind.timing {
            // Zahnkranz über die Riemenbreite, steckt 0,3 mm in den Borden
            let from: Double = spec.flanges >= 1 ? lower - 0.3 : 0
            let to: Double = spec.flanges == 2 ? total - stack + 0.3 : total
            guard PulleyProfile.land(spec, allowance: 0) >= 0.25 else {
                return (nil, "Bei so wenigen Zähnen laufen die Nuten ineinander – mehr Zähne wählen.")
            }
            let outline: [NSNumber] = PulleyProfile.wire(spec, center: origin + up * from)
            guard !outline.isEmpty,
                  let crown = PCKShape.prism(profileWires: [outline], direction: up * (to - from)) else { return (nil, failed) }
            body = crown
            // Borde: je eine volle Scheibe, deren Kante zur Riemenseite mit 45° abgedreht ist. Der Zahnkranz steckt
            // 0,3 mm darin, so liegt keine Fläche auf einer anderen.
            if spec.flanges >= 1 {
                guard let disc = PCKShape.cylinder(base: origin, axis: up, radius: rim, height: stack),
                      let bevel = pulleyTurned([SIMD2<Double>(radius - 1, stack + 1), SIMD2<Double>(rim + 1, thick - 1),
                                                SIMD2<Double>(rim + 1, stack + 1)], origin: origin),
                      let flange = disc.cutting(bevel),
                      let joined = body.fusing(flange) else { return (nil, failed) }
                body = joined
            }
            if spec.flanges == 2 {
                guard let disc = PCKShape.cylinder(base: origin + up * (total - stack), axis: up, radius: rim, height: stack),
                      let bevel = pulleyTurned([SIMD2<Double>(radius - 1, total - stack - 1),
                                                SIMD2<Double>(rim + 1, total - stack - 1),
                                                SIMD2<Double>(rim + 1, total - thick + 1)], origin: origin),
                      let flange = disc.cutting(bevel),
                      let joined = body.fusing(flange) else { return (nil, failed) }
                body = joined
            }
        } else {
            // Glatt bzw. Keilrille: ein Zylinder, aus dem die Lauffläche bzw. die Rille als Ring herausgedreht wird
            let tall: Double = spec.kind == .vee ? spec.belt + 2 * thick : total
            let widest: Double = spec.kind == .flat && spec.flanges >= 1 ? rim : radius
            guard let blank = PCKShape.cylinder(base: origin, axis: up, radius: widest, height: tall) else { return (nil, failed) }
            body = blank
            var ring: [SIMD2<Double>] = []
            if spec.kind == .vee {
                // V-Rille mit 38° Öffnung, mittig; am Grund 0,6 mm breit
                let groove: Double = depth
                let lean: Double = tan(19 * Double.pi / 180)
                let middle: Double = tall / 2
                let mouth: Double = 0.3 + (groove + 1) * lean
                ring = [SIMD2<Double>(radius + 1, middle - mouth), SIMD2<Double>(radius + 1, middle + mouth),
                        SIMD2<Double>(radius - groove, middle + 0.3), SIMD2<Double>(radius - groove, middle - 0.3)]
                guard middle - mouth >= 0.6 else { return (nil, "Die Rille ist für diese Riemenbreite zu tief – breiter wählen.") }
            } else if spec.flanges >= 1 {
                // Lauffläche zwischen den Borden; die Schrägen stehen 45°
                let upperEnd: Double = spec.flanges == 2 ? tall - thick + 1 : tall + 1
                ring = [SIMD2<Double>(radius, thick + slope), SIMD2<Double>(rim + 1, thick - 1),
                        SIMD2<Double>(rim + 1, upperEnd), SIMD2<Double>(radius, spec.flanges == 2 ? tall - thick - slope : tall + 1)]
            }
            if !ring.isEmpty {
                guard let cutter = pulleyTurned(ring, origin: origin), let turned = body.cutting(cutter) else {
                    return (nil, failed)
                }
                body = turned
            }
        }
        let high: Double = spec.kind == .vee ? spec.belt + 2 * thick : total
        // Nabe oben: steckt 0,5 mm in der Scheibe
        if spec.hub > 0.05 {
            guard spec.hubRadius >= boreReach + 1.5 else { return (nil, "Die Bohrung ist für die Nabe zu groß.") }
            guard let hub = PCKShape.cylinder(base: origin + up * (high - 0.5), axis: up, radius: spec.hubRadius,
                                              height: spec.hub + 0.5),
                  let joined = body.fusing(hub) else { return (nil, failed) }
            body = joined
        }
        var tools: [PCKShape] = []
        if spec.bore != .none {
            let wire: [NSNumber] = gearBoreWire(spec.bore, size: spec.boreSize, center: origin - up * 1)
            guard let drill = PCKShape.prism(profileWires: [wire], direction: up * (high + spec.hub + 2)) else {
                return (nil, failed)
            }
            tools.append(drill)
        }
        // Querloch für eine Madenschraube M3 mitten in der Nabe (2,8 mm: die Schraube schneidet ihr Gewinde selbst)
        if spec.setScrew, spec.hub >= 5, spec.bore != .none {
            let base: SIMD3<Double> = origin + up * (high + spec.hub / 2)
            if let cross = PCKShape.cylinder(base: base, axis: SIMD3<Double>(1, 0, 0), radius: 1.4, height: spec.hubRadius + 1) {
                tools.append(cross)
            }
        }
        guard !tools.isEmpty else {
            guard let plain = body.validatedSolid() else { return (nil, failed) }
            return (plain, nil)
        }
        guard let tool = tools.count == 1 ? tools[0] : PCKShape.compound(tools),
              let cut = body.cutting(tool, fuzzy: 0),
              let checked = cut.validatedSolid() else { return (nil, failed) }
        return (checked, nil)
    }
}
