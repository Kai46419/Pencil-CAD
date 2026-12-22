import Foundation
import simd

// Build 192 (Kai: „Schraubendosen … dafür möchte ich auch so eine Art Generator haben“): Stapelkasten – ein vorn
// offener Kasten für Kleinteile, wie man ihn als Sichtlagerkasten kennt. Eigene Form, kein Nachbau eines Produkts.
//
// Aufbau: ein Block mit gerundeten Ecken (vorn mit dem Vorsprung für den Etikettenhalter), aus dem in EINEM Schritt
// alles ausgeschnitten wird – Fächer, die Schräge der Öffnung, der Raum über dem Rand bis auf die Stapelnasen, die
// Kerben für die Nasen des unteren Kastens, Schlitz und Fenster des Etikettenhalters. Kein Vereinen, keine Fläche
// liegt auf einer anderen.
//
// Lage: Tiefe entlang X (vorn = −X), Breite entlang Y, damit die Schnittansicht (Ebene quer zu Y) das Seitenprofil
// zeigt. origin = Mitte der Grundfläche. Alle Maße in mm.

/// Build 219 (Kai: „Seitenwandgeneratoren … geriffelt, zum Beispiel geraut“): Struktur außen auf Seiten- und Rückwand
enum BinTexture: String, CaseIterable, Identifiable {
    case plain = "Glatt"
    case ribs = "Rillen senkrecht"
    case bands = "Rillen quer"
    case waffle = "Waffel"
    case honeycomb = "Wabe"
    case diamond = "Raute"
    case triangle = "Dreieck"
    case square = "Quadrat"
    case round = "Kreis"
    case heart = "Herz"

    var id: Self { self }

    /// Build 221 (Kai: „nicht ins Negative … weil das ja eine Box ist“): Muster als flaches Relief, nie als Loch
    var relief: BoxWall? {
        switch self {
        case .plain, .ribs, .bands, .waffle: return nil
        case .honeycomb: return .honeycomb
        case .diamond: return .diamond
        case .triangle: return .triangle
        case .square: return .square
        case .round: return .round
        case .heart: return .heart
        }
    }
}

/// Maße und Wahl des Stapelkasten-Generators
struct BinSpec: Equatable {
    /// Struktur der Außenwände
    var texture: BinTexture = .plain
    /// Rillen: Abstand von Rille zu Rille und Tiefe (die Wand behält mindestens 1,4 mm)
    static let groovePitch: Double = 3
    var grooveDepth: Double { min(0.6, wall - 1.4) }
    var width: Double = 100
    var depth: Double = 160
    var height: Double = 75
    var wall: Double = 3
    /// Build 222: Ecken außen als Fase statt als Rundung
    var chamferedCorners = false
    var floor: Double = 1.6
    /// Eckenradius außen (0 = eckig)
    var radius: Double = 3
    /// Höhe der Frontlippe
    var lip: Double = 28
    /// Neigung der Seitenwände nach vorn, in Grad gegen die Waagerechte
    var slope: Double = 55
    /// Fächer nebeneinander
    var cells = 1
    /// Stapelnasen oben und Kerben unten
    var tabs = true
    /// Spiel je Seite zwischen Nase und Kerbe
    var clearance: Double = 0.3
    /// Etikettenhalter vorn mit Schild als eigenem Körper
    var label = true
    /// Build 224 (Kai: Text auf dem Schild): Beschriftung des Schilds, leer = glattes Schild; vertieft statt erhaben
    var labelText = ""
    var labelEngraved = false
    /// Schrift: Höhe über dem Schild bzw. Tiefe im Schild, Rand um die Schrift (das Fenster des Halters lässt 3 mm frei)
    static let labelRelief: Double = 0.6
    static let labelEngrave: Double = 0.4
    static let labelMargin: Double = 3.5
    /// Lose Einlage für den Boden (zweite Farbe)
    var liner = false
    /// Schild und Einlage eingesetzt zeigen (sonst druckfertig daneben)
    var seated = false
    /// Vorschau: ein zweiter Kasten gestapelt darüber
    var stacked = false

    static let divider: Double = 1.2
    /// Etikettenhalter: Stärke der vorderen Leisten und Breite des Schlitzes
    static let skin: Double = 1.0
    static let slot: Double = 1.2
    static let labelThickness: Double = 0.8
    /// Unterkante des Schilds über dem Boden
    static let labelBottom: Double = 2
    /// Halter: Leiste links und rechts neben dem Schild, Luft des Schilds je Seite
    static let rail: Double = 1.6
    static let labelGap: Double = 0.3
    static let tabLength: Double = 12
    static let tabHeight: Double = 2
    /// So weit stehen die Nasen hinter der Außenfläche zurück
    static let tabInset: Double = 0.2
    /// Abstand der Nasen auf den Seitenwänden, von hinten gezählt
    static let tabPitch: Double = 40
    static let linerThickness: Double = 0.8

    /// Tiefe des Etikettenhalters vor der Frontwand
    var holder: Double { label ? Self.skin + Self.slot : 0 }
    /// X der Frontwand außen und der Rückwand außen (von der Mitte aus)
    var front: Double { -depth / 2 + holder }
    var back: Double { depth / 2 }
    var bodyLength: Double { depth - holder }
    var innerLength: Double { bodyLength - 2 * wall }
    var innerWidth: Double { width - 2 * wall }
    var innerRadius: Double { max(radius - wall, 0) }
    var cellWidth: Double { (innerWidth - Double(cells - 1) * Self.divider) / Double(cells) }
    /// Eckenradius der Fächer
    var cellRadius: Double {
        let limit: Double = min(cellWidth, innerLength) / 2 - 0.1
        let wanted: Double = cells > 1 ? max(innerRadius, 1) : innerRadius
        return max(min(wanted, limit), 0)
    }
    /// X, an dem die Schräge an der Frontlippe beginnt, und X, an dem sie die volle Höhe erreicht
    var slopeStart: Double { front + wall + 0.4 }
    var slopeEnd: Double { slopeStart + (height - lip) / tan(slope * Double.pi / 180) }
    /// Länge des geraden Rands oben, von der Rückwand aus
    var flat: Double { back - slopeEnd }
    /// Kerbe: Tiefe in der Wand (dahinter bleiben mindestens 0,6 mm stehen)
    /// Build 221 (Kai: „ohne dass man an den Seiten die Ausklinkungen sieht“): die Kerbe ist eine Tasche in der
    /// Unterseite der Wand. Außen bleiben 0,6 mm Wand stehen, innen 0,45 mm – von der Seite sieht man nichts.
    static let pocketSkin: Double = 0.6
    static let pocketInner: Double = 0.45
    /// Breite der Tasche quer zur Wand
    var notchDepth: Double { min(wall - Self.pocketSkin - Self.pocketInner, 3) }
    var tabThickness: Double { notchDepth - 2 * clearance }
    /// Build 222 (Kai: „dass die Nase mittig von dem Rand ist“): Nase und Tasche sitzen genau in der Mitte der Wand
    var pocketOuter: Double { (wall - notchDepth) / 2 }
    var tabCenter: Double { wall / 2 }
    /// Fase oben an den Längskanten der Nase, damit der obere Kasten leichter aufsetzt
    var tabChamfer: Double { min(0.5, tabThickness / 3) }
    /// Abstand der Nasen von den Ecken
    var tabMargin: Double { max(radius, 4) + 4 }

    private func sidePlace(_ index: Int) -> Double {
        back - tabMargin - Self.tabLength / 2 - Double(index) * Self.tabPitch
    }
    /// Mitten der Stapelnasen auf den Seitenwänden (X): von hinten gezählt, so viele auf dem geraden Rand Platz haben
    var sideTabs: [Double] {
        guard tabs else { return [] }
        var list: [Double] = []
        for index in 0..<2 {
            let x: Double = sidePlace(index)
            if x - Self.tabLength / 2 >= slopeEnd + 9 { list.append(x) }
        }
        return list
    }
    /// Kerben unten in den Seitenwänden: alle Plätze, an denen ein Kasten darunter Nasen haben kann
    var sideNotches: [Double] {
        guard tabs else { return [] }
        var list: [Double] = []
        for index in 0..<2 {
            let x: Double = sidePlace(index)
            if x - Self.tabLength / 2 - 1 >= front + tabMargin { list.append(x) }
        }
        return list
    }
    /// Mitten der Nasen (und Kerben) an der Rückwand (Y)
    var backTabs: [Double] {
        guard tabs else { return [] }
        let y: Double = width / 2 - tabMargin - Self.tabLength / 2
        if y >= Self.tabLength / 2 + 3 { return [-y, y] }
        if width - 2 * tabMargin >= Self.tabLength { return [0] }
        return []
    }

    /// Build 214 (Kai: „immer dieselbe Höhe … nicht, dass ich verschiedene Größen von Schildern drucken muss“):
    /// das Schild ist immer 15 mm hoch und sitzt immer an derselben Stelle unten an der Front. Die Breite ist die
    /// größte der festen Stufen, die auf den Kasten passt – so gibt es nur wenige Schildgrößen.
    static let labelFixed: Double = 15
    static let labelWidths: [Double] = [80, 60, 40, 30, 20]
    var labelWidth: Double {
        let room: Double = width - 2 * (radius + 1) - 2 * (Self.rail + Self.labelGap)
        for size in Self.labelWidths where size <= room { return size }
        return 0
    }
    var holderWidth: Double { labelWidth + 2 * (Self.rail + Self.labelGap) }
    var labelHeight: Double { Self.labelFixed }
    /// Oberkante des Etikettenhalters über dem Boden
    var holderTop: Double { Self.labelBottom + Self.labelFixed }

    /// Inhalt bis zur Oberkante der Frontlippe in mm³
    var volume: Double {
        let r: Double = cellRadius
        let area: Double = innerLength * cellWidth - (4 - Double.pi) * r * r
        return max(area, 0) * max(lip - floor, 0) * Double(cells)
    }
}

/// Ergebnis des Generators
struct BinResult {
    var body: PCKShape
    var label: PCKShape?
    /// Erhabene Schrift auf dem Schild (eigener Körper für die zweite Farbe)
    var labelLetters: PCKShape?
    /// Erreichte Schrifthöhe auf dem Schild, 0 = kein Text
    var labelCap: Double = 0
    var liners: [PCKShape]
    /// Zweiter Kasten der Stapel-Vorschau
    var upper: PCKShape?
}

enum BinProfile {
    /// Grundriss des Kastens für PCKShape.prism(profileWires:): Rechteck x0…x1 × ±halfY mit gerundeten Ecken, gegen
    /// den Uhrzeigersinn. bump > 0 setzt vorn (bei x0) mittig einen Vorsprung der Breite bumpWidth an – der
    /// Etikettenhalter. Die Kontur liegt auf der Höhe origin.z.
    static func outline(origin: SIMD3<Double>, x0: Double, x1: Double, halfY: Double, radius: Double, bump: Double,
                        bumpWidth: Double, chamfered: Bool = false) -> [NSNumber] {
        let r: Double = max(min(radius, min((x1 - x0) / 2, halfY) - 0.05), 0)
        var code: [NSNumber] = []
        func point(_ x: Double, _ y: Double) -> [NSNumber] {
            [NSNumber(value: origin.x + x), NSNumber(value: origin.y + y), NSNumber(value: origin.z)]
        }
        func line(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) {
            code.append(NSNumber(value: 0))
            code += point(ax, ay)
            code += point(bx, by)
        }
        func arc(_ ax: Double, _ ay: Double, _ mx: Double, _ my: Double, _ bx: Double, _ by: Double) {
            code.append(NSNumber(value: 1))
            code += point(ax, ay)
            code += point(mx, my)
            code += point(bx, by)
        }
        // Build 222 (Kai: „die Ecken nicht rund, sondern … angefast“): Ecke als Bogen oder als gerade Fase
        func corner(_ ax: Double, _ ay: Double, _ mx: Double, _ my: Double, _ bx: Double, _ by: Double) {
            if chamfered { line(ax, ay, bx, by) } else { arc(ax, ay, mx, my, bx, by) }
        }
        let rounded: Bool = r > 0.02
        let c: Double = rounded ? r : 0
        // Punkt auf dem Bogen: von der Ecke aus um r·(1 − 1/√2) nach innen
        let k: Double = c * (1 - 0.5.squareRoot())
        line(x0 + c, -halfY, x1 - c, -halfY)
        if rounded { corner(x1 - c, -halfY, x1 - k, -halfY + k, x1, -halfY + c) }
        line(x1, -halfY + c, x1, halfY - c)
        if rounded { corner(x1, halfY - c, x1 - k, halfY - k, x1 - c, halfY) }
        line(x1 - c, halfY, x0 + c, halfY)
        if rounded { corner(x0 + c, halfY, x0 + k, halfY - k, x0, halfY - c) }
        // Vorderseite von +Y nach −Y, mit dem Vorsprung in der Mitte
        let half: Double = bumpWidth / 2
        if bump > 0.01, half > 0.5, half < halfY - c - 0.2 {
            line(x0, halfY - c, x0, half)
            line(x0, half, x0 - bump, half)
            line(x0 - bump, half, x0 - bump, -half)
            line(x0 - bump, -half, x0, -half)
            line(x0, -half, x0, -halfY + c)
        } else {
            line(x0, halfY - c, x0, -halfY + c)
        }
        if rounded { corner(x0, -halfY + c, x0 + k, -halfY + k, x0 + c, -halfY) }
        return code
    }
}

extension ModelStore {
    /// Build 219: Rillen außen in Seitenwänden und Rückwand. Je Wand und Richtung EIN Werkzeug: ein Sägezahnprofil,
    /// das zur Hälfte in der Wand steckt – senkrechte Rillen entlang Z gezogen, Querrillen entlang der Wand. Die
    /// Flanken sind flacher als 45°, Querrillen drucken deshalb ohne Stützen. Unten bleiben 6 mm frei (Kerben zum
    /// Stapeln), oben 4 mm, an den Ecken der Radius plus 2 mm.
    private func binTextureTools(_ spec: BinSpec, origin: SIMD3<Double>) -> [PCKShape] {
        let pitch: Double = BinSpec.groovePitch
        let deep: Double = spec.grooveDepth
        let low: Double = 6
        let high: Double = spec.height - 4
        let inset: Double = spec.radius + 2
        guard high - low >= 2 * pitch else { return [] }
        var tools: [PCKShape] = []
        func number(_ value: Double) -> NSNumber { NSNumber(value: value) }
        // Sägezahn: along läuft von from bis to, out ist der Abstand von der Wandfläche nach außen (+) bzw. innen (−)
        func teeth(from: Double, to: Double) -> [SIMD2<Double>] {
            let count: Int = Int(((to - from) / pitch).rounded(.down))
            guard count >= 1 else { return [] }
            let start: Double = (from + to) / 2 - Double(count) * pitch / 2
            var points: [SIMD2<Double>] = [SIMD2<Double>(start, deep + 1), SIMD2<Double>(start, deep)]
            for index in 0..<count {
                points.append(SIMD2<Double>(start + (Double(index) + 0.5) * pitch, -deep))
                points.append(SIMD2<Double>(start + Double(index + 1) * pitch, deep))
            }
            points.append(SIMD2<Double>(start + Double(count) * pitch, deep + 1))
            return points
        }
        // Wände: Punkt aus (Lage entlang der Wand, Abstand nach außen, Höhe) und die Richtung entlang der Wand
        let half: Double = spec.width / 2
        let sides: [(from: Double, to: Double, place: (Double, Double, Double) -> SIMD3<Double>, along: SIMD3<Double>)] = [
            (spec.front + inset, spec.back - inset, { a, out, z in SIMD3<Double>(a, half + out, z) }, SIMD3<Double>(1, 0, 0)),
            (spec.front + inset, spec.back - inset, { a, out, z in SIMD3<Double>(a, -half - out, z) }, SIMD3<Double>(1, 0, 0)),
            (-half + inset, half - inset, { a, out, z in SIMD3<Double>(spec.back + out, a, z) }, SIMD3<Double>(0, 1, 0))
        ]
        for side in sides {
            guard side.to - side.from >= 2 * pitch else { continue }
            if spec.texture == .ribs || spec.texture == .waffle {
                // Profil im Grundriss, gezogen nach oben
                var code: [NSNumber] = []
                for point in teeth(from: side.from, to: side.to) {
                    let world: SIMD3<Double> = origin + side.place(point.x, point.y, low)
                    code += [number(world.x), number(world.y), number(world.z)]
                }
                if code.count >= 9, let tool = PCKShape.prism(pointsXYZ: code, direction: SIMD3<Double>(0, 0, high - low)) {
                    tools.append(tool)
                }
            }
            if spec.texture == .bands || spec.texture == .waffle {
                // Profil im Aufriss (Höhe gegen Abstand), gezogen entlang der Wand
                var code: [NSNumber] = []
                for point in teeth(from: low, to: high) {
                    let world: SIMD3<Double> = origin + side.place(side.from, point.y, point.x)
                    code += [number(world.x), number(world.y), number(world.z)]
                }
                if code.count >= 9, let tool = PCKShape.prism(pointsXYZ: code, direction: side.along * (side.to - side.from)) {
                    tools.append(tool)
                }
            }
        }
        return tools
    }

    /// Build 221: Muster als flaches Relief außen auf Seitenwänden und Rückwand – jede Form ist eine 0,6 mm tiefe
    /// Vertiefung, nie ein Loch. An den Seitenwänden bleiben die Formen unter der Schräge der Öffnung.
    private func binReliefTools(_ spec: BinSpec, pattern: BoxWall, origin: SIMD3<Double>) -> [PCKShape] {
        let deep: Double = spec.grooveDepth
        let low: Double = 6
        let high: Double = spec.height - 4
        let inset: Double = spec.radius + 3
        guard high - low >= 8 else { return [] }
        let half: Double = spec.width / 2
        let sideWidth: Double = spec.back - spec.front - 2 * inset
        let backWidth: Double = spec.width - 2 * inset
        // Größe der Formen wächst mit dem Kasten, damit es nicht zu viele werden
        let opening: Double = max(10, max(sideWidth, high - low) / 12)
        let web: Double = 2
        let middleX: Double = (spec.front + spec.back) / 2
        let middleZ: Double = (low + high) / 2
        let rise: Double = tan(spec.slope * Double.pi / 180)
        var tools: [PCKShape] = []
        for side in [-1.0, 1.0] {
            guard sideWidth >= opening + 2 else { continue }
            let axes = GrilleAxes(origin: origin + SIMD3<Double>(middleX, side * (half + 1), middleZ),
                                  u: SIMD3<Double>(1, 0, 0), v: SIMD3<Double>(0, 0, 1))
            let wires = WallPattern.wires(pattern, width: sideWidth, height: high - low, opening: opening, web: web,
                                          axes: axes) { point in
                // 3 mm unter der Schräge der Öffnung bleiben
                let limit: Double = spec.lip + (middleX + point.x - spec.slopeStart) * rise - 3
                return middleZ + point.y <= limit
            }
            for wire in wires {
                if let prism = PCKShape.prism(profileWires: [wire], direction: SIMD3<Double>(0, -side * (1 + deep), 0)) {
                    tools.append(prism)
                }
            }
        }
        if backWidth >= opening + 2 {
            let axes = GrilleAxes(origin: origin + SIMD3<Double>(spec.back + 1, 0, middleZ),
                                  u: SIMD3<Double>(0, 1, 0), v: SIMD3<Double>(0, 0, 1))
            let wires = WallPattern.wires(pattern, width: backWidth, height: high - low, opening: opening, web: web, axes: axes)
            for wire in wires {
                if let prism = PCKShape.prism(profileWires: [wire], direction: SIMD3<Double>(-(1 + deep), 0, 0)) {
                    tools.append(prism)
                }
            }
        }
        return tools
    }

    /// Quader zwischen zwei Ecken
    private func binBlock(from low: SIMD3<Double>, to high: SIMD3<Double>) -> PCKShape? {
        let size: SIMD3<Double> = high - low
        guard size.x > 1e-6, size.y > 1e-6, size.z > 1e-6 else { return nil }
        let shift = SIMD3<Double>((low.x + high.x) / 2, (low.y + high.y) / 2, low.z)
        return PCKShape.box(width: size.x, depth: size.y, height: size.z).translated(by: shift)
    }

    /// Stapelkasten rechnen. origin = Mitte der Grundfläche; vorn ist −X.
    func binShapes(_ spec: BinSpec, at origin: SIMD3<Double>) -> (result: BinResult?, error: String?) {
        let up = SIMD3<Double>(0, 0, 1)
        let failed = "Der Kasten ließ sich so nicht rechnen – Maße etwas ändern."
        guard spec.width >= 40, spec.depth >= 60 else {
            return (nil, "Breite mindestens 40 mm, Tiefe mindestens 60 mm.")
        }
        guard spec.height >= 25 else { return (nil, "Die Höhe muss mindestens 25 mm sein.") }
        guard spec.wall >= 1.2, spec.floor >= 0.8 else { return (nil, "Wand mindestens 1,2 mm, Boden mindestens 0,8 mm.") }
        guard spec.lip >= spec.floor + 6, spec.lip <= spec.height - 8 else {
            return (nil, "Die Frontlippe muss zwischen Boden + 6 mm und Höhe − 8 mm liegen.")
        }
        guard spec.slope >= 30, spec.slope <= 85 else { return (nil, "Neigung zwischen 30° und 85° wählen.") }
        guard spec.radius >= 0, spec.radius <= min(spec.width, spec.bodyLength) / 2 - 1 else {
            return (nil, "Der Eckenradius ist zu groß für diesen Kasten.")
        }
        guard spec.cells >= 1, spec.cellWidth >= 8 else {
            return (nil, "Die Fächer werden schmaler als 8 mm – weniger Fächer oder einen breiteren Kasten wählen.")
        }
        if spec.cells > 1 {
            // Die Rundung der Öffnung muss in ein Fach passen, sonst schnitte das Eckfach durch die Außenwand
            let most: Double = min(spec.cellWidth, spec.innerLength) / 2 - 0.1 + spec.wall
            guard spec.radius <= most + 1e-9 else {
                let limit: Double = (most * 10).rounded(.down) / 10
                let text: String = limit.formatted(.number.precision(.fractionLength(0...1)))
                return (nil, "Mit diesen Fächern darf der Eckenradius höchstens \(text) mm sein.")
            }
        }
        guard spec.clearance >= 0, spec.clearance <= 1 else { return (nil, "Spiel zwischen 0 und 1 mm wählen.") }
        if spec.tabs {
            guard spec.tabThickness >= 0.7 else {
                let need: Double = BinSpec.pocketSkin + BinSpec.pocketInner + 2 * spec.clearance + 0.7
                let text: String = need.formatted(.number.precision(.fractionLength(0...1)))
                return (nil, "Für Stapelnasen muss die Wand mindestens \(text) mm dick sein.")
            }
            guard spec.flat >= spec.tabMargin + BinSpec.tabLength + 3 else {
                return (nil, "Für Stapelnasen ist der gerade Rand oben zu kurz – Neigung steiler, Frontlippe höher oder "
                    + "den Kasten tiefer wählen.")
            }
        } else {
            guard spec.flat >= 10 else {
                return (nil, "Die Schräge reicht bis an die Rückwand – Neigung steiler oder Frontlippe höher wählen.")
            }
        }
        if spec.label {
            guard spec.labelWidth >= 20 else { return (nil, "Für den Etikettenhalter ist der Kasten zu schmal.") }
            guard spec.lip >= spec.holderTop + 1 else {
                return (nil, "Für den Etikettenhalter muss die Frontlippe mindestens 18 mm hoch sein.")
            }
        }

        let height: Double = spec.height
        let sideTabs: [Double] = spec.sideTabs
        let backTabs: [Double] = spec.backTabs
        let hasTabs: Bool = !sideTabs.isEmpty || !backTabs.isEmpty
        // Der Block ist um die Nasenhöhe höher; über dem Rand wird alles bis auf die Nasen weggeschnitten
        let extra: Double = hasTabs ? BinSpec.tabHeight : 0
        let top: Double = height + extra
        func xyz(_ x: Double, _ y: Double, _ z: Double) -> [NSNumber] {
            [NSNumber(value: origin.x + x), NSNumber(value: origin.y + y), NSNumber(value: origin.z + z)]
        }

        let outline = BinProfile.outline(origin: origin, x0: spec.front, x1: spec.back, halfY: spec.width / 2,
                                         radius: spec.radius, bump: spec.holder, bumpWidth: spec.holderWidth,
                                         chamfered: spec.chamferedCorners)
        guard let block = PCKShape.prism(profileWires: [outline], direction: up * top) else { return (nil, failed) }
        var tools: [PCKShape] = []
        // Struktur der Außenwände: gezackte Werkzeuge, die mit in den einen Schnitt gehen
        if spec.texture != .plain, spec.grooveDepth >= 0.3 {
            if let pattern = spec.texture.relief {
                tools += binReliefTools(spec, pattern: pattern, origin: origin)
            } else {
                tools += binTextureTools(spec, origin: origin)
            }
        }

        // Fächer nebeneinander, bis über die Oberkante
        let cellX: Double = spec.innerLength
        let cellY: Double = spec.cellWidth
        let middleX: Double = (spec.front + spec.back) / 2
        var cellCenters: [SIMD3<Double>] = []
        for index in 0..<spec.cells {
            let y: Double = -spec.innerWidth / 2 + cellY / 2 + Double(index) * (cellY + BinSpec.divider)
            let center: SIMD3<Double> = origin + SIMD3<Double>(middleX, y, spec.floor)
            cellCenters.append(center)
            let wire = BoxProfile.roundedRect(center: center, sizeX: cellX, sizeY: cellY, radius: spec.cellRadius)
            guard let pocket = PCKShape.prism(profileWires: [wire], direction: up * (top + 1 - spec.floor)) else {
                return (nil, failed)
            }
            tools.append(pocket)
        }

        // Schräge der Öffnung: alles über der Frontlippe und über der schrägen Linie nach hinten oben
        let angle: Double = spec.slope * Double.pi / 180
        let wedgeTop: Double = top + 2
        let startX: Double = spec.slopeStart
        let endX: Double = startX + (wedgeTop - spec.lip) / tan(angle)
        let frontX: Double = -spec.depth / 2 - 3
        let sideY: Double = -spec.width / 2 - 2
        // Build 222 (Kai: „das muss ein bisschen schöner abgerundet sein“): die Schräge geht unten an der Frontlippe und
        // oben am Rand in einer Rundung über. Die Rundungen sind kurze gerade Stücke (keine Fläche berührt eine
        // andere nur tangential); die obere endet 12° vor der Waagerechten und läuft gerade über den Rand hinaus.
        var wedge: [NSNumber] = []
        let slopeRun: Double = (height - spec.lip) / sin(angle)
        let lowRound: Double = min(6, slopeRun * 0.3 / tan(angle / 2))
        let highRound: Double = min(8, slopeRun * 0.3 / tan(angle / 2))
        let slopeAlong = SIMD2<Double>(cos(angle), sin(angle))
        let foot = SIMD2<Double>(startX, spec.lip)
        let crown: SIMD2<Double> = foot + slopeAlong * slopeRun
        wedge += xyz(frontX, sideY, spec.lip)
        if lowRound >= 1, highRound >= 1 {
            let roundSteps = 6
            // Unten: Mittelpunkt über der Lippe, Bogen von senkrecht nach unten bis zur Schräge
            let lowCenter = SIMD2<Double>(startX - lowRound * tan(angle / 2), spec.lip + lowRound)
            for index in 0...roundSteps {
                let turn: Double = -Double.pi / 2 + angle * Double(index) / Double(roundSteps)
                wedge += xyz(lowCenter.x + lowRound * cos(turn), sideY, lowCenter.y + lowRound * sin(turn))
            }
            // Oben: Mittelpunkt unter dem Rand, Bogen von der Schräge bis 12° vor der Waagerechten
            let highCenter = SIMD2<Double>(crown.x + highRound * tan(angle / 2), height - highRound)
            let restAngle: Double = 12 * Double.pi / 180
            var lastPoint = SIMD2<Double>(0, 0)
            for index in 0...roundSteps {
                let turn: Double = Double.pi / 2 + angle - (angle - restAngle) * Double(index) / Double(roundSteps)
                lastPoint = SIMD2<Double>(highCenter.x + highRound * cos(turn), highCenter.y + highRound * sin(turn))
                wedge += xyz(lastPoint.x, sideY, lastPoint.y)
            }
            // Gerade weiter in der letzten Richtung bis über den Rand, dann senkrecht nach oben
            let overshoot: Double = (height + 0.6 - lastPoint.y) / sin(restAngle)
            wedge += xyz(lastPoint.x + overshoot * cos(restAngle), sideY, height + 0.6)
            wedge += xyz(lastPoint.x + overshoot * cos(restAngle), sideY, wedgeTop)
        } else {
            wedge += xyz(startX, sideY, spec.lip)
            wedge += xyz(endX, sideY, wedgeTop)
        }
        wedge += xyz(frontX, sideY, wedgeTop)
        guard let slopeTool = PCKShape.prism(pointsXYZ: wedge, direction: SIMD3<Double>(0, spec.width + 4, 0)) else {
            return (nil, failed)
        }
        tools.append(slopeTool)

        // Über dem Rand: eine Platte mit Löchern an den Stellen der Nasen – was in den Löchern steht, bleibt
        if hasTabs {
            let level: SIMD3<Double> = origin + up * height
            var wires: [[NSNumber]] = [BoxProfile.roundedRect(center: level, sizeX: spec.depth + 12,
                                                              sizeY: spec.width + 12, radius: 0)]
            let thick: Double = spec.tabThickness
            let offsetY: Double = spec.width / 2 - spec.tabCenter
            for x in sideTabs {
                for side in [-1.0, 1.0] {
                    let center: SIMD3<Double> = level + SIMD3<Double>(x, side * offsetY, 0)
                    wires.append(BoxProfile.roundedRect(center: center, sizeX: BinSpec.tabLength, sizeY: thick, radius: 0))
                }
            }
            let backX: Double = spec.back - spec.tabCenter
            for y in backTabs {
                let center: SIMD3<Double> = level + SIMD3<Double>(backX, y, 0)
                wires.append(BoxProfile.roundedRect(center: center, sizeX: thick, sizeY: BinSpec.tabLength, radius: 0))
            }
            guard let rim = PCKShape.prism(profileWires: wires, direction: up * (extra + 1.5)) else { return (nil, failed) }
            tools.append(rim)
            // Build 222: Fasen oben an den Längskanten der Nasen – je Kante ein Keil, dessen schräge Seite die Fase ist
            let bevel: Double = spec.tabChamfer
            let crest: Double = height + extra
            if bevel >= 0.15 {
                let long: Double = BinSpec.tabLength + 1
                for x in sideTabs {
                    for side in [-1.0, 1.0] {
                        for out in [-1.0, 1.0] {
                            let edge: Double = side * offsetY + out * thick / 2
                            var points: [NSNumber] = []
                            points += xyz(x - long / 2, edge - out * (bevel + 0.3), crest + 0.3)
                            points += xyz(x - long / 2, edge + out * 0.3, crest - bevel - 0.3)
                            points += xyz(x - long / 2, edge + out * 0.6, crest + 0.6)
                            if let wedge = PCKShape.prism(pointsXYZ: points, direction: SIMD3<Double>(long, 0, 0)) {
                                tools.append(wedge)
                            }
                        }
                    }
                }
                for y in backTabs {
                    for out in [-1.0, 1.0] {
                        let edge: Double = backX + out * thick / 2
                        var points: [NSNumber] = []
                        points += xyz(edge - out * (bevel + 0.3), y - long / 2, crest + 0.3)
                        points += xyz(edge + out * 0.3, y - long / 2, crest - bevel - 0.3)
                        points += xyz(edge + out * 0.6, y - long / 2, crest + 0.6)
                        if let wedge = PCKShape.prism(pointsXYZ: points, direction: SIMD3<Double>(0, long, 0)) {
                            tools.append(wedge)
                        }
                    }
                }
            }
        }

        // Kerben unten für die Nasen des Kastens darunter. Querschnitt: u = Abstand von der Außenfläche nach innen;
        // die Decke steigt mit 45° nach außen und druckt deshalb ohne Stützen.
        if spec.tabs {
            let deep: Double = spec.notchDepth
            let high: Double = BinSpec.tabHeight + 0.4
            let long: Double = BinSpec.tabLength + 2 * (spec.clearance + 0.2)
            // Tasche von unten, außen und innen geschlossen; das Dach ist ein Giebel und druckt ohne Stützen
            let skin: Double = spec.pocketOuter
            let profile: [(Double, Double)] = [(skin, -1), (skin + deep, -1), (skin + deep, high),
                                               (skin + deep / 2, high + deep / 2), (skin, high)]
            for x in spec.sideNotches {
                for side in [-1.0, 1.0] {
                    var points: [NSNumber] = []
                    for (u, z) in profile {
                        points += xyz(x - long / 2, side * (spec.width / 2 - u), z)
                    }
                    guard let notch = PCKShape.prism(pointsXYZ: points, direction: SIMD3<Double>(long, 0, 0)) else {
                        return (nil, failed)
                    }
                    tools.append(notch)
                }
            }
            for y in spec.backTabs {
                var points: [NSNumber] = []
                for (u, z) in profile {
                    points += xyz(spec.back - u, y - long / 2, z)
                }
                guard let notch = PCKShape.prism(pointsXYZ: points, direction: SIMD3<Double>(0, long, 0)) else {
                    return (nil, failed)
                }
                tools.append(notch)
            }
        }

        // Etikettenhalter: Schlitz von oben für das Schild, davor ein Fenster, das oben offen ist – es bleiben
        // links, rechts und unten Leisten stehen, die das Schild halten
        let outer: Double = -spec.depth / 2
        let labelHalf: Double = spec.labelWidth / 2
        let slotFront: Double = outer + BinSpec.skin
        if spec.label {
            let slotLow: SIMD3<Double> = origin + SIMD3<Double>(slotFront, -labelHalf - BinSpec.labelGap, BinSpec.labelBottom)
            let slotHigh: SIMD3<Double> = origin + SIMD3<Double>(slotFront + BinSpec.slot, labelHalf + BinSpec.labelGap,
                                                                 spec.lip + 4.3)
            let windowLow: SIMD3<Double> = origin + SIMD3<Double>(outer - 1, -labelHalf + 3, BinSpec.labelBottom + 3)
            // Schlitz und Fenster reichen bis über die Lippe; der Schnitt weiter unten kürzt den Halter auf Schildhöhe
            let windowHigh: SIMD3<Double> = origin + SIMD3<Double>(slotFront + BinSpec.slot / 2, labelHalf - 3, spec.lip + 5.1)
            guard let slot = binBlock(from: slotLow, to: slotHigh),
                  let window = binBlock(from: windowLow, to: windowHigh) else { return (nil, failed) }
            tools.append(slot)
            tools.append(window)
        }

        guard let tool = PCKShape.compound(tools),
              var cut = block.cutting(tool, fuzzy: 0) else { return (nil, failed) }
        // Build 214: der Etikettenhalter endet an der Oberkante des Schilds – der Vorsprung darüber fällt weg, auch
        // wenn die Frontlippe höher ist. Eigener Schnitt: gelingt er nicht, bleibt der Halter eben so hoch wie die Lippe.
        if spec.label, spec.lip > spec.holderTop + 0.5,
           let above = binBlock(from: origin + SIMD3<Double>(outer - 1, -spec.holderWidth / 2 - 1, spec.holderTop),
                                to: origin + SIMD3<Double>(spec.front, spec.holderWidth / 2 + 1, height + 2)),
           let trimmed = cut.cutting(above, fuzzy: 0), trimmed.volume > 1e-6 {
            cut = trimmed
        }
        guard let body = cut.validatedSolid() else { return (nil, failed) }

        // Lose Teile liegen druckfertig neben dem Kasten (in +Y) oder sitzen an ihrem Platz
        var beside: Double = spec.width / 2 + 12
        var labelShape: PCKShape?
        var labelLetters: PCKShape?
        var labelCap: Double = 0
        let caption: String = spec.labelText.trimmingCharacters(in: .whitespacesAndNewlines)
        if spec.label, !caption.isEmpty {
            // Build 224: Schild mit Text – gerechnet wie im Schilder-Generator (flach, Schrift nach oben), eingesetzt
            // wird es aufgestellt: Schrift nach vorn, lesbar von links nach rechts
            let plateHeight: Double = spec.labelHeight
            var sign = SignSpec()
            sign.lines = [caption]
            sign.width = spec.labelWidth
            sign.height = plateHeight
            sign.plate = BinSpec.labelThickness
            sign.corner = 0
            sign.shape = .rounded
            sign.style = spec.labelEngraved ? .engraved : .raised
            sign.relief = spec.labelEngraved ? BinSpec.labelEngrave : BinSpec.labelRelief
            sign.fit = true
            sign.margin = BinSpec.labelMargin
            sign.frame = false
            sign.holes = 0
            let anchor: SIMD3<Double>
            if spec.seated {
                let x: Double = slotFront + (BinSpec.slot - BinSpec.labelThickness) / 2 + BinSpec.labelThickness
                anchor = origin + SIMD3<Double>(x, 0, BinSpec.labelBottom + plateHeight / 2)
            } else {
                anchor = origin + SIMD3<Double>(0, beside + plateHeight / 2, 0)
                beside += plateHeight + 12
            }
            let written = signShapes(sign, at: anchor)
            guard let made = written.result else {
                return (nil, written.error.map { "Schild: \($0)" } ?? failed)
            }
            func upright(_ shape: PCKShape) -> PCKShape? {
                guard spec.seated else { return shape }
                guard let tipped = shape.rotated(origin: anchor, axis: SIMD3<Double>(1, 0, 0), angle: Double.pi / 2) else {
                    return nil
                }
                return tipped.rotated(origin: anchor, axis: SIMD3<Double>(0, 0, 1), angle: -Double.pi / 2)
            }
            guard let plate = upright(made.plate) else { return (nil, failed) }
            labelShape = plate
            if let letters = made.letters {
                guard let placed = upright(letters) else { return (nil, failed) }
                labelLetters = placed
            }
            labelCap = made.capHeight
        } else if spec.label {
            let plateHeight: Double = spec.labelHeight
            let low: SIMD3<Double>
            let high: SIMD3<Double>
            if spec.seated {
                let x: Double = slotFront + (BinSpec.slot - BinSpec.labelThickness) / 2
                low = origin + SIMD3<Double>(x, -labelHalf, BinSpec.labelBottom)
                high = origin + SIMD3<Double>(x + BinSpec.labelThickness, labelHalf, BinSpec.labelBottom + plateHeight)
            } else {
                low = origin + SIMD3<Double>(-labelHalf, beside, 0)
                high = origin + SIMD3<Double>(labelHalf, beside + plateHeight, BinSpec.labelThickness)
                beside += plateHeight + 12
            }
            guard let plate = binBlock(from: low, to: high) else { return (nil, failed) }
            labelShape = plate
        }
        var liners: [PCKShape] = []
        if spec.liner {
            let shift: SIMD3<Double> = spec.seated ? .zero : SIMD3<Double>(0, beside + spec.width / 2, -spec.floor)
            for center in cellCenters {
                let wire = BoxProfile.roundedRect(center: center + shift, sizeX: cellX - 1, sizeY: cellY - 1,
                                                  radius: max(spec.cellRadius - 0.5, 0))
                guard let plate = PCKShape.prism(profileWires: [wire], direction: up * BinSpec.linerThickness) else {
                    return (nil, failed)
                }
                liners.append(plate)
            }
        }
        var upper: PCKShape?
        if spec.stacked {
            guard let second = body.translated(by: up * height) else { return (nil, failed) }
            upper = second
        }
        return (BinResult(body: body, label: labelShape, labelLetters: labelLetters, labelCap: labelCap, liners: liners,
                          upper: upper), nil)
    }
}
