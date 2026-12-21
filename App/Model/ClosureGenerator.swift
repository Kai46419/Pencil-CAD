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
    case bayonet = "Bajonett"
    case slip = "Steckdeckel"
    case snap = "Schnappdeckel"
    case plug = "Stopfen"

    var id: Self { self }

    /// Deckel wird gedreht (Griff am Umfang sinnvoll)
    var turns: Bool { self == .screw || self == .bayonet }

    /// Build 189 (Kai: „einen kleinen Text, ein Zwei- oder Dreizeiler, wofür das … geeignet ist“)
    var purpose: String {
        switch self {
        case .screw:
            return "Hält am sichersten und lässt sich fest anziehen. Braucht ein paar Umdrehungen – mit mehr Gängen "
                + "geht es schneller."
        case .bayonet:
            return "Aufsetzen, kurz drehen, eingerastet. Schnell auf und zu, für leichte Lasten. Nicht dicht."
        case .slip:
            return "Einfach aufstecken, hält durch Reibung. Schnell gedruckt, kann sich bei Erschütterung lösen."
        case .snap:
            return "Rastet beim Aufdrücken ein und hält besser als der Steckdeckel. Der Deckel muss etwas federn – "
                + "PETG eignet sich besser als PLA."
        case .plug:
            return "Steckt im Rohr, außen bleibt alles glatt. Mit Nut für einen Dichtring gegen Staub und Spritzwasser."
        }
    }
}

/// Build 187: Maße des Bajonetts. Die Nocken sitzen außen am Rohr, unten mit 45° angeschrägt (druckt am stehenden
/// Rohr ohne Stützen); der Deckel hat je Nocke eine Einführnut und eine Rastnut mit der gleichen Schräge.
struct ClosureBayonet: Equatable {
    let lugs: Int
    /// Breite einer Nocke und Drehwinkel bis zum Anschlag (Bogenmaß)
    let width: Double
    let turn: Double

    /// Höhe der Nocke über der Rohrwand, ihre Dicke entlang der Achse und der Abstand zum Rohrrand
    static let rise: Double = 1.6
    static let thickness: Double = 2.5
    static let topMargin: Double = 2

    init(lugs: Int) {
        let count = min(max(lugs, 2), 4)
        self.lugs = count
        let degrees: (width: Double, turn: Double) = count == 2 ? (40, 60) : (count == 3 ? (30, 45) : (22, 35))
        width = degrees.width * Double.pi / 180
        turn = degrees.turn * Double.pi / 180
    }
}

/// Gewindeprofil des Schraubdeckels
enum ClosureThread: String, CaseIterable, Identifiable {
    case printable = "Druck 45°"
    case trapezoidal = "Trapez 30°"
    case buttress = "Säge 45°"
    case round = "Rund"
    case metric = "Metrisch 60°"

    var id: Self { self }

    /// Build 189: wofür das Gewinde gut ist (Info-Fenster links)
    var purpose: String {
        switch self {
        case .printable:
            return "Für den 3D-Druck gemacht: beide Flanken 45°, druckt stehend ohne Stützen und läuft auch mit "
                + "sichtbaren Schichtlinien leicht. Die sichere Wahl für Dosen und Röhren."
        case .trapezoidal:
            return "Normprofil für Spindeln (DIN 103): kräftig und leichtgängig. Stehend gedruckt hängen die Flanken "
                + "stark über – nur mit feiner Schichthöhe sauber."
        case .buttress:
            return "Unten 45°, oben steil: druckt ohne Stützen, breite kräftige Gänge. Gut, wenn der Deckel Druck von "
                + "oben tragen soll. Gegen Abziehen hält es nicht besser als Druck 45°."
        case .round:
            return "Runde Gänge wie bei Flaschen: unempfindlich gegen Schmutz, verkantet kaum. Stehend gedruckt wird "
                + "es unsauber – feine Schichthöhe und 0,5 mm Spiel wählen."
        case .metric:
            return "Das Normprofil von Schrauben: feine, flache Gänge – gut bei dünner Wand und kleiner Steigung. "
                + "Druckt mit 0,2 mm Schichthöhe noch sauber."
        }
    }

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

/// Wo der Deckel steht
enum ClosurePlace: String {
    /// Druckfertig neben dem Rohr, Öffnung nach oben
    case beside
    /// Umgedreht mit Abstand über dem Rohr
    case above
    /// Build 190: aufgesetzt und zugedreht (zum Ansehen, mit der Schnittansicht auch von innen)
    case seated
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
    /// Lage des Deckels: druckfertig daneben, über dem Rohr oder aufgesetzt
    var place: ClosurePlace = .beside
    /// Stopfen: Nut für einen Dichtring
    var seal = false
    /// Bajonett: Zahl der Nocken (2–4)
    var lugs = 3
    /// Build 189 (Kai: „Option Testdruck … nur das Gewinde“): nur der Verschluss – ein kurzes Rohrstück mit dem
    /// Gewinde bzw. Absatz und der Deckel dazu (Schraubdeckel als offener Ring), um das Spiel zu prüfen
    var testPrint = false
    /// Höhe des glatten Rohrstücks unter dem Verschluss beim Testdruck (zum Anfassen)
    static let testCollar: Double = 8

    var wall: Double { (outer - inner) / 2 }
    /// Bodenstärke (0 = offen)
    var floor: Double { closedBottom ? min(max(wall, 2), 4) : 0 }
    /// Wand des Deckels (bei Griffmulden und Rändel dicker, damit nach dem Einschneiden genug bleibt)
    var capWall: Double {
        let base = min(max(wall, 2), 4)
        guard kind.turns else { return base }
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
        case .bayonet: return min(10, length * 0.5)
        case .slip: return min(12, length * 0.4)
        case .snap: return min(8, length * 0.4)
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
        let wall = spec.wall, gap = spec.clearance
        let test = spec.testPrint
        guard spec.inner >= 4 else { return (nil, "Der Innen-Ø muss mindestens 4 mm sein.") }
        guard wall >= 1.2 else { return (nil, "Die Wand muss mindestens 1,2 mm dick sein – Außen-Ø größer oder Innen-Ø kleiner.") }
        guard spec.length >= 15 else { return (nil, "Die Länge muss mindestens 15 mm sein.") }
        guard gap >= 0, gap <= 1 else { return (nil, "Spiel zwischen 0 und 1 mm wählen.") }
        // Der Verschluss ist beim Testdruck derselbe wie am ganzen Rohr (neck hängt an der echten Länge)
        let neck = spec.neck
        let length: Double = test ? neck + ClosureSpec.testCollar : spec.length
        let bottom: Double = test ? 0 : spec.floor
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
        // Für „aufgesetzt“: Dicke der geschlossenen Seite des Deckels und die Drehung um die Rohrachse, mit der
        // er zu ist (Gewindegänge greifen ineinander, Bajonett-Nocken stehen in der Endlage)
        var capFloor = 0.0
        var seatTurn = 0.0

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
            capBase = origin + SIMD3<Double>(outerRadius + capRadius + 12, 0, 0)
            let holeRadius: Double = outerRadius + gap / 2 - depth
            // Testdruck: der Deckel ist nur der Gewindering (ohne Boden, beidseitig offen)
            let floorHeight: Double = test ? 0 : capWall
            capHeight = floorHeight + depthInside
            capFloor = floorHeight
            // Beide Gewinde beginnen eine Steigung + 0,5 mm vor ihrem freien Ende und laufen gleich herum; daraus
            // folgt der Winkel, bei dem die Gänge des umgedrehten Deckels genau in die Nuten des Rohrs fallen
            seatTurn = -(2 * Double.pi / (spec.pitch * Double(thread.starts))) * (depthInside + 2 * (spec.pitch + 0.5))
            guard let lid = PCKShape.cylinder(base: capBase, axis: up, radius: capRadius, height: capHeight),
                  let hole = PCKShape.cylinder(base: capBase + up * (test ? -1 : capWall), axis: up, radius: holeRadius,
                                               height: depthInside + 2),
                  let cup = lid.cutting(hole) else { return (nil, failed) }
            thread.fullLength = true
            thread.customForm = spec.thread.capForm(pitch: spec.pitch, clearance: gap)
            // Das Gewinde beginnt immer an der oberen Öffnung (beim Ring sonst unten – das Säge-Profil läge verkehrt)
            thread.fromOtherEnd = test
            let inside = ThreadTarget(body: 0, origin: capBase + up * floorHeight, axis: up, radius: holeRadius,
                                      length: depthInside, external: false, lowOpen: test, highOpen: true)
            let tapped = threadedBody(cup, spec: thread, target: inside)
            guard let finished = tapped.shape else { return (nil, tapped.error ?? failed) }
            cap = closureGrip(finished, spec: spec, base: capBase, radius: capRadius, height: capHeight)
        case .bayonet:
            guard spec.length >= 20 else { return (nil, "Für das Bajonett muss das Rohr mindestens 20 mm lang sein.") }
            let layout = ClosureBayonet(lugs: spec.lugs)
            capRadius = outerRadius + ClosureBayonet.rise + gap + capWall
            capHeight = capWall + neck
            engaged = neck
            capFloor = capWall
            seatTurn = -layout.turn
            capBase = origin + SIMD3<Double>(outerRadius + capRadius + 12, 0, 0)
            guard let lugged = bayonetTube(blank, bore: bore, origin: origin, outerRadius: outerRadius, length: length,
                                           layout: layout),
                  let slotted = bayonetCap(base: capBase, outerRadius: outerRadius, gap: gap, capWall: capWall,
                                           depth: neck, layout: layout) else { return (nil, failed) }
            tube = lugged
            cap = closureGrip(slotted, spec: spec, base: capBase, radius: capRadius, height: capHeight)
        case .slip, .snap:
            let snaps = spec.kind == .snap
            guard wall >= (snaps ? 3 : 2) else {
                return (nil, snaps ? "Für den Schnappdeckel muss die Wand mindestens 3 mm dick sein."
                                   : "Für den Steckdeckel muss die Wand mindestens 2 mm dick sein (Absatz am Rohr).")
            }
            // Absatz: oben ist das Rohr außen um die halbe Wand schmaler, der Deckel sitzt bündig
            let neckRadius: Double = outerRadius - wall / 2
            // Schnappdeckel: Wulst am Absatz, passende Rille im Deckel. Der Deckel muss sich um das Übermaß dehnen
            // (rund 1 % vom Radius, das hält PLA aus), dazu das halbe Spiel.
            let bead: Double = min(0.35, max(0.15, 0.01 * outerRadius)) + gap / 2
            guard let lower = PCKShape.cylinder(base: origin, axis: up, radius: outerRadius, height: length - neck),
                  let upper = PCKShape.cylinder(base: origin, axis: up, radius: neckRadius, height: length),
                  var stepped = lower.fusing(upper) else { return (nil, failed) }
            if snaps {
                guard let ridge = PCKShape.torus(center: origin + up * (length - neck / 2), axis: up,
                                                 majorRadius: neckRadius, minorRadius: bead),
                      let beaded = stepped.fusing(ridge) else { return (nil, failed) }
                stepped = beaded
            }
            guard let hollow = stepped.cutting(bore) else { return (nil, failed) }
            tube = hollow
            capRadius = outerRadius
            let depthInside: Double = neck - 0.3
            engaged = depthInside
            capHeight = capWall + depthInside
            capFloor = capWall
            capBase = origin + SIMD3<Double>(2 * outerRadius + 12, 0, 0)
            // Steckpassung: halbes Spiel je Seite, damit der Deckel durch Reibung hält
            guard let lid = PCKShape.cylinder(base: capBase, axis: up, radius: capRadius, height: capHeight),
                  let hole = PCKShape.cylinder(base: capBase + up * capWall, axis: up, radius: neckRadius + gap / 2,
                                               height: depthInside + 1),
                  var cup = lid.cutting(hole) else { return (nil, failed) }
            if snaps {
                // Rille dort, wo die Wulst bei aufgesetztem Deckel sitzt (Deckelboden liegt auf dem Rohrrand)
                guard let channel = PCKShape.torus(center: capBase + up * (capWall + neck / 2), axis: up,
                                                   majorRadius: neckRadius + gap / 2, minorRadius: bead + 0.1),
                      let grooved = cup.cutting(channel) else { return (nil, failed) }
                cup = grooved
            }
            cap = cup
        case .plug:
            guard let hollow = blank.cutting(bore) else { return (nil, failed) }
            tube = hollow
            capRadius = outerRadius
            let plate: Double = min(max(wall, 2), 4) + 1
            capHeight = plate + neck
            engaged = neck
            capFloor = plate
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
        if spec.place != .beside {
            // Umdrehen (Öffnung nach unten) und über das Rohr setzen: mit Abstand, oder so, dass die geschlossene
            // Seite auf dem Rohrrand liegt
            let seated = spec.place == .seated
            let middle: SIMD3<Double> = capBase + up * (capHeight / 2)
            let lift: Double = seated ? length - (capHeight - capFloor) : length + 8
            let shift = SIMD3<Double>(origin.x - capBase.x, origin.y - capBase.y, lift)
            guard let turned = checkedCap.rotated(origin: middle, axis: SIMD3<Double>(1, 0, 0), angle: Double.pi),
                  var placed = turned.translated(by: shift) else { return (nil, failed) }
            if seated, abs(seatTurn) > 1e-9 {
                guard let closed = placed.rotated(origin: origin, axis: up, angle: seatTurn) else { return (nil, failed) }
                placed = closed
            }
            checkedCap = placed
        }
        return (ClosureResult(tube: checkedTube, cap: checkedCap, capDiameter: 2 * capRadius,
                              threadDepth: threadDepth, engaged: engaged), nil)
    }

    /// Tortenstück um eine senkrechte Achse durch center: von Winkel from bis to (Bogenmaß), Höhe height nach oben.
    /// radius großzügig wählen – der Bogen ist ein Vieleck, die runde Außenkante kommt vom Zylinder, mit dem
    /// geschnitten wird.
    private func closureWedge(center: SIMD3<Double>, from: Double, to: Double, radius: Double,
                              height: Double) -> PCKShape? {
        guard to > from, radius > 0, height > 0 else { return nil }
        let steps = max(2, Int(((to - from) / (Double.pi / 18)).rounded(.up)))
        var xyz: [NSNumber] = [NSNumber(value: center.x), NSNumber(value: center.y), NSNumber(value: center.z)]
        for step in 0...steps {
            let angle: Double = from + (to - from) * Double(step) / Double(steps)
            xyz.append(NSNumber(value: center.x + radius * cos(angle)))
            xyz.append(NSNumber(value: center.y + radius * sin(angle)))
            xyz.append(NSNumber(value: center.z))
        }
        return PCKShape.prism(pointsXYZ: xyz, direction: SIMD3<Double>(0, 0, height))
    }

    /// Rohr mit Bajonett-Nocken: Ring mit 45°-Schräge nach unten, je Nocke ein Tortenstück davon, danach die Bohrung.
    private func bayonetTube(_ blank: PCKShape, bore: PCKShape, origin: SIMD3<Double>, outerRadius: Double,
                             length: Double, layout: ClosureBayonet) -> PCKShape? {
        let up = SIMD3<Double>(0, 0, 1)
        let rise = ClosureBayonet.rise, thick = ClosureBayonet.thickness
        let flat: Double = length - ClosureBayonet.topMargin - thick
        guard let band = PCKShape.cylinder(base: origin + up * flat, axis: up, radius: outerRadius + rise, height: thick),
              let slope = PCKShape.cone(base: origin + up * (flat - rise - 0.3), axis: up, bottomRadius: outerRadius - 0.3,
                                        topRadius: outerRadius + rise, height: rise + 0.3),
              let ring = band.fusing(slope) else { return nil }
        var bar = blank
        let reach: Double = (outerRadius + rise) * 1.1 + 2
        for index in 0..<layout.lugs {
            let middle: Double = 2 * Double.pi * Double(index) / Double(layout.lugs)
            guard let wedge = closureWedge(center: origin + up * (flat - rise - 1), from: middle - layout.width / 2,
                                           to: middle + layout.width / 2, radius: reach, height: rise + thick + 2),
                  let lug = ring.intersecting(wedge), let joined = bar.fusing(lug) else { return nil }
            bar = joined
        }
        return bar.cutting(bore)?.validatedSolid()
    }

    /// Bajonett-Deckel (Öffnung oben, base = Mitte der geschlossenen Seite): je Nocke eine Einführnut bis zur Öffnung
    /// und daneben die Rastnut. Zugedreht wird im Uhrzeigersinn – in dieser Lage (Deckel liegt umgedreht) läuft die
    /// Rastnut darum zu kleineren Winkeln. Vor der Endlage steht ein runder Höcker (Build 188: Ausschnitt eines
    /// Rundstabs statt einer eckigen Stufe – die Nocke gleitet darüber und fällt dahinter ein, auf wie zu).
    private func bayonetCap(base: SIMD3<Double>, outerRadius: Double, gap: Double, capWall: Double, depth: Double,
                            layout: ClosureBayonet) -> PCKShape? {
        let up = SIMD3<Double>(0, 0, 1)
        let rise = ClosureBayonet.rise, thick = ClosureBayonet.thickness, margin = ClosureBayonet.topMargin
        let boreRadius: Double = outerRadius + gap / 2
        let slotRadius: Double = outerRadius + rise + gap
        let height: Double = capWall + depth
        // Nut entlang der Achse, vom Deckelboden aus gemessen: 0,3 mm Luft über der Nocke. Die Schräge der Nut liegt
        // 0,15 mm unter der Schräge der Nocke – so viel kann der zugedrehte Deckel noch angehoben werden. (Weil die
        // Nut im Radius um das Spiel größer ist, beginnt ihre Schräge entsprechend früher.)
        let low: Double = capWall + margin - 0.3
        let flat: Double = capWall + margin + thick + 0.15 - gap
        guard flat + (slotRadius - boreRadius) + 1.5 <= height,
              let lid = PCKShape.cylinder(base: base, axis: up, radius: slotRadius + capWall, height: height),
              let hole = PCKShape.cylinder(base: base + up * capWall, axis: up, radius: boreRadius, height: depth + 1),
              var cap = lid.cutting(hole),
              let band = PCKShape.cylinder(base: base + up * low, axis: up, radius: slotRadius, height: flat - low),
              let slope = PCKShape.cone(base: base + up * flat, axis: up, bottomRadius: slotRadius,
                                        topRadius: boreRadius - 0.3, height: slotRadius - boreRadius + 0.3),
              let pocket = band.fusing(slope),
              let shaft = PCKShape.cylinder(base: base + up * low, axis: up, radius: slotRadius,
                                            height: height - low + 1) else { return nil }
        // Höcker: ragt um Spiel + 0,15 mm in die Nut (die Nocke klemmt dort mit 0,15 mm) und ist 6° breit
        let bulge: Double = gap + 0.15
        let halfChord: Double = slotRadius * tan(3 * Double.pi / 180)
        let rodRadius: Double = (halfChord * halfChord + bulge * bulge) / (2 * bulge)
        let rodDistance: Double = slotRadius + rodRadius - bulge
        let degree: Double = Double.pi / 180
        let entry: Double = layout.width + 4 * degree
        let reach: Double = slotRadius * 1.1 + 2
        let wedgeBase: SIMD3<Double> = base + up * (low - 1)
        let wedgeHeight: Double = height - low + 3
        for index in 0..<layout.lugs {
            let middle: Double = 2 * Double.pi * Double(index) / Double(layout.lugs)
            let near: Double = middle - entry / 2
            let far: Double = near - layout.turn
            // Höcker direkt vor der Endlage der Nocke (sie liegt dann zwischen far und far + Breite + 2°)
            let bumpAngle: Double = middle - layout.turn + layout.width / 2 + 4 * degree
            let rodBase: SIMD3<Double> = wedgeBase + SIMD3<Double>(rodDistance * cos(bumpAngle),
                                                                  rodDistance * sin(bumpAngle), 0)
            guard let entryWedge = closureWedge(center: wedgeBase, from: near, to: middle + entry / 2, radius: reach,
                                                height: wedgeHeight),
                  let entryCut = shaft.intersecting(entryWedge),
                  let lockWedge = closureWedge(center: wedgeBase, from: far, to: near + degree, radius: reach,
                                               height: wedgeHeight),
                  let lockFull = pocket.intersecting(lockWedge),
                  let rod = PCKShape.cylinder(base: rodBase, axis: up, radius: rodRadius, height: wedgeHeight),
                  let lockCut = lockFull.cutting(rod),
                  let opened = cap.cutting(entryCut),
                  let locked = opened.cutting(lockCut) else { return nil }
            cap = locked
        }
        return cap.validatedSolid()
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
        let prefix: String = spec.testPrint ? "Test " : ""
        var tube = newBody(result.tube, name: "Rohr")
        tube.name = "\(prefix)Rohr Ø \(LengthUnit.current.format(spec.outer))"
        var cap = newBody(result.cap, name: "Deckel")
        cap.name = prefix + spec.kind.rawValue
        showPreview(bodies + [tube, cap], name: spec.testPrint ? "Testdruck \(spec.kind.rawValue)"
                                                              : "Rohr mit \(spec.kind.rawValue)")
        return (result, nil)
    }
}
