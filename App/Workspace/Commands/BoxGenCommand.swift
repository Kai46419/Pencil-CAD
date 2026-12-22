import SwiftUI
import simd

// Build 191 (Kai: „Boxen-Generator mit Deckel und Fächern“, erster der Generatoren nach dem Verschlussgenerator).
//
// Maße im Eigenschaften-Fenster, die Vorschau ist das echte Modell (BoxGenerator.swift). Links steht das
// Info-Fenster mit Innenmaßen, Fachgröße, Inhalt, Deckelmaßen, Material und Gewicht. OK legt Box und Deckel als
// zwei Körper an.

enum BoxKey {
    static let mode = "mode"
    static let length = "length"
    static let width = "width"
    static let height = "height"
    static let wall = "wall"
    static let floor = "floor"
    static let radius = "radius"
    static let columns = "columns"
    static let rows = "rows"
    static let dividers = "dividers"
    static let lid = "lid"
    static let lidHeight = "lidHeight"
    static let clearance = "clearance"
    static let place = "place"
    static let notch = "notch"
    static let rail = "rail"
    static let grip = "grip"
    static let gripHole = "gripHole"
    static let snap = "snap"
    static let opening = "opening"
    static let hingeSide = "hingeSide"
    static let hingeSnap = "hingeSnap"
    static let hingeLock = "hingeLock"
    static let hingePin = "hingePin"
    static let lockHole = "lockHole"
    static let wallPattern = "wallPattern"
    static let wallOpening = "wallOpening"
    static let wallWeb = "wallWeb"
    static let test = "test"
}

enum BoxGenCommand: ModelCommandDriver {
    static let id: ModelCommandID = .genBox
    static let title = "Boxen-Generator"
    static let icon = "shippingbox"
    static var explanation: String? {
        "Maße eingeben, Fächer und Deckel wählen – Box und Deckel entstehen als zwei Körper, der Deckel liegt "
            + "druckfertig daneben. Die Maße gelten wahlweise außen oder innen. Das Spiel ist der Abstand zwischen Box "
            + "und Deckel je Seite: 0,3 mm passt bei den meisten Druckern. Mit „Testdruck“ entsteht nur der obere Rand "
            + "mit Deckel, um die Passung zu prüfen."
    }

    static let presets = GeneratorPresetStore(
        storageKey: "box.presets",
        valueKeys: [BoxKey.length, BoxKey.width, BoxKey.height, BoxKey.wall, BoxKey.floor, BoxKey.radius, BoxKey.columns,
                    BoxKey.rows, BoxKey.lidHeight, BoxKey.gripHole, BoxKey.wallOpening, BoxKey.wallWeb, BoxKey.hingePin,
                    BoxKey.lockHole],
        choiceKeys: [BoxKey.mode, BoxKey.dividers, BoxKey.lid, BoxKey.clearance, BoxKey.rail, BoxKey.grip,
                     BoxKey.wallPattern, BoxKey.opening, BoxKey.hingeSide],
        flagKeys: [BoxKey.notch, BoxKey.snap, BoxKey.hingeSnap, BoxKey.hingeLock])

    static func make(_ ws: Workspace) -> ModelCommand {
        let cmd = ModelCommand(id, inputs: [])
        cmd.putNumber(BoxKey.length, 100)
        cmd.putNumber(BoxKey.width, 70)
        cmd.putNumber(BoxKey.height, 50)
        cmd.putNumber(BoxKey.wall, 2)
        cmd.putNumber(BoxKey.floor, 1.6)
        cmd.putNumber(BoxKey.radius, 4)
        cmd.putNumber(BoxKey.columns, 1)
        cmd.putNumber(BoxKey.rows, 1)
        cmd.putNumber(BoxKey.lidHeight, 10)
        cmd.choices[BoxKey.mode] = "outer"
        cmd.choices[BoxKey.dividers] = BoxDividers.full.rawValue
        cmd.choices[BoxKey.lid] = BoxLid.cap.rawValue
        cmd.choices[BoxKey.clearance] = "0.3"
        cmd.choices[BoxKey.place] = BoxPlace.beside.rawValue
        cmd.choices[GeneratorKey.view] = "full"
        cmd.flags[BoxKey.notch] = true
        cmd.choices[BoxKey.rail] = BoxRail.square.rawValue
        cmd.choices[BoxKey.grip] = BoxGrip.notch.rawValue
        cmd.putNumber(BoxKey.gripHole, 18)
        cmd.flags[BoxKey.snap] = true
        cmd.choices[BoxKey.opening] = BoxOpening.top.rawValue
        cmd.choices[BoxKey.hingeSide] = BoxHingeSide.long.rawValue
        cmd.flags[BoxKey.hingeSnap] = true
        cmd.flags[BoxKey.hingeLock] = false
        cmd.putNumber(BoxKey.hingePin, 2)
        cmd.putNumber(BoxKey.lockHole, 4.5)
        cmd.choices[BoxKey.wallPattern] = BoxWall.plain.rawValue
        cmd.putNumber(BoxKey.wallOpening, 8)
        cmd.putNumber(BoxKey.wallWeb, 2)
        GeneratorPlacement.remember(cmd, ws)
        cmd.autoOperation = false
        ws.model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl. Bei „Innenmaße“ kommen Wand und Boden obendrauf.
    static func spec(_ cmd: ModelCommand) -> BoxSpec {
        var spec = BoxSpec()
        spec.wall = cmd.number(BoxKey.wall, default: 2)
        spec.floor = cmd.number(BoxKey.floor, default: 1.6)
        spec.length = cmd.number(BoxKey.length, default: 100)
        spec.width = cmd.number(BoxKey.width, default: 70)
        spec.height = cmd.number(BoxKey.height, default: 50)
        spec.radius = cmd.number(BoxKey.radius, default: 4)
        spec.columns = min(max(Int(cmd.number(BoxKey.columns, default: 1).rounded()), 1), 10)
        spec.rows = min(max(Int(cmd.number(BoxKey.rows, default: 1).rounded()), 1), 10)
        spec.dividers = BoxDividers(rawValue: cmd.option(BoxKey.dividers, default: "")) ?? .full
        spec.lid = BoxLid(rawValue: cmd.option(BoxKey.lid, default: "")) ?? .cap
        spec.clearance = Double(cmd.option(BoxKey.clearance, default: "0.3")) ?? 0.3
        spec.lidHeight = cmd.number(BoxKey.lidHeight, default: 10)
        spec.place = BoxPlace(rawValue: cmd.option(BoxKey.place, default: "beside")) ?? .beside
        spec.notch = cmd.isOn(BoxKey.notch, default: true)
        spec.rail = BoxRail(rawValue: cmd.option(BoxKey.rail, default: "")) ?? .square
        spec.grip = BoxGrip(rawValue: cmd.option(BoxKey.grip, default: "")) ?? .notch
        spec.gripHole = cmd.number(BoxKey.gripHole, default: 18)
        spec.snap = cmd.isOn(BoxKey.snap, default: true)
        spec.opening = BoxOpening(rawValue: cmd.option(BoxKey.opening, default: "")) ?? .top
        spec.hingeSide = BoxHingeSide(rawValue: cmd.option(BoxKey.hingeSide, default: "")) ?? .long
        spec.hingeSnap = cmd.isOn(BoxKey.hingeSnap, default: true)
        spec.hingeLock = cmd.isOn(BoxKey.hingeLock, default: false)
        spec.hingePin = cmd.number(BoxKey.hingePin, default: 2)
        spec.lockHole = cmd.number(BoxKey.lockHole, default: 4.5)
        spec.wallPattern = BoxWall(rawValue: cmd.option(BoxKey.wallPattern, default: "")) ?? .plain
        spec.wallOpening = cmd.number(BoxKey.wallOpening, default: 8)
        spec.wallWeb = cmd.number(BoxKey.wallWeb, default: 2)
        spec.testPrint = cmd.isOn(BoxKey.test, default: false)
        // Testdruck: nur Rand und Deckel, ohne Fächer
        if spec.testPrint {
            spec.columns = 1
            spec.rows = 1
        }
        if cmd.option(BoxKey.mode, default: "outer") == "inner", spec.lid == .slide, spec.opening != .top {
            // Schiebedeckel an der Seite: oben und unten eine Wand, hinten der Boden, vorn der Platz für den Deckel
            let lidRoom: Double = spec.floor + spec.slideThickness + spec.slideDrop
            let forward: Bool = spec.sideAlongLength
            spec.height += 2 * spec.wall
            spec.length += forward ? 2 * spec.wall : lidRoom
            spec.width += forward ? lidRoom : 2 * spec.wall
            spec.radius += spec.radius > 0 ? spec.wall : 0
        } else if cmd.option(BoxKey.mode, default: "outer") == "inner" {
            spec.length += 2 * spec.wall
            spec.width += 2 * spec.wall
            // Innenhöhe = nutzbare Höhe: Boden und der Platz für Einlege- oder Schiebedeckel kommen dazu
            spec.height += spec.floor
            if spec.lid == .inset { spec.height += BoxSpec.lipHeight }
            if spec.lid == .slide { spec.height += spec.slideThickness + spec.slideDrop }
            // Der Radius meint dann die Innenecke
            spec.radius += spec.radius > 0 ? spec.wall : 0
        }
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: BoxSpec) -> SIMD3<Double> {
        GeneratorPlacement.origin(cmd, halfWidth: spec.length / 2)
    }

    static func preview(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        CommandCache.run(cmd) { compute(cmd, ws) }
    }

    private static func compute(_ cmd: ModelCommand, _ ws: Workspace) -> String? {
        let model = ws.model
        let spec = Self.spec(cmd)
        model.message = nil
        guard model.requireKernel() else { return model.message }
        let base: SIMD3<Double> = origin(cmd, spec: spec)
        let built = model.boxShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212 (Kai: „verschwindet einfach das Bauteil“): der letzte gültige Stand bleibt zu sehen, die Meldung
            // steht im Info-Fenster links, OK ist gesperrt (cmd.error)
            cmd.choices[GeneratorKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        show(result, spec: spec, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        cmd.choices[GeneratorKey.blocks] = "\(spec.lid == .none ? "Box ohne Deckel" : spec.lid.rawValue)\t\(spec.lid.purpose)"
        cmd.choices[GeneratorKey.info] = infoLines(spec, result).joined(separator: "\n")
        cmd.choices[GeneratorKey.advice] = advice(spec)
        return nil
    }

    /// Build 224: Zeilen für die Box mit Schiebedeckel an der Seite – Maße der stehenden Box
    private static func sideLines(_ spec: BoxSpec, _ result: BoxResult) -> [String] {
        let flat: BoxSpec = spec.laid
        var lines: [String] = []
        lines.append("Außen \(number(spec.length)) × \(number(spec.width)) × \(number(spec.height)) mm")
        let deep: Double = flat.usableTop - flat.floor
        lines.append("Innen breit \(number(flat.innerWidth)) · tief \(number(deep)) · hoch \(number(flat.innerLength)) mm")
        lines.append("Offen an der Seite (\(spec.opening.rawValue)) – der Deckel wird nach oben herausgezogen")
        let cells = flat.columns * flat.rows
        if cells > 1 { lines.append("\(cells) Fächer: „längs“ teilt in der Höhe, „quer“ nebeneinander") }
        if !flat.testPrint { lines.append("Inhalt \(GeneratorText.content(flat.totalVolume))") }
        let size = flat.lidSize
        lines.append("Deckel \(number(size.x)) × \(number(size.y)) × \(number(flat.lidTotal)) mm")
        let volume: Double = result.body.volume + (result.lid?.volume ?? 0)
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    private static func show(_ result: BoxResult, spec: BoxSpec, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        let prefix: String = spec.testPrint ? "Test " : ""
        var parts: [GeneratorPart] = [GeneratorPart(shape: result.body, name: "\(prefix)Box", cutColor: nil)]
        if let lid = result.lid {
            parts.append(GeneratorPart(shape: lid, name: prefix + spec.lid.rawValue, cutColor: GeneratorColor.second))
        }
        let title: String = spec.lid == .none ? "Box" : "Box mit \(spec.lid.rawValue)"
        model.showGenerator(parts, title: spec.testPrint ? "Testdruck \(title)" : title, cut: cut, planeY: base.y)
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        GeneratorText.number(value, digits)
    }

    static func infoLines(_ spec: BoxSpec, _ result: BoxResult) -> [String] {
        if spec.lid == .slide, spec.opening != .top { return sideLines(spec, result) }
        var lines: [String] = []
        let height: Double = spec.bodyHeight
        lines.append("Außen \(number(spec.length)) × \(number(spec.width)) × \(number(height)) mm")
        let usable: Double = spec.usableTop - spec.floor
        lines.append("Innen \(number(spec.innerLength)) × \(number(spec.innerWidth)) × \(number(usable)) mm")
        let cells = spec.columns * spec.rows
        if cells > 1 {
            lines.append("\(cells) Fächer je \(number(spec.cellLength)) × \(number(spec.cellWidth)) mm")
        }
        if spec.testPrint {
            lines.append("Testdruck: nur der obere Rand der Box, \(number(height)) mm hoch")
        } else if cells > 1 {
            lines.append("Inhalt \(GeneratorText.content(spec.totalVolume)) · je Fach \(GeneratorText.content(spec.cellVolume))")
        } else {
            lines.append("Inhalt \(GeneratorText.content(spec.totalVolume))")
        }
        if spec.lid != .none {
            let size = spec.lidSize
            lines.append("Deckel \(number(size.x)) × \(number(size.y)) × \(number(spec.lidTotal)) mm")
        }
        if spec.lid == .hinge {
            let layout = BoxHingeLayout(spec)
            lines.append("Scharnier: \(spec.hingeSide.rawValue), \(layout.count) Glieder, \(number(layout.hingeLength)) mm lang")
            lines.append("Stift Ø \(number(layout.pin)) × \(number(layout.pinLength)) mm"
                         + (layout.pin <= 2.2 ? " – ein Stück 1,75-mm-Filament passt" : ""))
            if layout.lock { lines.append("Ösen fürs Vorhängeschloss: Loch Ø \(number(layout.lockHole)) mm") }
        }
        let volume: Double = result.body.volume + (result.lid?.volume ?? 0)
        if let material = GeneratorText.material(volume) { lines.append(material) }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: BoxSpec) -> String? {
        if spec.wall < 1.2 {
            return "Unter 1,2 mm Wand sind es mit der 0,4er Düse weniger als drei Bahnen – die Box wird weich."
        }
        if spec.lid == .slide, spec.opening != .top {
            return "Zum Drucken die Box mit der offenen Seite nach oben legen – so, wie sie hier steht, bräuchte sie "
                + "Stützen. Der Deckel liegt bei „Daneben“ schon flach."
        }
        if spec.lid == .hinge {
            return "Den Stift durch alle Glieder stecken und an beiden Enden kurz mit dem Lötkolben anstauchen, dann "
                + "rutscht er nicht heraus. Der Deckel liegt bei „Daneben“ mit der Oberseite auf dem Druckbett."
        }
        if spec.lid == .slide, spec.rail == .square, spec.grooveDepth >= 1.2 {
            return "Die Vierkant-Nut hat oben einen kleinen waagrechten Überhang (\(number(spec.grooveDepth, 1)) mm). Das druckt in der Regel sauber; hängt es durch, die Führung „Schräge 45°“ nehmen."
        }
        if spec.lid == .slide, spec.grooveDepth < 1.2 {
            return "Die Nut ist nur \(number(spec.grooveDepth, 2)) mm tief. Ab 2 mm Wand hält der Schiebedeckel sicherer."
        }
        if spec.lid == .cap, spec.skirt < spec.lidHeight - 0.01 {
            return "Der Deckelrand ist auf \(number(spec.skirt)) mm gekürzt, damit er nicht über die halbe Box reicht."
        }
        if (spec.columns > 1 || spec.rows > 1), spec.dividerTop < spec.bodyHeight - 0.01, spec.dividers == .full {
            return "Die Trennwände enden \(number(spec.bodyHeight - spec.dividerTop)) mm unter dem Rand, damit der Deckel Platz hat."
        }
        return nil
    }

    /// Antippen im Modell ändert nichts: die Vorschau soll man gefahrlos drehen und antippen können.
    static func tapped(_ tap: CommandTap, _ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        true
    }

    static func canCommit(_ cmd: ModelCommand, _ ws: Workspace) -> Bool {
        cmd.error == nil && ws.model.hasPreview
    }

    static func commit(_ cmd: ModelCommand, _ ws: Workspace) {
        let spec = Self.spec(cmd)
        // Die Schnittansicht ist nur Anzeige: angelegt werden die ganzen Körper
        if GeneratorPlacement.showsCut(cmd) {
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            if let result = ws.model.boxShapes(spec, at: base).result {
                show(result, spec: spec, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        if spec.testPrint {
            ws.model.message = "Testdruck angelegt. Passt der Deckel, den Haken bei „Testdruck“ herausnehmen und die "
                + "ganze Box erzeugen."
        } else if spec.lid == .none {
            ws.model.message = "Box angelegt."
        } else if spec.place == .beside {
            ws.model.message = "Box und \(spec.lid.rawValue) angelegt – beide liegen druckfertig nebeneinander."
        } else {
            ws.model.message = "Box und \(spec.lid.rawValue) angelegt."
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(BoxRows(cmd: cmd, ws: ws))
    }

    /// Name einer Vorlage aus dem aktuellen Stand
    static func presetName(_ cmd: ModelCommand) -> String {
        let spec = Self.spec(cmd)
        let cells = spec.columns * spec.rows
        let size: String = "\(number(spec.length)) × \(number(spec.width)) × \(number(spec.height))"
        let compartments: String = cells > 1 ? ", \(cells) Fächer" : ""
        return "Box \(size), \(spec.lid.rawValue)\(compartments)"
    }
}

private struct BoxRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = BoxKey

    private static let modes = [CommandChoice(id: "outer", title: "Außenmaße"), CommandChoice(id: "inner", title: "Innenmaße")]
    private static let lids = BoxLid.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let dividers = BoxDividers.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let walls = BoxWall.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let rails = BoxRail.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let grips = BoxGrip.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let openings = BoxOpening.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let hingeSides = BoxHingeSide.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let clearances = [("0.2", "0,2"), ("0.3", "0,3"), ("0.4", "0,4"), ("0.5", "0,5")]
        .map { CommandChoice(id: $0.0, title: $0.1) }
    private static let places = [CommandChoice(id: "beside", title: "Daneben"), CommandChoice(id: "above", title: "Über der Box"),
                                 CommandChoice(id: "seated", title: "Aufgesetzt")]

    private var lid: BoxLid {
        BoxLid(rawValue: cmd.option(Key.lid, default: "")) ?? .cap
    }

    private var hasCells: Bool {
        cmd.number(Key.columns, default: 1) > 1.5 || cmd.number(Key.rows, default: 1) > 1.5
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeneratorPresetMenu(cmd: cmd, workspace: ws, store: BoxGenCommand.presets) { BoxGenCommand.presetName(cmd) }
            PaletteSection("Box", collapsible: false) { box }
            PaletteSection("Fächer", collapsible: false) { cells }
            PaletteSection("Deckel", collapsible: false) { lidRows }
            PaletteSection("Wände", collapsible: false) { wallRows }
            PaletteSection("Anzeige", collapsible: false) { display }
            if cmd.isOn(Key.test, default: false) {
                PaletteHint(text: "Es entsteht nur der obere Rand der Box mit dem Deckel – erst das drucken und die "
                            + "Passung prüfen.")
            }
            if lid != .none, cmd.option(Key.place, default: "beside") != "beside" {
                PaletteHint(text: "Zum Drucken „Daneben“ wählen: dort liegt der Deckel flach auf dem Druckbett.")
            }
        }
    }

    @ViewBuilder private var box: some View {
        CommandOptionRow(title: "Maße gelten als", cmd: cmd, key: Key.mode, options: Self.modes, fallback: "outer",
                         workspace: ws)
        GeneratorSizeRow(title: "Länge", cmd: cmd, key: Key.length, fallback: 100, range: 15...400, step: 1, workspace: ws)
        GeneratorSizeRow(title: "Breite", cmd: cmd, key: Key.width, fallback: 70, range: 15...400, step: 1, workspace: ws)
        GeneratorSizeRow(title: "Höhe", cmd: cmd, key: Key.height, fallback: 50, range: 8...300, step: 1, workspace: ws)
        CommandNumberRow(title: "Wand", cmd: cmd, key: Key.wall, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 0.8), 6) })
        CommandNumberRow(title: "Boden", cmd: cmd, key: Key.floor, fallback: 1.6, workspace: ws,
                         adjust: { min(max($0, 0.6), 6) })
        CommandNumberRow(title: "Eckenradius", cmd: cmd, key: Key.radius, fallback: 4, workspace: ws,
                         adjust: { min(max($0, 0), 60) })
    }

    @ViewBuilder private var cells: some View {
        CommandCountRow(title: "Fächer längs", cmd: cmd, key: Key.columns, fallback: 1, range: 1...10, workspace: ws)
        CommandCountRow(title: "Fächer quer", cmd: cmd, key: Key.rows, fallback: 1, range: 1...10, workspace: ws)
        if hasCells {
            CommandOptionRow(title: "Trennwände", cmd: cmd, key: Key.dividers, options: Self.dividers,
                             fallback: BoxDividers.full.rawValue, workspace: ws)
        }
    }

    @ViewBuilder private var lidRows: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.lid, options: Self.lids, fallback: BoxLid.cap.rawValue,
                         workspace: ws)
        if lid == .cap {
            CommandNumberRow(title: "Rand des Deckels", cmd: cmd, key: Key.lidHeight, fallback: 10, workspace: ws,
                             adjust: { min(max($0, 3), 60) })
        }
        if lid == .inset {
            CommandFlagRow(title: "Griffmulde", cmd: cmd, key: Key.notch, fallback: true, workspace: ws)
        }
        if lid == .slide {
            slideRows
        }
        if lid == .hinge {
            hingeRows
        }
        if lid != .none, lid != .hinge {
            CommandOptionRow(title: "Spiel je Seite (mm)", cmd: cmd, key: Key.clearance, options: Self.clearances,
                             fallback: "0.3", workspace: ws)
        }
        if lid != .none {
            CommandFlagRow(title: "Testdruck – nur Rand und Deckel", cmd: cmd, key: Key.test, workspace: ws)
        }
    }

    /// Build 216 (Kai: „Wandgenerator für die Box“): Muster in den vier Wänden
    @ViewBuilder private var wallRows: some View {
        CommandOptionRow(title: "Muster", cmd: cmd, key: Key.wallPattern, options: Self.walls, fallback: BoxWall.plain.rawValue,
                         workspace: ws)
        if cmd.option(Key.wallPattern, default: BoxWall.plain.rawValue) != BoxWall.plain.rawValue {
            GeneratorSizeRow(title: "Öffnung", cmd: cmd, key: Key.wallOpening, fallback: 8, range: 3...40, step: 0.5,
                             workspace: ws)
            CommandNumberRow(title: "Steg", cmd: cmd, key: Key.wallWeb, fallback: 2, workspace: ws,
                             adjust: { min(max($0, 1), 20) })
        }
    }

    /// Build 224 (Kai): Klappdeckel – Seite des Scharniers, Einschnappen, Ösen fürs Vorhängeschloss
    @ViewBuilder private var hingeRows: some View {
        CommandOptionRow(title: "Scharnier an", cmd: cmd, key: Key.hingeSide, options: Self.hingeSides,
                         fallback: BoxHingeSide.long.rawValue, workspace: ws)
        CommandFlagRow(title: "Einschnappen, wenn der Deckel zu ist", cmd: cmd, key: Key.hingeSnap, fallback: true,
                       workspace: ws)
        CommandFlagRow(title: "Ösen für ein Vorhängeschloss", cmd: cmd, key: Key.hingeLock, fallback: false, workspace: ws)
        if cmd.isOn(Key.hingeLock, default: false) {
            CommandNumberRow(title: "Loch für den Bügel Ø", cmd: cmd, key: Key.lockHole, fallback: 4.5, workspace: ws,
                             adjust: { min(max($0, 2.5), 10) })
        }
        CommandNumberRow(title: "Stiftloch Ø", cmd: cmd, key: Key.hingePin, fallback: 2, workspace: ws,
                         adjust: { min(max($0, 1.5), 6) })
    }

    /// Build 213 (Kai): Führung, Griff und Einrasten des Schiebedeckels
    @ViewBuilder private var slideRows: some View {
        CommandOptionRow(title: "Offene Seite", cmd: cmd, key: Key.opening, options: Self.openings,
                         fallback: BoxOpening.top.rawValue, workspace: ws)
        CommandOptionRow(title: "Führung", cmd: cmd, key: Key.rail, options: Self.rails, fallback: BoxRail.square.rawValue,
                         workspace: ws)
        CommandOptionRow(title: "Griff", cmd: cmd, key: Key.grip, options: Self.grips, fallback: BoxGrip.notch.rawValue,
                         workspace: ws)
        if cmd.option(Key.grip, default: "") == BoxGrip.hole.rawValue {
            CommandNumberRow(title: "Fingerloch Ø", cmd: cmd, key: Key.gripHole, fallback: 18, workspace: ws,
                             adjust: { min(max($0, 6), 40) })
        }
        CommandFlagRow(title: "Einrasten, wenn der Deckel zu ist", cmd: cmd, key: Key.snap, fallback: true, workspace: ws)
    }

    @ViewBuilder private var display: some View {
        if lid != .none {
            CommandOptionRow(title: "Deckel zeigen", cmd: cmd, key: Key.place, options: Self.places, fallback: "beside",
                             workspace: ws)
        }
        GeneratorViewRow(cmd: cmd, workspace: ws)
    }
}
