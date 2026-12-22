import SwiftUI
import simd

// Build 186 (Kai: „so ein Werkzeug … Röhrengenerator oder Verschlussgenerator. Wenn ich darauf klicke, möchte ich
// die ganzen Eigenschaften sehen und … direkt eine Vorschau, wie das fertig aussehen würde“).
//
// Eigenschaften stehen im Eigenschaften-Fenster wie bei jedem Werkzeug; die Vorschau ist das echte Modell in der
// 3D-Ansicht (Rohr und Deckel als zwei Körper, gerechnet in ClosureGenerator.swift). Darunter Wand, Deckel-Ø,
// Inhalt, Material und Gewicht. OK legt beide Körper an.

enum ClosureKey {
    static let inner = "inner"
    static let outer = "outer"
    static let length = "length"
    static let pitch = "pitch"
    static let kind = "kind"
    static let thread = "thread"
    static let starts = "starts"
    static let grip = "grip"
    static let clearance = "clearance"
    static let bottom = "bottom"
    static let place = "place"
    static let seal = "seal"
    static let lugs = "lugs"
    static let test = "test"
    /// Build 193: Außenform des Rohrs, zwei Verschlüsse, Loch im Deckel (Schalter und Ø)
    static let shape = "shape"
    static let both = "both"
    static let hole = "hole"
    static let holeSize = "holeSize"
    /// Fußpunkt des Rohrs: rechte Kante der vorhandenen Körper (leer = Ursprung)
    static let edgeX = "edgeX"
    static let baseY = "baseY"
    static let baseZ = "baseZ"
    /// Ergebniszeilen der letzten Vorschau (mit Zeilenumbruch getrennt)
    static let info = "info"
    static let advice = "advice"
}

enum ClosureCommand: ModelCommandDriver {
    static let id: ModelCommandID = .closure
    static let title = "Verschlussgenerator"
    static let icon = "cylinder.split.1x2"
    static var explanation: String? {
        "Maße des Rohrs eingeben, Verschluss wählen (Schraubdeckel, Bajonett, Steckdeckel, Schnappdeckel, Stopfen) – Rohr und passender Deckel entstehen als zwei Körper. Das Rohr kann außen eine andere Form bekommen und an beiden Enden einen Verschluss, der Deckel ein Loch. Der Deckel "
            + "liegt druckfertig daneben (Öffnung nach oben). Links steht, wofür Verschluss und Gewinde gut sind, "
            + "dazu Wand, Inhalt und Material. Das Spiel ist der Abstand zwischen Rohr und Deckel für "
            + "den 3D-Druck: 0,3 mm passt bei den meisten Druckern, bei strammem Sitz 0,4 wählen."
    }

    static func make(_ ws: Workspace) -> ModelCommand {
        // Build 189 (Kai: „die Position … könnten wir doch einfach entfernen“): kein Auswahlfeld. Das Rohr steht
        // neben den vorhandenen Körpern und lässt sich danach wie jeder Körper verschieben.
        let cmd = ModelCommand(id, inputs: [])
        let model = ws.model
        cmd.putNumber(ClosureKey.inner, 40)
        cmd.putNumber(ClosureKey.outer, 46)
        cmd.putNumber(ClosureKey.length, 120)
        cmd.putNumber(ClosureKey.pitch, 4)
        cmd.choices[ClosureKey.kind] = ClosureKind.screw.rawValue
        cmd.choices[ClosureKey.thread] = ClosureThread.printable.rawValue
        cmd.choices[ClosureKey.starts] = "2"
        cmd.choices[ClosureKey.grip] = ClosureGrip.scallops.rawValue
        cmd.choices[ClosureKey.clearance] = "0.3"
        cmd.choices[ClosureKey.bottom] = "closed"
        cmd.choices[ClosureKey.place] = "beside"
        cmd.choices[ClosureKey.lugs] = "3"
        cmd.choices[ClosureKey.shape] = ClosureTubeShape.round.rawValue
        cmd.choices[GeneratorKey.view] = "full"
        cmd.putNumber(ClosureKey.holeSize, 10)
        // Neben die vorhandenen Körper stellen (rechte Kante gemerkt, damit die Vorschau selbst nichts verschiebt)
        if model.bodies.contains(where: { !$0.isHidden }), let box = model.mesh.bounds {
            cmd.putNumber(ClosureKey.edgeX, Double(box.max.x) + 12)
            cmd.putNumber(ClosureKey.baseY, Double(box.min.y + box.max.y) / 2)
            cmd.putNumber(ClosureKey.baseZ, Double(box.min.z))
        }
        cmd.autoOperation = false
        model.resetSelection()
        ws.tool = .select
        return cmd
    }

    /// Maße und Wahl aus dem Befehl
    static func spec(_ cmd: ModelCommand) -> ClosureSpec {
        var spec = ClosureSpec()
        spec.inner = cmd.number(ClosureKey.inner, default: 40)
        spec.outer = cmd.number(ClosureKey.outer, default: 46)
        spec.length = cmd.number(ClosureKey.length, default: 120)
        spec.pitch = cmd.number(ClosureKey.pitch, default: 4)
        spec.kind = ClosureKind(rawValue: cmd.option(ClosureKey.kind, default: "")) ?? .screw
        spec.thread = ClosureThread(rawValue: cmd.option(ClosureKey.thread, default: "")) ?? .printable
        spec.starts = Int(cmd.option(ClosureKey.starts, default: "2")) ?? 2
        spec.grip = ClosureGrip(rawValue: cmd.option(ClosureKey.grip, default: "")) ?? .scallops
        spec.clearance = Double(cmd.option(ClosureKey.clearance, default: "0.3")) ?? 0.3
        spec.closedBottom = cmd.option(ClosureKey.bottom, default: "closed") == "closed"
        spec.place = ClosurePlace(rawValue: cmd.option(ClosureKey.place, default: "beside")) ?? .beside
        spec.seal = cmd.isOn(ClosureKey.seal, default: false)
        spec.lugs = Int(cmd.option(ClosureKey.lugs, default: "3")) ?? 3
        spec.testPrint = cmd.isOn(ClosureKey.test, default: false)
        spec.tubeShape = ClosureTubeShape(rawValue: cmd.option(ClosureKey.shape, default: "")) ?? .round
        spec.bothEnds = cmd.isOn(ClosureKey.both, default: false)
        spec.capHole = cmd.isOn(ClosureKey.hole, default: false) ? cmd.number(ClosureKey.holeSize, default: 10) : 0
        return spec
    }

    static func origin(_ cmd: ModelCommand, spec: ClosureSpec) -> SIMD3<Double> {
        guard cmd.values[ClosureKey.edgeX] != nil else { return .zero }
        let x: Double = cmd.number(ClosureKey.edgeX, default: 0) + spec.tubeReach
        return SIMD3<Double>(x, cmd.number(ClosureKey.baseY, default: 0), cmd.number(ClosureKey.baseZ, default: 0))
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
        let started = Date()
        let built = model.closureShapes(spec, at: base)
        guard let result = built.result else {
            // Build 212: der letzte gültige Stand bleibt zu sehen, die Meldung steht im Info-Fenster, OK ist gesperrt
            cmd.choices[ClosureKey.advice] = nil
            return built.error ?? "Maße ungültig."
        }
        let solved = Date()
        show(result, spec: spec, base: base, cut: GeneratorPlacement.showsCut(cmd), model: model)
        let shown = Date()
        var lines: [String] = infoLines(spec, result)
        // Build 193 (Kai: „Das dauert teilweise echt lange“): zeigen, wo die Zeit bleibt – beim Rechnen der Körper
        // oder beim Aufbau der Anzeige
        let solving: Double = solved.timeIntervalSince(started)
        let drawing: Double = shown.timeIntervalSince(solved)
        if solving + drawing > 0.4 {
            lines.append("Rechenzeit: Körper \(number(solving)) s · Anzeige \(number(drawing)) s")
        }
        cmd.choices[ClosureKey.info] = lines.joined(separator: "\n")
        cmd.choices[ClosureKey.advice] = advice(spec, result)
        return nil
    }

    /// Vorschau: Rohr und Deckel als neue Körper. cut = Schnittansicht – ein echter Schnitt längs durch die
    /// Rohrachse mit ebenen Schnittflächen (Build 193, Kai: „als wenn es ein Vollkörper wäre“), die Deckel farbig.
    private static func show(_ result: ClosureResult, spec: ClosureSpec, base: SIMD3<Double>, cut: Bool, model: ModelStore) {
        let prefix: String = spec.testPrint ? "Test " : ""
        let tubeName: String = "\(prefix)Rohr Ø \(LengthUnit.current.format(spec.outer))"
        var parts: [GeneratorPart] = [GeneratorPart(shape: result.tube, name: tubeName, cutColor: nil)]
        parts.append(GeneratorPart(shape: result.cap, name: prefix + spec.kind.rawValue, cutColor: GeneratorColor.second))
        if let second = result.secondCap {
            parts.append(GeneratorPart(shape: second, name: "\(spec.kind.rawValue) unten", cutColor: GeneratorColor.third))
        }
        let title: String = spec.testPrint ? "Testdruck \(spec.kind.rawValue)" : "Rohr mit \(spec.kind.rawValue)"
        model.showGenerator(parts, title: title, cut: cut, planeY: base.y)
    }

    private static func number(_ value: Double, _ digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    /// Wand, Deckel, Inhalt, Material und Gewicht (PLA 1,24 g/cm³)
    static func infoLines(_ spec: ClosureSpec, _ result: ClosureResult) -> [String] {
        var lines: [String] = []
        lines.append("Wand \(number(spec.wall, 2)) mm · Deckel Ø \(number(result.capDiameter)) mm")
        if spec.kind == .screw {
            let turns: Double = result.engaged / (spec.pitch * Double(max(spec.starts, 1)))
            lines.append("Gewinde \(number(result.engaged)) mm im Eingriff, \(number(result.threadDepth, 2)) mm tief · "
                         + "zu nach \(number(turns)) Umdrehungen")
        }
        if spec.kind == .bayonet {
            let layout = ClosureBayonet(lugs: spec.lugs)
            let degrees: Double = layout.turn * 180 / Double.pi
            lines.append("Bajonett mit \(layout.lugs) Nocken · zu nach \(number(degrees, 0))° Drehung im Uhrzeigersinn")
        }
        if result.acrossFlats > 0 {
            lines.append("Deckel Sechskant, Schlüsselweite \(number(result.acrossFlats, 0)) mm")
        }
        if spec.shaped {
            let flats: Double = 2 * (spec.outer / 2 + ClosureSpec.shapeMargin)
            switch spec.tubeShape {
            case .hex, .octagon, .square:
                lines.append("Rohr außen \(spec.tubeShape.rawValue), \(number(flats)) mm über die Flächen")
            case .cone:
                lines.append("Rohr außen konisch, unten Ø \(number(spec.outer + 2 * spec.coneFoot)) mm")
            default:
                lines.append("Rohr außen \(spec.tubeShape.rawValue), größter Ø \(number(2 * spec.tubeReach)) mm")
            }
        }
        if spec.doubled {
            lines.append("Zwei Verschlüsse: beide Enden gleich, zwei gleiche Deckel")
        }
        if spec.testPrint {
            let stub: Double = spec.neck + ClosureSpec.testCollar
            lines.append("Testdruck: Rohrstück \(number(stub)) mm hoch, Verschluss wie am ganzen Rohr")
        } else {
            let content: Double = spec.innerVolume / 1000
            lines.append(spec.closedBottom || spec.doubled ? "Inhalt \(number(content, content < 20 ? 1 : 0)) ml"
                                                           : "Inhalt \(number(content, content < 20 ? 1 : 0)) ml (Boden offen)")
        }
        let material: Double = (result.tube.volume + result.cap.volume + (result.secondCap?.volume ?? 0)) / 1000
        if material > 0 {
            lines.append("Material \(number(material)) cm³ · ca. \(number(material * 1.24, 0)) g PLA")
        }
        return lines
    }

    /// Hinweis zur Druckbarkeit; nil = nichts zu sagen
    static func advice(_ spec: ClosureSpec, _ result: ClosureResult) -> String? {
        if spec.doubled {
            // Das untere Ende ist das obere, auf den Kopf gestellt – was oben ohne Stützen druckt, hängt unten über
            if spec.kind == .screw, spec.thread != .printable {
                return "Am unteren Ende steht dieses Gewinde beim Drucken auf dem Kopf und hängt stark über. Für zwei "
                    + "Verschlüsse „Druck 45°“ wählen – das druckt an beiden Enden gleich."
            }
            if spec.kind == .bayonet || spec.kind == .slip || spec.kind == .snap {
                return "Am unteren Ende hängt der Absatz bzw. die Nocke beim Drucken über. Mit Stützen am unteren Ende "
                    + "drucken oder das Rohr liegend drucken."
            }
        }
        if spec.kind == .screw {
            let rest: Double = spec.wall - spec.clearance / 2 - result.threadDepth
            if rest < 1.2 {
                return "Unter dem Gewinde bleibt nur \(number(rest, 2)) mm Wand – dickere Wand oder kleinere Steigung wählen."
            }
            if spec.thread == .trapezoidal || spec.thread == .round {
                let play: String = spec.thread == .round && spec.clearance < 0.45 ? " und 0,5 mm Spiel" : ""
                return "Die Flanken stehen nur 15° schräg und hängen beim Drucken stark über: sauber nur mit feiner "
                    + "Schichthöhe (0,1–0,15 mm)\(play). „Druck 45°“ ist die sichere Wahl."
            }
            if spec.thread == .metric {
                return "Metrisch 60° druckt mit 60° Überhang – klappt mit 0,2 mm Schichthöhe, „Druck 45°“ ist unempfindlicher."
            }
        }
        if spec.kind == .bayonet {
            return "Rastet die Nocke zu streng oder gar nicht ein: Spiel eine Stufe ändern und nur den Deckel neu drucken."
        }
        if spec.kind == .snap {
            return "Der Deckel muss sich beim Aufdrücken leicht dehnen – PETG schnappt besser als PLA. Zu stramm: Spiel 0,4 wählen."
        }
        if spec.kind == .slip, spec.wall < 2.4 {
            return "Die Deckelwand wird \(number(spec.wall / 2 - spec.clearance / 2, 2)) mm dünn – ab 3 mm Rohrwand hält der Steckdeckel besser."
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
        // Die Schnittansicht ist nur Anzeige: angelegt werden die ganzen Körper (aus dem Zwischenspeicher)
        if GeneratorPlacement.showsCut(cmd) {
            let base: SIMD3<Double> = origin(cmd, spec: spec)
            if let result = ws.model.closureShapes(spec, at: base).result {
                show(result, spec: spec, base: base, cut: false, model: ws.model)
            }
        }
        ws.model.commitPreview()
        if spec.testPrint {
            ws.model.message = "Testdruck angelegt: Rohrstück und \(spec.kind.rawValue). Passt das Spiel, den Haken bei "
                + "„Testdruck“ herausnehmen und das ganze Rohr erzeugen."
            return
        }
        switch spec.place {
        case .beside:
            ws.model.message = "Rohr und \(spec.kind.rawValue) angelegt – beide stehen druckfertig nebeneinander."
        case .above:
            ws.model.message = "Rohr und \(spec.kind.rawValue) angelegt – der Deckel steht über dem Rohr."
        case .seated:
            ws.model.message = "Rohr und \(spec.kind.rawValue) angelegt – der Deckel sitzt auf dem Rohr."
        }
    }

    /// Außen- und Innen-Ø halten Abstand: wer geändert wird, schiebt den anderen mit (mindestens 1,5 mm Wand)
    static func keepWall(_ cmd: ModelCommand, changed key: String, to value: Double) {
        if key == ClosureKey.inner {
            let outer: Double = cmd.number(ClosureKey.outer, default: 46)
            if outer < value + 3 { cmd.putNumber(ClosureKey.outer, value + 3) }
        } else if key == ClosureKey.outer {
            let inner: Double = cmd.number(ClosureKey.inner, default: 40)
            if inner > value - 3 { cmd.putNumber(ClosureKey.inner, max(value - 3, 4)) }
        }
    }

    static func rows(_ cmd: ModelCommand, _ ws: Workspace) -> AnyView {
        AnyView(ClosureRows(cmd: cmd, ws: ws))
    }
}

/// Build 190 (Kai: „eigene Voreinstellungen speichern“): eine gespeicherte Vorlage des Verschlussgenerators.
struct ClosurePreset: Codable, Identifiable, Equatable {
    var name: String
    var values: [String: String]
    var choices: [String: String]
    var flags: [String: Bool]

    var id: String { name }
}

enum ClosurePresets {
    static let storageKey = "closure.presets"
    static let valueKeys = [ClosureKey.inner, ClosureKey.outer, ClosureKey.length, ClosureKey.pitch, ClosureKey.holeSize]
    static let choiceKeys = [ClosureKey.kind, ClosureKey.thread, ClosureKey.starts, ClosureKey.grip, ClosureKey.clearance,
                             ClosureKey.bottom, ClosureKey.lugs, ClosureKey.shape]
    static let flagKeys = [ClosureKey.seal, ClosureKey.both, ClosureKey.hole]

    static func load() -> [ClosurePreset] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let list = try? JSONDecoder().decode([ClosurePreset].self, from: data) else { return [] }
        return list
    }

    static func store(_ list: [ClosurePreset]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    /// Stand des Befehls als Vorlage; der Name nennt Verschluss, Maße und Spiel
    @MainActor static func capture(_ cmd: ModelCommand) -> ClosurePreset {
        let spec = ClosureCommand.spec(cmd)
        let text: (Double) -> String = { value in value.formatted(.number.precision(.fractionLength(0...1))) }
        let sizes: String = "Ø \(text(spec.outer))/\(text(spec.inner)) × \(text(spec.length))"
        let name: String = "\(spec.kind.rawValue) \(sizes), Spiel \(text(spec.clearance))"
        var preset = ClosurePreset(name: name, values: [:], choices: [:], flags: [:])
        for key in valueKeys { preset.values[key] = cmd.values[key] }
        for key in choiceKeys { preset.choices[key] = cmd.choices[key] }
        for key in flagKeys { preset.flags[key] = cmd.flags[key] }
        return preset
    }

    static func apply(_ preset: ClosurePreset, to cmd: ModelCommand) {
        for key in valueKeys { if let value = preset.values[key] { cmd.values[key] = value } }
        for key in choiceKeys { if let value = preset.choices[key] { cmd.choices[key] = value } }
        for key in flagKeys { cmd.flags[key] = preset.flags[key] ?? false }
    }

    /// Gleicher Name ersetzt die alte Vorlage; die neueste steht oben
    static func adding(_ preset: ClosurePreset, to list: [ClosurePreset]) -> [ClosurePreset] {
        var next = list.filter { $0.name != preset.name }
        next.insert(preset, at: 0)
        store(next)
        return next
    }

    static func removing(_ preset: ClosurePreset, from list: [ClosurePreset]) -> [ClosurePreset] {
        let next = list.filter { $0.name != preset.name }
        store(next)
        return next
    }
}

/// Maß mit Zahlenfeld und Schieber; der Schieber rechnet erst beim Loslassen neu (das Gewinde braucht einen Moment).
private struct ClosureSizeRow: View {
    let title: String
    @ObservedObject var cmd: ModelCommand
    let key: String
    let fallback: Double
    let range: ClosedRange<Double>
    let workspace: Workspace

    private func clamped(_ value: Double) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CommandNumberRow(title: title, cmd: cmd, key: key, fallback: fallback, workspace: workspace,
                             adjust: { value in
                                 let limited: Double = clamped(value)
                                 ClosureCommand.keepWall(cmd, changed: key, to: limited)
                                 return limited
                             })
            Slider(value: Binding(get: { clamped(cmd.number(key, default: fallback)) },
                                  set: { value in
                                      let stepped: Double = (value * 2).rounded() / 2
                                      cmd.putNumber(key, stepped)
                                      ClosureCommand.keepWall(cmd, changed: key, to: stepped)
                                  }), in: range) { editing in
                if !editing { CommandCache.refreshNow(cmd, workspace) }
            }
            .accessibilityLabel(title)
        }
    }
}

private struct ClosureRows: View {
    @ObservedObject var cmd: ModelCommand
    let ws: Workspace

    private typealias Key = ClosureKey

    private static let kinds = ClosureKind.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let threads = ClosureThread.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let grips = ClosureGrip.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }
    private static let starts = ["1", "2", "3", "4"].map { CommandChoice(id: $0, title: $0) }
    private static let lugs = ["2", "3", "4"].map { CommandChoice(id: $0, title: $0) }
    private static let clearances = [("0.2", "0,2"), ("0.3", "0,3"), ("0.4", "0,4"), ("0.5", "0,5")]
        .map { CommandChoice(id: $0.0, title: $0.1) }
    private static let bottoms = [CommandChoice(id: "closed", title: "Geschlossen"), CommandChoice(id: "open", title: "Offen")]
    private static let places = [CommandChoice(id: "beside", title: "Daneben"), CommandChoice(id: "above", title: "Über dem Rohr"),
                                 CommandChoice(id: "seated", title: "Aufgesetzt")]
    private static let shapes = ClosureTubeShape.allCases.map { CommandChoice(id: $0.rawValue, title: $0.rawValue) }

    @State private var presets: [ClosurePreset] = ClosurePresets.load()

    private var kind: ClosureKind {
        ClosureKind(rawValue: cmd.option(Key.kind, default: "")) ?? .screw
    }

    private var shape: ClosureTubeShape {
        ClosureTubeShape(rawValue: cmd.option(Key.shape, default: "")) ?? .round
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            presetMenu
            PaletteSection("Rohr", collapsible: false) { tube }
            PaletteSection("Verschluss", collapsible: false) { closure }
            PaletteSection("Anzeige", collapsible: false) { display }
            if cmd.isOn(Key.test, default: false) {
                PaletteHint(text: "Es entstehen nur ein kurzes Rohrstück mit dem Verschluss und der Deckel dazu "
                            + "(Schraubdeckel als offener Ring). Erst das drucken und das Spiel prüfen.")
            }
            if cmd.option(Key.place, default: "beside") != "beside" {
                PaletteHint(text: "Zum Drucken „Daneben“ wählen: dort liegt der Deckel mit der Öffnung nach oben.")
            }
        }
    }

    @ViewBuilder private var tube: some View {
        ClosureSizeRow(title: "Innen-Ø", cmd: cmd, key: Key.inner, fallback: 40, range: 4...200, workspace: ws)
        ClosureSizeRow(title: "Außen-Ø", cmd: cmd, key: Key.outer, fallback: 46, range: 7...210, workspace: ws)
        ClosureSizeRow(title: "Länge", cmd: cmd, key: Key.length, fallback: 120, range: 15...400, workspace: ws)
        CommandOptionRow(title: "Form außen", cmd: cmd, key: Key.shape, options: Self.shapes,
                         fallback: ClosureTubeShape.round.rawValue, workspace: ws)
        if shape != .round {
            PaletteHint(text: shape.purpose + " Innen bleibt das Rohr rund, der Verschluss sitzt auf einem runden Stück.")
        }
        CommandFlagRow(title: "Verschluss an beiden Enden", cmd: cmd, key: Key.both, workspace: ws)
        if !cmd.isOn(Key.both, default: false) {
            CommandOptionRow(title: "Boden", cmd: cmd, key: Key.bottom, options: Self.bottoms, fallback: "closed",
                             workspace: ws)
        }
    }

    @ViewBuilder private var closure: some View {
        CommandOptionRow(title: "Art", cmd: cmd, key: Key.kind, options: Self.kinds, fallback: ClosureKind.screw.rawValue,
                         workspace: ws)
        switch kind {
        case .screw:
            CommandOptionRow(title: "Gewinde", cmd: cmd, key: Key.thread, options: Self.threads,
                             fallback: ClosureThread.printable.rawValue, workspace: ws)
            CommandNumberRow(title: "Steigung", cmd: cmd, key: Key.pitch, fallback: 4, workspace: ws,
                             adjust: { min(max(($0 * 2).rounded() / 2, 2), 8) })
            CommandOptionRow(title: "Gänge", cmd: cmd, key: Key.starts, options: Self.starts, fallback: "2", workspace: ws)
            CommandOptionRow(title: "Griff am Deckel", cmd: cmd, key: Key.grip, options: Self.grips,
                             fallback: ClosureGrip.scallops.rawValue, workspace: ws)
        case .bayonet:
            CommandOptionRow(title: "Nocken", cmd: cmd, key: Key.lugs, options: Self.lugs, fallback: "3", workspace: ws)
            CommandOptionRow(title: "Griff am Deckel", cmd: cmd, key: Key.grip, options: Self.grips,
                             fallback: ClosureGrip.scallops.rawValue, workspace: ws)
            PaletteHint(text: "Deckel aufsetzen und im Uhrzeigersinn drehen, bis die Nocken einrasten.")
        case .slip:
            PaletteHint(text: "Das Rohr bekommt oben einen Absatz, der Deckel sitzt außen bündig und hält durch Reibung.")
        case .snap:
            PaletteHint(text: "Wie der Steckdeckel, dazu eine Wulst am Rohr und eine Rille im Deckel: er schnappt hörbar ein.")
        case .plug:
            CommandFlagRow(title: "Nut für Dichtring (2 mm Schnur)", cmd: cmd, key: Key.seal, workspace: ws)
            PaletteHint(text: "Der Stopfen steckt im Rohr, sein Rand liegt oben auf.")
        }
        CommandOptionRow(title: "Spiel für den Druck (mm)", cmd: cmd, key: Key.clearance, options: Self.clearances,
                         fallback: "0.3", workspace: ws)
        CommandFlagRow(title: "Loch im Deckel", cmd: cmd, key: Key.hole, workspace: ws)
        if cmd.isOn(Key.hole, default: false) {
            CommandNumberRow(title: "Loch-Ø", cmd: cmd, key: Key.holeSize, fallback: 10, workspace: ws,
                             adjust: { min(max(($0 * 2).rounded() / 2, 1), 200) })
        }
        CommandFlagRow(title: "Testdruck – nur der Verschluss", cmd: cmd, key: Key.test, workspace: ws)
    }

    @ViewBuilder private var display: some View {
        CommandOptionRow(title: "Deckel zeigen", cmd: cmd, key: Key.place, options: Self.places, fallback: "beside",
                         workspace: ws)
        GeneratorViewRow(cmd: cmd, workspace: ws)
    }

    /// Build 190: eigene Vorlagen – bewährte Maße samt Verschluss und Spiel speichern und wieder laden
    private var presetMenu: some View {
        Menu {
            Button {
                let preset = ClosurePresets.capture(cmd)
                presets = ClosurePresets.adding(preset, to: presets)
                ws.model.message = "Vorlage „\(preset.name)“ gespeichert."
            } label: {
                Label("Aktuelle Maße als Vorlage speichern", systemImage: "plus")
            }
            if !presets.isEmpty {
                Section("Vorlage laden") {
                    ForEach(presets) { preset in
                        Button(preset.name) {
                            ClosurePresets.apply(preset, to: cmd)
                            CommandCache.refreshNow(cmd, ws)
                        }
                    }
                }
                Menu("Vorlage löschen") {
                    ForEach(presets) { preset in
                        Button(preset.name, role: .destructive) {
                            presets = ClosurePresets.removing(preset, from: presets)
                        }
                    }
                }
            }
        } label: {
            Label(presets.isEmpty ? "Vorlagen" : "Vorlagen (\(presets.count))", systemImage: "bookmark")
                .frame(maxWidth: .infinity, minHeight: PaletteStyle.touch)
        }
        .buttonStyle(.bordered)
    }
}

/// Build 189 (Kai: „links ein kleines Fensterchen … wofür das Gewinde geeignet ist“ und „die Vorschau … links mit
/// unter die Information packen“): Info-Fenster links oben, solange der Verschlussgenerator offen ist. Nur Anzeige –
/// Berührungen gehen durch zum Modell.
struct ClosureInfoCard: View {
    @ObservedObject var cmd: ModelCommand

    private var kind: ClosureKind {
        ClosureKind(rawValue: cmd.option(ClosureKey.kind, default: "")) ?? .screw
    }

    private var thread: ClosureThread {
        ClosureThread(rawValue: cmd.option(ClosureKey.thread, default: "")) ?? .printable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            block(kind.rawValue, kind.purpose)
            if kind == .screw {
                block("Gewinde \(thread.rawValue)", thread.purpose)
            }
            Divider()
            values
            warning
        }
        .padding(12)
        .frame(width: 270, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var values: some View {
        let lines: [String] = cmd.option(ClosureKey.info, default: "").split(separator: "\n").map(String.init)
        if let error = cmd.error {
            // Build 212: Meldung hier statt nur im Eigenschaften-Fenster
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "xmark.octagon.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                Text(lines.isEmpty ? error : error + " Zu sehen ist der letzte gültige Stand.")
                    .font(.footnote.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if lines.isEmpty {
            if cmd.error == nil {
                Text("Wird gerechnet …")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.footnote)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var warning: some View {
        if let advice = cmd.choices[ClosureKey.advice] {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text(advice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
