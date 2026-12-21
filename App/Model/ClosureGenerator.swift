import Foundation
import simd

// Build 186 (Kai: „verschließbare Röhren … Innendurchmesser, Außendurchmesser, Länge, mehrere Gewindearten, die
// praktikabel zum Drucken sind, verschiedene Verschlusskappen“): Verschlussgenerator.
//
// Aus wenigen Maßen entstehen zwei Körper: das Rohr und daneben der passende Deckel, mit der Öffnung nach oben
// (so druckt er ohne Stützen). Das Gewinde rechnet das vorhandene Gewinde-Werkzeug (ThreadModeling.swift) – hier mit
// freiem Durchmesser und, als Standard, dem Druckgewinde 45°. Das Spiel für den 3D-Druck gilt je Seite zwischen
// Rohr und Deckel.

/// Art des Verschlusses
enum ClosureKind: String, CaseIterable, Identifiable {
    case screw = "Schraubdeckel"
    case slip = "Steckdeckel"
    case plug = "Stopfen"

    var id: Self { self }
}

/// Gewindeprofil des Schraubdeckels
enum ClosureThread: String, CaseIterable, Identifiable {
    case printable = "Druck 45°"
    case trapezoidal = "Trapez 30°"
    case buttress = "Säge 45°"
    case round = "Rund"
    case metric = "Metrisch 60°"

    var id: Self { self }

    var form: ThreadForm {
        switch self {
        case .printable: return .printable
        case .trapezoidal: return .trapezoidal
        // Sägengewinde für den Druck: die Flanke, die am stehenden Rohr nach unten zeigt, hat 45° (druckt ohne
        // Stützen), die obere ist steil. DIN 513 (3° nach unten) ließe sich stehend nicht drucken.
        case .buttress: return ThreadForm(flankStart: 5, flankEnd: 45, depth: 0.45, crest: 0.15, round: 0,
                                          angleText: "5°/45°")
        case .round: return .rounded
        case .metric: return .iso
        }
    }

    /// Profil für das Innengewinde im Deckel: bei steilen Flanken bringt das Spiel im Radius kaum Luft zwischen den
    /// Flanken (Trapez 15°: nur ein Viertel davon). Darum wird der Gang im Deckel zusätzlich etwas breiter, bis
    /// zwischen den Flanken rund 0,7 × Spiel frei sind – so viel, wie das Druckgewinde 45° von selbst hat.
    func capForm(pitch: Double, clearance: Double) -> ThreadForm {
        let base = form
        guard base.round == 0, pitch > 0, clearance > 0 else { return base }
        // Der Gang wird um seine Mitte breiter: jede Flanke bekommt, was die steilere braucht
        var perFlank = 0.0
        for angle in [base.flankStart, base.flankEnd] {
            let phi: Double = angle * Double.pi / 180
            perFlank = max(perFlank, clearance * (0.7 - sin(phi)) / cos(phi))
        }
        let widen: Double = 2 * perFlank
        guard widen > 1e-6 else { return base }
        // Der Gang des Gegenstücks darf höchstens 0,9 P breit werden (sonst bliebe im Deckel kein Gang stehen)
        let width: Double = base.crest + base.depth * (tan(base.flankStart * Double.pi / 180) + tan(base.flankEnd * Double.pi / 180))
        let extra: Double = min(widen / pitch, max(0, 0.9 - width))
        return ThreadForm(flankStart: base.flankStart, flankEnd: base.flankEnd, depth: base.depth,
                          crest: base.crest + extra, round: 0, angleText: base.angleText)
    }
}

/// Griff am Deckel
enum ClosureGrip: String, CaseIterable, Identifiable {
    case plain = "Glatt"
    case grooves = "Rändel"
    case scallops = "Griffmulden"

    var id: Self { self }
}

/// Maße und Wahl des Verschlussgenerators (alles in mm)
struct ClosureSpec: Equatable {
    var inner: Double = 40
    var outer: Double = 46
    var length: Double = 120
    var closedBottom = true
    var kind: ClosureKind = .screw
    var thread: ClosureThread = .printable
    var pitch: Double = 4
    var starts = 2
    var grip: ClosureGrip = .scallops
    /// Spiel zwischen Rohr und Deckel (Gewinde: rundum im Radius; Steckdeckel und Stopfen: im Durchmesser)
    var clearance: Double = 0.3
    /// Deckel umgedreht über dem Rohr zeigen statt druckfertig daneben
    var capAbove = false
    /// Stopfen: Nut für einen Dichtring
    var seal = false

    var wall: Double { (outer - inner) / 2 }
    /// Bodenstärke (0 = offen)
    var floor: Double { closedBottom ? min(max(wall, 2), 4) : 0 }
    /// Wand des Deckels (bei Griffmulden und Rändel dicker, damit nach dem Einschneiden genug bleibt)
    var capWall: Double {
        let base = min(max(wall, 2), 4)
        guard kind == .screw else { return base }
        switch grip {
        case .plain: return base
        case .grooves: return base + 0.6
        case .scallops: return base + 1.5
        }
    }
    /// Länge des Gewindes bzw. Höhe des Absatzes, auf dem der Deckel sitzt
    var neck: Double {
        switch kind {
        case .screw: return min(max(14, 4 * pitch), length * 0.6)
        case .slip: return min(12, length * 0.4)
        case .plug: return min(10, length * 0.4)
        }
    }
    /// Inhalt in mm³ (beim Stopfen bis zu dessen Unterkante)
    var innerVolume: Double {
        let height: Double = length - floor - (kind == .plug ? neck : 0)
        return Double.pi * inner * inner / 4 * max(height, 0)
    }
}

/// Ergebnis des Generators
struct ClosureResult {
    var tube: PCKShape
    var cap: PCKShape
    /// Außen-Ø des Deckels
    var capDiameter: Double
    /// Gewindetiefe (0 ohne Gewinde)
    var threadDepth: Double
    /// Länge, auf der Deckel und Rohr ineinandergreifen
    var engaged: Double
}

extension ModelStore {
    /// Rohr und Deckel rechnen. origin = Mitte des Rohrbodens; der Deckel steht in +X daneben.
    func closureShapes(_ spec: ClosureSpec, at origin: SIMD3<Double>) -> (result: ClosureResult?, error: String?) {
        let up = SIMD3<Double>(0, 0, 1)
        let outerRadius = spec.outer / 2, innerRadius = spec.inner / 2
        let wall = spec.wall, gap = spec.clearance, length = spec.length
        guard spec.inner >= 4 else { return (nil, "Der Innen-Ø muss mindestens 4 mm sein.") }
        guard wall >= 1.2 else { return (nil, "Die Wand muss mindestens 1,2 mm dick sein – Außen-Ø größer oder Innen-Ø kleiner.") }
        guard length >= 15 else { return (nil, "Die Länge muss mindestens 15 mm sein.") }
        guard gap >= 0, gap <= 1 else { return (nil, "Spiel zwischen 0 und 1 mm wählen.") }
        let neck = spec.neck
        let bottom = spec.floor
        let capWall = spec.capWall
        let failed = "Rohr und Deckel ließen sich so nicht rechnen – Maße etwas ändern."
        guard let blank = PCKShape.cylinder(base: origin, axis: up, radius: outerRadius, height: length) else {
            return (nil, failed)
        }
        // Bohrung: bei geschlossenem Boden ab der Bodenstärke, sonst durch
        let boreStart: Double = bottom > 0 ? bottom : -1
        let boreBase: SIMD3<Double> = origin + up * boreStart
        let boreHeight: Double = length - boreStart + 1
        guard let bore = PCKShape.cylinder(base: boreBase, axis: up, radius: innerRadius, height: boreHeight) else {
            return (nil, failed)
        }
        let tube: PCKShape
        let cap: PCKShape
        var capRadius = outerRadius
        var capHeight = 0.0
        var capBase = origin
        var threadDepth = 0.0
        var engaged = 0.0

        switch spec.kind {
        case .screw:
            let form = spec.thread.form
            let depth = form.depth * spec.pitch
            threadDepth = depth
            guard outerRadius - gap / 2 - depth - innerRadius >= 0.8 else {
                return (nil, "Die Wand ist für diese Steigung zu dünn – kleinere Steigung oder dickere Wand wählen.")
            }
            var thread = ThreadSpec()
            thread.family = .trapezoidal
            thread.customSize = ThreadSize(name: "Rohr", diameter: spec.outer, pitch: spec.pitch)
            thread.customForm = form
            thread.pitch = spec.pitch
            thread.starts = min(max(spec.starts, 1), 4)
            thread.clearance = gap
            thread.cosmetic = false
            thread.chamfer = true
            thread.runoutDIN76 = false
            // Außengewinde oben am Rohr (am vollen Stab, die Bohrung kommt danach)
            thread.fullLength = false
            thread.length = neck
            thread.offset = 0
            let outside = ThreadTarget(body: 0, origin: origin, axis: up, radius: outerRadius, length: length,
                                       external: true, lowOpen: false, highOpen: true)
            let threaded = threadedBody(blank, spec: thread, target: outside)
            guard let bar = threaded.shape else { return (nil, threaded.error ?? failed) }
            guard let hollow = bar.cutting(bore) else { return (nil, failed) }
            tube = hollow
            // Deckel: Öffnung oben, Innengewinde von der Öffnung bis zum Grund
            capRadius = outerRadius + gap / 2 + capWall
            // Der Deckel greift nur so weit, wie die Gewindenut am Rohr reicht (sie endet 0,3 P vor dem Absatz) –
            // so liegt sein Boden auf dem Rohrrand auf, statt vorher am glatten Rohr anzustoßen
            let depthInside: Double = neck - max(0.3 * spec.pitch, 0.2) - 0.3
            engaged = depthInside
            capHeight = capWall + depthInside
            capBase = origin + SIMD3<Double>(outerRadius + capRadius + 12, 0, 0)
            let holeRadius: Double = outerRadius + gap / 2 - depth
            guard let lid = PCKShape.cylinder(base: capBase, axis: up, radius: capRadius, height: capHeight),
                  let hole = PCKShape.cylinder(base: capBase + up * capWall, axis: up, radius: holeRadius,
                                               height: depthInside + 1),
                  let cup = lid.cutting(hole) else { return (nil, failed) }
            thread.fullLength = true
            thread.customForm = spec.thread.capForm(pitch: spec.pitch, clearance: gap)
            let inside = ThreadTarget(body: 0, origin: capBase + up * capWall, axis: up, radius: holeRadius,
                                      length: depthInside, external: false, lowOpen: false, highOpen: true)
            let tapped = threadedBody(cup, spec: thread, target: inside)
            guard let finished = tapped.shape else { return (nil, tapped.error ?? failed) }
            cap = closureGrip(finished, spec: spec, base: capBase, radius: capRadius, height: capHeight)
        case .slip:
            guard wall >= 2 else {
                return (nil, "Für den Steckdeckel muss die Wand mindestens 2 mm dick sein (Absatz am Rohr).")
            }
            // Absatz: oben ist das Rohr außen um die halbe Wand schmaler, der Deckel sitzt bündig
            let neckRadius: Double = outerRadius - wall / 2
            guard let lower = PCKShape.cylinder(base: origin, axis: up, radius: outerRadius, height: length - neck),
                  let upper = PCKShape.cylinder(base: origin, axis: up, radius: neckRadius, height: length),
                  let stepped = lower.fusing(upper), let hollow = stepped.cutting(bore) else { return (nil, failed) }
            tube = hollow
            capRadius = outerRadius
            let depthInside: Double = neck - 0.3
            engaged = depthInside
            capHeight = capWall + depthInside
            capBase = origin + SIMD3<Double>(2 * outerRadius + 12, 0, 0)
            // Steckpassung: halbes Spiel je Seite, damit der Deckel durch Reibung hält
            guard let lid = PCKShape.cylinder(base: capBase, axis: up, radius: capRadius, height: capHeight),
                  let hole = PCKShape.cylinder(base: capBase + up * capWall, axis: up, radius: neckRadius + gap / 2,
                                               height: depthInside + 1),
                  let cup = lid.cutting(hole) else { return (nil, failed) }
            cap = cup
        case .plug:
            guard let hollow = blank.cutting(bore) else { return (nil, failed) }
            tube = hollow
            capRadius = outerRadius
            let plate: Double = min(max(wall, 2), 4) + 1
            capHeight = plate + neck
            engaged = neck
            capBase = origin + SIMD3<Double>(2 * outerRadius + 12, 0, 0)
            let plugRadius: Double = innerRadius - gap / 2
            guard plugRadius > 1.5,
                  let flange = PCKShape.cylinder(base: capBase, axis: up, radius: capRadius, height: plate),
                  let stem = PCKShape.cylinder(base: capBase, axis: up, radius: plugRadius, height: capHeight),
                  var stopper = flange.fusing(stem) else { return (nil, failed) }
            if spec.seal, plugRadius > 4,
               let ring = PCKShape.torus(center: capBase + up * (plate + neck * 0.55), axis: up, majorRadius: plugRadius,
                                         minorRadius: 1),
               let grooved = stopper.cutting(ring) {
                stopper = grooved
            }
            cap = stopper
        }
        guard let checkedTube = tube.validatedSolid(), var checkedCap = cap.validatedSolid() else {
            return (nil, failed)
        }
        if spec.capAbove {
            // Umdrehen (Öffnung nach unten) und mit Abstand über das Rohr setzen
            let middle: SIMD3<Double> = capBase + up * (capHeight / 2)
            let shift = SIMD3<Double>(origin.x - capBase.x, origin.y - capBase.y, length + 8)
            guard let turned = checkedCap.rotated(origin: middle, axis: SIMD3<Double>(1, 0, 0), angle: Double.pi),
                  let lifted = turned.translated(by: shift) else { return (nil, failed) }
            checkedCap = lifted
        }
        return (ClosureResult(tube: checkedTube, cap: checkedCap, capDiameter: 2 * capRadius,
                              threadDepth: threadDepth, engaged: engaged), nil)
    }

    /// Griff in den Deckel schneiden: Rändel bzw. Griffmulden längs am Umfang, zur Öffnung hin offen (druckt ohne
    /// Überhang). Geht das nicht, bleibt er glatt.
    private func closureGrip(_ cap: PCKShape, spec: ClosureSpec, base: SIMD3<Double>, radius: Double,
                             height: Double) -> PCKShape {
        guard spec.grip != .plain, height > 6 else { return cap }
        let up = SIMD3<Double>(0, 0, 1)
        let scallops = spec.grip == .scallops
        // Griffmulden passen sich kleinen Deckeln an (sonst würden sie ineinanderlaufen)
        let cutterRadius: Double = scallops ? min(6, max(2.5, radius * 0.45)) : 0.9
        let depth: Double = scallops ? min(1.4, cutterRadius * 0.3) : 0.55
        let spacing: Double = scallops ? cutterRadius * 2.5 : 3.6
        let count = min(max(Int((2 * Double.pi * radius / spacing).rounded()), 6), 48)
        // Am geschlossenen Ende bleiben 1,5 mm stehen, zur Öffnung hin laufen die Schnitte aus
        let from: Double = 1.5, cutHeight: Double = height - from + 1
        var cutters: [PCKShape] = []
        for index in 0..<count {
            let angle: Double = 2 * Double.pi * Double(index) / Double(count)
            let distance: Double = radius + cutterRadius - depth
            let center: SIMD3<Double> = base + SIMD3<Double>(distance * cos(angle), distance * sin(angle), from)
            if let cutter = PCKShape.cylinder(base: center, axis: up, radius: cutterRadius, height: cutHeight) {
                cutters.append(cutter)
            }
        }
        guard !cutters.isEmpty else { return cap }
        if let tool = PCKShape.compound(cutters), let cut = cap.cutting(tool, fuzzy: 0), cut.validatedSolid() != nil {
            return cut
        }
        // Rückfall: einzeln abziehen
        var result = cap
        for cutter in cutters {
            guard let next = result.cutting(cutter) else { return cap }
            result = next
        }
        return result.validatedSolid() != nil ? result : cap
    }

    /// Vorschau: Rohr und Deckel als zwei neue Körper; bei Fehler nil und der Grund.
    func previewClosure(_ spec: ClosureSpec, at origin: SIMD3<Double>) -> (result: ClosureResult?, error: String?) {
        guard requireKernel() else { return (nil, message) }
        let built = closureShapes(spec, at: origin)
        guard let result = built.result else {
            dropPreview()
            return (nil, built.error ?? "Maße ungültig.")
        }
        var tube = newBody(result.tube, name: "Rohr")
        tube.name = "Rohr Ø \(LengthUnit.current.format(spec.outer))"
        var cap = newBody(result.cap, name: "Deckel")
        cap.name = spec.kind.rawValue
        showPreview(bodies + [tube, cap], name: "Rohr mit \(spec.kind.rawValue)")
        return (result, nil)
    }
}
