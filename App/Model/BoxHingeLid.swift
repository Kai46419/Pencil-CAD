import Foundation
import simd

// Build 224 (Kai: „die Option, es wie ein Scharnier nutzen zu können, um es aufzuklappen. Einmal Scharnier längs auf
// der längeren Seite oder auf der kurzen Seite … mit einzuschnappen … ein kleines Mini-Vorhängeschloss“).
//
// Klappdeckel der Box: eine ebene Platte auf dem Rand, hinten ein Scharnier aus Gliedern (Box und Deckel im
// Wechsel), durch die ein Stift gesteckt wird – ein Stück 1,75-mm-Filament passt in das 2-mm-Loch. Vorn wahlweise
// eine Schnapplasche am Deckel, die über eine Rippe an der Box rastet, und zwei Ösen nebeneinander (eine an der
// Box, eine am Deckel), durch die der Bügel eines kleinen Vorhängeschlosses passt.
//
// Gerechnet wird in einem Hilfssystem: Scharnierachse längs X, Scharnier an der Wand +Y, Verschluss an −Y. Liegt
// das Scharnier an der anderen Seite, wird alles am Ende um die Hochachse gedreht.
//
// Die Achse liegt so, dass die Glieder oben mit dem Deckel abschließen (der Deckel liegt beim Drucken mit der
// Oberseite auf dem Bett) und der Deckel frei aufschwenkt: geprüft für 1536 Maßsätze (hingelid.py).

/// Seite, an der das Scharnier sitzt
enum BoxHingeSide: String, CaseIterable, Identifiable {
    case long = "Lange Seite"
    case short = "Kurze Seite"

    var id: Self { self }
}

/// Abgeleitete Maße des Klappdeckels
struct BoxHingeLayout {
    /// Länge der Scharnierseite und Maß quer dazu
    var span: Double
    var across: Double
    var height: Double
    /// Deckelstärke
    var plate: Double
    /// Außenradius der Glieder
    var knuckle: Double
    /// Durchmesser des Stiftlochs
    var pin: Double
    /// true: Scharnier an einer Wand quer zur Länge der Box (alles wird um die Hochachse gedreht)
    var turned: Bool
    var snap: Bool
    var lock: Bool
    var lockHole: Double
    /// Länge des Scharniers und Zahl der Glieder
    var hingeLength: Double
    var count: Int

    /// Luft zwischen Glied und Wand, Luft zwischen den Gliedern, Überlappung in die Wand
    static let wallGap: Double = 0.5
    static let axialGap: Double = 0.4
    static let embed: Double = 0.4
    /// Schnapplasche: Abstand zur Wand, Stärke, Rippe an der Box, Nase an der Lasche, Luft in der Höhe, Griffkante
    static let tabGap: Double = 1.0
    static let tabThick: Double = 1.4
    static let ridge: Double = 0.8
    static let bump: Double = 0.9
    static let slack: Double = 0.15
    static let flare: Double = 1.4
    static let tabWidth: Double = 14
    /// Schlossöse: Stärke je Öse, Luft zwischen beiden
    static let eyeThick: Double = 3.2
    static let eyeGap: Double = 0.5

    init(_ spec: BoxSpec) {
        let alongLength: Bool = (spec.hingeSide == .long) == (spec.length >= spec.width)
        turned = !alongLength
        span = alongLength ? spec.length : spec.width
        across = alongLength ? spec.width : spec.length
        height = spec.bodyHeight
        let thick: Double = spec.hingePlate
        let bore: Double = min(max(spec.hingePin, 1.5), 6)
        plate = thick
        pin = bore
        knuckle = max(thick + 1.2, bore / 2 + 1.8)
        snap = spec.hingeSnap
        lock = spec.hingeLock && !spec.testPrint
        lockHole = min(max(spec.lockHole, 2.5), 10)
        let margin: Double = max(spec.radius + 2, 6)
        let usable: Double = (alongLength ? spec.length : spec.width) - 2 * margin
        hingeLength = usable
        count = usable < 50 ? 3 : (usable < 130 ? 5 : 7)
    }

    /// Achse des Scharniers: Abstand von der Boxmitte und Höhe über dem Boxboden
    var axisY: Double { across / 2 + Self.wallGap + knuckle }
    var axisZ: Double { height + plate - knuckle }
    /// Länge eines Glieds
    var segment: Double { (hingeLength - Double(count - 1) * Self.axialGap) / Double(count) }
    /// Anfang des Glieds i (X von der Boxmitte)
    func segmentStart(_ index: Int) -> Double {
        -hingeLength / 2 + Double(index) * (segment + Self.axialGap)
    }
    /// Mitte der Rippe an der Box, Mitte der Nase an der Lasche, Unterkante der Lasche
    var ridgeZ: Double { height - 5 }
    var bumpZ: Double { ridgeZ - Self.ridge - Self.slack + Self.tabGap - Self.bump }
    var tabBottom: Double { bumpZ - Self.bump - 1.2 }
    /// Schlossöse: Außenradius, Mitte des Lochs
    var eyeRadius: Double { lockHole / 2 + 2.4 }
    var eyeY: Double { -across / 2 - (lockHole / 2 + 2.8) }
    var eyeZ: Double { height - (lockHole / 2 + 3.2) }
    /// Mitte der Schnapplasche und Mitte des Ösenpaars längs der Scharnierseite
    var tabCenter: Double {
        guard snap, lock else { return 0 }
        return -groupWidth / 2 + Self.tabWidth / 2
    }
    var eyeCenter: Double {
        guard snap, lock else { return 0 }
        return groupWidth / 2 - Self.eyeThick - Self.eyeGap / 2
    }
    /// Breite von Lasche und Ösenpaar nebeneinander
    var groupWidth: Double { Self.tabWidth + 5 + 2 * Self.eyeThick + Self.eyeGap }
    /// Tiefster Punkt der Öse an der Box
    var eyeLow: Double {
        let r: Double = eyeRadius
        return eyeZ - r * 2.0.squareRoot() - (lockHole / 2 + 2.8) - Self.embed
    }
    /// Tiefster Punkt der Glieder an der Box
    var knuckleLow: Double { axisZ - knuckle * (1 + 2.0.squareRoot()) - Self.wallGap - Self.embed }
    /// Länge des Stifts
    var pinLength: Double { hingeLength }
}

/// Schreibt eine Kontur quer zur Scharnierachse: erste Zahl nach hinten (Y), zweite nach oben (Z), an der Stelle x
struct BoxSidePen {
    var code: [NSNumber] = []
    var at: SIMD2<Double>
    let first: SIMD2<Double>
    let origin: SIMD3<Double>
    let x: Double

    init(start: SIMD2<Double>, origin: SIMD3<Double>, x: Double) {
        at = start
        first = start
        self.origin = origin
        self.x = x
    }

    private func numbers(_ point: SIMD2<Double>) -> [NSNumber] {
        [NSNumber(value: origin.x + x), NSNumber(value: origin.y + point.x), NSNumber(value: origin.z + point.y)]
    }

    mutating func line(to point: SIMD2<Double>) {
        guard simd_distance(at, point) > 1e-7 else { return }
        code.append(NSNumber(value: 0))
        code += numbers(at)
        code += numbers(point)
        at = point
    }

    /// Bogen um center vom aktuellen Punkt bis zum Winkel end (Grad, gegen den Uhrzeigersinn ab der Y-Richtung)
    mutating func arc(center: SIMD2<Double>, radius: Double, from begin: Double, to end: Double) {
        func point(_ degrees: Double) -> SIMD2<Double> {
            let turn: Double = degrees * Double.pi / 180
            return center + SIMD2<Double>(cos(turn), sin(turn)) * radius
        }
        let target: SIMD2<Double> = point(end)
        code.append(NSNumber(value: 1))
        code += numbers(at)
        code += numbers(point((begin + end) / 2))
        code += numbers(target)
        at = target
    }

    mutating func close() {
        line(to: first)
    }
}

extension ModelStore {
    /// Teile des Klappdeckels: Anbauten an die Box (Glieder, Rippe, Öse), Bohrungen durch die Box (Stift, Schloss)
    /// und der fertige Deckel, geschlossen auf der Box sitzend. origin = Mitte des Boxbodens.
    func boxHingeParts(_ spec: BoxSpec, origin: SIMD3<Double>)
        -> (add: [PCKShape], holes: [PCKShape], lid: PCKShape?, layout: BoxHingeLayout, error: String?) {
        let layout = BoxHingeLayout(spec)
        let failed = "Der Klappdeckel ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.wall >= 1.2 else { return ([], [], nil, layout, "Für den Klappdeckel muss die Wand mindestens 1,2 mm dick sein.") }
        guard layout.hingeLength >= 24 else {
            return ([], [], nil, layout, "Die Scharnierseite ist zu kurz – längere Seite wählen oder den Eckenradius kleiner.")
        }
        guard layout.knuckleLow >= 2 else {
            return ([], [], nil, layout, "Für das Scharnier ist die Box zu niedrig – mindestens 16 mm hoch.")
        }
        if layout.snap {
            guard layout.tabBottom >= 2 else {
                return ([], [], nil, layout, "Für die Schnapplasche ist die Box zu niedrig.")
            }
        }
        if layout.lock {
            guard layout.eyeLow >= 2 else {
                return ([], [], nil, layout, "Für die Schlossöse ist die Box zu niedrig – höher machen oder das Loch kleiner.")
            }
            if layout.snap {
                guard layout.groupWidth <= layout.hingeLength else {
                    return ([], [], nil, layout, "Für Schnapplasche und Schlossöse nebeneinander ist die Seite zu kurz.")
                }
            }
        }
        let radius: Double = layout.knuckle
        let embed: Double = BoxHingeLayout.embed
        let back: Double = layout.across / 2
        let front: Double = -layout.across / 2
        let height: Double = layout.height
        let plate: Double = layout.plate
        let axis = SIMD2<Double>(layout.axisY, layout.axisZ)
        let along = SIMD3<Double>(1, 0, 0)
        let root2: Double = 2.0.squareRoot()

        var attach: [PCKShape] = []
        var bores: [PCKShape] = []

        // Glieder an der Box: Zylinder um die Achse, zur Wand hin ein Steg, darunter eine 45°-Schräge (druckt ohne
        // Stütze). Der Steg reicht 0,4 mm in die Wand.
        let touch = SIMD2<Double>(axis.x + radius / root2, axis.y - radius / root2)
        let knuckleLow: Double = touch.y - (touch.x - (back - embed))
        for index in stride(from: 0, to: layout.count, by: 2) {
            var pen = BoxSidePen(start: SIMD2<Double>(back - embed, axis.y), origin: origin, x: layout.segmentStart(index))
            pen.line(to: SIMD2<Double>(back - embed, knuckleLow))
            pen.line(to: touch)
            pen.arc(center: axis, radius: radius, from: -45, to: 180)
            pen.close()
            guard let piece = PCKShape.prism(profileWires: [pen.code], direction: along * layout.segment) else {
                return ([], [], nil, layout, failed)
            }
            attach.append(piece)
        }
        // Stiftloch durch alle Glieder der Box
        let pinStart: SIMD3<Double> = origin + SIMD3<Double>(-layout.hingeLength / 2 - 1, axis.x, axis.y)
        guard let boxPin = PCKShape.cylinder(base: pinStart, axis: along, radius: layout.pin / 2,
                                             height: layout.hingeLength + 2) else { return ([], [], nil, layout, failed) }
        bores.append(boxPin)

        // Rippe für die Schnapplasche: Dreikant auf der Vorderwand
        let gap: Double = BoxHingeLayout.tabGap
        let ridge: Double = BoxHingeLayout.ridge
        let bump: Double = BoxHingeLayout.bump
        let ridgeZ: Double = layout.ridgeZ
        if layout.snap {
            let ridgeLength: Double = BoxHingeLayout.tabWidth - 3
            var pen = BoxSidePen(start: SIMD2<Double>(front + embed, ridgeZ + ridge + embed), origin: origin,
                                 x: layout.tabCenter - ridgeLength / 2)
            pen.line(to: SIMD2<Double>(front - ridge, ridgeZ))
            pen.line(to: SIMD2<Double>(front + embed, ridgeZ - ridge - embed))
            pen.close()
            guard let piece = PCKShape.prism(profileWires: [pen.code], direction: along * ridgeLength) else {
                return ([], [], nil, layout, failed)
            }
            attach.append(piece)
        }

        // Schlossöse an der Box: runde Lasche mit Loch, darunter eine 45°-Schräge
        let eye = SIMD2<Double>(layout.eyeY, layout.eyeZ)
        let eyeRadius: Double = layout.eyeRadius
        let eyeThick: Double = BoxHingeLayout.eyeThick
        let boxEyeStart: Double = layout.eyeCenter - BoxHingeLayout.eyeGap / 2 - eyeThick
        let lidEyeStart: Double = layout.eyeCenter + BoxHingeLayout.eyeGap / 2
        var lockTool: PCKShape?
        if layout.lock {
            let leave = SIMD2<Double>(eye.x - eyeRadius / root2, eye.y - eyeRadius / root2)
            let eyeLow: Double = leave.y - ((front + embed) - leave.x)
            var pen = BoxSidePen(start: SIMD2<Double>(front + embed, eye.y + eyeRadius), origin: origin, x: boxEyeStart)
            pen.line(to: SIMD2<Double>(eye.x, eye.y + eyeRadius))
            pen.arc(center: eye, radius: eyeRadius, from: 90, to: 225)
            pen.line(to: SIMD2<Double>(front + embed, eyeLow))
            pen.close()
            guard let piece = PCKShape.prism(profileWires: [pen.code], direction: along * eyeThick) else {
                return ([], [], nil, layout, failed)
            }
            attach.append(piece)
            let lockStart: SIMD3<Double> = origin + SIMD3<Double>(boxEyeStart - 1, eye.x, eye.y)
            guard let drill = PCKShape.cylinder(base: lockStart, axis: along, radius: layout.lockHole / 2,
                                                height: 2 * eyeThick + BoxHingeLayout.eyeGap + 2) else {
                return ([], [], nil, layout, failed)
            }
            bores.append(drill)
            lockTool = drill
        }

        // Deckel: Querschnitt (Platte, vorn die Lasche, hinten das Glied) längs durch die ganze Box gezogen und mit
        // dem Grundriss geschnitten – der Grundriss bestimmt, wo Lasche und Glieder stehen bleiben.
        let tabInner: Double = front - gap
        let tabOuter: Double = tabInner - BoxHingeLayout.tabThick
        let flare: Double = BoxHingeLayout.flare
        let bumpZ: Double = layout.bumpZ
        let tabBottom: Double = layout.tabBottom
        let reach: Double = (radius * radius - (radius - plate) * (radius - plate)).squareRoot()
        let begin: Double = atan2(radius - plate, -reach) * 180 / Double.pi
        var side: BoxSidePen
        if layout.snap {
            side = BoxSidePen(start: SIMD2<Double>(tabOuter, height + plate), origin: origin, x: -layout.span / 2 - 2)
            side.line(to: SIMD2<Double>(tabOuter, tabBottom + flare))
            side.line(to: SIMD2<Double>(tabOuter - flare, tabBottom))
            side.line(to: SIMD2<Double>(tabInner, tabBottom))
            side.line(to: SIMD2<Double>(tabInner, bumpZ - bump))
            side.line(to: SIMD2<Double>(tabInner + bump, bumpZ))
            side.line(to: SIMD2<Double>(tabInner, bumpZ + bump))
            side.line(to: SIMD2<Double>(tabInner, height))
        } else {
            side = BoxSidePen(start: SIMD2<Double>(front - 2, height + plate), origin: origin, x: -layout.span / 2 - 2)
            side.line(to: SIMD2<Double>(front - 2, height))
        }
        side.line(to: SIMD2<Double>(axis.x - reach, height))
        side.arc(center: axis, radius: radius, from: begin, to: 450)
        side.close()

        // Grundriss: Umriss der Box, hinten Zungen für die Glieder des Deckels, vorn eine für die Lasche
        let halfX: Double = layout.span / 2
        let halfY: Double = layout.across / 2
        let corner: Double = min(max(spec.radius, 0), min(halfX, halfY) - 0.5)
        let k: Double = corner * (1 - 0.5.squareRoot())
        let low: Double = height - 16
        let frontEnd: Double = tabOuter - flare - 1
        let backEnd: Double = axis.x + radius + 1
        var plan = SpringProfile.Pen(start: SIMD2<Double>(-halfX + corner, -halfY), origin: origin + SIMD3<Double>(0, 0, low))
        if layout.snap {
            let from: Double = layout.tabCenter - BoxHingeLayout.tabWidth / 2
            let to: Double = layout.tabCenter + BoxHingeLayout.tabWidth / 2
            plan.line(to: SIMD2<Double>(from, -halfY))
            plan.line(to: SIMD2<Double>(from, frontEnd))
            plan.line(to: SIMD2<Double>(to, frontEnd))
            plan.line(to: SIMD2<Double>(to, -halfY))
        }
        plan.line(to: SIMD2<Double>(halfX - corner, -halfY))
        if corner > 0.05 { plan.arc(through: SIMD2<Double>(halfX - k, -halfY + k), to: SIMD2<Double>(halfX, -halfY + corner)) }
        plan.line(to: SIMD2<Double>(halfX, halfY - corner))
        if corner > 0.05 { plan.arc(through: SIMD2<Double>(halfX - k, halfY - k), to: SIMD2<Double>(halfX - corner, halfY)) }
        for index in stride(from: layout.count - 2, through: 1, by: -2) {
            let from: Double = layout.segmentStart(index)
            let to: Double = from + layout.segment
            plan.line(to: SIMD2<Double>(to, halfY))
            plan.line(to: SIMD2<Double>(to, backEnd))
            plan.line(to: SIMD2<Double>(from, backEnd))
            plan.line(to: SIMD2<Double>(from, halfY))
        }
        plan.line(to: SIMD2<Double>(-halfX + corner, halfY))
        if corner > 0.05 { plan.arc(through: SIMD2<Double>(-halfX + k, halfY - k), to: SIMD2<Double>(-halfX, halfY - corner)) }
        plan.line(to: SIMD2<Double>(-halfX, -halfY + corner))
        if corner > 0.05 { plan.arc(through: SIMD2<Double>(-halfX + k, -halfY + k), to: SIMD2<Double>(-halfX + corner, -halfY)) }
        plan.line(to: SIMD2<Double>(-halfX + corner, -halfY))

        guard let drawn = PCKShape.prism(profileWires: [side.code], direction: along * (layout.span + 4)),
              let column = PCKShape.prism(profileWires: [plan.code], direction: SIMD3<Double>(0, 0, 16 + plate + 2)),
              var lid = drawn.intersecting(column), lid.volume > 1e-6 else { return ([], [], nil, layout, failed) }
        // Öse am Deckel: hängt neben der Öse der Box herab, oben ein Stück in die Platte eingelassen
        if layout.lock {
            var pen = BoxSidePen(start: SIMD2<Double>(eye.x - eyeRadius, height + plate), origin: origin, x: lidEyeStart)
            pen.line(to: SIMD2<Double>(eye.x - eyeRadius, eye.y))
            pen.arc(center: eye, radius: eyeRadius, from: 180, to: 360)
            pen.line(to: SIMD2<Double>(eye.x + eyeRadius, height))
            pen.line(to: SIMD2<Double>(front + 1, height))
            pen.line(to: SIMD2<Double>(front + 1, height + plate))
            pen.close()
            guard let piece = PCKShape.prism(profileWires: [pen.code], direction: along * eyeThick),
                  let joined = lid.fusing(piece) else { return ([], [], nil, layout, failed) }
            lid = joined
        }
        // Stiftloch im Deckel 0,2 mm weiter als in der Box: der Stift klemmt in der Box, der Deckel dreht sich frei
        var lidTools: [PCKShape] = []
        if let lidPin = PCKShape.cylinder(base: pinStart, axis: along, radius: layout.pin / 2 + 0.1,
                                          height: layout.hingeLength + 2) {
            lidTools.append(lidPin)
        }
        if let lockTool { lidTools.append(lockTool) }
        guard !lidTools.isEmpty, let tool = lidTools.count == 1 ? lidTools[0] : PCKShape.compound(lidTools),
              let drilled = lid.cutting(tool, fuzzy: 0), drilled.volume > 1e-6 else { return ([], [], nil, layout, failed) }
        lid = drilled

        // Scharnier an der anderen Seite: alles um die Hochachse drehen (Scharnier nach +X, Verschluss nach −X)
        if layout.turned {
            let upward = SIMD3<Double>(0, 0, 1)
            let quarter: Double = -Double.pi / 2
            var turnedAdd: [PCKShape] = []
            for piece in attach {
                guard let moved = piece.rotated(origin: origin, axis: upward, angle: quarter) else {
                    return ([], [], nil, layout, failed)
                }
                turnedAdd.append(moved)
            }
            var turnedHoles: [PCKShape] = []
            for piece in bores {
                guard let moved = piece.rotated(origin: origin, axis: upward, angle: quarter) else {
                    return ([], [], nil, layout, failed)
                }
                turnedHoles.append(moved)
            }
            guard let turnedLid = lid.rotated(origin: origin, axis: upward, angle: quarter) else {
                return ([], [], nil, layout, failed)
            }
            return (turnedAdd, turnedHoles, turnedLid, layout, nil)
        }
        return (attach, bores, lid, layout, nil)
    }
}
