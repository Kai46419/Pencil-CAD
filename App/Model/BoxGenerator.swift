import Foundation
import simd

// Build 191 (Kai: „Boxen-Generator mit Deckel und Fächern“): Box aus wenigen Maßen.
//
// Die Box ist ein Block mit gerundeten Ecken, aus dem die Fächer in einem Schritt ausgeschnitten werden (exakte
// Bögen, keine Vielecke). Der Deckel entsteht umgedreht daneben – so liegt seine glatte Seite auf dem Druckbett und
// er druckt ohne Stützen. Alle Maße in mm; die Box steht mit der Mitte ihres Bodens auf origin.

/// Art des Deckels
enum BoxLid: String, CaseIterable, Identifiable {
    case none = "Ohne"
    case cap = "Stülpdeckel"
    case inset = "Einlegedeckel"
    case slide = "Schiebedeckel"
    case hinge = "Klappdeckel"

    var id: Self { self }

    var purpose: String {
        switch self {
        case .none:
            return "Offene Box, etwa als Schubladeneinsatz oder Sortierkasten."
        case .cap:
            return "Der Deckel greift außen über den Rand. Unempfindlich beim Drucken, hält durch sein Gewicht und "
                + "etwas Reibung."
        case .inset:
            return "Der Deckel schließt außen bündig ab und hat innen einen Rand, der in die Öffnung greift. "
                + "Sieht sauber aus und lässt sich stapeln."
        case .slide:
            return "Der Deckel läuft in einer Nut und wird von vorn eingeschoben. Er kann nicht abfallen – gut für "
                + "Kleinteile und Spiele. Führung als Vierkant oder als Schräge (45°, druckt ganz ohne Überhang)."
        case .hinge:
            return "Der Deckel hängt an einem Scharnier und klappt auf. Durch die Glieder kommt ein Stift – ein "
                + "Stück 1,75-mm-Filament passt. Vorn wahlweise eine Schnapplasche und Ösen für ein kleines "
                + "Vorhängeschloss."
        }
    }
}

/// Höhe der Trennwände
enum BoxDividers: String, CaseIterable, Identifiable {
    case full = "Volle Höhe"
    case half = "Halbe Höhe"

    var id: Self { self }
}

/// Wo der Deckel steht
enum BoxPlace: String {
    case beside
    case above
    case seated
}

/// Build 213 (Kai: „Macht doch lieber massives Vierkant“): Führung des Schiebedeckels
enum BoxRail: String, CaseIterable, Identifiable {
    case square = "Vierkant"
    case bevel = "Schräge 45°"

    var id: Self { self }
}

/// Build 213 (Kai: Mulde, nach außen gestülpt oder ein Loch für den Finger): Griff am Schiebedeckel
/// Build 224 (Kai: „Man kann ja auch die Seiten als Deckel nutzen“): Seite, an der die Box mit Schiebedeckel offen ist
enum BoxOpening: String, CaseIterable, Identifiable {
    case top = "Oben"
    case long = "Lange Seite"
    case short = "Kurze Seite"

    var id: Self { self }
}

enum BoxGrip: String, CaseIterable, Identifiable {
    case notch = "Mulde"
    case ridge = "Leiste"
    case hole = "Fingerloch"
    case none = "Ohne"

    var id: Self { self }
}

/// Build 216 (Kai: „Wandgenerator für die Box … Herzchen, Raute, Waben, Dreiecke, Kreise“): Muster in den Wänden
enum BoxWall: String, CaseIterable, Identifiable {
    case plain = "Glatt"
    case honeycomb = "Wabe"
    case diamond = "Raute"
    case triangle = "Dreieck"
    case square = "Quadrat"
    case round = "Kreis"
    case heart = "Herz"

    var id: Self { self }
}

/// Maße und Wahl des Boxen-Generators
struct BoxSpec: Equatable {
    /// Außenmaße der Box ohne Deckel
    var length: Double = 100
    var width: Double = 70
    var height: Double = 50
    var wall: Double = 2
    var floor: Double = 2
    /// Eckenradius außen (0 = eckig)
    var radius: Double = 4
    /// Fächer in X und Y
    var columns = 1
    var rows = 1
    var divider: Double = 1.2
    var dividers: BoxDividers = .full
    var lid: BoxLid = .cap
    /// Spiel je Seite zwischen Box und Deckel
    var clearance: Double = 0.3
    /// Stülpdeckel: Höhe des Rands, der über die Box greift
    var lidHeight: Double = 10
    var place: BoxPlace = .beside
    /// Griffmulde: beim Einlegedeckel ein Ausschnitt im Rand der Box, beim Schiebedeckel eine Kerbe im Deckel
    var notch = true
    /// Nur der obere Rand der Box mit Deckel, um die Passung zu prüfen
    var testPrint = false
    /// Schiebedeckel: Führung, Griff, Durchmesser des Fingerlochs, Rastnase am vorderen Rand
    var rail: BoxRail = .square
    var grip: BoxGrip = .notch
    var gripHole: Double = 18
    var snap = true
    /// Schiebedeckel: Seite, an der die Box offen ist (Seite: der Deckel wird nach oben herausgezogen)
    var opening: BoxOpening = .top
    /// Klappdeckel: Seite des Scharniers, Schnapplasche, Ösen fürs Vorhängeschloss, Stiftloch, Loch der Ösen
    var hingeSide: BoxHingeSide = .long
    var hingeSnap = true
    var hingeLock = false
    var hingePin: Double = 2
    var lockHole: Double = 4.5

    /// Muster in den vier Wänden: Art, Größe der Öffnungen, Steg dazwischen
    var wallPattern: BoxWall = .plain
    var wallOpening: Double = 8
    var wallWeb: Double = 2

    /// Schiebedeckel mit Vierkant-Führung: Dicke der Platte, Wand über der Nut, Luft in der Höhe
    static let slidePlate: Double = 2
    static let slideLip: Double = 1.6
    static let slidePlay: Double = 0.25

    /// Einlegedeckel: Höhe und Stärke des Rands, der in die Öffnung greift
    static let lipHeight: Double = 4
    static let lipWall: Double = 1.6
    /// Höhe der Box beim Testdruck
    static let testHeight: Double = 14

    /// Schiebedeckel: Tiefe der Nut in der Wand (mindestens 0,8 mm Wand bleiben dahinter stehen)
    var grooveDepth: Double { min(1.2, wall - 0.8) }
    /// Schiebedeckel: so weit liegen die senkrechten Kanten des Deckelraums innerhalb der Öffnung (damit beim
    /// Schneiden keine Fläche auf einer Wandfläche liegt)
    static let slideInset: Double = 0.3
    /// Schiebedeckel: Dicke des Deckels (Schräge der Nut plus ein gerader Rand)
    var slideThickness: Double { rail == .square ? Self.slidePlate : grooveDepth + Self.slideInset + 0.7 }
    /// Schiebedeckel: so weit liegt die Oberseite des Deckels unter dem Rand der Box (Vierkant: Wand über der Nut)
    var slideDrop: Double { rail == .square ? Self.slideLip + Self.slidePlay : 0 }
    /// Schiebedeckel: Unterkante des Deckels über dem Boden der Box (Schräge: er schließt oben bündig ab)
    var slideBottom: Double { bodyHeight - slideThickness - slideDrop }

    /// Klappdeckel: Stärke der Deckelplatte
    var hingePlate: Double { min(max(floor, 2), 3) }
    /// Schiebedeckel an der Seite: offene Seite läuft längs der Länge der Box (zeigt nach vorn) – sonst längs der Breite
    var sideAlongLength: Bool { (opening == .long) == (length >= width) }
    /// Schiebedeckel an der Seite: dieselbe Box liegend, mit der Öffnung nach oben – so wird sie gerechnet. Ihre
    /// Länge ist die Höhe der stehenden Box (der Deckel wird nach oben herausgezogen).
    var laid: BoxSpec {
        var flat = self
        flat.opening = .top
        flat.place = .seated
        flat.length = height
        flat.width = sideAlongLength ? length : width
        flat.height = sideAlongLength ? width : length
        flat.radius = max(min(radius, min(flat.length, flat.width) / 2 - 0.5), 0)
        return flat
    }

    var innerLength: Double { length - 2 * wall }
    var innerWidth: Double { width - 2 * wall }
    /// Eckenradius der Öffnung (Wand bleibt in der Ecke gleich dick)
    var innerRadius: Double { max(radius - wall, 0) }
    /// Größe eines Fachs
    var cellLength: Double { (innerLength - Double(columns - 1) * divider) / Double(columns) }
    var cellWidth: Double { (innerWidth - Double(rows - 1) * divider) / Double(rows) }
    /// Höhe, mit der gerechnet wird (Testdruck: nur der Rand)
    var bodyHeight: Double { testPrint ? min(height, Self.testHeight) : height }
    /// Stärke der Deckelplatte
    var lidTop: Double { min(max(floor, 1.2), 3) }
    /// Wand des Stülpdeckels
    var lidWall: Double { min(max(wall, 1.6), 3) }
    /// Rand des Stülpdeckels, begrenzt auf 60 % der Boxhöhe
    var skirt: Double { min(max(lidHeight, 3), bodyHeight * 0.6) }
    /// Oberkante der Trennwände über dem Boden der Box (von außen unten gemessen)
    var dividerTop: Double {
        guard columns > 1 || rows > 1, !testPrint else { return bodyHeight }
        var top: Double = dividers == .full ? bodyHeight : floor + (bodyHeight - floor) / 2
        // Der Rand des Einlegedeckels und der Schiebedeckel brauchen Platz über den Trennwänden
        if lid == .inset { top = min(top, bodyHeight - Self.lipHeight - 0.5) }
        if lid == .slide { top = min(top, slideBottom - 0.5) }
        return top
    }
    /// Inhalt eines Fachs und aller Fächer in mm³ (ohne Abzug für die gerundeten Ecken unterhalb 1 %)
    var cellVolume: Double {
        let r: Double = cellRadius
        let area: Double = cellLength * cellWidth - (4 - Double.pi) * r * r
        return max(area, 0) * max(dividerTop - floor, 0)
    }
    var totalVolume: Double {
        let lower: Double = cellVolume * Double(columns * rows)
        let r: Double = innerRadius
        let open: Double = innerLength * innerWidth - (4 - Double.pi) * r * r
        return lower + max(open, 0) * max(usableTop - dividerTop, 0)
    }
    /// Eckenradius der Fächer
    var cellRadius: Double {
        let limit: Double = min(cellLength, cellWidth) / 2 - 0.1
        let wanted: Double = (columns > 1 || rows > 1) ? max(innerRadius, 1) : innerRadius
        return max(min(wanted, limit), 0)
    }
    /// Außenmaße des Deckels in X und Y
    var lidSize: SIMD2<Double> {
        switch lid {
        case .none: return .zero
        case .cap: return SIMD2<Double>(length + 2 * (clearance + lidWall), width + 2 * (clearance + lidWall))
        case .inset: return SIMD2<Double>(length, width)
        case .slide: return SIMD2<Double>(length - wall + grooveDepth - clearance,
                                          innerWidth + 2 * (grooveDepth - clearance))
        case .hinge: return SIMD2<Double>(length, width)
        }
    }
    /// Gesamthöhe des Deckels
    var lidTotal: Double {
        switch lid {
        case .none: return 0
        case .cap: return lidTop + skirt
        case .inset: return lidTop + Self.lipHeight
        case .slide: return slideThickness
        case .hinge: return hingePlate
        }
    }
    /// Höhe, bis zu der die Fächer nutzbar sind (unter einem Einlege- oder Schiebedeckel weniger)
    var usableTop: Double {
        switch lid {
        case .none, .cap, .hinge: return bodyHeight
        case .inset: return bodyHeight - Self.lipHeight
        case .slide: return slideBottom
        }
    }
}

/// Ergebnis des Generators
struct BoxResult {
    var body: PCKShape
    var lid: PCKShape?
}

enum BoxProfile {
    /// Rechteck mit gerundeten Ecken als Kontur für PCKShape.prism(profileWires:): vier Strecken, vier Bögen (gegen
    /// den Uhrzeigersinn, in der Ebene z = center.z). radius 0 = eckig.
    static func roundedRect(center: SIMD3<Double>, sizeX: Double, sizeY: Double, radius: Double) -> [NSNumber] {
        let hx: Double = sizeX / 2, hy: Double = sizeY / 2
        let r: Double = max(min(radius, min(hx, hy) - 0.05), 0)
        let z: Double = center.z
        var code: [NSNumber] = []
        func point(_ x: Double, _ y: Double) -> [NSNumber] {
            [NSNumber(value: center.x + x), NSNumber(value: center.y + y), NSNumber(value: z)]
        }
        func line(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) {
            code.append(NSNumber(value: 0))
            code += point(ax, ay)
            code += point(bx, by)
        }
        guard r > 0.02 else {
            line(-hx, -hy, hx, -hy)
            line(hx, -hy, hx, hy)
            line(hx, hy, -hx, hy)
            line(-hx, hy, -hx, -hy)
            return code
        }
        // Punkt auf dem Bogen: von der Ecke aus um r·(1 − 1/√2) nach innen
        let k: Double = r * (1 - 0.5.squareRoot())
        func arc(_ ax: Double, _ ay: Double, _ mx: Double, _ my: Double, _ bx: Double, _ by: Double) {
            code.append(NSNumber(value: 1))
            code += point(ax, ay)
            code += point(mx, my)
            code += point(bx, by)
        }
        line(-hx + r, -hy, hx - r, -hy)
        arc(hx - r, -hy, hx - k, -hy + k, hx, -hy + r)
        line(hx, -hy + r, hx, hy - r)
        arc(hx, hy - r, hx - k, hy - k, hx - r, hy)
        line(hx - r, hy, -hx + r, hy)
        arc(-hx + r, hy, -hx + k, hy - k, -hx, hy - r)
        line(-hx, hy - r, -hx, -hy + r)
        arc(-hx, -hy + r, -hx + k, -hy + k, -hx + r, -hy)
        return code
    }
}

/// Build 221: Konturen eines Wandmusters – gemeinsam für die Löcher in den Wänden der Box und das Relief auf den
/// Wänden des Stapelkastens
enum WallPattern {
    /// Konturen des Musters in einem Feld width × height um den Ursprung der Achsen. keep: alle Eckpunkte einer
    /// Öffnung müssen es erfüllen (z. B. unter der Schräge des Stapelkastens bleiben).
    static func wires(_ pattern: BoxWall, width: Double, height: Double, opening: Double, web: Double, axes: GrilleAxes,
                      keep: (SIMD2<Double>) -> Bool = { _ in true }) -> [[NSNumber]] {
        guard pattern != .plain else { return [] }
        if pattern == .heart {
            return BoxHearts.wires(width: width, height: height, size: opening, web: web, axes: axes, keep: keep)
        }
        var grille = GrilleSpec()
        grille.frame = .rectangle
        grille.length = width + 2
        grille.width = height + 2
        grille.corner = 0
        grille.border = 1
        grille.opening = opening
        grille.web = web
        grille.clipped = false
        switch pattern {
        case .honeycomb, .plain, .heart: grille.kind = .honeycomb
        case .diamond:
            grille.kind = .diamond
            grille.stretch = 1.7
        case .triangle: grille.kind = .triangle
        case .square: grille.kind = .square
        case .round: grille.kind = .roundStaggered
        }
        guard let layout = GrilleLayout.cells(grille).result else { return [] }
        var result: [[NSNumber]] = []
        for cell in layout.cells {
            var corners: [SIMD2<Double>] = []
            switch cell {
            case .polygon(let points):
                corners = points
            case .circle(let center, let radius):
                corners = [center + SIMD2<Double>(radius, 0), center - SIMD2<Double>(radius, 0),
                           center + SIMD2<Double>(0, radius), center - SIMD2<Double>(0, radius)]
            case .slot(let from, let to, _):
                corners = [from, to]
            }
            guard corners.allSatisfy(keep) else { continue }
            let code = GrilleLayout.wire(cell, axes: axes, rounding: 0)
            if !code.isEmpty { result.append(code) }
        }
        return result
    }
}

/// Build 216: Herzen als Wandmuster – versetzte Reihen, jedes Herz ein Vieleck aus der bekannten Herzkurve
enum BoxHearts {
    /// Umriss eines Herzens der Breite size um die Mitte center (Spitze nach unten), gegen den Uhrzeigersinn
    static func outline(center: SIMD2<Double>, size: Double) -> [SIMD2<Double>] {
        var points: [SIMD2<Double>] = []
        let steps = 32
        let scale: Double = size / 32
        for index in 0..<steps {
            // t läuft rückwärts: die Kurve ist im Uhrzeigersinn parametrisiert
            let t: Double = -2 * Double.pi * Double(index) / Double(steps)
            let sine: Double = sin(t)
            let x: Double = 16 * sine * sine * sine
            let y: Double = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
            // Die Kurve reicht von −17 bis +12: um 2,5 anheben, damit sie mittig sitzt
            points.append(center + SIMD2<Double>(x, y + 2.5) * scale)
        }
        return points
    }

    /// Konturen aller Herzen in einem Feld width × height (Mitte im Ursprung der Achsen)
    static func wires(width: Double, height: Double, size: Double, web: Double, axes: GrilleAxes,
                      keep: (SIMD2<Double>) -> Bool = { _ in true }) -> [[NSNumber]] {
        let tall: Double = size * 29 / 32
        let stepX: Double = size + web
        let stepY: Double = tall + web
        let rows: Int = Int(((height + web) / stepY).rounded(.down))
        guard rows >= 1 else { return [] }
        var result: [[NSNumber]] = []
        for row in 0..<rows {
            let y: Double = (Double(row) - Double(rows - 1) / 2) * stepY
            let shifted: Bool = row % 2 == 1
            let room: Double = width - (shifted ? stepX : 0)
            let count: Int = Int(((room + web) / stepX).rounded(.down))
            guard count >= 1 else { continue }
            for column in 0..<count {
                let x: Double = (Double(column) - Double(count - 1) / 2) * stepX
                let points = outline(center: SIMD2<Double>(x, y), size: size)
                guard points.allSatisfy(keep) else { continue }
                var code: [NSNumber] = []
                for index in points.indices {
                    let a: SIMD3<Double> = axes.world(points[index])
                    let b: SIMD3<Double> = axes.world(points[(index + 1) % points.count])
                    code.append(NSNumber(value: 0))
                    code += [NSNumber(value: a.x), NSNumber(value: a.y), NSNumber(value: a.z)]
                    code += [NSNumber(value: b.x), NSNumber(value: b.y), NSNumber(value: b.z)]
                }
                result.append(code)
            }
        }
        return result
    }
}

extension ModelStore {
    /// Box und Deckel rechnen. origin = Mitte des Boxbodens; der Deckel liegt in +X daneben, mit der Öffnung nach oben.
    func boxShapes(_ wanted: BoxSpec, at origin: SIMD3<Double>) -> (result: BoxResult?, error: String?) {
        // Build 224: Schiebedeckel an der Seite – die Box wird liegend gerechnet und dann aufgestellt
        if wanted.lid == .slide, wanted.opening != .top { return boxSideShapes(wanted, at: origin) }
        // Testdruck: nur Rand und Deckel, ohne Fächer (Trennwände in voller Höhe stießen sonst an den Deckelrand)
        var spec = wanted
        if spec.testPrint {
            spec.columns = 1
            spec.rows = 1
        }
        let up = SIMD3<Double>(0, 0, 1)
        let failed = "Die Box ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.length >= 15, spec.width >= 15 else { return (nil, "Länge und Breite müssen mindestens 15 mm sein.") }
        guard spec.height >= 8 else { return (nil, "Die Höhe muss mindestens 8 mm sein.") }
        guard spec.wall >= 0.8, spec.floor >= 0.6 else { return (nil, "Wand mindestens 0,8 mm, Boden mindestens 0,6 mm.") }
        guard spec.height > spec.floor + 3 else { return (nil, "Die Box ist für diesen Boden zu niedrig.") }
        guard spec.radius <= min(spec.length, spec.width) / 2 - 0.5 else {
            return (nil, "Der Eckenradius ist zu groß für diese Box.")
        }
        guard spec.cellLength >= 5, spec.cellWidth >= 5 else {
            return (nil, "Die Fächer werden kleiner als 5 mm – weniger Fächer oder eine größere Box wählen.")
        }
        // Mit Fächern muss die Rundung der Öffnung in ein Fach passen – sonst schnitte das Eckfach durch die
        // gerundete Außenwand
        if spec.columns > 1 || spec.rows > 1 {
            let most: Double = min(spec.cellLength, spec.cellWidth) / 2 - 0.1 + spec.wall
            guard spec.radius <= most + 1e-9 else {
                let limit: Double = (most * 10).rounded(.down) / 10
                let text: String = limit.formatted(.number.precision(.fractionLength(0...1)))
                return (nil, "Mit diesen Fächern darf der Eckenradius höchstens \(text) mm sein.")
            }
        }
        guard spec.clearance >= 0, spec.clearance <= 1 else { return (nil, "Spiel zwischen 0 und 1 mm wählen.") }
        let height = spec.bodyHeight
        let top = spec.dividerTop
        guard top > spec.floor + 2 else { return (nil, "Für Trennwände und Deckelrand ist die Box zu niedrig.") }
        // Einlege- und Schiebedeckel ragen in die Box: darunter müssen mindestens 2 mm frei bleiben
        guard spec.usableTop >= spec.floor + 2 else {
            return (nil, "Für diesen Deckel ist die Box zu niedrig – höher machen oder den Boden dünner.")
        }

        // Fächer: Konturen im Raster, von der Ecke unten links aus
        let cellX = spec.cellLength, cellY = spec.cellWidth
        var cells: [[NSNumber]] = []
        for column in 0..<spec.columns {
            for row in 0..<spec.rows {
                let x: Double = -spec.innerLength / 2 + cellX / 2 + Double(column) * (cellX + spec.divider)
                let y: Double = -spec.innerWidth / 2 + cellY / 2 + Double(row) * (cellY + spec.divider)
                let center: SIMD3<Double> = origin + SIMD3<Double>(x, y, spec.floor)
                cells.append(BoxProfile.roundedRect(center: center, sizeX: cellX, sizeY: cellY, radius: spec.cellRadius))
            }
        }
        let outline = BoxProfile.roundedRect(center: origin, sizeX: spec.length, sizeY: spec.width, radius: spec.radius)
        // Unterteil: Block bis zur Oberkante der Trennwände, die Fächer in einem Schritt ausgeschnitten (die
        // Werkzeuge ragen oben 1 mm heraus, damit keine Fläche auf Fläche liegt)
        var pockets: [PCKShape] = []
        for cell in cells {
            guard let pocket = PCKShape.prism(profileWires: [cell], direction: up * (top - spec.floor + 1)) else {
                return (nil, failed)
            }
            pockets.append(pocket)
        }
        guard let block = PCKShape.prism(profileWires: [outline], direction: up * top),
              let tool = pockets.count == 1 ? pockets[0] : PCKShape.compound(pockets),
              var body = block.cutting(tool, fuzzy: 0) else { return (nil, failed) }
        // Niedrige Trennwände: darüber ein Rahmen mit der ganzen Öffnung
        if height - top > 0.05 {
            let frameBase: SIMD3<Double> = origin + up * top
            let frameOuter = BoxProfile.roundedRect(center: frameBase, sizeX: spec.length, sizeY: spec.width,
                                                    radius: spec.radius)
            let frameInner = BoxProfile.roundedRect(center: frameBase, sizeX: spec.innerLength, sizeY: spec.innerWidth,
                                                    radius: spec.innerRadius)
            guard let frame = PCKShape.prism(profileWires: [frameOuter, frameInner], direction: up * (height - top)),
                  let joined = body.fusing(frame) else { return (nil, failed) }
            body = joined
        }
        let gap = spec.clearance
        let half = spec.innerWidth / 2
        // Schiebedeckel: Nut und Einschub aus der Box schneiden. Das Werkzeug ist der Raum des Deckels: unten um
        // die Nuttiefe breiter als die Öffnung, mit 45° nach oben schmaler, vorn durch die Wand hindurch. Seine
        // senkrechten Flächen liegen 0,3 mm innerhalb der Öffnung, damit keine Fläche auf einer Wandfläche liegt.
        if spec.lid == .slide {
            guard spec.wall >= 1.6 else { return (nil, "Für den Schiebedeckel muss die Wand mindestens 1,6 mm dick sein.") }
            guard let space = slideSolid(spec, origin: origin, shrink: 0, top: height + 1, front: -spec.length / 2 - 1),
                  let grooved = body.cutting(space) else { return (nil, failed) }
            // Build 228: Der Schnitt darf nur Nut und Einschub wegnehmen – bleibt fast nichts übrig, ist er misslungen
            guard grooved.volume > body.volume * 0.5 else { return (nil, failed) }
            body = grooved
            // Rastnase: flacher Wulst auf dem vorderen Rand, der Deckel schnappt mit einer Rille darüber ein
            if spec.snap, let bump = slideDetent(spec, origin: origin, extra: 0), let joined = body.fusing(bump) {
                body = joined
            }
        }
        // Einlegedeckel: Griffmulde im vorderen Rand, damit man unter den bündigen Deckel greifen kann
        if spec.lid == .inset, spec.notch, spec.length >= 40 {
            let notchRadius: Double = 9
            // 3,5 mm tief: bleibt über der Unterkante des Deckelrands (4 mm), damit kein Schlitz in die Box entsteht
            let notchBase: SIMD3<Double> = origin + SIMD3<Double>(0, -spec.width / 2 - 1, height + notchRadius - 3.5)
            if let cutter = PCKShape.cylinder(base: notchBase, axis: SIMD3<Double>(0, 1, 0), radius: notchRadius,
                                              height: spec.wall + 2),
               let notched = body.cutting(cutter) {
                body = notched
            }
        }
        // Build 224: Klappdeckel – Glieder, Rippe und Öse an die Box, dann Stift- und Schlossloch bohren (vor dem
        // Wandmuster, solange die Box noch wenige Flächen hat)
        var hingeLid: PCKShape?
        if spec.lid == .hinge {
            let made = boxHingeParts(spec, origin: origin)
            guard let lidShape = made.lid else { return (nil, made.error ?? failed) }
            for piece in made.add {
                guard let joined = body.fusing(piece) else { return (nil, failed) }
                body = joined
            }
            if !made.holes.isEmpty {
                guard let drill = made.holes.count == 1 ? made.holes[0] : PCKShape.compound(made.holes),
                      let drilled = body.cutting(drill, fuzzy: 0), drilled.volume > 1e-6 else { return (nil, failed) }
                body = drilled
            }
            hingeLid = lidShape
        }
        // Wandmuster: alle Öffnungen aller vier Wände in einem Schnitt
        if spec.wallPattern != .plain, !spec.testPrint {
            let made = boxWallTools(spec, origin: origin)
            guard let tools = made.tools else { return (nil, made.error ?? failed) }
            if !tools.isEmpty {
                guard let tool = PCKShape.compound(tools), let pierced = body.cutting(tool, fuzzy: 0),
                      pierced.volume > 1e-6 else {
                    return (nil, "Das Wandmuster ließ sich nicht schneiden – Öffnung größer wählen oder „Glatt“ nehmen.")
                }
                body = pierced
            }
        }
        guard let checkedBody = body.validatedSolid() else { return (nil, failed) }

        guard spec.lid != .none else { return (BoxResult(body: checkedBody, lid: nil), nil) }
        // Klappdeckel: geschlossen gerechnet. Daneben: umgedreht, die glatte Oberseite auf dem Druckbett.
        if spec.lid == .hinge {
            guard let closed = hingeLid, var flap = closed.validatedSolid() else { return (nil, failed) }
            let layout = BoxHingeLayout(spec)
            switch spec.place {
            case .seated:
                break
            case .above:
                guard let raised = flap.translated(by: up * 12) else { return (nil, failed) }
                flap = raised
            case .beside:
                let lidTopZ: Double = height + layout.plate
                let reach: Double = layout.turned ? spec.length / 2 + 2 * layout.knuckle + 6 : spec.length / 2
                let shift = SIMD3<Double>(spec.length / 2 + 12 + reach, 0, -lidTopZ)
                guard let turned = flap.rotated(origin: origin + up * lidTopZ, axis: SIMD3<Double>(1, 0, 0), angle: Double.pi),
                      let moved = turned.translated(by: shift) else { return (nil, failed) }
                flap = moved
            }
            return (BoxResult(body: checkedBody, lid: flap), nil)
        }
        let lidSize = spec.lidSize
        let plate = spec.lidTop
        let total = spec.lidTotal
        // Schiebedeckel: liegt so, wie er eingeschoben wird (breite Seite unten) – auch auf dem Druckbett
        if spec.lid == .slide {
            guard var slider = slideSolid(spec, origin: origin, shrink: gap, top: height, front: -spec.length / 2) else {
                return (nil, failed)
            }
            // Griff: Mulde, aufgesetzte Leiste oder Loch für den Finger – vorn, wo man schiebt
            let lidTop: Double = spec.slideBottom + spec.slideThickness
            let span: Double = min(spec.innerWidth - 12, 40)
            switch spec.grip {
            case .notch:
                // Kerbe quer über den Deckel: flach genug zum Drucken, tief genug für den Fingernagel
                let kerf: Double = 5
                let kerfBase: SIMD3<Double> = origin + SIMD3<Double>(-spec.length / 2 + 12, -span / 2, lidTop + kerf - 0.8)
                if span >= 10, spec.length >= 40,
                   let cutter = PCKShape.cylinder(base: kerfBase, axis: SIMD3<Double>(0, 1, 0), radius: kerf, height: span),
                   let notched = slider.cutting(cutter) {
                    slider = notched
                }
            case .ridge:
                // Leiste: steht 2,5 mm über dem Deckel, 0,3 mm in ihn eingelassen (keine Fläche auf Fläche)
                if span >= 10,
                   let bar = PCKShape.box(width: 3, depth: span, height: 2.8)
                    .translated(by: origin + SIMD3<Double>(-spec.length / 2 + 12, 0, lidTop - 0.3)),
                   let joined = slider.fusing(bar) {
                    slider = joined
                }
            case .hole:
                let size: Double = min(max(spec.gripHole, 6), spec.innerWidth - 8)
                let center: SIMD3<Double> = origin + SIMD3<Double>(-spec.length / 2 + max(10, size / 2 + 6), 0,
                                                                   spec.slideBottom - 1)
                if size >= 6,
                   let cutter = PCKShape.cylinder(base: center, axis: SIMD3<Double>(0, 0, 1), radius: size / 2,
                                                  height: spec.slideThickness + 2),
                   let holed = slider.cutting(cutter) {
                    slider = holed
                }
            case .none:
                break
            }
            // Rille für die Rastnase in der Unterseite
            if spec.snap, let groove = slideDetent(spec, origin: origin, extra: 0.15), let cut = slider.cutting(groove) {
                slider = cut
            }
            guard var checkedSlider = slider.validatedSolid() else { return (nil, failed) }
            let shift: SIMD3<Double>
            switch spec.place {
            case .beside: shift = SIMD3<Double>(spec.length + 12, 0, -spec.slideBottom)
            case .above: shift = SIMD3<Double>(0, 0, 12)
            case .seated: shift = .zero
            }
            if simd_length(shift) > 1e-9 {
                guard let moved = checkedSlider.translated(by: shift) else { return (nil, failed) }
                checkedSlider = moved
            }
            return (BoxResult(body: checkedBody, lid: checkedSlider), nil)
        }

        // Stülp- und Einlegedeckel: umgedreht daneben, die glatte Oberseite auf dem Druckbett
        let lidBase: SIMD3<Double> = origin + SIMD3<Double>(spec.length / 2 + lidSize.x / 2 + 12, 0, 0)
        let lid: PCKShape
        if spec.lid == .cap {
            // Block minus Tasche, in die der Rand der Box greift
            let outer = BoxProfile.roundedRect(center: lidBase, sizeX: lidSize.x, sizeY: lidSize.y,
                                               radius: spec.radius + gap + spec.lidWall)
            let pocket = BoxProfile.roundedRect(center: lidBase + up * plate, sizeX: spec.length + 2 * gap,
                                                sizeY: spec.width + 2 * gap, radius: spec.radius + gap)
            guard let solid = PCKShape.prism(profileWires: [outer], direction: up * total),
                  let hollow = PCKShape.prism(profileWires: [pocket], direction: up * (spec.skirt + 1)),
                  let cut = solid.cutting(hollow) else { return (nil, failed) }
            lid = cut
        } else {
            // Block minus alles außerhalb des Rands und minus die Mulde im Rand – übrig bleiben Platte und Rand
            let lipX: Double = spec.innerLength - 2 * gap, lipY: Double = 2 * half - 2 * gap
            guard lipX > 2 * BoxSpec.lipWall + 4, lipY > 2 * BoxSpec.lipWall + 4 else {
                return (nil, "Für den Einlegedeckel ist die Öffnung zu klein.")
            }
            let lipRadius: Double = max(spec.innerRadius - gap, 0)
            let above: SIMD3<Double> = lidBase + up * plate
            let outer = BoxProfile.roundedRect(center: lidBase, sizeX: spec.length, sizeY: spec.width, radius: spec.radius)
            let around = BoxProfile.roundedRect(center: above, sizeX: spec.length + 4, sizeY: spec.width + 4,
                                                radius: spec.radius + 2)
            let lipOuter = BoxProfile.roundedRect(center: above, sizeX: lipX, sizeY: lipY, radius: lipRadius)
            let lipInner = BoxProfile.roundedRect(center: above, sizeX: lipX - 2 * BoxSpec.lipWall,
                                                  sizeY: lipY - 2 * BoxSpec.lipWall,
                                                  radius: max(lipRadius - BoxSpec.lipWall, 0))
            guard let solid = PCKShape.prism(profileWires: [outer], direction: up * total),
                  let outside = PCKShape.prism(profileWires: [around, lipOuter], direction: up * (BoxSpec.lipHeight + 1)),
                  let inside = PCKShape.prism(profileWires: [lipInner], direction: up * (BoxSpec.lipHeight + 1)),
                  let tools = PCKShape.compound([outside, inside]),
                  let cut = solid.cutting(tools, fuzzy: 0) else { return (nil, failed) }
            lid = cut
        }
        guard var checkedLid = lid.validatedSolid() else { return (nil, failed) }
        if spec.place != .beside {
            // Umdrehen (Öffnung nach unten) und über die Box setzen: mit Abstand, oder so, dass die Platte auf dem
            // Rand der Box liegt
            let middle: SIMD3<Double> = lidBase + up * (total / 2)
            let lift: Double = spec.place == .seated ? height - (total - plate) : height + 10
            let shift = SIMD3<Double>(origin.x - lidBase.x, origin.y - lidBase.y, lift)
            guard let turned = checkedLid.rotated(origin: middle, axis: SIMD3<Double>(1, 0, 0), angle: Double.pi),
                  let placed = turned.translated(by: shift) else { return (nil, failed) }
            checkedLid = placed
        }
        return (BoxResult(body: checkedBody, lid: checkedLid), nil)
    }

    /// Build 224 (Kai: „Es muss ja nicht immer oben der große Deckel sein. Man kann ja auch die Seiten als Deckel
    /// nutzen.“): Box mit Schiebedeckel an einer Seite. Gerechnet wird dieselbe Box liegend mit der Öffnung nach
    /// oben (BoxSpec.laid), dann wird sie aufgestellt: die Einschubseite zeigt nach oben, der Deckel wird nach oben
    /// herausgezogen und kann nicht von selbst herausfallen.
    private func boxSideShapes(_ wanted: BoxSpec, at origin: SIMD3<Double>) -> (result: BoxResult?, error: String?) {
        let failed = "Die Box ließ sich so nicht rechnen – Maße etwas ändern."
        let flat: BoxSpec = wanted.laid
        let built = boxShapes(flat, at: origin)
        guard let lying = built.result else { return (nil, built.error ?? failed) }
        let forward: Bool = wanted.sideAlongLength
        let depth: Double = flat.bodyHeight
        // Aufstellen: Schieberichtung (−X der liegenden Box) nach oben, Öffnung nach vorn (−Y) bzw. zur Seite (−X)
        let lift: SIMD3<Double> = forward ? SIMD3<Double>(0, depth / 2, wanted.height / 2)
                                          : SIMD3<Double>(depth / 2, 0, wanted.height / 2)
        func stand(_ shape: PCKShape) -> PCKShape? {
            guard let tipped = shape.rotated(origin: origin, axis: SIMD3<Double>(0, 1, 0), angle: Double.pi / 2),
                  let faced = tipped.rotated(origin: origin, axis: SIMD3<Double>(0, 0, 1),
                                             angle: forward ? -Double.pi / 2 : Double.pi) else { return nil }
            return faced.translated(by: lift)
        }
        guard let standing = stand(lying.body) else { return (nil, failed) }
        guard let slider = lying.lid else { return (BoxResult(body: standing, lid: nil), nil) }
        let placed: PCKShape?
        switch wanted.place {
        case .seated:
            placed = stand(slider)
        case .above:
            placed = stand(slider)?.translated(by: SIMD3<Double>(0, 0, wanted.height + 10))
        case .beside:
            // Flach aufs Druckbett neben die Box
            let reach: Double = (forward ? wanted.length : depth) / 2 + 12 + flat.length / 2
            placed = slider.translated(by: SIMD3<Double>(reach, 0, -flat.slideBottom))
        }
        guard let lid = placed else { return (nil, failed) }
        return (BoxResult(body: standing, lid: lid), nil)
    }

    /// Build 216: Werkzeuge für das Wandmuster – je Öffnung ein Prisma quer durch die Wand. Das Feld jeder Wand hält
    /// 4 mm Abstand zu Boden, Ecken und zu allem, was oben für den Deckel gebraucht wird.
    private func boxWallTools(_ spec: BoxSpec, origin: SIMD3<Double>) -> (tools: [PCKShape]?, error: String?) {
        guard spec.wallOpening >= 3, spec.wallOpening <= 40 else { return (nil, "Öffnung im Wandmuster zwischen 3 und 40 mm wählen.") }
        guard spec.wallWeb >= 1, spec.wallWeb <= 20 else { return (nil, "Steg im Wandmuster zwischen 1 und 20 mm wählen.") }
        let margin: Double = 4
        var topLimit: Double = spec.bodyHeight
        switch spec.lid {
        case .none, .cap: break
        case .inset: topLimit = spec.bodyHeight - BoxSpec.lipHeight
        case .slide: topLimit = spec.slideBottom
        // Klappdeckel: unter Gliedern, Rippe und Öse bleiben
        case .hinge: topLimit = spec.bodyHeight - (spec.hingeLock && !spec.testPrint ? 18 : 11)
        }
        let low: Double = spec.floor + margin
        let high: Double = topLimit - margin
        let side: Double = max(spec.radius, spec.wall) + margin
        var tools: [PCKShape] = []
        // Wand: Mitte außen, Richtung entlang der Wand, Richtung nach innen, Länge
        let walls: [(SIMD3<Double>, SIMD3<Double>, SIMD3<Double>, Double)] = [
            (SIMD3<Double>(-spec.length / 2 - 1, 0, 0), SIMD3<Double>(0, 1, 0), SIMD3<Double>(1, 0, 0), spec.width),
            (SIMD3<Double>(spec.length / 2 + 1, 0, 0), SIMD3<Double>(0, 1, 0), SIMD3<Double>(-1, 0, 0), spec.width),
            (SIMD3<Double>(0, -spec.width / 2 - 1, 0), SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0), spec.length),
            (SIMD3<Double>(0, spec.width / 2 + 1, 0), SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, -1, 0), spec.length)
        ]
        for wall in walls {
            let fieldWidth: Double = wall.3 - 2 * side
            let fieldHeight: Double = high - low
            guard fieldWidth >= spec.wallOpening + 1, fieldHeight >= spec.wallOpening + 1 else { continue }
            let axes = GrilleAxes(origin: origin + wall.0 + SIMD3<Double>(0, 0, (low + high) / 2), u: wall.1,
                                  v: SIMD3<Double>(0, 0, 1))
            let through: SIMD3<Double> = wall.2 * (spec.wall + 2)
            let wires: [[NSNumber]] = WallPattern.wires(spec.wallPattern, width: fieldWidth, height: fieldHeight,
                                                        opening: spec.wallOpening, web: spec.wallWeb, axes: axes)
            for wire in wires {
                if let prism = PCKShape.prism(profileWires: [wire], direction: through) { tools.append(prism) }
            }
            guard tools.count <= 400 else {
                return (nil, "Das Wandmuster hat mehr als 400 Öffnungen – Öffnung oder Steg größer wählen.")
            }
        }
        return (tools, nil)
    }

    /// Build 213 (Kai: an den Ecken stieß der Deckel durch die Wand): Grundriss des Schiebedeckels bzw. seines Raums.
    /// Vorn gerade bei front, hinten folgt er mit einem Radius der Außenrundung der Box – hinter der Nut bleibt
    /// überall dieselbe Wand stehen.
    private func slidePlan(_ spec: BoxSpec, origin: SIMD3<Double>, level: Double, shrink: Double,
                           front: Double) -> [NSNumber] {
        let depth: Double = spec.grooveDepth
        let wide: Double = spec.innerWidth / 2 + depth - shrink
        let back: Double = spec.innerLength / 2 + depth - shrink
        let corner: Double = min(max(spec.radius - (spec.wall - depth) - shrink, 0), wide - 0.5)
        var pen = SpringProfile.Pen(start: SIMD2<Double>(front, -wide), origin: origin + SIMD3<Double>(0, 0, level))
        if corner > 0.05 {
            let k: Double = corner * (1 - 0.5.squareRoot())
            pen.line(to: SIMD2<Double>(back - corner, -wide))
            pen.arc(through: SIMD2<Double>(back - k, -wide + k), to: SIMD2<Double>(back, -wide + corner))
            pen.line(to: SIMD2<Double>(back, wide - corner))
            pen.arc(through: SIMD2<Double>(back - k, wide - k), to: SIMD2<Double>(back - corner, wide))
        } else {
            pen.line(to: SIMD2<Double>(back, -wide))
            pen.line(to: SIMD2<Double>(back, wide))
        }
        pen.line(to: SIMD2<Double>(front, wide))
        pen.line(to: SIMD2<Double>(front, -wide))
        return pen.code
    }

    /// Rastnase des Schiebedeckels: liegender Zylinder quer auf dem vorderen Rand der Box, zum größten Teil in der
    /// Wand versenkt. extra vergrößert den Radius (Rille im Deckel).
    private func slideDetent(_ spec: BoxSpec, origin: SIMD3<Double>, extra: Double) -> PCKShape? {
        let radius: Double = min(0.7, spec.wall * 0.35)
        let long: Double = min(10, spec.innerWidth - 10)
        guard long >= 4 else { return nil }
        let reach: Double = long + (extra > 0 ? 1 : 0)
        let base: SIMD3<Double> = origin + SIMD3<Double>(-spec.length / 2 + spec.wall * 0.6, -reach / 2,
                                                         spec.slideBottom - radius * 0.57)
        return PCKShape.cylinder(base: base, axis: SIMD3<Double>(0, 1, 0), radius: radius + extra, height: reach)
    }

    /// Raum des Schiebedeckels in der Box (shrink 0) bzw. der Deckel selbst (shrink = Spiel): unten um die Nuttiefe
    /// breiter als die Öffnung, an beiden Längsseiten und hinten mit 45° nach oben schmaler, danach senkrecht bis
    /// top (Höhe über dem Boxboden). Vorn reicht er bis front (X, von der Boxmitte aus). Gebaut als Schnitt zweier
    /// Prismen: Querschnitt längs durch die Box und Querschnitt quer dazu.
    private func slideSolid(_ spec: BoxSpec, origin: SIMD3<Double>, shrink: Double, top: Double,
                            front: Double) -> PCKShape? {
        // Vierkant-Führung: der Deckel ist eine ebene Platte, sein Raum eine etwas höhere Platte – dazu der Einschub
        // darüber, wo die Vorderwand wegfällt
        if spec.rail == .square {
            let slabHeight: Double = spec.slideThickness + (shrink > 0 ? 0 : BoxSpec.slidePlay)
            let plan = slidePlan(spec, origin: origin, level: spec.slideBottom, shrink: shrink, front: front)
            guard let slab = PCKShape.prism(profileWires: [plan], direction: SIMD3<Double>(0, 0, slabHeight)) else {
                return nil
            }
            guard shrink <= 0 else { return slab }
            let narrowHalf: Double = spec.innerWidth / 2 - BoxSpec.slideInset
            let narrowBack: Double = spec.innerLength / 2 - BoxSpec.slideInset
            let low: Double = spec.slideBottom + slabHeight - 0.3
            guard top - low > 0.2, narrowBack - front > 1,
                  let open = PCKShape.box(width: narrowBack - front, depth: 2 * narrowHalf, height: top - low)
                    .translated(by: origin + SIMD3<Double>((front + narrowBack) / 2, 0, low)) else { return slab }
            // Build 228: Platte und Einschub überlappen sich. Als loses Paar taugten sie nicht als Schnittwerkzeug –
            // der Schnitt ließ von der Box nur einen Splitter übrig (Kais Foto: nur der Deckel war zu sehen).
            // Deshalb zu einem Körper vereinen.
            return slab.fusing(open)
        }
        let bottom: Double = spec.slideBottom
        let depth: Double = spec.grooveDepth
        // Breite unten und oben (halb), Höhe der Schräge: 45°, also Höhe = Unterschied der Breiten
        let wide: Double = spec.innerWidth / 2 + depth - shrink
        let narrow: Double = spec.innerWidth / 2 - BoxSpec.slideInset - shrink
        let rise: Double = wide - narrow
        let back: Double = spec.innerLength / 2 + depth - shrink
        let backNarrow: Double = spec.innerLength / 2 - BoxSpec.slideInset - shrink
        guard rise > 0.2, bottom + rise < top, narrow > 2 else { return nil }
        func number(_ value: Double) -> NSNumber { NSNumber(value: value) }
        // Querschnitt quer zur Schieberichtung (Y/Z), gezogen entlang X
        let x0: Double = origin.x + front
        var across: [NSNumber] = []
        let crossPoints: [(Double, Double)] = [(-wide, bottom), (wide, bottom), (narrow, bottom + rise), (narrow, top),
                                               (-narrow, top), (-narrow, bottom + rise)]
        for (y, z) in crossPoints {
            across += [number(x0), number(origin.y + y), number(origin.z + z)]
        }
        // Querschnitt längs (X/Z), gezogen entlang Y: vorn senkrecht, hinten die Schräge
        let y0: Double = origin.y - wide - 2
        var along: [NSNumber] = []
        let sidePoints: [(Double, Double)] = [(front - 1, bottom), (back, bottom), (backNarrow, bottom + rise),
                                              (backNarrow, top), (front - 1, top)]
        for (x, z) in sidePoints {
            along += [number(origin.x + x), number(y0), number(origin.z + z)]
        }
        guard let first = PCKShape.prism(pointsXYZ: across, direction: SIMD3<Double>(back - front + 1, 0, 0)),
              let second = PCKShape.prism(pointsXYZ: along, direction: SIMD3<Double>(0, 2 * wide + 4, 0)) else {
            return nil
        }
        guard let shaped = first.intersecting(second) else { return nil }
        // Hinten mit dem Grundriss beschneiden: die Ecken folgen der Außenrundung
        let plan = slidePlan(spec, origin: origin, level: bottom - 1, shrink: shrink, front: front - 2)
        guard let column = PCKShape.prism(profileWires: [plan], direction: SIMD3<Double>(0, 0, top - bottom + 3)),
              let trimmed = shaped.intersecting(column) else { return shaped }
        return trimmed
    }
}
